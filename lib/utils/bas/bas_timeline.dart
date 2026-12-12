import 'package:PiliPlus/utils/bas/bas_easing.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_parser.dart';

class BasElementState {
  BasElementState(this.element);

  final BasElement element;
  bool visible = false;
  double x = 0;
  double y = 0;
  double width = 0;
  double height = 0;
  double scale = 1;
  double alpha = 1;
  int color = 0xFFFFFF;
  double rotateX = 0;
  double rotateY = 0;
  double rotateZ = 0;
  double fontSize = 25;
  String content = '';
  int parentIndex = -1;
  int zIndex = 0;
}

typedef BasMeasurer = void Function(
  BasElementState state,
  double containerWidth,
  double containerHeight,
);

/// 通道只编译一次；每帧更新不分配 scene。
class BasTimeline {
  BasTimeline(this.program)
    : states = program.elements.map(BasElementState.new).toList() {
    final names = <String, int>{
      for (var i = 0; i < program.elements.length; i++)
        program.elements[i].name: i,
    };
    _nodes = [
      for (final state in states)
        _Node(
          state,
          program.transitions
              .where((e) => e.elementName == state.element.name)
              .toList(),
        ),
    ];
    for (var i = 0; i < states.length; i++) {
      final state = states[i];
      final parent = state.element.parentName == null
          ? -1
          : (names[state.element.parentName] ?? -1);
      state.parentIndex =
          parent >= 0 && states[parent].element.type == BasElementType.text
          ? parent
          : -1;
      state.zIndex = basNumber(state.element.attributes, 'zIndex').round();
    }

    final order = <int>[];
    final visited = List<bool>.filled(states.length, false);
    final visiting = List<bool>.filled(states.length, false);
    void visit(int index) {
      if (visited[index]) return;
      if (visiting[index]) {
        throw const FormatException('Cyclic BAS parent');
      }
      visiting[index] = true;
      final parent = states[index].parentIndex;
      if (parent >= 0) visit(parent);
      visiting[index] = false;
      visited[index] = true;
      order.add(index);
    }

    for (var i = 0; i < states.length; i++) {
      visit(i);
    }
    layoutOrder = order;
  }

  final BasProgram program;
  final List<BasElementState> states;
  late final List<_Node> _nodes;
  late final List<int> layoutOrder;

  void update(
    int timeMs,
    double stageWidth,
    double stageHeight,
    BasMeasurer measurer,
  ) {
    for (final index in layoutOrder) {
      final node = _nodes[index];
      final state = states[index];
      final parentIndex = state.parentIndex;
      final parent = parentIndex >= 0 ? states[parentIndex] : null;
      final missingParent = state.element.parentName != null && parent == null;
      state.visible =
          timeMs >= 0 &&
          timeMs < state.element.durationMs &&
          !missingParent &&
          (parent == null || parent.visible);
      if (!state.visible) continue;
      final width = parent?.width ?? stageWidth;
      final height = parent?.height ?? stageHeight;
      state.x = node.x.evaluate(timeMs, width);
      state.y = node.y.evaluate(timeMs, height);
      state.scale = node.scale.evaluate(timeMs, 100);
      state.alpha = node.alpha.evaluate(timeMs, 100);
      state.color = node.color.evaluate(timeMs, 100).round() & 0xFFFFFF;
      state.rotateX = node.rotateX.evaluate(timeMs, 100);
      state.rotateY = node.rotateY.evaluate(timeMs, 100);
      state.rotateZ = node.rotateZ.evaluate(timeMs, 100);
      state.fontSize = node.fontSize.evaluate(timeMs, stageWidth);
      state.content = node.content.evaluate(timeMs);
      measurer(state, width, height);
    }
  }
}

class _Node {
  _Node(BasElementState state, List<BasTransition> transitions)
    : x = _numeric(state, transitions, 'x', 0),
      y = _numeric(state, transitions, 'y', 0),
      scale = _numeric(state, transitions, 'scale', 1),
      alpha = _numeric(
        state,
        transitions,
        'alpha',
        1,
        textOnly: state.element.type != BasElementType.path,
      ),
      color = _numeric(
        state,
        transitions,
        'color',
        16777215,
        rgb: true,
        textOnly: state.element.type == BasElementType.text,
      ),
      rotateX = _numeric(
        state,
        transitions,
        'rotateX',
        0,
        textOnly: state.element.type == BasElementType.text,
      ),
      rotateY = _numeric(
        state,
        transitions,
        'rotateY',
        0,
        textOnly: state.element.type == BasElementType.text,
      ),
      rotateZ = _numeric(
        state,
        transitions,
        'rotateZ',
        0,
        textOnly: state.element.type == BasElementType.text,
      ),
      fontSize = _numeric(
        state,
        transitions,
        'fontSize',
        25,
        instant: true,
      ),
      content = _TextTrack(
        state.element.attributes,
        state.element.type == BasElementType.button ? 'text' : 'content',
        transitions,
      );

  final _NumericTrack x;
  final _NumericTrack y;
  final _NumericTrack scale;
  final _NumericTrack alpha;
  final _NumericTrack color;
  final _NumericTrack rotateX;
  final _NumericTrack rotateY;
  final _NumericTrack rotateZ;
  final _NumericTrack fontSize;
  final _TextTrack content;

  static _NumericTrack _numeric(
    BasElementState state,
    List<BasTransition> transitions,
    String key,
    double fallback, {
    bool instant = false,
    bool rgb = false,
    bool textOnly = false,
  }) {
    final mutable = BasScriptParser.mutableProperties(state.element.type);
    final events = <_Event>[];
    for (final transition in transitions) {
      final raw = transition.properties[key];
      if (raw == null || !mutable.contains(key)) continue;
      final array = raw is BasArray ? raw : null;
      final value = array == null
          ? raw
          : (array.values.isEmpty ? null : array.values.first);
      if (value == null) continue;
      final easingName =
          array != null && array.values.length > 1 && array.values[1] is BasText
          ? (array.values[1] as BasText).value
          : transition.easing;
      events.add(
        _Event(
          key,
          value,
          transition.startTimeMs,
          transition.durationMs,
          transition.order,
          BasEasings.parse(easingName),
        ),
      );
    }

    final surviving =
        events.where((earlier) {
          return !events.any(
            (later) =>
                later.order > earlier.order &&
                _sameChannel(earlier.key, later.key) &&
                _overlaps(earlier, later),
          );
        }).toList()..sort((a, b) {
          final start = a.start.compareTo(b.start);
          return start != 0 ? start : a.order.compareTo(b.order);
        });

    final initialRaw = state.element.attributes[key];
    final initial =
        (!textOnly || state.element.type == BasElementType.text) &&
            initialRaw is BasNumber
        ? initialRaw
        : BasNumber(fallback);
    return _NumericTrack(
      initial,
      surviving,
      instant: instant,
      rgb: rgb,
    );
  }

  static const transforms = {
    'x',
    'y',
    'scale',
    'rotateX',
    'rotateY',
    'rotateZ',
  };

  static bool _sameChannel(String a, String b) =>
      a == b || (transforms.contains(a) && transforms.contains(b));

  static bool _overlaps(_Event a, _Event b) {
    final aEnd = a.start + a.duration;
    final bEnd = b.start + b.duration;
    if (a.duration == 0 && b.duration == 0) return a.start == b.start;
    if (a.duration == 0) return a.start >= b.start && a.start < bEnd;
    if (b.duration == 0) return b.start >= a.start && b.start < aEnd;
    return a.start < bEnd && b.start < aEnd;
  }
}

class _Event {
  const _Event(
    this.key,
    this.value,
    this.start,
    this.duration,
    this.order,
    this.easing,
  );

  final String key;
  final BasValue value;
  final int start;
  final int duration;
  final int order;
  final BasEasing easing;
}

class _Coefficients {
  const _Coefficients(this.pixels, this.fraction);

  final double pixels;
  final double fraction;

  double resolved(double size) => pixels + fraction * size;

  _Coefficients blend(_Coefficients other, double progress) => _Coefficients(
    pixels + (other.pixels - pixels) * progress,
    fraction + (other.fraction - fraction) * progress,
  );
}

class _Segment {
  const _Segment(
    this.start,
    this.duration,
    this.from,
    this.to,
    this.easing,
  );

  final int start;
  final int duration;
  final _Coefficients from;
  final _Coefficients to;
  final BasEasing easing;

  double progress(int time) {
    if (duration == 0 || time >= start + duration) return 1;
    final raw = (time - start) / duration;
    return easing(raw.clamp(0, 1));
  }
}

class _NumericTrack {
  _NumericTrack(
    BasNumber initial,
    List<_Event> events, {
    required bool instant,
    required bool rgb,
  }) : _initial = _coefficients(initial),
       _rgb = rgb {
    final compiled = <_Segment>[];
    for (final event in events) {
      final target = event.value;
      if (target is! BasNumber) continue;
      final previous = compiled.isEmpty ? null : compiled.last;
      final _Coefficients from;
      if (previous == null) {
        from = _initial;
      } else {
        final p = previous.progress(event.start);
        from = rgb
            ? _Coefficients(
                _blendColor(previous.from.pixels, previous.to.pixels, p),
                0,
              )
            : previous.from.blend(previous.to, p);
      }
      compiled.add(
        _Segment(
          event.start,
          instant ? 0 : event.duration,
          from,
          _coefficients(target),
          event.easing,
        ),
      );
    }
    _segments = compiled;
  }

  final _Coefficients _initial;
  final bool _rgb;
  late final List<_Segment> _segments;

  double evaluate(int time, double size) {
    var low = 0;
    var high = _segments.length - 1;
    var selected = -1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (_segments[middle].start <= time) {
        selected = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    if (selected < 0) return _initial.resolved(size);
    final segment = _segments[selected];
    final progress = segment.progress(time);
    if (_rgb) {
      return _blendColor(segment.from.pixels, segment.to.pixels, progress);
    }
    final from = segment.from.resolved(size);
    return from + (segment.to.resolved(size) - from) * progress;
  }

  static _Coefficients _coefficients(BasNumber value) =>
      value.unit == BasUnit.percent
      ? _Coefficients(0, value.value / 100)
      : _Coefficients(value.value, 0);

  static double _blendColor(double from, double to, double progress) {
    final a = from.round();
    final b = to.round();
    var color = 0;
    for (var shift = 16; shift >= 0; shift -= 8) {
      final start = (a >> shift) & 255;
      final end = (b >> shift) & 255;
      final value = (start + (end - start) * progress)
          .round()
          .clamp(0, 255)
          .toInt();
      color |= value << shift;
    }
    return color.toDouble();
  }
}

class _TextTrack {
  _TextTrack(
    Map<String, BasValue> attrs,
    String key,
    List<BasTransition> transitions,
  ) : _initial = basText(attrs, key) {
    _starts = <int>[];
    _values = <String>[];
    for (final transition in transitions) {
      final raw =
          transition.properties[key] ?? transition.properties['content'];
      if (raw == null) continue;
      final value = raw is BasArray
          ? (raw.values.isEmpty ? null : raw.values.first)
          : raw;
      _starts.add(transition.startTimeMs);
      _values.add(
        switch (value) {
          BasText(:final value) => value,
          BasReference(:final name) => name,
          _ => _initial,
        },
      );
    }
  }

  final String _initial;
  late final List<int> _starts;
  late final List<String> _values;

  String evaluate(int time) {
    var low = 0;
    var high = _starts.length - 1;
    var selected = -1;
    while (low <= high) {
      final middle = (low + high) >> 1;
      if (_starts[middle] <= time) {
        selected = middle;
        low = middle + 1;
      } else {
        high = middle - 1;
      }
    }
    return selected < 0 ? _initial : _values[selected];
  }
}
