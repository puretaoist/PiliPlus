// ignore_for_file: avoid_print

import 'dart:io';

import 'package:PiliPlus/utils/playback_progress_hive.dart';
import 'package:hive_ce/hive.dart';

Future<void> main() async {
  final dir = Directory.systemTemp.createTempSync('pili_progress_');
  Hive.init(dir.path);

  var box = await Hive.openBox<int>('watchProgress');
  box.put('555', 12000);
  var store = PlaybackProgressHiveStore(box);

  _check(
    store.getByCidSuffix(cid: 555) == 12000,
    'legacy plain-cid entry must be readable',
  );
  _check(
    store.saveFor(
      bvid: '',
      cid: 77,
      positionMs: 20000,
      durationMs: 600000,
    ),
    'local cid-only progress must save',
  );
  _check(box.get('77') == 20000, 'local progress must keep legacy box key');
  _check(
    store.saveFor(
      bvid: 'BV1',
      cid: 88,
      positionMs: 30000,
      durationMs: 600000,
      accountMid: 111,
    ),
    'online progress must save',
  );
  _check(
    box.get('111:BV1#88') == 30000,
    'online progress must be account scoped',
  );
  _check(
    store.getFor(bvid: 'BV1', cid: 88, accountMid: 222) == null,
    'other account must not read online progress',
  );

  await box.close();
  box = await Hive.openBox<int>('watchProgress');
  store = PlaybackProgressHiveStore(box);
  _check(
    store.getFor(bvid: 'BV1', cid: 88, accountMid: 111) == 30000,
    'online progress must survive a restart',
  );
  _check(
    store.getFor(bvid: '', cid: 77) == 20000,
    'local progress must survive a restart',
  );
  _check(
    box.get('77') == 20000,
    'download page style plain-cid read must still work',
  );

  _check(
    store.saveFor(
      bvid: 'BV1',
      cid: 88,
      positionMs: 595000,
      durationMs: 600000,
      accountMid: 111,
    ),
    'near-end progress must be kept as completed',
  );
  _check(
    box.get('111:BV1#88') == 600000,
    'completion must keep the full duration in the box',
  );

  final smallBox = await Hive.openBox<int>('watchProgressSmall');
  final smallStore = PlaybackProgressHiveStore(smallBox, maxEntries: 4);
  for (var i = 0; i < 6; i++) {
    smallStore.saveFor(
      bvid: '',
      cid: 900 + i,
      positionMs: 10000,
      durationMs: 600000,
    );
  }
  _check(smallBox.length == 4, 'box must stay bounded');
  _check(smallBox.get('900') == null, 'oldest box entry must be evicted');
  _check(smallBox.get('905') == 10000, 'newest box entry must remain');

  await smallBox.close();
  await box.close();
  await Hive.close();
  try {
    dir.deleteSync(recursive: true);
  } catch (_) {}

  print('PASS playback_hive');
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}
