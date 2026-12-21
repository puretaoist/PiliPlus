import 'dart:convert';

const int liveCdnMemoryTtlMs = 12 * 60 * 60 * 1000;
const int _liveCdnMaxBuckets = 4;
const int _liveCdnMaxHostsPerBucket = 24;

class LiveHostHealthEntry {
  final int ewmaLatencyMs;
  final int failureStreak;
  final int cooldownUntilMs;
  final int updatedAtMs;

  const LiveHostHealthEntry({
    this.ewmaLatencyMs = 0,
    this.failureStreak = 0,
    this.cooldownUntilMs = 0,
    this.updatedAtMs = 0,
  });
}

class LiveHostProbeResult {
  final String host;
  final bool reachable;
  final int? latencyMs;

  const LiveHostProbeResult({
    required this.host,
    required this.reachable,
    this.latencyMs,
  });
}

String extractLiveHost(String url) {
  final host = Uri.tryParse(url)?.host.trim().toLowerCase() ?? '';
  return host;
}

int computeLiveHostCooldownMs(int failureStreak) => switch (failureStreak) {
  <= 0 => 0,
  1 => 45 * 1000,
  2 => 120 * 1000,
  _ => 300 * 1000,
};

int updateLiveEwmaLatencyMs(int previousMs, int sampleMs) {
  final sample = sampleMs.clamp(1, 15000);
  if (previousMs <= 0) return sample;
  return ((previousMs * 65) + (sample * 35)) ~/ 100;
}

class _PersistedLiveHostRecord {
  final int ewmaLatencyMs;
  final int updatedAtMs;

  const _PersistedLiveHostRecord({
    required this.ewmaLatencyMs,
    required this.updatedAtMs,
  });

  Map<String, Object> toJson() => {
    'ewmaLatencyMs': ewmaLatencyMs,
    'updatedAtMs': updatedAtMs,
  };
}

class LiveCdnHealthMemory {
  LiveCdnHealthMemory() : _buckets = {}, _preferredHost = '';

  LiveCdnHealthMemory._({
    Map<String, Map<String, _PersistedLiveHostRecord>>? buckets,
    String? preferredHost,
  }) : _buckets = buckets ?? {},
       _preferredHost = _normalizePreferredHost(preferredHost);

  final Map<String, Map<String, _PersistedLiveHostRecord>> _buckets;
  final Map<String, Map<String, LiveHostHealthEntry>> _runtime = {};
  String? _preferredHost;

  String? get preferredHost => _preferredHost;

  factory LiveCdnHealthMemory.fromJsonString(String? source) {
    if (source == null || source.isEmpty) return LiveCdnHealthMemory();
    try {
      final decoded = jsonDecode(source);
      if (decoded is! Map) return LiveCdnHealthMemory();
      final rawBuckets = decoded['buckets'];
      final buckets = <String, Map<String, _PersistedLiveHostRecord>>{};
      if (rawBuckets is Map) {
        for (final bucketEntry in rawBuckets.entries) {
          final hosts = bucketEntry.value;
          if (hosts is! Map) continue;
          final parsedHosts = <String, _PersistedLiveHostRecord>{};
          for (final hostEntry in hosts.entries) {
            final value = hostEntry.value;
            if (value is! Map) continue;
            final ewma = _asInt(value['ewmaLatencyMs']);
            final updatedAt = _asInt(value['updatedAtMs']);
            if (ewma <= 0 || updatedAt <= 0) continue;
            parsedHosts[hostEntry.key
                .toString()
                .toLowerCase()] = _PersistedLiveHostRecord(
              ewmaLatencyMs: ewma,
              updatedAtMs: updatedAt,
            );
          }
          if (parsedHosts.isNotEmpty) {
            buckets[bucketEntry.key.toString()] = parsedHosts;
          }
        }
      }
      return LiveCdnHealthMemory._(
        buckets: buckets,
        preferredHost: decoded['preferredHost'] as String?,
      );
    } catch (_) {
      return LiveCdnHealthMemory();
    }
  }

  String toJsonString() => jsonEncode({
    'preferredHost': _preferredHost,
    'buckets': {
      for (final bucket in _buckets.entries)
        bucket.key: {
          for (final host in bucket.value.entries)
            host.key: host.value.toJson(),
        },
    },
  });

  Map<String, LiveHostHealthEntry> healthForBucket(
    String bucket, {
    required int nowMs,
  }) {
    final combined = <String, LiveHostHealthEntry>{};
    final persisted = _buckets[bucket];
    if (persisted != null) {
      for (final entry in persisted.entries) {
        final record = entry.value;
        final age = nowMs - record.updatedAtMs;
        if (age < 0 || age > liveCdnMemoryTtlMs) continue;
        combined[entry.key] = LiveHostHealthEntry(
          ewmaLatencyMs: record.ewmaLatencyMs,
          updatedAtMs: record.updatedAtMs,
        );
      }
    }
    final runtime = _runtime[bucket];
    if (runtime != null) {
      for (final entry in runtime.entries) {
        final existing = combined[entry.key];
        final current = entry.value;
        combined[entry.key] = LiveHostHealthEntry(
          ewmaLatencyMs: current.ewmaLatencyMs > 0
              ? current.ewmaLatencyMs
              : existing?.ewmaLatencyMs ?? 0,
          failureStreak: current.failureStreak,
          cooldownUntilMs: current.cooldownUntilMs,
          updatedAtMs: current.updatedAtMs > (existing?.updatedAtMs ?? 0)
              ? current.updatedAtMs
              : existing?.updatedAtMs ?? 0,
        );
      }
    }
    return combined;
  }

  List<String> rankUrls(
    List<String> urls, {
    required String bucket,
    int? nowMs,
    String? preferredHost,
    Map<String, LiveHostProbeResult> probeByHost = const {},
  }) {
    final ranked = rankIndices(
      urls,
      bucket: bucket,
      nowMs: nowMs,
      preferredHost: preferredHost,
      probeByHost: probeByHost,
    );
    return [for (final index in ranked) urls[index]];
  }

  List<int> rankIndices(
    List<String> urls, {
    required String bucket,
    int? nowMs,
    String? preferredHost,
    Map<String, LiveHostProbeResult> probeByHost = const {},
  }) {
    final currentMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    if (urls.length <= 1) return List.generate(urls.length, (i) => i);
    final healthByHost = healthForBucket(bucket, nowMs: currentMs);
    final preferred = _normalizePreferredHost(
      preferredHost ?? _preferredHost,
    );
    final entries = <_RankedLiveUrl>[];
    for (var index = 0; index < urls.length; index++) {
      final url = urls[index];
      final host = extractLiveHost(url);
      final health = healthByHost[host];
      final probe = probeByHost[host];
      final cooling = health != null && health.cooldownUntilMs > currentMs;
      final probeFailed = probe != null && !probe.reachable;
      final rememberedLatency =
          health != null &&
              health.ewmaLatencyMs > 0 &&
              (currentMs - health.updatedAtMs) >= 0 &&
              (currentMs - health.updatedAtMs) <= liveCdnMemoryTtlMs
          ? health.ewmaLatencyMs
          : null;
      final effectiveLatency =
          probe != null && probe.reachable && probe.latencyMs != null
          ? probe.latencyMs
          : rememberedLatency;
      entries.add(
        _RankedLiveUrl(
          index: index,
          host: host,
          cooling: cooling,
          cooldownUntilMs: health?.cooldownUntilMs ?? 0,
          probeFailed: probeFailed,
          preferred: preferred.isNotEmpty && host == preferred,
          latencyMs: effectiveLatency,
        ),
      );
    }
    entries.sort((a, b) {
      var compare = (a.cooling ? 1 : 0).compareTo(b.cooling ? 1 : 0);
      if (compare != 0) return compare;
      compare = (a.probeFailed ? 1 : 0).compareTo(b.probeFailed ? 1 : 0);
      if (compare != 0) return compare;
      compare = (b.preferred ? 1 : 0).compareTo(a.preferred ? 1 : 0);
      if (compare != 0) return compare;
      compare = (a.latencyMs ?? 1 << 62).compareTo(
        b.latencyMs ?? 1 << 62,
      );
      if (compare != 0) return compare;
      compare = (a.cooling ? a.cooldownUntilMs : 0).compareTo(
        b.cooling ? b.cooldownUntilMs : 0,
      );
      if (compare != 0) return compare;
      return a.index.compareTo(b.index);
    });
    return [for (final entry in entries) entry.index];
  }

  bool isHostCooling(
    String urlOrHost, {
    required String bucket,
    int? nowMs,
  }) {
    final host = urlOrHost.contains('://')
        ? extractLiveHost(urlOrHost)
        : urlOrHost.trim().toLowerCase();
    if (host.isEmpty) return false;
    final runtime = _runtime[bucket]?[host];
    return runtime != null &&
        runtime.cooldownUntilMs >
            (nowMs ?? DateTime.now().millisecondsSinceEpoch);
  }

  void setPreferredHost(String? host) {
    _preferredHost = _normalizePreferredHost(host);
  }

  void recordSuccess({
    required String url,
    required String bucket,
    required int latencyMs,
    int? nowMs,
  }) {
    final host = extractLiveHost(url);
    if (host.isEmpty || latencyMs <= 0) return;
    final currentMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final persistedRecord = _buckets[bucket]?[host];
    final previousRuntime = _runtime[bucket]?[host];
    final previousLatency =
        previousRuntime != null && previousRuntime.ewmaLatencyMs > 0
        ? previousRuntime.ewmaLatencyMs
        : persistedRecord?.ewmaLatencyMs ?? 0;
    final nextLatency = updateLiveEwmaLatencyMs(previousLatency, latencyMs);
    _runtime.putIfAbsent(bucket, () => {})[host] = LiveHostHealthEntry(
      ewmaLatencyMs: nextLatency,
      updatedAtMs: currentMs,
    );
    _buckets.putIfAbsent(bucket, () => {})[host] = _PersistedLiveHostRecord(
      ewmaLatencyMs: nextLatency,
      updatedAtMs: currentMs,
    );
    _prune(nowMs: currentMs);
  }

  void recordFailure({
    required String url,
    required String bucket,
    int? nowMs,
  }) {
    final host = extractLiveHost(url);
    if (host.isEmpty) return;
    final currentMs = nowMs ?? DateTime.now().millisecondsSinceEpoch;
    final previous = _runtime[bucket]?[host];
    final nextStreak = (previous?.failureStreak ?? 0) + 1;
    _runtime.putIfAbsent(bucket, () => {})[host] = LiveHostHealthEntry(
      ewmaLatencyMs: previous?.ewmaLatencyMs ?? 0,
      failureStreak: nextStreak,
      cooldownUntilMs: currentMs + computeLiveHostCooldownMs(nextStreak),
      updatedAtMs: currentMs,
    );
  }

  void clear({String? bucket}) {
    if (bucket == null) {
      _buckets.clear();
      _runtime.clear();
      _preferredHost = null;
      return;
    }
    _buckets.remove(bucket);
    _runtime.remove(bucket);
  }

  void _prune({required int nowMs}) {
    for (final bucket in _buckets.entries) {
      bucket.value.removeWhere(
        (_, record) => (nowMs - record.updatedAtMs) > liveCdnMemoryTtlMs,
      );
      if (bucket.value.length > _liveCdnMaxHostsPerBucket) {
        final kept = bucket.value.entries.toList()
          ..sort((a, b) => b.value.updatedAtMs.compareTo(a.value.updatedAtMs));
        _buckets[bucket.key] = {
          for (final entry in kept.take(_liveCdnMaxHostsPerBucket))
            entry.key: entry.value,
        };
      }
    }
    _buckets.removeWhere((_, hosts) => hosts.isEmpty);
    if (_buckets.length > _liveCdnMaxBuckets) {
      final kept = _buckets.entries.toList()
        ..sort((a, b) {
          final aUpdated = a.value.values.fold<int>(
            0,
            (previous, record) =>
                record.updatedAtMs > previous ? record.updatedAtMs : previous,
          );
          final bUpdated = b.value.values.fold<int>(
            0,
            (previous, record) =>
                record.updatedAtMs > previous ? record.updatedAtMs : previous,
          );
          return bUpdated.compareTo(aUpdated);
        });
      _buckets
        ..clear()
        ..addEntries(kept.take(_liveCdnMaxBuckets));
    }
  }
}

class _RankedLiveUrl {
  final int index;
  final String host;
  final bool cooling;
  final int cooldownUntilMs;
  final bool probeFailed;
  final bool preferred;
  final int? latencyMs;

  const _RankedLiveUrl({
    required this.index,
    required this.host,
    required this.cooling,
    required this.cooldownUntilMs,
    required this.probeFailed,
    required this.preferred,
    required this.latencyMs,
  });
}

String _normalizePreferredHost(String? host) =>
    host?.trim().toLowerCase() ?? '';

int _asInt(dynamic value) => switch (value) {
  int number => number,
  num number => number.toInt(),
  String text => int.tryParse(text) ?? 0,
  _ => 0,
};
