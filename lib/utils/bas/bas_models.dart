enum BasUnit { number, percent, time }

enum BasElementType { text, button, path }

sealed class BasValue {
  const BasValue();
}

class BasNumber extends BasValue {
  const BasNumber(this.value, [this.unit = BasUnit.number]);

  final double value;
  final BasUnit unit;
}

class BasText extends BasValue {
  const BasText(this.value);

  final String value;
}

class BasObject extends BasValue {
  const BasObject(this.type, this.attributes);

  final String type;
  final Map<String, BasValue> attributes;
}

class BasArray extends BasValue {
  const BasArray(this.values);

  final List<BasValue> values;
}

class BasReference extends BasValue {
  const BasReference(this.name);

  final String name;
}

class BasElement {
  const BasElement({
    required this.name,
    required this.type,
    required this.attributes,
    required this.durationMs,
    this.parentName,
    this.target,
  });

  final String name;
  final BasElementType type;
  final Map<String, BasValue> attributes;
  final int durationMs;
  final String? parentName;
  final BasTarget? target;
}

class BasTransition {
  const BasTransition({
    required this.elementName,
    required this.properties,
    required this.startTimeMs,
    required this.durationMs,
    required this.easing,
    required this.order,
    required this.group,
  });

  final String elementName;
  final Map<String, BasValue> properties;
  final int startTimeMs;
  final int durationMs;
  final String easing;
  final int order;
  final int group;
}

class BasProgram {
  const BasProgram({
    required this.elements,
    required this.transitions,
    required this.durationMs,
    required this.textContent,
  });

  final List<BasElement> elements;
  final List<BasTransition> transitions;
  final int durationMs;
  final String textContent;
}

sealed class BasTarget {
  const BasTarget();
}

class BasSeekTarget extends BasTarget {
  const BasSeekTarget(this.timeMs);

  final int timeMs;
}

class BasVideoTarget extends BasTarget {
  const BasVideoTarget({
    this.aid,
    this.bvid,
    required this.page,
    required this.timeMs,
  });

  final int? aid;
  final String? bvid;
  final int page;
  final int timeMs;
}

class BasBangumiTarget extends BasTarget {
  const BasBangumiTarget({
    this.seasonId,
    this.episodeId,
    required this.timeMs,
  });

  final int? seasonId;
  final int? episodeId;
  final int timeMs;
}

class BasParseException implements Exception {
  const BasParseException(this.message, this.line, this.column);

  final String message;
  final int line;
  final int column;

  @override
  String toString() => '$message at $line:$column';
}

class BasDanmaku {
  const BasDanmaku({
    required this.id,
    required this.startTimeMs,
    required this.source,
    required this.program,
    this.userHash = '',
    this.isSelf = false,
    this.color = 0xFFFFFF,
    this.fontScale = 1,
  });

  final int id;
  final int startTimeMs;
  final String source;
  final BasProgram program;
  final String userHash;
  final bool isSelf;
  final int color;
  final double fontScale;

  int get durationMs => program.durationMs;
  String get content => program.textContent;
}

double basNumber(
  Map<String, BasValue> attrs,
  String name, [
  double fallback = 0,
]) {
  final value = attrs[name];
  return value is BasNumber ? value.value : fallback;
}

String basText(
  Map<String, BasValue> attrs,
  String name, [
  String fallback = '',
]) {
  final value = attrs[name];
  return switch (value) {
    BasText(:final value) => value,
    BasReference(:final name) => name,
    _ => fallback,
  };
}
