// ignore_for_file: avoid_print, cascade_invocations

import 'package:PiliPlus/utils/playback_progress_policy.dart';

void main() {
  _verifySaveAndRead();
  _verifyAccountIsolation();
  _verifyCompletionClear();
  _verifyEviction();
  _verifyResume();
  _verifyImportExport();
  print('PASS playback_progress');
}

void _verifySaveAndRead() {
  var clock = 100;
  final store = PlaybackProgressStore(now: () => clock++);
  _check(
    !store.save(bvid: 'BV1', cid: 1, positionMs: 4999).saved,
    'must reject <5s',
  );
  _check(
    store.save(bvid: 'BV1', cid: 1, positionMs: 5000).saved,
    'must save 5s',
  );
  _check(store.get(bvid: 'BV1', cid: 1) == 5000, 'must read saved position');
  _check(
    store.save(bvid: '', cid: 77, positionMs: 12000).saved,
    'local cid-only progress must save',
  );
  _check(
    store.get(bvid: '', cid: 77) == 12000,
    'local cid-only progress must read',
  );
  _check(
    store.keys.contains('guest:BV1#1'),
    'guest key must be guest:BV1#1',
  );
  store.save(
    bvid: 'BV1',
    cid: 1,
    positionMs: 6000,
    accountMid: 4100,
  );
  _check(
    store.keys.contains('4100:BV1#1'),
    'scoped key format must be mid:bvid#cid',
  );
  _check(
    PlaybackProgressPolicy.scopedKey(
          accountMid: 4100,
          bvid: 'BV1',
          cid: 1,
        ) ==
        '4100:BV1#1',
    'scoped key builder mismatch',
  );
  _check(
    PlaybackProgressPolicy.scopedKey(
          accountMid: 0,
          bvid: 'BV1',
          cid: 0,
        ) ==
        'guest:BV1',
    'cid fallback key mismatch',
  );
}

void _verifyAccountIsolation() {
  final store = PlaybackProgressStore();
  store.save(
    bvid: 'BV1',
    cid: 2,
    positionMs: 30000,
    accountMid: 100,
  );
  _check(
    store.get(bvid: 'BV1', cid: 2, accountMid: 100) == 30000,
    'same account must read',
  );
  _check(
    store.get(bvid: 'BV1', cid: 2, accountMid: 200) == null,
    'other account must not read',
  );
}

void _verifyCompletionClear() {
  final store = PlaybackProgressStore();
  store.save(bvid: 'BV2', cid: 3, positionMs: 20000, durationMs: 120000);
  final result = store.save(
    bvid: 'BV2',
    cid: 3,
    positionMs: 115000,
    durationMs: 120000,
  );
  _check(result.completed, 'completion must be marked');
  _check(
    store.get(bvid: 'BV2', cid: 3) == 120000,
    'completion must keep the full duration',
  );
  _check(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 120000,
          durationMs: 120000,
        ) ==
        0,
    'completion must restart from zero',
  );
}

void _verifyEviction() {
  final store = PlaybackProgressStore();
  for (var i = 0; i < 4097; i++) {
    store.save(bvid: 'BV$i', cid: i + 1, positionMs: 10000);
  }
  _check(store.length == 4096, 'must stay bounded at 4096');
  _check(store.get(bvid: 'BV0', cid: 1) == null, 'oldest must be evicted');
  _check(store.get(bvid: 'BV4096', cid: 4097) != null, 'newest must remain');
}

void _verifyResume() {
  _check(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 99700,
          durationMs: 100000,
        ) ==
        0,
    'near-end must restart at zero',
  );
  _check(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 99500,
          durationMs: 100000,
        ) ==
        99000,
    'resume must clamp to duration-1000',
  );
  _check(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 30000,
          durationMs: 100000,
        ) ==
        30000,
    'mid-video must stay unchanged',
  );
}

void _verifyImportExport() {
  final store = PlaybackProgressStore();
  store.save(
    bvid: 'BV5',
    cid: 5,
    positionMs: 60000,
    accountMid: 9,
  );
  final exported = store.export();
  final restored = PlaybackProgressStore();
  restored.import(exported);
  _check(
    restored.get(bvid: 'BV5', cid: 5, accountMid: 9) == 60000,
    'import must restore progress',
  );
  _check(
    restored.export().toString() == exported.toString(),
    'export/import must round-trip',
  );
}

void _check(bool condition, String message) {
  assert(condition, message);
  if (!condition) throw StateError(message);
}
