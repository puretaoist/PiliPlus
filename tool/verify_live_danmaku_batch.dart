// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_danmaku_batch.dart';

void main() {
  final batch = LiveDanmakuBatch<String>();
  _expect(batch.add('1'), 'first item must schedule one flush');
  _expect(!batch.add('2'), 'same batch must not schedule twice');
  _expect(!batch.add('3'), 'same batch keeps one flush');
  _expect(
    batch.take().join(',') == '1,2,3',
    'batch must preserve receive order',
  );
  _expect(batch.length == 0, 'take must drain pending items');
  _expect(batch.add('4'), 'flush must be re-armed after take');
  _expect(
    batch.clear().join(',') == '4' && batch.length == 0,
    'clear must drain in order and leave no residue',
  );
  _expect(batch.add('5') && !batch.add('6'), 'clear resets scheduler');
  print('PASS live_danmaku_batch');
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
