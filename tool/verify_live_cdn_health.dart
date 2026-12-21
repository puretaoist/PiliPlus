// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_cdn_health.dart';

void main() {
  _verifyCooldownAndEwma();
  _verifyHealthRanking();
  _verifyFailureRecovery();
  _verifyPersistenceAndBuckets();
  print('PASS live_cdn_health');
}

void _verifyCooldownAndEwma() {
  _expect(computeLiveHostCooldownMs(0) == 0, 'zero failures must not cool');
  _expect(
    computeLiveHostCooldownMs(1) == 45000 &&
        computeLiveHostCooldownMs(2) == 120000 &&
        computeLiveHostCooldownMs(3) == 300000 &&
        computeLiveHostCooldownMs(8) == 300000,
    'cooldown must grow 45s -> 120s -> 300s and cap',
  );
  _expect(
    updateLiveEwmaLatencyMs(0, 500) == 500,
    'first latency sample must initialize ewma',
  );
  _expect(
    updateLiveEwmaLatencyMs(1000, 2000) == 1350,
    'ewma must use 65/35 weighting',
  );
  _expect(
    updateLiveEwmaLatencyMs(100, 999999) == 5315,
    'sample must clamp to 15 seconds before blending',
  );
}

void _verifyHealthRanking() {
  final memory = LiveCdnHealthMemory();
  const urls = [
    'https://slow.example.com/live.flv',
    'https://preferred.example.com/live.flv',
    'https://fast.example.com/live.flv',
  ];
  memory
    ..recordSuccess(
      url: urls[0],
      bucket: 'wifi',
      latencyMs: 1200,
      nowMs: 1000,
    )
    ..recordSuccess(
      url: urls[1],
      bucket: 'wifi',
      latencyMs: 900,
      nowMs: 1000,
    )
    ..recordSuccess(
      url: urls[2],
      bucket: 'wifi',
      latencyMs: 200,
      nowMs: 1000,
    )
    ..setPreferredHost('preferred.example.com');
  _expect(
    memory.rankIndices(urls, bucket: 'wifi', nowMs: 2000).join(',') == '1,2,0',
    'manual preference must win over a faster healthy host',
  );

  memory.recordFailure(
    url: urls[1],
    bucket: 'wifi',
    nowMs: 2000,
  );
  _expect(
    memory.rankIndices(urls, bucket: 'wifi', nowMs: 2000).join(',') == '2,0,1',
    'cooling preferred host must move behind healthy hosts',
  );
  _expect(
    memory
            .rankIndices(
              urls,
              bucket: 'wifi',
              nowMs: 2000,
              probeByHost: {
                'preferred.example.com': const LiveHostProbeResult(
                  host: 'preferred.example.com',
                  reachable: false,
                ),
              },
            )
            .join(',') ==
        '2,0,1',
    'failed probe must never promote a host',
  );
}

void _verifyFailureRecovery() {
  final memory = LiveCdnHealthMemory();
  const url = 'https://cdn.example.com/live.flv';
  memory.recordFailure(url: url, bucket: 'cellular', nowMs: 10000);
  _expect(
    memory.isHostCooling(url, bucket: 'cellular', nowMs: 10001),
    'failure must enter cooldown',
  );
  _expect(
    !memory.isHostCooling(url, bucket: 'wifi', nowMs: 10001),
    'cooldown must be isolated by network bucket',
  );
  memory.recordSuccess(
    url: url,
    bucket: 'cellular',
    latencyMs: 300,
    nowMs: 20000,
  );
  _expect(
    !memory.isHostCooling(url, bucket: 'cellular', nowMs: 20001),
    'success must clear failure cooldown',
  );
  final health = memory.healthForBucket(
    'cellular',
    nowMs: 20001,
  )['cdn.example.com']!;
  _expect(
    health.failureStreak == 0 && health.ewmaLatencyMs == 300,
    'success must reset failure streak and store latency',
  );
}

void _verifyPersistenceAndBuckets() {
  final memory = LiveCdnHealthMemory();
  const url = 'https://cdn.example.com/live.flv';
  memory
    ..recordSuccess(
      url: url,
      bucket: 'wifi',
      latencyMs: 400,
      nowMs: 1000,
    )
    ..setPreferredHost('cdn.example.com');
  final restored = LiveCdnHealthMemory.fromJsonString(memory.toJsonString());
  final entry = restored.healthForBucket(
    'wifi',
    nowMs: 2000,
  )['cdn.example.com'];
  _expect(
    restored.preferredHost == 'cdn.example.com' &&
        entry?.ewmaLatencyMs == 400 &&
        entry?.updatedAtMs == 1000,
    'persistent snapshot must round-trip host latency and preference',
  );
  _expect(
    restored
        .healthForBucket('wifi', nowMs: 1000 + liveCdnMemoryTtlMs + 1)
        .isEmpty,
    'expired latency memory must not be reused',
  );
  _expect(
    extractLiveHost('https://CDN.Example.com:8443/live.flv') ==
        'cdn.example.com',
    'host extraction must normalize case and ignore path/port',
  );
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
