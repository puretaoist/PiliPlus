import 'package:PiliPlus/utils/adaptive_buffer_policy.dart';

void main() {
  final decision = AdaptiveBufferPolicy.decide(
    bufferedMediaMs: 0,
    watchedWallMs: 0,
    playbackSpeed: 1,
    playing: true,
    buffering: false,
    started: true,
  );
  if (decision.targetMediaMs != 15000) {
    throw StateError('unexpected target: ${decision.targetMediaMs}');
  }
  if (decision.lowWaterMediaMs != 11250) {
    throw StateError('unexpected low water: ${decision.lowWaterMediaMs}');
  }
  print('PASS adaptive_buffer_test');
}
