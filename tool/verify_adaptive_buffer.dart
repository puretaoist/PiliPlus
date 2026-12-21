import 'package:PiliPlus/utils/adaptive_buffer_policy.dart';

void expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final first = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 0,
    watchedWallMs: 0,
    playbackSpeed: 1,
    playing: true,
    buffering: false,
    started: true,
  );
  expect(first.targetMediaMs == 15000, 'watched < 8s should target 15s');
  expect(first.lowWaterMediaMs == 11250, 'low water should be 75%');
  expect(first.needsMore, 'empty buffer should need data');

  final medium = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 20000,
    watchedWallMs: 10000,
    playbackSpeed: 1,
    playing: true,
    buffering: false,
    started: true,
  );
  expect(medium.targetMediaMs == 35000, '8-30s should target 35s');
  expect(medium.needsMore, '20s buffer is below 35s');

  final mature = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 50000,
    watchedWallMs: 31000,
    playbackSpeed: 1,
    playing: true,
    buffering: false,
    started: true,
  );
  expect(mature.targetMediaMs == 60000, '30s+ should target 60s');
  expect(mature.lowWaterMediaMs == 45000, 'mature low water should be 75%');

  final rebuffer = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 1000,
    watchedWallMs: 5000,
    playbackSpeed: 1,
    playing: true,
    buffering: true,
    started: true,
  );
  expect(
    rebuffer.targetMediaMs == 60000,
    'rebuffer should target at least 60s',
  );

  final startupBuffering = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 1000,
    watchedWallMs: 0,
    playbackSpeed: 1,
    playing: true,
    buffering: true,
    started: false,
  );
  expect(
    startupBuffering.targetMediaMs == 15000,
    'startup buffering must not be treated as a rebuffer',
  );

  final fast = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 0,
    watchedWallMs: 31000,
    playbackSpeed: 3,
    playing: true,
    buffering: false,
    started: true,
  );
  expect(fast.targetMediaMs == 180000, 'speed-scaled target must cap at 180s');

  final paused = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 10000,
    watchedWallMs: 31000,
    playbackSpeed: 1,
    playing: false,
    buffering: false,
    started: true,
  );
  expect(paused.targetMediaMs == 30000, 'paused playback should keep 30s');
  expect(paused.lowWaterMediaMs == 30000, 'paused low water should stay full');

  final prewarm = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 0,
    watchedWallMs: 0,
    playbackSpeed: 1,
    playing: false,
    buffering: false,
    started: false,
  );
  expect(
    prewarm.targetMediaMs == 1000,
    'not-started paused state should prewarm 1s',
  );

  print('PASS adaptive_buffer_policy');
}
