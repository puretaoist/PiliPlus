import 'dart:collection';

/// Minimum position (5 seconds) worth persisting as resumable progress.
const int playbackProgressMinSaveMs = 5000;

/// Hard upper bound for the in-memory progress store.
const int playbackProgressMaxEntries = 4096;

/// A video is complete only after 95% AND inside the final 60 seconds.
const int playbackCompletionPercent = 95;
const int playbackCompletionTailMs = 60000;

/// Positions this close to the end restart from zero instead of resuming.
const int playbackResumeEndGuardMs = 400;

/// Keep resume positions at least one second away from the end.
const int playbackResumeTailGuardMs = 1000;

const String _guestPrefix = 'guest:';

abstract final class PlaybackProgressPolicy {
  static String accountPrefix(int accountMid) =>
      accountMid > 0 ? '$accountMid:' : _guestPrefix;

  /// Scoped key: `"$mid:$bvid#$cid"`, or `"$mid:$bvid"` when cid is unknown.
  ///
  /// Local downloads have no account/bvid context. They keep the legacy plain
  /// cid key so existing download pages can still read and delete progress.
  static String scopedKey({
    required int accountMid,
    required String bvid,
    required int cid,
  }) {
    if (bvid.isEmpty) {
      return cid > 0 ? '$cid' : '';
    }
    final prefix = accountPrefix(accountMid);
    return cid > 0 ? '$prefix$bvid#$cid' : '$prefix$bvid';
  }

  /// Bvid-level fallback key used by entry points that cannot provide a cid.
  static String bvidFallbackKey({
    required int accountMid,
    required String bvid,
  }) => scopedKey(accountMid: accountMid, bvid: bvid, cid: 0);

  static bool shouldSave({
    required String bvid,
    required int cid,
    required int positionMs,
  }) => (bvid.isNotEmpty || cid > 0) && positionMs >= playbackProgressMinSaveMs;

  /// Earliest position considered complete: max(95%, duration - 60s).
  static int completionPositionMs(int durationMs) {
    if (durationMs <= 0) return 0;
    final percentPosition = durationMs * playbackCompletionPercent ~/ 100;
    final tailPosition = durationMs - playbackCompletionTailMs;
    return percentPosition > tailPosition ? percentPosition : tailPosition;
  }

  static bool isCompleted({
    required int positionMs,
    required int durationMs,
  }) {
    if (durationMs <= 0) return false;
    return positionMs >= durationMs * playbackCompletionPercent ~/ 100 &&
        durationMs - positionMs <= playbackCompletionTailMs;
  }

  /// An explicit seek is handled by callers; this is for automatic resume.
  static int resolveResumePositionMs({
    required int progressMs,
    required int durationMs,
  }) {
    if (durationMs <= 0) return progressMs > 0 ? progressMs : 0;
    if (progressMs >= durationMs - playbackResumeEndGuardMs) return 0;

    final upper = durationMs - playbackResumeTailGuardMs;
    final clampedUpper = upper > 0 ? upper : 0;
    if (progressMs <= 0) return 0;
    return progressMs > clampedUpper ? clampedUpper : progressMs;
  }
}

class PlaybackProgressEntry {
  const PlaybackProgressEntry({
    required this.positionMs,
    required this.savedAtMs,
  });

  final int positionMs;
  final int savedAtMs;
}

class PlaybackProgressSaveResult {
  const PlaybackProgressSaveResult({
    required this.saved,
    required this.cleared,
    this.completed = false,
    this.writes = const {},
    this.removedKeys = const [],
    this.evictedKeys = const [],
  });

  final bool saved;
  final bool cleared;
  final bool completed;
  final Map<String, int> writes;
  final List<String> removedKeys;
  final List<String> evictedKeys;
}

/// Pure in-memory store with an injectable clock and oldest-first eviction.
class PlaybackProgressStore {
  PlaybackProgressStore({
    this.maxEntries = playbackProgressMaxEntries,
    int Function()? now,
  }) : _now = now ?? _defaultNow;

  final int maxEntries;
  final int Function() _now;
  final LinkedHashMap<String, PlaybackProgressEntry> _entries =
      LinkedHashMap<String, PlaybackProgressEntry>();

  int get length => _entries.length;

  Iterable<String> get keys => _entries.keys;

  static int _defaultNow() => DateTime.now().millisecondsSinceEpoch;

  PlaybackProgressSaveResult save({
    required String bvid,
    required int cid,
    required int positionMs,
    int durationMs = 0,
    int accountMid = 0,
  }) {
    if (!PlaybackProgressPolicy.shouldSave(
      bvid: bvid,
      cid: cid,
      positionMs: positionMs,
    )) {
      return const PlaybackProgressSaveResult(saved: false, cleared: false);
    }

    // Keep completed videos at full length, matching the old behaviour.
    // Resume turns a near-end position into zero, while the recommendation
    // re-sort still sees the entry as completed and can demote it.
    final completed = PlaybackProgressPolicy.isCompleted(
      positionMs: positionMs,
      durationMs: durationMs,
    );
    final storedPosition = completed ? durationMs : positionMs;

    final key = PlaybackProgressPolicy.scopedKey(
      accountMid: accountMid,
      bvid: bvid,
      cid: cid,
    );
    final savedAtMs = _now();
    final entry = PlaybackProgressEntry(
      positionMs: storedPosition,
      savedAtMs: savedAtMs,
    );

    _entries[key] = entry;
    final writes = <String, int>{key: storedPosition};

    final evicted = _evictOldestIfNeeded();
    return PlaybackProgressSaveResult(
      saved: true,
      cleared: false,
      completed: completed,
      writes: writes,
      evictedKeys: evicted,
    );
  }

  int? get({
    required String bvid,
    required int cid,
    int accountMid = 0,
  }) {
    if (bvid.isEmpty && cid <= 0) return null;
    final key = PlaybackProgressPolicy.scopedKey(
      accountMid: accountMid,
      bvid: bvid,
      cid: cid,
    );
    final position = _entries[key]?.positionMs;
    return position != null && position > 0 ? position : null;
  }

  /// Bounded lookup for callers that only know the cid (recommendation feed).
  int? getByCidSuffix({
    required int cid,
    int accountMid = 0,
  }) {
    if (cid <= 0) return null;
    final prefix = PlaybackProgressPolicy.accountPrefix(accountMid);
    final suffix = '#$cid';
    int? bestPosition;
    var bestSavedAt = -1;
    for (final entry in _entries.entries) {
      final isScoped =
          entry.key.startsWith(prefix) && entry.key.endsWith(suffix);
      final isLegacyLocal = entry.key == cid.toString();
      if (!isScoped && !isLegacyLocal) {
        continue;
      }
      if (entry.value.savedAtMs > bestSavedAt) {
        bestSavedAt = entry.value.savedAtMs;
        bestPosition = entry.value.positionMs;
      }
    }
    return bestPosition != null && bestPosition > 0 ? bestPosition : null;
  }

  List<String> clear({
    required String bvid,
    required int cid,
    int accountMid = 0,
  }) {
    if (bvid.isEmpty && cid <= 0) return const [];
    final keys = <String>[
      PlaybackProgressPolicy.scopedKey(
        accountMid: accountMid,
        bvid: bvid,
        cid: cid,
      ),
      if (cid > 0)
        PlaybackProgressPolicy.bvidFallbackKey(
          accountMid: accountMid,
          bvid: bvid,
        ),
    ];
    final removed = <String>[];
    for (final key in keys) {
      if (_entries.remove(key) != null) removed.add(key);
    }
    return removed;
  }

  void clearAll() => _entries.clear();

  Map<String, int> export() => <String, int>{
    for (final entry in _entries.entries) entry.key: entry.value.positionMs,
  };

  void import(Map<String, int> values) {
    _entries.clear();
    var loadOrder = 0;
    for (final entry in values.entries) {
      if (entry.key.isEmpty || entry.value <= 0) continue;
      _entries[entry.key] = PlaybackProgressEntry(
        positionMs: entry.value,
        savedAtMs: loadOrder++,
      );
    }
    _evictOldestIfNeeded();
  }

  List<String> _evictOldestIfNeeded() {
    final evicted = <String>[];
    while (_entries.length > maxEntries) {
      String? oldestKey;
      var oldestSavedAt = 0;
      for (final entry in _entries.entries) {
        if (oldestKey == null || entry.value.savedAtMs < oldestSavedAt) {
          oldestKey = entry.key;
          oldestSavedAt = entry.value.savedAtMs;
        }
      }
      if (oldestKey == null) break;
      _entries.remove(oldestKey);
      evicted.add(oldestKey);
    }
    return evicted;
  }
}
