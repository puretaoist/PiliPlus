// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_danmaku_batch.dart';

void main() {
  final batch = LiveDanmakuBatch<int>();
  _expect(batch.add(1), 'first add schedules flush');
  _expect(!batch.add(2), 'second add reuses flush');
  _expect(batch.take().join(',') == '1,2', 'order must be preserved');
  _expect(batch.add(3), 'take re-arms scheduler');
  _expect(batch.clear().single == 3, 'clear returns drained items');
  _expect(batch.length == 0, 'clear empties pending list');
  print('PASS live_danmaku_batch_test');
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
