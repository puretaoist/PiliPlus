import 'dart:collection';
import 'dart:math' as math;

const int sponsorBlockSegmentsTtlMs = 5 * 60 * 1000;
const int sponsorBlockEmptyTtlMs = 2 * 60 * 1000;
const int sponsorBlockCacheLimit = 64;

enum SponsorBlockReadStatus {
  ok,
  notModified,
  empty,
  retryableFailure,
  permanentFailure,
}

SponsorBlockReadStatus classifySponsorBlockReadStatus(int statusCode) {
  if (statusCode == 200) return SponsorBlockReadStatus.ok;
  if (statusCode == 304) return SponsorBlockReadStatus.notModified;
  if (statusCode == 404) return SponsorBlockReadStatus.empty;
  if (statusCode == 408 ||
      statusCode == 429 ||
      (statusCode >= 500 && statusCode <= 599)) {
    return SponsorBlockReadStatus.retryableFailure;
  }
  return SponsorBlockReadStatus.permanentFailure;
}

String normalizeSponsorBlockServer(String server) {
  var normalized = server.trim();
  while (normalized.endsWith('/')) {
    normalized = normalized.substring(0, normalized.length - 1);
  }
  return normalized;
}

class SponsorBlockCacheKey {
  const SponsorBlockCacheKey({
    required this.server,
    required this.bvid,
    required this.cid,
  });

  final String server;
  final String bvid;
  final int cid;

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      other is SponsorBlockCacheKey &&
          other.server == server &&
          other.bvid == bvid &&
          other.cid == cid;

  @override
  int get hashCode => Object.hash(server, bvid, cid);
}

class SponsorBlockCachedResponse<T> {
  const SponsorBlockCachedResponse({
    required this.value,
    required this.expiresAtMs,
    required this.empty,
    this.etag,
  });

  final T value;
  final int expiresAtMs;
  final bool empty;
  final String? etag;

  bool isFresh(int nowMs) => nowMs < expiresAtMs;
}

class SponsorBlockResponseCache<T> {
  SponsorBlockResponseCache({
    this.maxEntries = sponsorBlockCacheLimit,
    this.segmentsTtlMs = sponsorBlockSegmentsTtlMs,
    this.emptyTtlMs = sponsorBlockEmptyTtlMs,
    int Function()? nowMs,
  }) : _nowMs = nowMs ?? _systemNowMs;

  final int maxEntries;
  final int segmentsTtlMs;
  final int emptyTtlMs;
  final int Function() _nowMs;
  final LinkedHashMap<SponsorBlockCacheKey, SponsorBlockCachedResponse<T>>
  _entries = LinkedHashMap();

  static int _systemNowMs() => DateTime.now().millisecondsSinceEpoch;

  int get length => _entries.length;

  SponsorBlockCachedResponse<T>? getFresh(SponsorBlockCacheKey key) {
    final entry = _touch(key);
    if (entry == null || !entry.isFresh(_nowMs())) return null;
    return entry;
  }

  SponsorBlockCachedResponse<T>? getStale(SponsorBlockCacheKey key) =>
      _touch(key);

  void put(
    SponsorBlockCacheKey key,
    T value, {
    required bool empty,
    String? etag,
    bool cacheable = true,
  }) {
    if (!cacheable || maxEntries <= 0) return;
    final ttlMs = empty ? emptyTtlMs : segmentsTtlMs;
    _entries.remove(key);
    _entries[key] = SponsorBlockCachedResponse(
      value: value,
      expiresAtMs: _nowMs() + math.max(0, ttlMs),
      empty: empty,
      etag: etag,
    );
    while (_entries.length > maxEntries) {
      _entries.remove(_entries.keys.first);
    }
  }

  void remove(SponsorBlockCacheKey key) => _entries.remove(key);

  void clear() => _entries.clear();

  SponsorBlockCachedResponse<T>? _touch(SponsorBlockCacheKey key) {
    final entry = _entries.remove(key);
    if (entry == null) return null;
    _entries[key] = entry;
    return entry;
  }
}

class SponsorBlockServerRouter {
  SponsorBlockServerRouter({
    int Function()? nowMs,
    List<int> backoffScheduleMs = defaultBackoffScheduleMs,
  }) : _nowMs = nowMs ?? _systemNowMs,
       backoffScheduleMs = List.unmodifiable(
         backoffScheduleMs.isEmpty
             ? defaultBackoffScheduleMs
             : backoffScheduleMs,
       );

  static const List<int> defaultBackoffScheduleMs = [
    5 * 60 * 1000,
    15 * 60 * 1000,
    60 * 60 * 1000,
    6 * 60 * 60 * 1000,
  ];

  final int Function() _nowMs;
  final List<int> backoffScheduleMs;
  final Map<String, _SponsorBlockNodeHealth> _healthByUrl = {};
  final Map<String, String> _activeByPool = {};

  static int _systemNowMs() => DateTime.now().millisecondsSinceEpoch;

  List<String> resolveCandidatePool({
    required String primaryUrl,
    required List<String> fallbackUrls,
    required String defaultPrimaryUrl,
    required String defaultBackupUrl,
  }) {
    final primary = normalizeSponsorBlockServer(primaryUrl);
    if (primary.isEmpty) return const [];
    final configuredFallbacks = fallbackUrls
        .map(normalizeSponsorBlockServer)
        .where((url) => url.isNotEmpty && url != primary)
        .toSet()
        .toList();
    final effectiveFallbacks = configuredFallbacks.isNotEmpty
        ? configuredFallbacks
        : _defaultFallbacks(
            primary,
            defaultPrimaryUrl,
            defaultBackupUrl,
          );
    return [primary, ...effectiveFallbacks];
  }

  List<String> selectReadCandidates(List<String> candidates) {
    final unique = candidates
        .map(normalizeSponsorBlockServer)
        .where((url) => url.isNotEmpty)
        .toSet()
        .toList();
    if (unique.length <= 1) return unique;

    final now = _nowMs();
    final ordered = _prioritizeActive(unique);
    final ready = <String>[];
    final open = <({String url, int openUntilMs})>[];
    for (final url in ordered) {
      final health = _healthByUrl[url];
      if (health == null || health.openUntilMs <= now) {
        ready.add(url);
      } else {
        open.add((url: url, openUntilMs: health.openUntilMs));
      }
    }
    if (ready.isNotEmpty) return ready;
    open.sort((a, b) => a.openUntilMs.compareTo(b.openUntilMs));
    return open.map((item) => item.url).toList();
  }

  void recordSuccess(String baseUrl, {List<String> pool = const []}) {
    final normalized = normalizeSponsorBlockServer(baseUrl);
    if (normalized.isEmpty) return;
    _healthByUrl.remove(normalized);
    final normalizedPool = pool
        .map(normalizeSponsorBlockServer)
        .where((url) => url.isNotEmpty)
        .toSet()
        .toList();
    if (normalizedPool.length > 1 && normalizedPool.contains(normalized)) {
      _activeByPool[normalizedPool.join('\n')] = normalized;
    }
  }

  void recordFailure(String baseUrl) {
    final normalized = normalizeSponsorBlockServer(baseUrl);
    if (normalized.isEmpty) return;
    final health = _healthByUrl.putIfAbsent(
      normalized,
      _SponsorBlockNodeHealth.new,
    );
    final index = math.min(
      health.backoffLevel,
      backoffScheduleMs.length - 1,
    );
    final delayMs = backoffScheduleMs[index];
    health.backoffLevel = math.min(
      health.backoffLevel + 1,
      backoffScheduleMs.length,
    );
    health.openUntilMs = _nowMs() + delayMs;
    _activeByPool.removeWhere((_, value) => value == normalized);
  }

  void reset() {
    _healthByUrl.clear();
    _activeByPool.clear();
  }

  List<String> _defaultFallbacks(
    String primary,
    String defaultPrimaryUrl,
    String defaultBackupUrl,
  ) {
    if (primary != normalizeSponsorBlockServer(defaultPrimaryUrl)) {
      return const [];
    }
    final backup = normalizeSponsorBlockServer(defaultBackupUrl);
    if (backup.isEmpty || backup == primary) return const [];
    return [backup];
  }

  List<String> _prioritizeActive(List<String> unique) {
    final active = _activeByPool[unique.join('\n')];
    if (active == null || !unique.contains(active)) return unique;
    return [active, ...unique.where((url) => url != active)];
  }
}

class _SponsorBlockNodeHealth {
  int openUntilMs = 0;
  int backoffLevel = 0;
}

class SponsorBlockFetchFailure implements Exception {
  const SponsorBlockFetchFailure(
    this.message, {
    this.statusCode,
    this.retryable = true,
    this.cause,
  });

  final String message;
  final int? statusCode;
  final bool retryable;
  final Object? cause;

  @override
  String toString() => message;
}

abstract class SponsorBlockFetchResult<T> {
  const SponsorBlockFetchResult();
}

class SponsorBlockFetched<T> extends SponsorBlockFetchResult<T> {
  const SponsorBlockFetched(
    this.value, {
    this.empty = false,
    this.etag,
    this.cacheable = true,
  });

  final T value;
  final bool empty;
  final String? etag;
  final bool cacheable;
}

class SponsorBlockNotModified<T> extends SponsorBlockFetchResult<T> {
  const SponsorBlockNotModified({this.etag, this.cacheable = true});

  final String? etag;
  final bool cacheable;
}

typedef SponsorBlockFetcher<T> = Future<SponsorBlockFetchResult<T>> Function(
  String server,
  SponsorBlockCachedResponse<T>? cached,
);

class SponsorBlockReadResult<T> {
  const SponsorBlockReadResult({
    required this.value,
    required this.server,
    required this.fromCache,
  });

  final T value;
  final String server;
  final bool fromCache;
}

class SponsorBlockReadResolver<T> {
  SponsorBlockReadResolver({
    required this.router,
    required this.cache,
    required this.defaultPrimaryServer,
    required this.defaultBackupServer,
  });

  final SponsorBlockServerRouter router;
  final SponsorBlockResponseCache<T> cache;
  final String defaultPrimaryServer;
  final String defaultBackupServer;

  Future<SponsorBlockReadResult<T>> load({
    required String primaryServer,
    List<String> fallbackServers = const [],
    required String bvid,
    required int cid,
    required SponsorBlockFetcher<T> fetch,
  }) async {
    final pool = router.resolveCandidatePool(
      primaryUrl: primaryServer,
      fallbackUrls: fallbackServers,
      defaultPrimaryUrl: defaultPrimaryServer,
      defaultBackupUrl: defaultBackupServer,
    );
    final candidates = router.selectReadCandidates(pool);
    if (candidates.isEmpty) {
      throw const SponsorBlockFetchFailure(
        '没有可用的 SponsorBlock 服务器',
        retryable: false,
      );
    }

    SponsorBlockFetchFailure? lastFailure;
    for (final server in candidates) {
      final key = SponsorBlockCacheKey(server: server, bvid: bvid, cid: cid);
      final fresh = cache.getFresh(key);
      if (fresh != null) {
        return SponsorBlockReadResult(
          value: fresh.value,
          server: server,
          fromCache: true,
        );
      }
      final stale = cache.getStale(key);
      try {
        final result = await fetch(server, stale);
        if (result is SponsorBlockFetched<T>) {
          if (result.cacheable) {
            cache.put(
              key,
              result.value,
              empty: result.empty,
              etag: result.etag,
            );
          } else {
            cache.remove(key);
          }
          router.recordSuccess(server, pool: pool);
          return SponsorBlockReadResult(
            value: result.value,
            server: server,
            fromCache: false,
          );
        }
        if (result is SponsorBlockNotModified<T>) {
          if (stale == null) {
            throw const SponsorBlockFetchFailure(
              '服务器返回 304，但没有可复用的缓存',
              statusCode: 304,
              retryable: true,
            );
          }
          if (result.cacheable) {
            cache.put(
              key,
              stale.value,
              empty: stale.empty,
              etag: result.etag ?? stale.etag,
            );
          } else {
            cache.remove(key);
          }
          router.recordSuccess(server, pool: pool);
          return SponsorBlockReadResult(
            value: stale.value,
            server: server,
            fromCache: false,
          );
        }
      } on SponsorBlockFetchFailure catch (failure) {
        if (!failure.retryable) rethrow;
        router.recordFailure(server);
        lastFailure = failure;
        continue;
      } catch (error) {
        router.recordFailure(server);
        lastFailure = SponsorBlockFetchFailure(
          error.toString(),
          retryable: true,
          cause: error,
        );
      }
    }
    throw lastFailure ??
        const SponsorBlockFetchFailure(
          '所有 SponsorBlock 服务器均不可用',
          retryable: true,
        );
  }
}
