import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/playback_progress_hive.dart';
import 'package:PiliPlus/utils/playback_progress_policy.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:hive_ce/hive.dart';

/// Hive-backed adapter for [PlaybackProgressStore].
///
/// The box keeps the scoped string key as its key and the position as its int
/// value, so existing `watchProgress` boxes remain readable.
abstract final class PlaybackProgressStorage {
  static PlaybackProgressHiveStore? _cache;

  static int get _accountMid {
    try {
      final mid = Accounts.history.mid;
      return mid > 0 ? mid : 0;
    } catch (_) {
      return 0;
    }
  }

  static Box<int>? get _box {
    try {
      return GStorage.watchProgress;
    } catch (_) {
      return null;
    }
  }

  static PlaybackProgressHiveStore get _store {
    final cached = _cache;
    if (cached != null) return cached;

    final box = _box;
    if (box == null) {
      // Storage may not be ready when the first video opens. Do not cache a
      // memory-only store, otherwise later saves would never reach Hive.
      return PlaybackProgressHiveStore(null);
    }
    return _cache = PlaybackProgressHiveStore(box);
  }

  static int? getFor({required String bvid, required int cid}) {
    if (bvid.isEmpty && cid <= 0) return null;
    final position = _store.getFor(
      bvid: bvid,
      cid: cid,
      accountMid: _accountMid,
    );
    return position != null && position > 0 ? position : null;
  }

  static int? resumeFor({
    required String bvid,
    required int cid,
    required int durationMs,
  }) {
    final position = getFor(bvid: bvid, cid: cid);
    if (position == null) return null;
    return PlaybackProgressPolicy.resolveResumePositionMs(
      progressMs: position,
      durationMs: durationMs,
    );
  }

  static bool saveFor({
    required String bvid,
    required int cid,
    required int positionMs,
    required int durationMs,
  }) {
    return _store.saveFor(
      bvid: bvid,
      cid: cid,
      positionMs: positionMs,
      durationMs: durationMs,
      accountMid: _accountMid,
    );
  }

  /// Bounded fallback for entry points that only have a cid.
  static int? getByCidSuffix(int cid) {
    if (cid <= 0) return null;
    final position = _store.getByCidSuffix(
      cid: cid,
      accountMid: _accountMid,
    );
    return position != null && position > 0 ? position : null;
  }
}
