abstract interface class RcmdIndexedItem {
  int? get rcmdIdx;
}

class RcmdFeedMergeResult<T> {
  final List<T> items;
  final int freshLength;

  const RcmdFeedMergeResult({
    required this.items,
    required this.freshLength,
  });
}

abstract final class RcmdAppFeedPolicy {
  static int? parseIdx(dynamic value) {
    return switch (value) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v),
      _ => null,
    };
  }

  static int cursor(Iterable<dynamic> items, {required bool newest}) {
    final source = newest ? items : items.toList().reversed;
    for (final item in source) {
      if (item is RcmdIndexedItem && item.rcmdIdx != null) {
        return item.rcmdIdx!;
      }
    }
    return 0;
  }

  static int? lastIdx(Iterable<dynamic> items) {
    for (final item in items.toList().reversed) {
      if (item is RcmdIndexedItem && item.rcmdIdx != null) {
        return item.rcmdIdx;
      }
    }
    return null;
  }

  static List<T> dedupeAgainstCurrent<T>({
    required Iterable<dynamic> current,
    required List<T> incoming,
    required String? Function(dynamic item) bvidOf,
  }) {
    final seen = <String>{};
    for (final item in current) {
      final key = _bvidKey(item, bvidOf);
      if (key != null) {
        seen.add(key);
      }
    }
    final result = <T>[];
    for (final item in incoming) {
      final key = _bvidKey(item, bvidOf);
      if (key == null || seen.add(key)) {
        result.add(item);
      }
    }
    return result;
  }

  static RcmdFeedMergeResult<T> mergeRefresh<T>({
    required Iterable<dynamic> existing,
    required List<T> incoming,
    required String? Function(dynamic item) bvidOf,
    required bool saveLastData,
    int oldLimitThreshold = 200,
    int oldLimit = 50,
  }) {
    final seen = <String>{};
    final fresh = <T>[];
    for (final item in incoming) {
      final key = _bvidKey(item, bvidOf);
      if (key == null || seen.add(key)) {
        fresh.add(item);
      }
    }
    final result = <T>[...fresh];
    if (!saveLastData) {
      return RcmdFeedMergeResult(items: result, freshLength: fresh.length);
    }

    final oldItems = <T>[];
    for (final item in existing) {
      if (item is T) {
        oldItems.add(item);
      }
    }
    final limit = fresh.isEmpty
        ? oldItems.length
        : (oldItems.length > oldLimitThreshold ? oldLimit : oldItems.length);
    var added = 0;
    for (final item in oldItems) {
      if (added >= limit) break;
      final key = _bvidKey(item, bvidOf);
      if (key == null || seen.add(key)) {
        result.add(item);
        added++;
      }
    }
    return RcmdFeedMergeResult(items: result, freshLength: fresh.length);
  }

  static String? _bvidKey(
    dynamic item,
    String? Function(dynamic item) bvidOf,
  ) {
    final bvid = bvidOf(item)?.trim();
    return bvid == null || bvid.isEmpty ? null : bvid;
  }
}
