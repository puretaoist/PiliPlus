/// Pure-Dart SponsorBlock segment policy.
///
/// This file intentionally has no Flutter imports so it can be verified with a
/// plain Dart VM (`dart.exe tool/verify_sponsor_segment.dart`).
library;

/// Same-category segments separated by at most this gap are merged.
const int sponsorSegmentGapToleranceMs = 2000;

/// A raw segment plus the caller's payload (for example a UI model).
class SponsorSegmentInput<T> {
  const SponsorSegmentInput({
    required this.item,
    required this.startMs,
    required this.endMs,
    required this.category,
  });

  final T item;
  final int startMs;
  final int endMs;

  /// Category identity. Adjacent merging only happens inside one category.
  final String category;
}

/// A sorted, non-overlapping segment produced by [mergeSponsorSegments].
class SponsorMergedSegment<T> {
  const SponsorMergedSegment({
    required this.startMs,
    required this.endMs,
    required this.category,
    required this.sources,
  });

  final int startMs;
  final int endMs;

  /// Category of the earliest source segment.
  final String category;

  /// Raw segments contained in this range, ordered by start time.
  final List<SponsorSegmentInput<T>> sources;

  T get item => sources.first.item;

  int get lengthMs => endMs - startMs;

  bool contains(int positionMs) => positionMs >= startMs && positionMs < endMs;
}

/// Sorts segments by start time and merges:
/// 1. overlapping ranges (any category);
/// 2. adjacent ranges of the same category with a gap <= [gapToleranceMs].
///
/// Zero-length ranges are ignored because they can never be hit.
List<SponsorMergedSegment<T>> mergeSponsorSegments<T>(
  Iterable<SponsorSegmentInput<T>> segments, {
  int gapToleranceMs = sponsorSegmentGapToleranceMs,
}) {
  final tolerance = gapToleranceMs < 0 ? 0 : gapToleranceMs;
  final indexed = <({int index, SponsorSegmentInput<T> segment})>[];
  var index = 0;
  for (final segment in segments) {
    if (segment.endMs > segment.startMs) {
      indexed.add((index: index, segment: segment));
    }
    index++;
  }
  indexed.sort((a, b) {
    final byStart = a.segment.startMs.compareTo(b.segment.startMs);
    if (byStart != 0) return byStart;
    final byEnd = a.segment.endMs.compareTo(b.segment.endMs);
    if (byEnd != 0) return byEnd;
    return a.index.compareTo(b.index);
  });

  final result = <SponsorMergedSegment<T>>[];
  for (final entry in indexed) {
    final segment = entry.segment;
    if (result.isNotEmpty) {
      final previous = result.last;
      final overlaps = segment.startMs < previous.endMs;
      final sameCategoryNextTo =
          segment.category == previous.category &&
          segment.startMs - previous.endMs <= tolerance;
      if (overlaps || sameCategoryNextTo) {
        result[result.length - 1] = SponsorMergedSegment<T>(
          startMs: previous.startMs,
          endMs: segment.endMs > previous.endMs
              ? segment.endMs
              : previous.endMs,
          category: previous.category,
          sources: [...previous.sources, segment],
        );
        continue;
      }
    }
    result.add(
      SponsorMergedSegment<T>(
        startMs: segment.startMs,
        endMs: segment.endMs,
        category: segment.category,
        sources: [segment],
      ),
    );
  }
  return result;
}

/// Finds the merged segment containing [positionMs].
///
/// [segments] must be the sorted output of [mergeSponsorSegments]. Start is
/// inclusive and end is exclusive, matching the player position semantics.
SponsorMergedSegment<T>? sponsorSegmentAt<T>(
  List<SponsorMergedSegment<T>> segments,
  int positionMs,
) {
  var low = 0;
  var high = segments.length - 1;
  while (low <= high) {
    final middle = (low + high) >> 1;
    final segment = segments[middle];
    if (positionMs < segment.startMs) {
      high = middle - 1;
    } else if (positionMs >= segment.endMs) {
      low = middle + 1;
    } else {
      return segment;
    }
  }
  return null;
}

/// Stable identity of a merged range, used by [SponsorSkipSession].
class SponsorSegmentKey {
  const SponsorSegmentKey({
    required this.startMs,
    required this.endMs,
    required this.category,
  });

  final int startMs;
  final int endMs;
  final String category;

  @override
  bool operator ==(Object other) =>
      other is SponsorSegmentKey &&
      other.startMs == startMs &&
      other.endMs == endMs &&
      other.category == category;

  @override
  int get hashCode => Object.hash(startMs, endMs, category);

  @override
  String toString() => '$category[$startMs,$endMs)';
}

/// Per-playback undo/cooldown state.
///
/// A successful skip records the position before the jump. Undo returns that
/// position and suppresses the range for the rest of this session, so seeking
/// back cannot immediately trigger the same automatic skip again.
class SponsorSkipSession {
  SponsorSegmentKey? _pendingKey;
  int? _pendingPositionMs;
  int? _lastUndoPositionMs;
  final Set<SponsorSegmentKey> _suppressed = <SponsorSegmentKey>{};

  bool get canUndo => _pendingKey != null;

  int? get pendingPositionMs => _pendingPositionMs;

  int? get lastUndoPositionMs => _lastUndoPositionMs;

  bool isSuppressed(SponsorSegmentKey key) => _suppressed.contains(key);

  /// Records the position before a skip. A later skip replaces the pending one.
  void markSkipped(SponsorSegmentKey key, int positionMs) {
    _pendingKey = key;
    _pendingPositionMs = positionMs;
  }

  /// Applies the pending undo and returns the original position, or null when
  /// there is nothing to undo.
  int? undo() {
    final key = _pendingKey;
    final positionMs = _pendingPositionMs;
    if (key == null || positionMs == null) return null;
    _suppressed.add(key);
    _pendingKey = null;
    _pendingPositionMs = null;
    _lastUndoPositionMs = positionMs;
    return positionMs;
  }

  void clearPendingUndo() {
    _pendingKey = null;
    _pendingPositionMs = null;
  }

  /// Clears everything, including suppression, when the playback changes.
  void reset() {
    clearPendingUndo();
    _lastUndoPositionMs = null;
    _suppressed.clear();
  }
}
