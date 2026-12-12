import 'dart:async';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/http/api.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_parser.dart';
import 'package:PiliPlus/utils/bas/bas_special_index.dart';
import 'package:PiliPlus/utils/diag_log.dart';
import 'package:dio/dio.dart';

const int _maxSpecialFileBytes = 2 * 1024 * 1024;
const int _maxIndexedBytes = 48 * 1024 * 1024;
const int _maxSpecialEntries = 20000;
const int _maxWindowRecords = 128;
const int _windowLookAheadMs = 6000;

/// 从 `x/v2/dm/web/view` 的 `specialDms` 文件按需读取 BAS。
///
/// gRPC `DmSegMobile` 通常不带 mode 9；真实 BAS 多数只在 `specialDms` 的
/// `.bin` 里。这里只索引时间/模式和字节偏移，内容在播放窗口内才拉取。
class BasSpecialDanmaku {
  BasSpecialDanmaku({required this.cid, this.aid});

  final int cid;
  final int? aid;
  final List<_SpecialRecord> _records = [];
  final Dio _dio = Dio(
    BaseOptions(
      connectTimeout: const Duration(seconds: 10),
      receiveTimeout: const Duration(seconds: 15),
      followRedirects: false,
      validateStatus: (_) => true,
      responseType: ResponseType.bytes,
      headers: const {
        'Referer': 'https://www.bilibili.com/',
        'Accept-Encoding': 'identity',
        'User-Agent':
            'Mozilla/5.0 (Windows NT 10.0; Win64; x64) '
            'AppleWebKit/537.36 (KHTML, like Gecko) '
            'Chrome/120.0.0.0 Safari/537.36',
      },
    ),
  );

  Future<void>? _indexFuture;
  bool _loading = false;
  bool _indexComplete = false;
  bool _disposed = false;

  Future<void> startIndex() => _indexFuture ??= _buildIndex();

  Future<List<BasDanmaku>> loadWindow(int positionMs) async {
    if (_records.isEmpty || _loading || _disposed) return const [];
    final start = math.max(0, positionMs);
    final end = start + _windowLookAheadMs;
    final candidates = <_SpecialRecord>[];
    for (final record in _records) {
      if (record.entry.startTimeMs >= end) {
        if (_indexComplete) break;
        continue;
      }
      candidates.add(record);
    }
    if (candidates.isEmpty) return const [];
    if (candidates.length > _maxWindowRecords) {
      final first = candidates.first;
      candidates
        ..removeRange(0, candidates.length - _maxWindowRecords + 1)
        ..insert(0, first);
    }

    _loading = true;
    try {
      for (var index = 0; index < candidates.length; index += 4) {
        final batch = candidates.sublist(
          index,
          math.min(index + 4, candidates.length),
        );
        await Future.wait(batch.map(_load));
        if (_disposed) return const [];
      }
      final result = <BasDanmaku>[];
      for (final record in candidates) {
        final item = record.item;
        if (item == null || item.startTimeMs >= end) continue;
        final duration = item.durationMs;
        if (duration <= 0 || item.startTimeMs + duration <= start) continue;
        result.add(item);
      }
      result.sort((a, b) => a.startTimeMs.compareTo(b.startTimeMs));
      return result;
    } finally {
      _loading = false;
    }
  }

  Future<void> _buildIndex() async {
    try {
      final response = await _dio.get(
        '${HttpString.apiBaseUrl}${Api.dmWebView}',
        queryParameters: {
          'type': 1,
          'oid': cid,
          if (aid != null && aid! > 0) 'pid': aid,
        },
        options: Options(
          responseType: ResponseType.bytes,
          validateStatus: (_) => true,
        ),
      );
      final body = response.data;
      if (response.statusCode != 200 || body is! List<int>) return;
      final reply = DmWebViewReply.fromBuffer(Uint8List.fromList(body));
      final files = reply.specialDms.toSet().take(24);
      for (final path in files) {
        if (_disposed || _records.length >= _maxSpecialEntries) break;
        final parsed = Uri.tryParse(
          path.startsWith('//') ? 'https:$path' : path,
        );
        final uri = parsed?.scheme == 'http'
            ? parsed!.replace(scheme: 'https')
            : parsed;
        if (uri == null || !_isBiliCdn(uri.host)) continue;
        final source = await _openSource(uri);
        if (source == null) continue;
        final reader = BasSpecialIndexReader(source.length, source.readRange);
        while (_records.length < _maxSpecialEntries) {
          final entry = await reader.next();
          if (entry == null) break;
          if (entry.mode == 9 && entry.byteLength <= 128 * 1024) {
            _records.add(_SpecialRecord(source, entry));
          }
        }
      }
      _records.sort(
        (a, b) => a.entry.startTimeMs.compareTo(b.entry.startTimeMs),
      );
    } catch (error) {
      DiagLog.log('bas.special.index', 'specialDms 索引失败 cid=$cid：$error');
    } finally {
      _indexComplete = true;
    }
  }

  Future<_SpecialSource?> _openSource(Uri uri) async {
    try {
      final head = await _dio.getUri(
        uri,
        options: Options(headers: {'Range': 'bytes=0-0'}),
      );
      if (head.statusCode == 206) {
        final match = RegExp(
          r'bytes 0-0/(\d+)',
        ).firstMatch(head.headers.value('content-range') ?? '');
        final length = int.tryParse(match?.group(1) ?? '');
        if (length == null || length <= 0 || length > _maxIndexedBytes) {
          return null;
        }
        return _SpecialSource(
          length,
          (offset, count) => _readRange(uri, offset, count, length),
        );
      }
      if (head.statusCode == 200) {
        final data = head.data;
        if (data is! List<int> || data.length > _maxSpecialFileBytes) {
          return null;
        }
        final bytes = Uint8List.fromList(data);
        return _SpecialSource(
          bytes.length,
          (offset, count) async =>
              Uint8List.sublistView(bytes, offset, offset + count),
        );
      }
    } catch (error) {
      DiagLog.log('bas.special.open', 'specialDms 打开失败 $uri：$error');
    }
    return null;
  }

  Future<Uint8List> _readRange(
    Uri uri,
    int offset,
    int count,
    int length,
  ) async {
    final end = offset + count - 1;
    final expected = 'bytes $offset-$end/$length';
    final response = await _dio.getUri(
      uri,
      options: Options(headers: {'Range': 'bytes=$offset-$end'}),
    );
    final data = response.data;
    if (response.statusCode != 206 ||
        response.headers.value('content-range') != expected ||
        data is! List<int> ||
        data.length != count) {
      throw StateError('specialDms range 不匹配 offset=$offset count=$count');
    }
    return Uint8List.fromList(data);
  }

  Future<void> _load(_SpecialRecord record) async {
    if (_disposed || record.item != null || record.failed) return;
    try {
      final bytes = await record.source.readRange(
        record.entry.offset,
        record.entry.byteLength,
      );
      final elems = DmSegMobileReply.fromBuffer(bytes).elems;
      if (elems.length != 1) {
        record.failed = true;
        return;
      }
      final element = elems.single;
      if (element.mode != 9 || element.content.isEmpty) {
        record.failed = true;
        return;
      }
      final program = BasScriptParser.parse(element.content);
      record.item = BasDanmaku(
        id: element.id.toInt(),
        startTimeMs: element.progress,
        source: element.content,
        program: program,
        userHash: element.midHash,
        color: element.color,
        fontScale: element.fontsize.toDouble() / 25,
      );
    } catch (error) {
      record.failed = true;
      DiagLog.log(
        'bas.special.load',
        'specialDms 解析失败 cid=$cid offset=${record.entry.offset}：$error',
      );
    }
  }

  void dispose() {
    _disposed = true;
    _dio.close(force: true);
  }

  static bool _isBiliCdn(String host) => const [
    'hdslb.com',
    'bilibili.com',
    'bilivideo.com',
    'bilivideo.cn',
  ].any((domain) => host == domain || host.endsWith('.$domain'));
}

class _SpecialSource {
  const _SpecialSource(this.length, this.readRange);

  final int length;
  final Future<Uint8List> Function(int offset, int count) readRange;
}

class _SpecialRecord {
  _SpecialRecord(this.source, this.entry);

  final _SpecialSource source;
  final BasSpecialEntry entry;
  BasDanmaku? item;
  bool failed = false;
}
