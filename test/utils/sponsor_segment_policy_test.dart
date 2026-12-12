// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/sponsor_segment_policy.dart';

void main() {
  _verifySorting();
  _verifyGapTolerance();
  _verifyOverlapAndNesting();
  _verifyCategories();
  _verifyHitTest();
  _verifyUndoSession();
  _verifyUndoStopsAutomaticSkip();
  print('PASS sponsor_segment_policy_test');
}

SponsorSegmentInput<String> _seg(
  int startMs,
  int endMs,
  String category,
  String id,
) => SponsorSegmentInput<String>(
  item: id,
  startMs: startMs,
  endMs: endMs,
  category: category,
);

void _verifySorting() {
  final merged = mergeSponsorSegments([
    _seg(9000, 10000, 'sponsor', 'c'),
    _seg(0, 1000, 'sponsor', 'a'),
    _seg(4000, 5000, 'sponsor', 'b'),
  ]);
  _check(merged.length == 3, 'out-of-order input must be sorted, not merged');
  _check(merged[0].startMs == 0, 'first segment must be the earliest');
  _check(merged[1].startMs == 4000, 'second segment order mismatch');
  _check(merged[2].startMs == 9000, 'third segment order mismatch');
}

void _verifyGapTolerance() {
  final gap1900 = mergeSponsorSegments([
    _seg(0, 2000, 'sponsor', 'a'),
    _seg(3900, 5000, 'sponsor', 'b'),
  ]);
  _check(gap1900.length == 1, '1.9s gap must merge');
  _check(
    gap1900.single.startMs == 0 && gap1900.single.endMs == 5000,
    'merged 1.9s range must span both sources',
  );
  _check(gap1900.single.sources.length == 2, 'merged range must keep sources');

  final gap2100 = mergeSponsorSegments([
    _seg(0, 2000, 'sponsor', 'a'),
    _seg(4100, 5000, 'sponsor', 'b'),
  ]);
  _check(gap2100.length == 2, '2.1s gap must not merge');

  final gap2000 = mergeSponsorSegments([
    _seg(0, 2000, 'sponsor', 'a'),
    _seg(4000, 5000, 'sponsor', 'b'),
  ]);
  _check(gap2000.length == 1, 'exactly 2.0s gap must merge');

  final chained = mergeSponsorSegments([
    _seg(0, 1000, 'sponsor', 'a'),
    _seg(2500, 3500, 'sponsor', 'b'),
    _seg(5000, 6000, 'sponsor', 'c'),
  ]);
  _check(chained.length == 1, 'chained 1.5s gaps must merge transitively');
  _check(chained.single.endMs == 6000, 'chained range must reach last end');
}

void _verifyOverlapAndNesting() {
  final overlap = mergeSponsorSegments([
    _seg(0, 5000, 'sponsor', 'a'),
    _seg(3000, 8000, 'sponsor', 'b'),
  ]);
  _check(overlap.length == 1, 'overlap must merge');
  _check(
    overlap.single.startMs == 0 && overlap.single.endMs == 8000,
    'overlap must use union bounds',
  );

  final nested = mergeSponsorSegments([
    _seg(0, 10000, 'sponsor', 'a'),
    _seg(2000, 4000, 'sponsor', 'b'),
  ]);
  _check(nested.length == 1, 'nested segment must merge');
  _check(
    nested.single.startMs == 0 && nested.single.endMs == 10000,
    'nested merge must keep the outer bounds',
  );

  final touchingSame = mergeSponsorSegments([
    _seg(0, 2000, 'sponsor', 'a'),
    _seg(2000, 4000, 'sponsor', 'b'),
  ]);
  _check(touchingSame.length == 1, 'touching same-category ranges must merge');

  final zeroLength = mergeSponsorSegments([
    _seg(0, 0, 'sponsor', 'label'),
    _seg(1000, 2000, 'sponsor', 'a'),
  ]);
  _check(zeroLength.length == 1, 'zero-length ranges must be ignored');
  _check(zeroLength.single.startMs == 1000, 'zero-length must not shift start');
}

void _verifyCategories() {
  final overlapDifferent = mergeSponsorSegments([
    _seg(0, 5000, 'sponsor', 'a'),
    _seg(3000, 8000, 'intro', 'b'),
  ]);
  _check(overlapDifferent.length == 1, 'overlap must merge across categories');
  _check(
    overlapDifferent.single.category == 'sponsor',
    'merged range must keep the earliest category',
  );

  final gapDifferent = mergeSponsorSegments([
    _seg(0, 2000, 'sponsor', 'a'),
    _seg(3900, 5000, 'intro', 'b'),
  ]);
  _check(
    gapDifferent.length == 2,
    'different categories must not merge by gap',
  );

  final touchingDifferent = mergeSponsorSegments([
    _seg(0, 2000, 'sponsor', 'a'),
    _seg(2000, 4000, 'intro', 'b'),
  ]);
  _check(
    touchingDifferent.length == 2,
    'different categories must not merge when touching',
  );
}

void _verifyHitTest() {
  final segments = mergeSponsorSegments([
    _seg(1000, 5000, 'sponsor', 'a'),
    _seg(7000, 9000, 'intro', 'b'),
  ]);
  _check(sponsorSegmentAt(segments, 999) == null, 'position before start');
  _check(sponsorSegmentAt(segments, 1000) != null, 'start must be inclusive');
  _check(sponsorSegmentAt(segments, 4999) != null, 'just before end must hit');
  _check(sponsorSegmentAt(segments, 5000) == null, 'end must be exclusive');
  _check(
    sponsorSegmentAt(segments, 7000)?.category == 'intro',
    'hit test must select the second range',
  );
  _check(
    sponsorSegmentAt(segments, 9000) == null,
    'last end must be exclusive',
  );
}

void _verifyUndoSession() {
  const key = SponsorSegmentKey(
    startMs: 1000,
    endMs: 5000,
    category: 'sponsor',
  );
  final session = SponsorSkipSession();
  _check(!session.canUndo, 'new session must not offer undo');
  _check(session.undo() == null, 'undo without a skip must do nothing');
  _check(!session.isSuppressed(key), 'new session must not suppress');

  session.markSkipped(key, 1234);
  _check(session.canUndo, 'skip must offer undo');
  _check(
    session.pendingPositionMs == 1234,
    'skip must record original position',
  );
  _check(session.undo() == 1234, 'undo must return the original position');
  _check(session.lastUndoPositionMs == 1234, 'undo point must be recorded');
  _check(session.isSuppressed(key), 'undo must suppress the range');
  _check(!session.canUndo, 'undo must be one-shot');
  _check(session.undo() == null, 'second undo must do nothing');

  const other = SponsorSegmentKey(
    startMs: 7000,
    endMs: 9000,
    category: 'intro',
  );
  _check(!session.isSuppressed(other), 'suppression must be range-specific');

  session.markSkipped(key, 2345);
  _check(session.undo() == 2345, 'manual skip must be undoable after undo');
  _check(session.isSuppressed(key), 'repeated undo must keep suppression');
}

void _verifyUndoStopsAutomaticSkip() {
  final segments = mergeSponsorSegments([
    _seg(10000, 20000, 'sponsor', 'a'),
    _seg(21900, 30000, 'sponsor', 'b'),
  ]);
  _check(segments.length == 1, 'adjacent sponsor ranges must merge');
  final segment = segments.single;
  final key = SponsorSegmentKey(
    startMs: segment.startMs,
    endMs: segment.endMs,
    category: segment.category,
  );
  final session = SponsorSkipSession();

  _check(
    sponsorSegmentAt(segments, 12000) != null,
    'original position must be inside the range',
  );
  session.markSkipped(key, 12000);
  _check(session.undo() == 12000, 'undo must seek back to 12000');

  for (var position = 10000; position < 30000; position += 1000) {
    if (sponsorSegmentAt(segments, position) == null) continue;
    _check(
      session.isSuppressed(key),
      'automatic skip must stay suppressed at $position after undo',
    );
  }
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}
