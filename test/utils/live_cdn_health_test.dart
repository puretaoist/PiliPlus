// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_cdn_health.dart';

void main() {
  final memory = LiveCdnHealthMemory();
  const urls = [
    'https://slow.example.com/live.flv',
    'https://fast.example.com/live.flv',
  ];
  memory
    ..recordSuccess(
      url: urls[0],
      bucket: 'wifi',
      latencyMs: 900,
      nowMs: 1000,
    )
    ..recordSuccess(
      url: urls[1],
      bucket: 'wifi',
      latencyMs: 200,
      nowMs: 1000,
    );
  _expect(
    memory.rankIndices(urls, bucket: 'wifi', nowMs: 2000).join(',') == '1,0',
    'lower remembered latency must rank first',
  );
  memory.recordFailure(
    url: urls[1],
    bucket: 'wifi',
    nowMs: 2000,
  );
  _expect(
    memory.rankIndices(urls, bucket: 'wifi', nowMs: 2000).join(',') == '0,1',
    'cooling host must rank after healthy host',
  );
  final restored = LiveCdnHealthMemory.fromJsonString(memory.toJsonString());
  _expect(
    restored
            .healthForBucket('wifi', nowMs: 3000)[extractLiveHost(urls[0])]!
            .ewmaLatencyMs ==
        900,
    'latency memory must survive serialization',
  );
  print('PASS live_cdn_health_test');
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
