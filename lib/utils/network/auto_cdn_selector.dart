import 'dart:async';
import 'dart:io';
import 'dart:math';

import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/video/base_quality.dart';
import 'package:PiliPlus/models/common/video/cdn_type.dart';
import 'package:PiliPlus/models/common/video/video_type.dart';
import 'package:PiliPlus/utils/network/cdn_route.dart';
import 'package:PiliPlus/utils/network/doh_resolver.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:PiliPlus/utils/video_utils.dart';
import 'package:dio/dio.dart';
import 'package:dio/io.dart';

/// 进程内 CDN 自动选线。
///
/// 设计约束：
/// - 只在用户开启 `autoCdn` 时运行；
/// - 使用 Range 请求，单线路最多读 1 MiB；
/// - 两轮取慢值，避免瞬时峰值把不稳定线路排到第一；
/// - 结果缓存 1 小时，失败保留旧结果。
class AutoCdnSelector {
  AutoCdnSelector._();

  static final instance = AutoCdnSelector._();
  static const _maxBytes = 1024 * 1024;
  static const _ttlMs = 60 * 60 * 1000;

  bool _probing = false;
  String? _best;
  int _measuredAt = 0;
  Map<String, double> _speeds = const {};

  String? get best => _best;
  bool get probing => _probing;
  Map<String, double> get speeds => _speeds;
  bool get isFresh =>
      _best != null &&
      DateTime.now().millisecondsSinceEpoch - _measuredAt < _ttlMs;

  void restore() {
    final raw = GStorage.localCache.get(LocalCacheKey.autoCdnSnapshot);
    if (raw is! Map) return;
    _best = raw['best'] as String?;
    _measuredAt = raw['measuredAt'] as int? ?? 0;
    final speeds = raw['speeds'];
    if (speeds is Map) {
      _speeds = speeds.map(
        (key, value) => MapEntry('$key', (value as num).toDouble()),
      );
    }
    if (Pref.autoCdn && _best != null && isFresh) {
      for (final service in CDNService.values) {
        if (service.name == _best) {
          VideoUtils.cdnService = service;
          break;
        }
      }
    }
  }

  Future<bool> ensureFresh({bool force = false}) async {
    if (!Pref.autoCdn) return false;
    restore();
    if (!force && isFresh) return true;
    if (_probing) return false;
    _probing = true;
    try {
      final result = await VideoHttp.videoUrl(
        cid: 196018899,
        bvid: 'BV1fK4y1t7hj',
        qn: VideoQuality.high1080.code,
        tryLook: false,
        videoType: VideoType.ugc,
      );
      final videos = result.dataOrNull?.dash?.video;
      final item = videos == null || videos.isEmpty ? null : videos.first;
      if (item == null) return false;
      final urls = CdnRoute.prioritize(item.playUrls);
      if (urls.isEmpty) return false;

      final candidates = <(CDNService, String)>[];
      final seenHosts = <String>{};
      for (final service in CDNService.values) {
        if (service.host == null) continue;
        final url = VideoUtils.getCdnUrl(
          urls,
          defaultCDNService: service,
        );
        final host = Uri.tryParse(url)?.host;
        if (host == null || !seenHosts.add(host)) continue;
        if (CdnRoute.classify(url).deprioritized) continue;
        candidates.add((service, url));
      }
      if (candidates.isEmpty) return false;

      final dio = Dio(
        BaseOptions(
          connectTimeout: const Duration(seconds: 5),
          receiveTimeout: const Duration(seconds: 10),
          headers: {
            'User-Agent': 'Mozilla/5.0',
            'Referer': 'https://www.bilibili.com/',
          },
        ),
      );
      if (Pref.enableDoh) {
        dio.httpClientAdapter = IOHttpClientAdapter(
          createHttpClient: () => HttpClient()
            ..idleTimeout = const Duration(seconds: 15)
            ..connectionFactory = DohResolver.connect,
        );
      }
      final results = <(CDNService, double)>[];
      final limiter = _Limiter(4);
      try {
        await Future.wait(
          candidates.map(
            (candidate) => limiter.run(() async {
              final snapshot = await _measure(dio, candidate.$2);
              if (snapshot == null) return;
              results.add((candidate.$1, snapshot));
            }),
          ),
        );
      } finally {
        dio.close(force: true);
      }
      if (results.isEmpty) return false;
      results.sort((a, b) => b.$2.compareTo(a.$2));
      _best = results.first.$1.name;
      _speeds = {for (final item in results) item.$1.name: item.$2};
      _measuredAt = DateTime.now().millisecondsSinceEpoch;
      await _persist();
      VideoUtils.cdnService = results.first.$1;
      return true;
    } catch (_) {
      return false;
    } finally {
      _probing = false;
    }
  }

  Future<double?> _measure(Dio dio, String url) async {
    double? slowest;
    for (var round = 0; round < 2; round++) {
      final value = await _measureRound(dio, url);
      if (value == null) return null;
      slowest = slowest == null ? value : min(slowest, value);
    }
    return slowest;
  }

  Future<double?> _measureRound(Dio dio, String url) async {
    final watch = Stopwatch()..start();
    Response<ResponseBody>? response;
    StreamSubscription<List<int>>? subscription;
    try {
      response = await dio.get<ResponseBody>(
        url,
        options: Options(
          responseType: ResponseType.stream,
          headers: {'Range': 'bytes=0-${_maxBytes - 1}'},
        ),
      );
      var total = 0;
      final completer = Completer<void>();
      subscription = response.data!.stream.listen(
        (chunk) {
          total += chunk.length;
          if (total >= _maxBytes && !completer.isCompleted) {
            completer.complete();
          }
        },
        onError: (Object error, StackTrace stack) {
          if (!completer.isCompleted) completer.completeError(error, stack);
        },
        onDone: () {
          if (!completer.isCompleted) completer.complete();
        },
        cancelOnError: true,
      );
      await completer.future.timeout(const Duration(seconds: 8));
      if (total == 0) return null;
      final seconds = watch.elapsedMicroseconds / 1000000;
      return total / 1024 / 1024 / max(seconds, 0.001);
    } catch (_) {
      return null;
    } finally {
      await subscription?.cancel();
      watch.stop();
    }
  }

  Future<void> _persist() {
    return GStorage.localCache.put(
      LocalCacheKey.autoCdnSnapshot,
      {
        'best': _best,
        'measuredAt': _measuredAt,
        'speeds': _speeds,
      },
    );
  }

  String describe() {
    if (_probing) return '正在测速…';
    if (_best == null) return '尚未测速';
    CDNService? service;
    for (final item in CDNService.values) {
      if (item.name == _best) {
        service = item;
        break;
      }
    }
    final speed = _speeds[_best];
    return '${service?.desc ?? _best}'
        '${speed == null ? '' : ' · ${speed.toStringAsFixed(1)} MB/s'}';
  }
}

class _Limiter {
  _Limiter(this.limit);

  final int limit;
  int _active = 0;
  final _waiters = <Completer<void>>[];

  Future<T> run<T>(Future<T> Function() action) async {
    if (_active >= limit) {
      final waiter = Completer<void>();
      _waiters.add(waiter);
      await waiter.future;
    }
    _active++;
    try {
      return await action();
    } finally {
      _active--;
      if (_waiters.isNotEmpty) _waiters.removeAt(0).complete();
    }
  }
}
