// ignore_for_file: cascade_invocations

import 'package:PiliPlus/utils/playback_progress_policy.dart';

void main() {
  _testSaveAndRead();
  _testAccountIsolation();
  _testCompletionClear();
  _testBoundedEviction();
  _testResumeClamping();
  _testImportExport();
}

void _testSaveAndRead() {
  var clock = 1000;
  final store = PlaybackProgressStore(now: () => clock++);

  _expect(
    store.save(bvid: '', cid: 1, positionMs: 10000).saved,
    'local files must keep the legacy cid-only key',
  );
  _expect(store.get(bvid: '', cid: 1) == 10000, 'local cid-only read');
  _expect(store.keys.contains('1'), 'local key must be the plain cid');
  _expect(
    !store.save(bvid: '', cid: 0, positionMs: 10000).saved,
    'missing bvid and cid must not be saved',
  );
  _expect(
    !store.save(bvid: 'BV1', cid: 1, positionMs: 4999).saved,
    'progress below 5s must not be saved',
  );
  _expect(
    store.save(bvid: 'BV1', cid: 1, positionMs: 5000).saved,
    '5s is the first saveable position',
  );
  _expect(store.get(bvid: 'BV1', cid: 1) == 5000, 'saved position must read');
  _expect(
    store.get(bvid: 'BV1', cid: 2) == null,
    'a different cid must not match',
  );
  _expect(
    store.keys.contains(
      PlaybackProgressPolicy.scopedKey(
        accountMid: 0,
        bvid: 'BV1',
        cid: 1,
      ),
    ),
    'guest scoped key must be used',
  );
}

void _testAccountIsolation() {
  final store = PlaybackProgressStore();
  store.save(
    bvid: 'BV1',
    cid: 7,
    positionMs: 30000,
    accountMid: 100,
  );

  _expect(
    store.get(bvid: 'BV1', cid: 7, accountMid: 100) == 30000,
    'account 100 must see its own progress',
  );
  _expect(
    store.get(bvid: 'BV1', cid: 7, accountMid: 200) == null,
    'account 200 must not see account 100 progress',
  );
  _expect(
    store.get(bvid: 'BV1', cid: 7) == null,
    'guest must not see account progress',
  );
}

void _testCompletionClear() {
  final store = PlaybackProgressStore();
  store.save(bvid: 'BV2', cid: 9, positionMs: 10000, durationMs: 120000);
  final result = store.save(
    bvid: 'BV2',
    cid: 9,
    positionMs: 115000,
    durationMs: 120000,
  );

  _expect(result.completed, '95% and final 60s must be marked completed');
  _expect(!result.cleared, 'completion must not delete the entry');
  _expect(
    store.get(bvid: 'BV2', cid: 9) == 120000,
    'completed progress must keep the full duration',
  );
  _expect(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 120000,
          durationMs: 120000,
        ) ==
        0,
    'completed progress must restart from zero',
  );

  final longStore = PlaybackProgressStore();
  _expect(
    longStore
        .save(
          bvid: 'BV3',
          cid: 10,
          positionMs: 3420000,
          durationMs: 3600000,
        )
        .saved,
    '95% with more than 60s left must still be resumable',
  );
  _expect(
    longStore
        .save(
          bvid: 'BV3',
          cid: 10,
          positionMs: 3550000,
          durationMs: 3600000,
        )
        .completed,
    'inside the final 60s and above 95% must be completed',
  );
}

void _testBoundedEviction() {
  final store = PlaybackProgressStore();
  for (var i = 0; i < playbackProgressMaxEntries + 1; i++) {
    store.save(bvid: 'BV$i', cid: i + 1, positionMs: 10000);
  }

  _expect(
    store.length == playbackProgressMaxEntries,
    'store must stay at 4096 entries',
  );
  _expect(
    store.get(bvid: 'BV0', cid: 1) == null,
    'oldest entry must be evicted',
  );
  _expect(
    store.get(
          bvid: 'BV$playbackProgressMaxEntries',
          cid: playbackProgressMaxEntries + 1,
        ) ==
        10000,
    'newest entry must survive',
  );
}

void _testResumeClamping() {
  _expect(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 99700,
          durationMs: 100000,
        ) ==
        0,
    'within 400ms of the end restarts from zero',
  );
  _expect(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 99500,
          durationMs: 100000,
        ) ==
        99000,
    'resume must stay 1s away from the end',
  );
  _expect(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 50000,
          durationMs: 100000,
        ) ==
        50000,
    'mid-video progress must be preserved',
  );
  _expect(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: -100,
          durationMs: 100000,
        ) ==
        0,
    'negative progress must clamp to zero',
  );
  _expect(
    PlaybackProgressPolicy.resolveResumePositionMs(
          progressMs: 1234,
          durationMs: 0,
        ) ==
        1234,
    'unknown duration must keep positive progress',
  );
}

void _testImportExport() {
  final store = PlaybackProgressStore();
  store.save(
    bvid: 'BV4',
    cid: 11,
    positionMs: 42000,
    accountMid: 88,
  );
  final exported = store.export();

  final restored = PlaybackProgressStore();
  restored.import(exported);
  _expect(
    restored.get(bvid: 'BV4', cid: 11, accountMid: 88) == 42000,
    'import must restore exported progress',
  );
  _expect(
    restored.export().toString() == exported.toString(),
    'export/import must round-trip',
  );
}

void _expect(bool condition, String message) {
  assert(condition, message);
  if (!condition) throw StateError(message);
}
