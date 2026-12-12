import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/utils/diag_log.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:crypto/crypto.dart';

/// 无系统 DNS 依赖的解析器：B 站 HTTPDNS 优先，Cloudflare DoH 兜底。
///
/// 只给独立的媒体下载客户端使用。API、gRPC、GitHub 更新检查等控制面请求
/// 继续走系统 DNS：B 站 HTTPDNS 会把任意域名解析成它自己的节点（实测
/// `api.github.com` 被解析到单个海外 IP），挂到全局 `HttpClient` 会导致
/// 首页、动态和更新检查一起连不上。
///
/// 只缓存 A 记录。解析失败时调用方必须回落到系统 DNS，不能让播放失败。
abstract final class DohResolver {
  static const _cloudflare = '1.1.1.1';
  static const _biliServers = ['116.63.10.135', '117.185.17.235'];
  static const _mediaSuffixes = [
    'bilivideo.com',
    'bilivideo.cn',
    'bilivideo.net',
    'akamaized.net',
    'szbdyd.com',
    'mountaintoys.cn',
    'nexusedgeio.com',
    'ahdohpiechei.com',
  ];
  static const _connectTimeout = Duration(seconds: 2);
  static const _connectBudget = Duration(seconds: 4);
  static const _failureTtl = Duration(seconds: 30);
  static final _cache = <String, _DnsEntry>{};

  static bool _isMediaHost(String host) {
    final h = host.toLowerCase();
    if (InternetAddress.tryParse(h) != null) return false;
    for (final suffix in _mediaSuffixes) {
      if (h == suffix || h.endsWith('.$suffix')) return true;
    }
    return false;
  }

  static Future<List<InternetAddress>> resolve(String host) async {
    if (!Pref.enableDoh || !_isMediaHost(host)) return const [];
    final cached = _cache[host];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.addresses;
    }

    for (final resolver in [_resolveBili, _resolveCloudflare]) {
      try {
        final result = await resolver(host);
        if (result.addresses.isNotEmpty) {
          _cache[host] = result;
          return result.addresses;
        }
      } catch (_) {}
    }
    // 失败也短时缓存，避免同一域名每个连接都重试两轮 DoH 超时。
    _cache[host] = _DnsEntry.failed(_failureTtl);
    DiagLog.log('doh.resolve.fail', 'DoH 解析失败，回退系统 DNS: $host');
    return const [];
  }

  /// 供 [HttpClient.connectionFactory] 使用。
  static Future<ConnectionTask<Socket>> connect(
    Uri url,
    String? proxyHost,
    int? proxyPort,
  ) async {
    if (proxyHost != null && proxyPort != null) {
      return Socket.startConnect(proxyHost, proxyPort);
    }
    final host = url.host;
    if (host.isEmpty || InternetAddress.tryParse(host) != null) {
      return Socket.startConnect(host, url.port);
    }
    final addresses = await resolve(host);
    final deadline = DateTime.now().add(_connectBudget);
    for (final address in addresses) {
      if (DateTime.now().isAfter(deadline)) break;
      try {
        return await Socket.startConnect(
          address,
          url.port,
        ).timeout(_connectTimeout);
      } catch (_) {}
    }
    if (addresses.isNotEmpty) {
      DiagLog.once('doh.fallback', 'DoH 地址均不可用，回退系统 DNS: $host');
    }
    return Socket.startConnect(host, url.port);
  }

  static Future<_DnsEntry> _resolveBili(String host) async {
    final sign = md5.convert(utf8.encode('$host*-Bili-dns^*-Http')).toString();
    Object? lastError;
    for (final server in _biliServers) {
      final client = HttpClient()
        ..connectionTimeout = const Duration(seconds: 2)
        ..idleTimeout = const Duration(seconds: 3);
      try {
        final request = await client.getUrl(
          Uri(
            scheme: 'http',
            host: server,
            path: '/resolve',
            queryParameters: {
              'host': host,
              'sign': sign,
              'query': '4',
            },
          ),
        );
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close().timeout(
          const Duration(seconds: 2),
        );
        final body = await utf8.decoder.bind(response).join();
        final json = jsonDecode(body);
        final entries = json['dns'];
        if (entries is! List) continue;
        final addresses = <InternetAddress>[];
        var ttl = 60;
        for (final entry in entries.whereType<Map>()) {
          final ips = entry['ips'];
          if (ips is List) {
            for (final ip in ips.whereType<String>()) {
              final address = InternetAddress.tryParse(ip);
              if (address != null) addresses.add(address);
            }
          }
          final value = entry['ttl'];
          if (value is num && value.toInt() < ttl) ttl = value.toInt();
        }
        if (addresses.isNotEmpty) return _entry(addresses, ttl);
      } catch (e) {
        lastError = e;
      } finally {
        client.close(force: true);
      }
    }
    if (lastError != null) throw lastError;
    return _DnsEntry.empty();
  }

  static Future<_DnsEntry> _resolveCloudflare(String host) async {
    final client = HttpClient()
      ..connectionTimeout = const Duration(seconds: 2)
      ..idleTimeout = const Duration(seconds: 3);
    try {
      final request = await client.getUrl(
        Uri(
          scheme: 'https',
          host: _cloudflare,
          path: '/dns-query',
          queryParameters: {'name': host, 'type': 'A'},
        ),
      );
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(
        const Duration(seconds: 2),
      );
      final body = await utf8.decoder.bind(response).join();
      final json = jsonDecode(body);
      if (json['Status'] != 0) return _DnsEntry.empty();
      final answers = json['Answer'];
      if (answers is! List) return _DnsEntry.empty();
      final addresses = <InternetAddress>[];
      var ttl = 60;
      for (final entry in answers.whereType<Map>()) {
        if (entry['type'] != 1 && entry['type'] != 28) continue;
        final address = InternetAddress.tryParse('${entry['data'] ?? ''}');
        if (address != null) addresses.add(address);
        final value = entry['TTL'];
        if (value is num && value.toInt() < ttl) ttl = value.toInt();
      }
      return _entry(addresses, ttl);
    } finally {
      client.close(force: true);
    }
  }

  static _DnsEntry _entry(List<InternetAddress> addresses, int ttl) {
    return _DnsEntry(
      addresses.toSet().toList(growable: false),
      ttl.clamp(30, 3600).toInt(),
    );
  }
}

class _DnsEntry {
  final List<InternetAddress> addresses;
  final DateTime expiresAt;

  _DnsEntry(this.addresses, int ttl)
    : expiresAt = DateTime.now().add(Duration(seconds: ttl));

  _DnsEntry.empty()
    : addresses = const [],
      expiresAt = DateTime.fromMillisecondsSinceEpoch(0);

  _DnsEntry.failed(Duration ttl)
    : addresses = const [],
      expiresAt = DateTime.now().add(ttl);
}
