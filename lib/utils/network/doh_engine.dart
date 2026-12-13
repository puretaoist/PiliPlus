import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';

/// 纯 `dart:io` 的 DoH 解析与连接引擎。
///
/// 不依赖 Flutter / Pref / DiagLog，`tool/verify_doh_fallback.dart`
/// 可以直接在 Dart VM 里注入假解析器，验证「失败 / 超时 → 回退系统 DNS」。
///
/// 只给独立的媒体下载客户端使用。API、gRPC、更新检查等控制面请求继续走
/// 系统 DNS：B 站 HTTPDNS 会把任意域名解析成它自己的节点（实测
/// `api.github.com` 被解析到单个海外 IP），挂到全局 `HttpClient` 会让
/// 首页、动态和更新检查一起连不上。
class DohEngine {
  DohEngine({
    required this.enabled,
    this.onFailure,
    this.onFallback,
    this.resolveBudget = const Duration(seconds: 3),
    this.connectBudget = const Duration(seconds: 4),
    this.attemptTimeout = const Duration(seconds: 2),
    this.failureTtl = const Duration(seconds: 30),
  });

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

  /// 每次连接前查询开关，保证设置改动后无需重建客户端。
  final bool Function() enabled;

  /// 解析失败（准备回退系统 DNS）时调用，key 用于日志节流。
  void Function(String key, String message)? onFailure;

  /// DoH 地址全部连不上、回退系统 DNS 时调用。
  void Function(String key, String message)? onFallback;

  /// 一次解析的总预算：B 站 HTTPDNS 与 Cloudflare 并发，超出直接失败。
  final Duration resolveBudget;

  /// 一次连接的总预算（解析 + 逐个地址连接）。
  final Duration connectBudget;

  /// 单个请求/单个地址连接的上限。
  final Duration attemptTimeout;

  /// 解析失败后的负缓存时间，期间直接走系统 DNS。
  final Duration failureTtl;

  final _cache = <String, _DnsEntry>{};
  int _failureStreak = 0;

  /// 验证脚本注入点：null 时走真实网络。
  List<Future<List<InternetAddress>> Function(String host, Duration budget)>?
  debugResolvers;

  /// 验证脚本用：绕过开关与媒体域名限制。
  bool debugForceEnabled = false;

  bool isMediaHost(String host) {
    final h = host.toLowerCase();
    if (InternetAddress.tryParse(h) != null) return false;
    for (final suffix in _mediaSuffixes) {
      if (h == suffix || h.endsWith('.$suffix')) return true;
    }
    return false;
  }

  /// 解析失败返回空列表，调用方必须回退系统 DNS。
  Future<List<InternetAddress>> resolve(String host) async {
    if (!debugForceEnabled && (!enabled() || !isMediaHost(host))) {
      return const [];
    }
    final cached = _cache[host];
    if (cached != null && cached.expiresAt.isAfter(DateTime.now())) {
      return cached.addresses;
    }

    final deadline = DateTime.now().add(resolveBudget);
    final debug = debugResolvers;
    final attempts = debug != null
        ? [
            for (final resolver in debug)
              () async => _entry(
                await resolver(
                  host,
                  _remaining(deadline) ?? Duration.zero,
                ),
                60,
              ),
          ]
        : <Future<_DnsEntry> Function()>[
            () => _resolveBili(host, deadline),
            () => _resolveCloudflare(host, deadline),
          ];
    final result = await _race(attempts, deadline);
    if (result.addresses.isNotEmpty) {
      _failureStreak = 0;
      _cache[host] = result;
      return result.addresses;
    }
    // 失败也缓存，避免同一域名每个连接都重试一轮 DoH 超时；连续失败
    // 时指数退避到 1 小时，坏网络下不会每 30 秒再卡一次解析预算。
    final ttl = _recordFailure();
    _cache[host] = _DnsEntry.failed(ttl);
    onFailure?.call(
      'doh.resolve.fail',
      'DoH 解析失败，${ttl.inSeconds} 秒内回退系统 DNS: $host',
    );
    return const [];
  }

  /// 供 [HttpClient.connectionFactory] 使用。
  Future<ConnectionTask<Socket>> connect(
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

    final deadline = DateTime.now().add(connectBudget);
    List<InternetAddress> addresses;
    try {
      addresses = await resolve(host).timeout(connectBudget);
    } on TimeoutException {
      addresses = const [];
    }
    for (final address in addresses) {
      final step = _step(deadline);
      if (step == null) break;
      ConnectionTask<Socket>? task;
      try {
        task = await Socket.startConnect(address, url.port).timeout(step);
        // startConnect 返回的 Future 只表示"开始连接"，真正的 TCP 握手在
        // task.socket 上。不在这里等它，地址不可达时会一直挂到系统超时
        // （Windows 实测 20 秒），回退系统 DNS 形同虚设。
        await task.socket.timeout(_step(deadline) ?? step);
        return task;
      } catch (_) {
        task?.cancel();
      }
    }
    if (addresses.isNotEmpty) {
      // 这批地址在本机网络下不可用，后续连接直接走系统 DNS。
      _cache[host] = _DnsEntry.failed(_recordFailure());
      onFallback?.call('doh.fallback', 'DoH 地址均不可用，回退系统 DNS: $host');
    }
    return Socket.startConnect(host, url.port);
  }

  Future<_DnsEntry> _race(
    List<Future<_DnsEntry> Function()> attempts,
    DateTime deadline,
  ) {
    if (attempts.isEmpty) return Future.value(_DnsEntry.empty());
    final completer = Completer<_DnsEntry>();
    var pending = attempts.length;
    void finish(_DnsEntry entry) {
      if (!completer.isCompleted) completer.complete(entry);
    }

    for (final attempt in attempts) {
      unawaited(() async {
        try {
          final entry = await attempt().timeout(
            _remaining(deadline) ?? Duration.zero,
          );
          if (entry.addresses.isNotEmpty) finish(entry);
        } catch (_) {
        } finally {
          pending--;
          if (pending == 0) finish(_DnsEntry.empty());
        }
      }());
    }
    // 兜底：并发任务自身超时，防止个别分支卡住整体回退。
    return completer.future.timeout(
      resolveBudget + const Duration(milliseconds: 200),
      onTimeout: _DnsEntry.empty,
    );
  }

  Future<_DnsEntry> _resolveBili(String host, DateTime deadline) async {
    final sign = md5.convert(utf8.encode('$host*-Bili-dns^*-Http')).toString();
    Object? lastError;
    for (final server in _biliServers) {
      final step = _step(deadline);
      if (step == null) break;
      final client = HttpClient()
        ..connectionTimeout = step
        ..idleTimeout = const Duration(seconds: 3);
      try {
        final request = await client
            .getUrl(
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
            )
            .timeout(step);
        request.headers.set(HttpHeaders.acceptHeader, 'application/json');
        final response = await request.close().timeout(step);
        if (response.statusCode != HttpStatus.ok) continue;
        final body = await utf8.decoder.bind(response).join().timeout(step);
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

  Future<_DnsEntry> _resolveCloudflare(String host, DateTime deadline) async {
    final step = _step(deadline);
    if (step == null) return _DnsEntry.empty();
    final client = HttpClient()
      ..connectionTimeout = step
      ..idleTimeout = const Duration(seconds: 3);
    try {
      final request = await client
          .getUrl(
            Uri(
              scheme: 'https',
              host: _cloudflare,
              path: '/dns-query',
              queryParameters: {'name': host, 'type': 'A'},
            ),
          )
          .timeout(step);
      request.headers.set(HttpHeaders.acceptHeader, 'application/dns-json');
      final response = await request.close().timeout(step);
      if (response.statusCode != HttpStatus.ok) return _DnsEntry.empty();
      final body = await utf8.decoder.bind(response).join().timeout(step);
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

  Duration? _step(DateTime deadline) {
    final left = deadline.difference(DateTime.now());
    if (left <= Duration.zero) return null;
    return left < attemptTimeout ? left : attemptTimeout;
  }

  Duration? _remaining(DateTime deadline) {
    final left = deadline.difference(DateTime.now());
    if (left <= Duration.zero) return null;
    return left;
  }

  Duration _recordFailure() {
    if (_failureStreak < 20) _failureStreak++;
    final shift = (_failureStreak - 1).clamp(0, 12);
    final millis = failureTtl.inMilliseconds * (1 << shift);
    return Duration(milliseconds: millis > 3600000 ? 3600000 : millis);
  }

  _DnsEntry _entry(List<InternetAddress> addresses, int ttl) {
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
