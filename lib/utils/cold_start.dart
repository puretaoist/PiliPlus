import 'dart:convert';
import 'dart:typed_data';

import 'package:PiliPlus/grpc/grpc_req.dart';
import 'package:PiliPlus/http/constants.dart';
import 'package:PiliPlus/http/init.dart';
import 'package:PiliPlus/utils/diag_log.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';

class ColdStartData {
  const ColdStartData({
    required this.addr,
    required this.country,
    required this.province,
    required this.city,
    required this.isp,
    required this.zoneId,
    required this.countryCode,
    required this.regionCode,
    required this.fetchedAt,
  });

  final String addr;
  final String country;
  final String province;
  final String city;
  final String isp;
  final int zoneId;
  final int countryCode;
  final String regionCode;
  final int fetchedAt;

  Map<String, dynamic> toJson() => {
    'addr': addr,
    'country': country,
    'province': province,
    'city': city,
    'isp': isp,
    'zone_id': zoneId,
    'country_code': countryCode,
    'region_code': regionCode,
    'fetched_at': fetchedAt,
  };

  static ColdStartData? fromJson(Object? value) {
    if (value is! Map) return null;
    return ColdStartData(
      addr: value['addr'] as String? ?? '',
      country: value['country'] as String? ?? '',
      province: value['province'] as String? ?? '',
      city: value['city'] as String? ?? '',
      isp: value['isp'] as String? ?? '',
      zoneId: (value['zone_id'] as num?)?.toInt() ?? 0,
      countryCode: (value['country_code'] as num?)?.toInt() ?? 0,
      regionCode: value['region_code'] as String? ?? 'CN',
      fetchedAt: (value['fetched_at'] as num?)?.toInt() ?? 0,
    );
  }
}

/// B 站冷启动延迟数据。只缓存 IP 归属区域，不参与风控或上报。
class ColdStartClient {
  ColdStartClient._();

  static final ColdStartClient instance = ColdStartClient._();

  static const String _endpoint =
      '/bilibili.app.coldstart.v1.ColdStart/GetColdStartDeferredData';
  static const String _ipBizKey = 'app.bilibili.com/x/resource/ip';
  static const Duration _ttl = Duration(hours: 24);
  static const Map<int, String> _countryCodes = {
    86: 'CN',
    852: 'HK',
    853: 'MO',
    886: 'TW',
    1: 'US',
    81: 'JP',
    82: 'KR',
    65: 'SG',
    60: 'MY',
    66: 'TH',
  };

  ColdStartData? get cached {
    final data = ColdStartData.fromJson(
      GStorage.localCache.get(LocalCacheKey.coldStartData),
    );
    if (data == null) return null;
    if (DateTime.now().millisecondsSinceEpoch - data.fetchedAt >
        _ttl.inMilliseconds) {
      return null;
    }
    return data;
  }

  Future<ColdStartData?> prefetch({bool force = false}) async {
    if (!force) {
      final cached = this.cached;
      if (cached != null) return cached;
    }
    try {
      final payload = _message(1, _stringField(1, _ipBizKey));
      final response = await Request().post<Uint8List>(
        HttpString.appBaseUrl + _endpoint,
        data: GrpcReq.compressProtobuf(payload),
        options: GrpcReq.options,
      );
      if (response.headers.value('Grpc-Status') != '0') return null;
      final raw = response.data;
      if (raw is! Uint8List) return null;
      final bytes = GrpcReq.decompressProtobuf(raw);
      final data = _parseResponse(bytes);
      if (data == null) return null;
      await GStorage.localCache.put(
        LocalCacheKey.coldStartData,
        data.toJson(),
      );
      return data;
    } catch (e) {
      DiagLog.log('coldstart.err', '获取冷启动数据失败: $e');
      return null;
    }
  }

  ColdStartData? _parseResponse(Uint8List bytes) {
    for (final field in _fields(bytes)) {
      if (field.number != 1 || field.bytes == null) continue;
      String? bizKey;
      Uint8List? anyBytes;
      for (final item in _fields(field.bytes!)) {
        if (item.number == 1 && item.bytes != null) {
          bizKey = utf8.decode(item.bytes!, allowMalformed: true);
        } else if (item.number == 2 && item.bytes != null) {
          anyBytes = item.bytes;
        }
      }
      if (bizKey != _ipBizKey || anyBytes == null) continue;
      final anyValue = _parseAny(anyBytes);
      if (anyValue == null) continue;
      final jsonText = _parseHttpJson(anyValue);
      if (jsonText == null) continue;
      final json = jsonDecode(jsonText);
      if (json is! Map) continue;
      final data = json['data'];
      if (data is! Map) continue;
      final countryCode = (data['country_code'] as num?)?.toInt() ?? 86;
      return ColdStartData(
        addr: data['addr'] as String? ?? '',
        country: data['country'] as String? ?? '',
        province: data['province'] as String? ?? '',
        city: data['city'] as String? ?? '',
        isp: data['isp'] as String? ?? '',
        zoneId: (data['zone_id'] as num?)?.toInt() ?? 0,
        countryCode: countryCode,
        regionCode: _countryCodes[countryCode] ?? 'CN',
        fetchedAt: DateTime.now().millisecondsSinceEpoch,
      );
    }
    return null;
  }

  Uint8List? _parseAny(Uint8List bytes) {
    for (final field in _fields(bytes)) {
      if (field.number == 2 && field.bytes != null) return field.bytes;
    }
    return null;
  }

  String? _parseHttpJson(Uint8List bytes) {
    for (final field in _fields(bytes)) {
      if (field.number == 1 && field.bytes != null) {
        return utf8.decode(field.bytes!, allowMalformed: true);
      }
    }
    return null;
  }
}

class _Field {
  const _Field(this.number, this.bytes);

  final int number;
  final Uint8List? bytes;
}

List<_Field> _fields(Uint8List bytes) {
  final result = <_Field>[];
  var offset = 0;
  while (offset < bytes.length) {
    final tag = _varint(bytes, offset);
    if (tag == null) break;
    offset = tag.$2;
    final number = tag.$1 >> 3;
    final wire = tag.$1 & 7;
    if (wire == 0) {
      final value = _varint(bytes, offset);
      if (value == null) break;
      offset = value.$2;
      result.add(_Field(number, null));
    } else if (wire == 2) {
      final length = _varint(bytes, offset);
      if (length == null) break;
      offset = length.$2;
      final end = offset + length.$1;
      if (end > bytes.length) break;
      result.add(_Field(number, Uint8List.sublistView(bytes, offset, end)));
      offset = end;
    } else {
      break;
    }
  }
  return result;
}

(int, int)? _varint(Uint8List bytes, int offset) {
  var value = 0;
  var shift = 0;
  var index = offset;
  while (index < bytes.length) {
    final byte = bytes[index++];
    value |= (byte & 0x7F) << shift;
    if (byte & 0x80 == 0) return (value, index);
    shift += 7;
    if (shift > 63) return null;
  }
  return null;
}

Uint8List _message(int field, Uint8List payload) {
  final builder = BytesBuilder();
  _writeVarint(builder, (field << 3) | 2);
  _writeVarint(builder, payload.length);
  builder.add(payload);
  return builder.takeBytes();
}

Uint8List _stringField(int field, String value) =>
    _message(field, utf8.encode(value));

void _writeVarint(BytesBuilder builder, int value) {
  var current = value;
  while (current >= 0x80) {
    builder.addByte((current & 0x7F) | 0x80);
    current >>= 7;
  }
  builder.addByte(current);
}
