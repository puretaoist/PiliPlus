import 'package:PiliPlus/utils/live_cdn_health.dart';
import 'package:PiliPlus/utils/storage.dart';

abstract final class LiveCdnHealthStore {
  static const _cacheKey = 'liveCdnHealthV1';
  static LiveCdnHealthMemory? _memory;

  static LiveCdnHealthMemory _store() {
    final existing = _memory;
    if (existing != null) return existing;
    String? source;
    try {
      source = GStorage.localCache.get(_cacheKey) as String?;
    } catch (_) {}
    return _memory = LiveCdnHealthMemory.fromJsonString(source);
  }

  static void _persist() {
    try {
      GStorage.localCache.put(_cacheKey, _store().toJsonString());
    } catch (_) {}
  }

  static String networkBucket({
    required bool isWifi,
    required bool isMobile,
  }) => isMobile ? (isWifi ? 'wifi' : 'cellular') : 'other';

  static List<int> rankIndices(
    List<String> urls, {
    required String bucket,
    int? nowMs,
    Map<String, LiveHostProbeResult> probeByHost = const {},
  }) => _store().rankIndices(
    urls,
    bucket: bucket,
    nowMs: nowMs,
    probeByHost: probeByHost,
  );

  static bool isHostCooling(
    String urlOrHost, {
    required String bucket,
    int? nowMs,
  }) => _store().isHostCooling(
    urlOrHost,
    bucket: bucket,
    nowMs: nowMs,
  );

  static void setPreferredUrl(String url) {
    final host = extractLiveHost(url);
    if (host.isEmpty) return;
    _store().setPreferredHost(host);
    _persist();
  }

  static void recordSuccess({
    required String url,
    required String bucket,
    required int latencyMs,
    int? nowMs,
  }) {
    _store().recordSuccess(
      url: url,
      bucket: bucket,
      latencyMs: latencyMs,
      nowMs: nowMs,
    );
    _persist();
  }

  static void recordFailure({
    required String url,
    required String bucket,
    int? nowMs,
  }) {
    _store().recordFailure(
      url: url,
      bucket: bucket,
      nowMs: nowMs,
    );
  }

  static void clear() {
    _store().clear();
    _persist();
  }
}
