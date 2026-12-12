import 'package:PiliPlus/utils/playback_progress_policy.dart';
import 'package:hive_ce/hive.dart';

/// Hive-backed store used by the app adapter and by runtime verification.
///
/// Online progress is scoped by account + bvid + cid. Local downloads keep the
/// legacy plain cid key so existing download pages remain compatible.
class PlaybackProgressHiveStore {
  PlaybackProgressHiveStore(
    this.box, {
    int maxEntries = playbackProgressMaxEntries,
  }) : _store = PlaybackProgressStore(maxEntries: maxEntries) {
    final values = <String, int>{};
    final source = box;
    if (source != null) {
      for (final entry in source.toMap().entries) {
        final key = entry.key;
        final value = entry.value;
        if (key is String && value > 0) {
          values[key] = value;
        }
      }
    }
    _store.import(values);
  }

  final Box<int>? box;
  final PlaybackProgressStore _store;

  int get length => _store.length;

  int? getFor({
    required String bvid,
    required int cid,
    int accountMid = 0,
  }) {
    final position = _store.get(
      bvid: bvid,
      cid: cid,
      accountMid: accountMid,
    );
    return position != null && position > 0 ? position : null;
  }

  int? getByCidSuffix({required int cid, int accountMid = 0}) {
    if (cid <= 0) return null;
    final position = _store.getByCidSuffix(
      cid: cid,
      accountMid: accountMid,
    );
    return position != null && position > 0 ? position : null;
  }

  bool saveFor({
    required String bvid,
    required int cid,
    required int positionMs,
    required int durationMs,
    int accountMid = 0,
  }) {
    final result = _store.save(
      bvid: bvid,
      cid: cid,
      positionMs: positionMs,
      durationMs: durationMs,
      accountMid: accountMid,
    );
    final target = box;
    if (target != null) {
      if (result.writes.isNotEmpty) target.putAll(result.writes);
      for (final key in result.removedKeys) {
        target.delete(key);
      }
      for (final key in result.evictedKeys) {
        target.delete(key);
      }
    }
    return result.saved;
  }
}
