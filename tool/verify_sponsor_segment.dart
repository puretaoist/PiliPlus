// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/sponsor_segment_policy.dart';

class _Model {
  const _Model(this.id, this.type, this.startMs, this.endMs);

  final String id;
  final String type;
  final int startMs;
  final int endMs;
}

void main() {
  var checks = 0;

  void check(bool condition, String message) {
    checks++;
    if (!condition) throw StateError(message);
  }

  List<SponsorSegmentInput<_Model>> inputs(List<_Model> models) => models
      .map(
        (model) => SponsorSegmentInput<_Model>(
          item: model,
          startMs: model.startMs,
          endMs: model.endMs,
          category: model.type,
        ),
      )
      .toList();

  final gap1900 = mergeSponsorSegments(
    inputs(const [
      _Model('a', 'sponsor', 10000, 20000),
      _Model('b', 'sponsor', 21900, 30000),
    ]),
  );
  check(gap1900.length == 1, '1.9s gap must merge into one range');
  check(
    gap1900.single.startMs == 10000 && gap1900.single.endMs == 30000,
    '1.9s merge bounds mismatch',
  );
  check(
    gap1900.single.sources.length == 2,
    '1.9s merge must keep both sources',
  );
  check(
    gap1900.single.item.id == 'a',
    'merged range must keep the earliest model',
  );

  final gap2100 = mergeSponsorSegments(
    inputs(const [
      _Model('a', 'sponsor', 10000, 20000),
      _Model('b', 'sponsor', 22100, 30000),
    ]),
  );
  check(gap2100.length == 2, '2.1s gap must stay as two ranges');

  final overlap = mergeSponsorSegments(
    inputs(const [
      _Model('a', 'sponsor', 10000, 20000),
      _Model('b', 'sponsor', 18000, 25000),
    ]),
  );
  check(overlap.length == 1, 'overlapping ranges must merge');
  check(
    overlap.single.startMs == 10000 && overlap.single.endMs == 25000,
    'overlap union bounds mismatch',
  );

  final nested = mergeSponsorSegments(
    inputs(const [
      _Model('outer', 'sponsor', 10000, 30000),
      _Model('inner', 'sponsor', 15000, 18000),
    ]),
  );
  check(nested.length == 1, 'nested ranges must merge');
  check(
    nested.single.startMs == 10000 && nested.single.endMs == 30000,
    'nested merge must keep outer bounds',
  );

  final mixedOverlap = mergeSponsorSegments(
    inputs(const [
      _Model('a', 'sponsor', 10000, 20000),
      _Model('b', 'intro', 19000, 25000),
    ]),
  );
  check(mixedOverlap.length == 1, 'cross-category overlap must merge');
  check(
    mixedOverlap.single.category == 'sponsor',
    'cross-category merge must keep earliest category',
  );

  check(
    sponsorSegmentAt(overlap, 9999) == null,
    'hit test must reject position before start',
  );
  check(
    sponsorSegmentAt(overlap, 10000) != null,
    'hit test must include start',
  );
  check(
    sponsorSegmentAt(overlap, 24999) != null,
    'hit test must include last millisecond',
  );
  check(
    sponsorSegmentAt(overlap, 25000) == null,
    'hit test must exclude end',
  );

  final key = SponsorSegmentKey(
    startMs: overlap.single.startMs,
    endMs: overlap.single.endMs,
    category: overlap.single.category,
  );
  final session = SponsorSkipSession()..markSkipped(key, 12000);
  check(session.canUndo, 'skip must be undoable');
  check(!session.isSuppressed(key), 'skip must stay allowed before undo');
  check(session.undo() == 12000, 'undo must return the pre-skip position');
  check(session.lastUndoPositionMs == 12000, 'undo point must be recorded');
  check(session.isSuppressed(key), 'undo must suppress the merged range');
  check(session.undo() == null, 'undo must be one-shot');
  check(
    session.isSuppressed(key) &&
        sponsorSegmentAt([overlap.single], 12000) != null,
    'undo must keep automatic skip off at the restored position',
  );

  print('PASS sponsor_segment ($checks checks)');
}
