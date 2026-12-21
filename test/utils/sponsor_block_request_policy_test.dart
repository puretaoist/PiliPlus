// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/sponsor_block_request_policy.dart';

Future<void> main() async {
  _verifyStatusClassification();
  _verifyResponseCache();
  _verifyServerRouter();
  await _verifyReadResolver();
  print('PASS sponsor_block_request_policy_test');
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void _verifyStatusClassification() {
  _check(
    classifySponsorBlockReadStatus(200) == SponsorBlockReadStatus.ok,
    '200 must be ok',
  );
  _check(
    classifySponsorBlockReadStatus(304) == SponsorBlockReadStatus.notModified,
    '304 must be not modified',
  );
  _check(
    classifySponsorBlockReadStatus(404) == SponsorBlockReadStatus.empty,
    '404 must be an empty result',
  );
  for (final code in [408, 429, 500, 503, 599]) {
    _check(
      classifySponsorBlockReadStatus(code) ==
          SponsorBlockReadStatus.retryableFailure,
      '$code must be retryable',
    );
  }
  for (final code in [400, 401, 403, 409]) {
    _check(
      classifySponsorBlockReadStatus(code) ==
          SponsorBlockReadStatus.permanentFailure,
      '$code must not be retried on another node',
    );
  }
}

void _verifyResponseCache() {
  var now = 0;
  final cache = SponsorBlockResponseCache<String>(
    maxEntries: 4,
    nowMs: () => now,
  );
  const segmentsKey = SponsorBlockCacheKey(
    server: 'https://a',
    bvid: 'BV1',
    cid: 1,
  );
  const emptyKey = SponsorBlockCacheKey(
    server: 'https://a',
    bvid: 'BV2',
    cid: 2,
  );

  cache.put(segmentsKey, 'segments', empty: false, etag: '"v1"');
  cache.put(emptyKey, 'empty', empty: true);
  _check(
    cache.getFresh(segmentsKey)?.etag == '"v1"',
    'fresh segment response must keep its ETag',
  );

  now = sponsorBlockEmptyTtlMs;
  _check(
    cache.getFresh(emptyKey) == null,
    'empty result must expire after its short TTL',
  );
  _check(
    cache.getFresh(segmentsKey) != null,
    'segment response must still be fresh at the empty TTL',
  );
  final staleEmpty = cache.getStale(emptyKey);
  _check(
    staleEmpty != null && staleEmpty.empty,
    'expired empty result must remain available for conditional revalidation',
  );

  now = sponsorBlockSegmentsTtlMs;
  _check(
    cache.getFresh(segmentsKey) == null,
    'segment response must expire after the segment TTL',
  );

  final lru = SponsorBlockResponseCache<String>(
    maxEntries: 2,
    nowMs: () => 0,
  );
  const a = SponsorBlockCacheKey(server: 'a', bvid: 'a', cid: 1);
  const b = SponsorBlockCacheKey(server: 'b', bvid: 'b', cid: 2);
  const c = SponsorBlockCacheKey(server: 'c', bvid: 'c', cid: 3);
  lru.put(a, 'a', empty: false);
  lru.put(b, 'b', empty: false);
  _check(lru.getFresh(a) != null, 'cache lookup must touch the LRU entry');
  lru.put(c, 'c', empty: false);
  _check(lru.length == 2, 'cache must enforce maxEntries');
  _check(
    lru.getStale(b) == null,
    'least recently used entry must be evicted',
  );
  _check(
    lru.getFresh(a) != null && lru.getFresh(c) != null,
    'recently used entries must survive eviction',
  );
}

void _verifyServerRouter() {
  final router = SponsorBlockServerRouter(
    nowMs: () => _clock,
    backoffScheduleMs: const [1000, 5000],
  );
  _clock = 0;

  final defaults = router.resolveCandidatePool(
    primaryUrl: 'https://primary/',
    fallbackUrls: const [],
    defaultPrimaryUrl: 'https://primary',
    defaultBackupUrl: 'https://backup/',
  );
  _check(
    defaults.join(',') == 'https://primary,https://backup',
    'default primary must get the built-in backup',
  );
  final custom = router.resolveCandidatePool(
    primaryUrl: 'https://custom',
    fallbackUrls: const [],
    defaultPrimaryUrl: 'https://primary',
    defaultBackupUrl: 'https://backup',
  );
  _check(
    custom.length == 1 && custom.single == 'https://custom',
    'custom server must remain isolated unless fallbacks are configured',
  );
  final configured = router.resolveCandidatePool(
    primaryUrl: 'https://custom',
    fallbackUrls: const ['https://custom/backup'],
    defaultPrimaryUrl: 'https://primary',
    defaultBackupUrl: 'https://backup',
  );
  _check(
    configured.join(',') == 'https://custom,https://custom/backup',
    'configured fallback order must be preserved',
  );

  router.recordFailure('https://primary');
  _check(
    router.selectReadCandidates(defaults).single == 'https://backup',
    'failed node must be skipped while another node is ready',
  );
  _clock = 1000;
  _check(
    router.selectReadCandidates(defaults).first == 'https://primary',
    'node must become ready after the first backoff window',
  );

  router.recordFailure('https://primary');
  _check(
    router.selectReadCandidates(defaults).single == 'https://backup',
    'second failure must reopen the node',
  );
  _clock = 1000 + 4999;
  _check(
    router.selectReadCandidates(defaults).single == 'https://backup',
    'second failure must use the longer backoff',
  );
  _clock += 1;
  _check(
    router.selectReadCandidates(defaults).first == 'https://primary',
    'node must recover when the longer backoff expires',
  );

  router.recordSuccess('https://backup', pool: defaults);
  final activeOrder = router.selectReadCandidates(defaults);
  _check(
    activeOrder.first == 'https://backup',
    'last successful node must be preferred for the same pool',
  );

  final allOpenRouter = SponsorBlockServerRouter(
    nowMs: () => 0,
    backoffScheduleMs: const [1000, 2000],
  );
  allOpenRouter.recordFailure('https://primary');
  allOpenRouter.recordFailure('https://backup');
  final allOpen = allOpenRouter.selectReadCandidates(defaults);
  _check(
    allOpen.length == 2 && allOpen.first == 'https://primary',
    'when all nodes are open, the one expiring first must be tried first',
  );
}

var _clock = 0;

Future<void> _verifyReadResolver() async {
  var now = 0;
  final router = SponsorBlockServerRouter(nowMs: () => now);
  final cache = SponsorBlockResponseCache<List<String>>(nowMs: () => now);
  final resolver = SponsorBlockReadResolver<List<String>>(
    router: router,
    cache: cache,
    defaultPrimaryServer: 'https://primary',
    defaultBackupServer: 'https://backup',
  );

  var calls = 0;
  SponsorBlockFetched<List<String>> fetched(
    List<String> value, {
    String? etag,
    bool empty = false,
    bool cacheable = true,
  }) => SponsorBlockFetched(
    value,
    empty: empty,
    etag: etag,
    cacheable: cacheable,
  );

  final first = await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      _check(server == 'https://primary', 'primary must be tried first');
      _check(cached == null, 'first request must not have a stale entry');
      return fetched(const ['sponsor'], etag: '"etag-1"');
    },
  );
  _check(
    !first.fromCache && first.value.single == 'sponsor',
    'first response must be loaded from the network',
  );

  final second = await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      throw StateError('fresh cache must short-circuit the fetch');
    },
  );
  _check(
    second.fromCache && calls == 1,
    'fresh cache hit must not issue another request',
  );

  now = sponsorBlockSegmentsTtlMs;
  final revalidated = await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      _check(
        cached?.etag == '"etag-1"',
        'expired cache must be sent as If-None-Match input',
      );
      return const SponsorBlockNotModified<List<String>>(
        etag: '"etag-1"',
      );
    },
  );
  _check(
    !revalidated.fromCache && revalidated.value.single == 'sponsor',
    '304 must reuse the stale value while revalidating the network',
  );
  _check(calls == 2, 'ETag revalidation must issue exactly one request');

  now += sponsorBlockSegmentsTtlMs - 1;
  final refreshed = await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      throw StateError('304 must refresh the cache TTL');
    },
  );
  _check(
    refreshed.fromCache && calls == 2,
    'revalidated response must stay fresh for a full segment TTL',
  );

  now += 1;
  final emptyResult = await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      return fetched(const [], etag: '"etag-2"', empty: true);
    },
  );
  _check(emptyResult.value.isEmpty, 'empty response must be returned');
  now += sponsorBlockEmptyTtlMs - 1;
  final cachedEmpty = await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      throw StateError('empty result must be cached for its short TTL');
    },
  );
  _check(
    cachedEmpty.fromCache && cachedEmpty.value.isEmpty,
    'empty result must hit the cache before its TTL',
  );
  now += 1;
  await resolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV1',
    cid: 11,
    fetch: (server, cached) async {
      calls++;
      return fetched(const ['after-empty'], etag: '"etag-3"');
    },
  );
  _check(calls == 4, 'expired empty result must be re-fetched');

  final cacheableCalls = <String>[];
  final noStoreResolver = SponsorBlockReadResolver<List<String>>(
    router: SponsorBlockServerRouter(nowMs: () => now),
    cache: SponsorBlockResponseCache<List<String>>(nowMs: () => now),
    defaultPrimaryServer: 'https://primary',
    defaultBackupServer: 'https://backup',
  );
  for (var i = 0; i < 2; i++) {
    await noStoreResolver.load(
      primaryServer: 'https://primary',
      bvid: 'BV-no-store',
      cid: 12,
      fetch: (server, cached) async {
        cacheableCalls.add(server);
        return fetched(const ['no-store'], cacheable: false);
      },
    );
  }
  _check(
    cacheableCalls.length == 2,
    'cacheable=false response must not be cached',
  );

  var noStoreRevalidationCalls = 0;
  final noStoreRevalidationResolver = SponsorBlockReadResolver<List<String>>(
    router: SponsorBlockServerRouter(nowMs: () => now),
    cache: SponsorBlockResponseCache<List<String>>(nowMs: () => now),
    defaultPrimaryServer: 'https://primary',
    defaultBackupServer: 'https://backup',
  );
  await noStoreRevalidationResolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV-no-store-304',
    cid: 18,
    fetch: (server, cached) async {
      noStoreRevalidationCalls++;
      return fetched(const ['old'], etag: '"old"');
    },
  );
  now += sponsorBlockSegmentsTtlMs;
  await noStoreRevalidationResolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV-no-store-304',
    cid: 18,
    fetch: (server, cached) async {
      noStoreRevalidationCalls++;
      _check(cached?.etag == '"old"', '304 must start from stale ETag');
      return const SponsorBlockNotModified<List<String>>(
        etag: '"old"',
        cacheable: false,
      );
    },
  );
  await noStoreRevalidationResolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV-no-store-304',
    cid: 18,
    fetch: (server, cached) async {
      noStoreRevalidationCalls++;
      _check(cached == null, 'no-store 304 must remove the cached response');
      return fetched(const ['new'], etag: '"new"');
    },
  );
  _check(
    noStoreRevalidationCalls == 3,
    'no-store 304 must force a fresh request next time',
  );

  final failoverCalls = <String>[];
  final failoverResolver = SponsorBlockReadResolver<List<String>>(
    router: SponsorBlockServerRouter(nowMs: () => now),
    cache: SponsorBlockResponseCache<List<String>>(nowMs: () => now),
    defaultPrimaryServer: 'https://primary',
    defaultBackupServer: 'https://backup',
  );
  final fallback = await failoverResolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV-failover',
    cid: 13,
    fetch: (server, cached) async {
      failoverCalls.add(server);
      if (server == 'https://primary') {
        throw const SponsorBlockFetchFailure(
          'primary down',
          statusCode: 503,
        );
      }
      return fetched(const ['backup'], etag: '"backup-etag"');
    },
  );
  _check(
    fallback.server == 'https://backup' &&
        failoverCalls.join(',') == 'https://primary,https://backup',
    'retryable primary failure must fall back to the backup node',
  );
  final fromBackupCache = await failoverResolver.load(
    primaryServer: 'https://primary',
    bvid: 'BV-failover',
    cid: 13,
    fetch: (server, cached) async {
      failoverCalls.add(server);
      throw StateError('fallback result must be cached by server');
    },
  );
  _check(
    fromBackupCache.fromCache &&
        fromBackupCache.server == 'https://backup' &&
        failoverCalls.length == 2,
    'active backup cache must be reused without retrying the open primary',
  );

  final permanentCalls = <String>[];
  var failed = false;
  try {
    await SponsorBlockReadResolver<List<String>>(
      router: SponsorBlockServerRouter(nowMs: () => now),
      cache: SponsorBlockResponseCache<List<String>>(nowMs: () => now),
      defaultPrimaryServer: 'https://primary',
      defaultBackupServer: 'https://backup',
    ).load(
      primaryServer: 'https://primary',
      bvid: 'BV-bad-request',
      cid: 14,
      fetch: (server, cached) async {
        permanentCalls.add(server);
        throw const SponsorBlockFetchFailure(
          'bad request',
          statusCode: 400,
          retryable: false,
        );
      },
    );
  } on SponsorBlockFetchFailure catch (failure) {
    failed = failure.statusCode == 400;
  }
  _check(
    failed && permanentCalls.length == 1,
    'non-retryable response must not be sent to another server',
  );

  final allFailedCalls = <String>[];
  failed = false;
  try {
    await SponsorBlockReadResolver<List<String>>(
      router: SponsorBlockServerRouter(nowMs: () => now),
      cache: SponsorBlockResponseCache<List<String>>(nowMs: () => now),
      defaultPrimaryServer: 'https://primary',
      defaultBackupServer: 'https://backup',
    ).load(
      primaryServer: 'https://primary',
      bvid: 'BV-all-fail',
      cid: 15,
      fetch: (server, cached) async {
        allFailedCalls.add(server);
        throw SponsorBlockFetchFailure(
          'unavailable',
          statusCode: 503,
        );
      },
    );
  } on SponsorBlockFetchFailure catch (failure) {
    failed = failure.statusCode == 503;
  }
  _check(
    failed && allFailedCalls.length == 2,
    'all retryable node failures must surface the last failure',
  );

  var staleRevalidationCalls = 0;
  final customResolver = SponsorBlockReadResolver<List<String>>(
    router: SponsorBlockServerRouter(nowMs: () => now),
    cache: SponsorBlockResponseCache<List<String>>(nowMs: () => now),
    defaultPrimaryServer: 'https://primary',
    defaultBackupServer: 'https://backup',
  );
  final customServer = await customResolver.load(
    primaryServer: 'https://custom',
    bvid: 'BV-custom',
    cid: 16,
    fetch: (server, cached) async {
      staleRevalidationCalls++;
      if (cached != null) return const SponsorBlockNotModified();
      return fetched(const ['custom'], etag: '"custom-etag"');
    },
  );
  _check(
    customServer.server == 'https://custom',
    'custom server must remain the only candidate',
  );
  now += sponsorBlockSegmentsTtlMs;
  final customRevalidated = await customResolver.load(
    primaryServer: 'https://custom',
    bvid: 'BV-custom',
    cid: 16,
    fetch: (server, cached) async {
      staleRevalidationCalls++;
      _check(
        server == 'https://custom' && cached?.etag == '"custom-etag"',
        'custom server must revalidate its own cached response',
      );
      return const SponsorBlockNotModified();
    },
  );
  _check(
    customRevalidated.value.single == 'custom' && staleRevalidationCalls == 2,
    'custom server revalidation must preserve the cached response',
  );
}
