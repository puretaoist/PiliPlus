class LiveDanmakuBatch<T> {
  final List<T> _pending = [];
  bool _flushScheduled = false;

  int get length => _pending.length;

  bool add(T item) {
    _pending.add(item);
    if (_flushScheduled) return false;
    _flushScheduled = true;
    return true;
  }

  List<T> take() {
    _flushScheduled = false;
    if (_pending.isEmpty) return const [];
    final result = List<T>.of(_pending);
    _pending.clear();
    return result;
  }

  List<T> clear() {
    _flushScheduled = false;
    if (_pending.isEmpty) return const [];
    final result = List<T>.of(_pending);
    _pending.clear();
    return result;
  }
}
