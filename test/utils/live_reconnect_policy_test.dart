// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_reconnect_policy.dart';

void main() {
  _testExponentialBackoff();
  _testJitterBounds();
  _testHeartbeatTimeout();
  _testGenerationGuard();
  print('PASS live_reconnect_policy');
}

void _testExponentialBackoff() {
  const policy = LiveReconnectPolicy(
    baseDelay: Duration(milliseconds: 100),
    maxDelay: Duration(milliseconds: 1000),
    multiplier: 2,
    jitterRatio: 0,
  );
  final delays = [
    for (var attempt = 0; attempt < 7; attempt++)
      policy.nextDelay(attempt, randomFraction: 0.5).inMilliseconds,
  ];
  _expect(
    delays.join(',') == '100,200,400,800,1000,1000,1000',
    'backoff sequence must double and cap: $delays',
  );
}

void _testJitterBounds() {
  const policy = LiveReconnectPolicy(
    baseDelay: Duration(milliseconds: 1000),
    maxDelay: Duration(milliseconds: 1000),
    multiplier: 2,
    jitterRatio: 0.2,
  );
  _expect(
    policy.nextDelay(0, randomFraction: 0).inMilliseconds == 800,
    'lowest jitter must be base*(1-ratio)',
  );
  _expect(
    policy.nextDelay(0, randomFraction: 1).inMilliseconds == 1000,
    'highest jitter must be capped at maxDelay',
  );
  _expect(
    policy.nextDelay(0, randomFraction: 0.5).inMilliseconds == 1000,
    'neutral jitter must keep the capped delay',
  );
}

void _testHeartbeatTimeout() {
  const policy = LiveReconnectPolicy(
    heartbeatTimeout: Duration(seconds: 75),
  );
  final lastActivity = DateTime(2026, 1, 1, 12);
  _expect(
    !policy.isHeartbeatTimedOut(
      lastActivityAt: lastActivity,
      now: lastActivity.add(const Duration(seconds: 74)),
    ),
    'heartbeat must not time out before the threshold',
  );
  _expect(
    policy.isHeartbeatTimedOut(
      lastActivityAt: lastActivity,
      now: lastActivity.add(const Duration(seconds: 75)),
    ),
    'heartbeat must time out at the threshold',
  );
  _expect(
    !policy.isHeartbeatTimedOut(
      lastActivityAt: lastActivity,
      now: lastActivity.subtract(const Duration(seconds: 1)),
    ),
    'a backwards clock must not time out',
  );
}

void _testGenerationGuard() {
  final generation = LiveConnectionGeneration();
  final first = generation.begin();
  _expect(first == 1, 'first generation must be 1');
  _expect(generation.isCurrent(first), 'first generation must be current');

  final second = generation.begin();
  _expect(second == 2, 'reconnect must advance the generation');
  _expect(
    !generation.isCurrent(first),
    'old generation callbacks must be rejected',
  );
  _expect(generation.isCurrent(second), 'new generation must be current');

  generation.close();
  _expect(generation.isClosed, 'active close must mark the gate closed');
  _expect(
    !generation.isCurrent(second),
    'active close must invalidate the latest generation',
  );
  _expect(generation.begin() == -1, 'closed gate must not begin again');
}

void _expect(bool condition, String message) {
  assert(condition, message);
  if (!condition) throw StateError(message);
}
