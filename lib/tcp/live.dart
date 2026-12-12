import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/http/live.dart';
import 'package:PiliPlus/services/logger.dart';
import 'package:PiliPlus/utils/diag_log.dart';
import 'package:PiliPlus/utils/live_reconnect_policy.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

class PackageHeader {
  final int protocolVer;
  final int operationCode;
  final int seq;

  @override
  String toString() {
    return 'PackageHeader{protocolVer: $protocolVer, operationCode: $operationCode, seq: $seq}';
  }

  const PackageHeader({
    required this.protocolVer,
    required this.operationCode,
    required this.seq,
  });

  Uint8List toBytes(int contentSize) {
    final bytes = ByteData(0x10)
      ..setInt32(0, 0x10 + contentSize, Endian.big)
      ..setInt16(4, 0x10, Endian.big)
      ..setInt16(6, protocolVer, Endian.big)
      ..setInt32(8, operationCode, Endian.big)
      ..setInt32(12, seq, Endian.big);
    return bytes.buffer.asUint8List();
  }
}

class PackageHeaderRes extends PackageHeader {
  PackageHeaderRes({
    required this.totalSize,
    required this.headerSize,
    required super.protocolVer,
    required super.operationCode,
    required super.seq,
  });
  final int totalSize;
  final int headerSize;

  static PackageHeaderRes? fromBytesData(Uint8List data) {
    if (data.length < 10) {
      logger.w('数据不足以解析PackageHeader');
      return null;
    }
    final byteData = ByteData.sublistView(data);

    final totalSize = byteData.getUint32(0, Endian.big);
    final headerSize = byteData.getUint16(4, Endian.big);
    final protocolVer = byteData.getUint16(6, Endian.big);
    final operationCode = byteData.getUint32(8, Endian.big);
    final seq = byteData.getUint32(12, Endian.big);

    return PackageHeaderRes(
      totalSize: totalSize,
      headerSize: headerSize,
      protocolVer: protocolVer,
      operationCode: operationCode,
      seq: seq,
    );
  }

  @override
  String toString() {
    return 'PackageHeaderRes{totalSize: $totalSize, headerSize: $headerSize, protocolVer: $protocolVer, operationCode: $operationCode, seq: $seq}';
  }
}

abstract class Message {
  String toJsonStr();
}

class AuthMessage implements Message {
  int roomid;
  int uid;
  int protover;
  String platform;
  int type;
  String key;

  AuthMessage({
    required this.roomid,
    required this.uid,
    required this.protover,
    required this.platform,
    required this.type,
    required this.key,
  });

  @override
  String toJsonStr() {
    final message = {
      'roomid': roomid,
      'uid': uid,
      'protover': protover,
      'platform': platform,
      'type': type,
      'key': key,
    };
    return jsonEncode(message);
  }
}

abstract class AbstractPackage<T> {
  PackageHeader header;
  T body;
  Uint8List marshal();
  AbstractPackage({required this.header, required this.body});
}

//认证包
class AuthPackage extends AbstractPackage<Message> {
  AuthPackage({required super.header, required super.body});

  @override
  Uint8List marshal() {
    final json = utf8.encode(body.toJsonStr());
    final buffer = BytesBuilder()
      ..add(header.toBytes(json.length))
      ..add(json);
    return buffer.toBytes();
  }
}

//心跳包
class HeartbeatPackage extends AbstractPackage<dynamic> {
  HeartbeatPackage({required super.header, super.body});

  @override
  Uint8List marshal() {
    return header.toBytes(0);
  }
}

class LiveMessageStream {
  String streamToken;
  int roomId, uid;
  List<String> servers;
  final List<void Function(dynamic obj)> _eventListeners = [];
  LiveMessageStream({
    required this.streamToken,
    required this.roomId,
    required this.uid,
    required this.servers,
  }) {
    _reconnect = LiveReconnectController(
      connect: _connect,
      onConnected: _onConnected,
      onMessage: _onMessage,
      onHeartbeat: _onHeartbeat,
      onDisconnected: _onDisconnected,
    );
  }

  static final _zlib = ZLibDecoder();

  static const String logTag = "LiveStreamService";

  late final LiveReconnectController _reconnect;
  bool _started = false;
  bool _closed = false;
  int _heartbeatSeq = 1;

  Future<void> init() async {
    if (_closed || _started) return;
    _started = true;
    await _reconnect.start();
  }

  Future<LiveSocketConnection> _connect(int generation) async {
    if (generation > 1) {
      await _refreshDanmakuConfig();
    }
    return _WebSocketLiveConnection(await _openChannel());
  }

  Future<void> _refreshDanmakuConfig() async {
    final res = await LiveHttp.liveRoomGetDanmakuToken(roomId: roomId);
    final info = res.dataOrNull;
    if (info == null) {
      throw StateError('refresh danmaku config failed');
    }
    final nextServers = <String>[];
    for (final host in info.hostList) {
      final name = host.host;
      final port = host.wssPort;
      if (name == null || name.isEmpty || port == null) continue;
      nextServers.add('wss://$name:$port/sub');
    }
    if (nextServers.isEmpty) {
      throw StateError('refresh danmaku host list is empty');
    }
    streamToken = info.token;
    servers = nextServers;
  }

  Future<WebSocketChannel> _openChannel() async {
    Object? lastError;
    for (final server in servers) {
      WebSocketChannel? channel;
      try {
        channel = WebSocketChannel.connect(Uri.parse(server));
        await channel.ready.timeout(const Duration(seconds: 8));
        return channel;
      } catch (error) {
        lastError = error;
        try {
          await channel?.sink.close();
        } catch (_) {}
      }
    }
    throw Exception('all servers connect failed: $lastError');
  }

  void _onConnected(int generation, LiveSocketConnection connection) {
    _heartbeatSeq = 1;
    final authPackage = AuthPackage(
      header: const PackageHeader(
        protocolVer: 1,
        operationCode: 7,
        seq: 1,
      ),
      body: AuthMessage(
        roomid: roomId,
        uid: uid,
        protover: 3,
        platform: 'web',
        type: 2,
        key: streamToken,
      ),
    );
    connection.send(authPackage.marshal());
  }

  void _onMessage(int generation, dynamic data) {
    if (!_reconnect.isCurrentGeneration(generation)) return;
    onData(data);
  }

  void _onHeartbeat(int generation, LiveSocketConnection connection) {
    final package = HeartbeatPackage(
      header: PackageHeader(
        protocolVer: 1,
        operationCode: 2,
        seq: _heartbeatSeq++,
      ),
    );
    connection.send(package.marshal());
  }

  void _onDisconnected(
    int generation,
    LiveDisconnectReason reason,
    Object? error,
  ) {
    final message =
        '$logTag disconnected gen=$generation reason=${reason.name}'
        '${error == null ? '' : ' error=$error'}';
    DiagLog.log('live.reconnect', message);
    if (kDebugMode) logger.w(message);
    if (generation == 1 && reason == LiveDisconnectReason.connectFailed) {
      SmartDialog.showToast("弹幕地址链接失败: ${error ?? reason.name}");
    }
  }

  @pragma('vm:notify-debugger-on-exception')
  void _processingData(Uint8List data) {
    try {
      final subHeader = PackageHeaderRes.fromBytesData(data);
      if (subHeader != null) {
        if (_eventListeners.isNotEmpty) {
          final msgBody = jsonDecode(
            utf8.decode(
              Uint8List.sublistView(
                data,
                subHeader.headerSize,
                subHeader.totalSize,
              ),
            ),
          );
          for (final f in _eventListeners) {
            f(msgBody);
          }
        }
        if (subHeader.totalSize < data.length) {
          _processingData(Uint8List.sublistView(data, subHeader.totalSize));
        }
      }
    } catch (_) {}
  }

  void addEventListener(void Function(dynamic) func) {
    _eventListeners.add(func);
  }

  @pragma('vm:notify-debugger-on-exception')
  void onData(dynamic data) {
    final header = PackageHeaderRes.fromBytesData(data as Uint8List);
    if (header != null) {
      //心跳包回复不用处理
      if (header.operationCode == 3) return;
      //认证回复不用处理
      if (header.operationCode == 8) return;
      final List<int> decompressedData;
      try {
        switch (header.protocolVer) {
          case 0:
          case 1:
            _processingData(data);
            return;
          case 2:
            decompressedData = _zlib.convert(Uint8List.sublistView(data, 0x10));
            break;
          case 3:
            decompressedData = Request.brotli.convert(
              Uint8List.sublistView(data, 0x10),
            );
          //debugPrint('Body: ${utf8.decode()}');
          default:
            return;
        }
        _processingData(
          decompressedData is Uint8List
              ? decompressedData
              : Uint8List.fromList(decompressedData),
        );
      } catch (_) {}
    }
  }

  void close() {
    if (_closed) return;
    _closed = true;
    if (kDebugMode) logger.i("$logTag close $hashCode");
    _eventListeners.clear();
    unawaited(_reconnect.close());
  }
}

class _WebSocketLiveConnection implements LiveSocketConnection {
  _WebSocketLiveConnection(this._channel);

  final WebSocketChannel _channel;

  @override
  Stream<dynamic> get stream => _channel.stream;

  @override
  void send(List<int> data) {
    _channel.sink.add(data);
  }

  @override
  Future<void> close() => _channel.sink.close();
}
