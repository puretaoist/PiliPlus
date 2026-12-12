import 'dart:collection';
import 'dart:math' as math;
import 'dart:typed_data';

import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_timeline.dart';
import 'package:material_ui/material_ui.dart';

final LinkedHashMap<String, TextPainter> _textCache = LinkedHashMap();
final LinkedHashMap<BasElement, _PathData> _pathCache = LinkedHashMap();
final HashSet<BasElement> _badPaths = HashSet();

TextPainter _painterFor(
  String text,
  double fontSize,
  int color,
  double alpha, {
  required bool bold,
  required String family,
  double strokeWidth = 0,
  bool shadow = true,
}) {
  // 量化透明度，避免每帧 alpha 微调都重新排版。
  final alphaByte = ((alpha.clamp(0.0, 1.0) * 31).round() * 255 / 31).round();
  final key =
      '${strokeWidth > 0 ? 's${strokeWidth.toStringAsFixed(1)}|' : ''}'
      '$text|${fontSize.toStringAsFixed(2)}|$color|$alphaByte|$bold|$family|'
      '$shadow';
  final cached = _textCache.remove(key);
  if (cached != null) {
    _textCache[key] = cached;
    return cached;
  }
  final argb = (alphaByte << 24) | (color & 0xFFFFFF);
  final style = TextStyle(
    color: strokeWidth > 0 ? null : Color(argb),
    fontSize: fontSize,
    fontWeight: bold ? FontWeight.bold : FontWeight.normal,
    fontFamily: family,
    height: 1.15,
    shadows: shadow
        ? const [
            Shadow(
              color: Color(0x99000000),
              offset: Offset(1, 1),
              blurRadius: 2,
            ),
          ]
        : null,
    foreground: strokeWidth > 0
        ? (Paint()
            ..style = PaintingStyle.stroke
            ..strokeWidth = strokeWidth
            ..color = Color(argb))
        : null,
  );
  final painter = TextPainter(
    text: TextSpan(text: text, style: style),
    textDirection: TextDirection.ltr,
  )..layout();
  _textCache[key] = painter;
  if (_textCache.length > 512) {
    _textCache.remove(_textCache.keys.first);
  }
  return painter;
}

class _PathData {
  const _PathData(this.path, this.bounds, this.viewBox);

  final Path path;
  final Rect bounds;
  final List<double>? viewBox;
}

_PathData? _pathData(BasElement element) {
  final cached = _pathCache.remove(element);
  if (cached != null) {
    _pathCache[element] = cached;
    return cached;
  }
  if (_badPaths.contains(element)) return null;
  final source = basText(element.attributes, 'd');
  if (source.isEmpty) {
    _badPaths.add(element);
    return null;
  }
  Path? path;
  try {
    path = _SvgPathParser(source).parse();
  } catch (_) {
    path = null;
  }
  final viewBox = _parseViewBox(
    basText(element.attributes, 'viewBox'),
  );
  if (path == null) {
    _badPaths.add(element);
    return null;
  }
  final data = _PathData(path, path.getBounds(), viewBox);
  _pathCache[element] = data;
  if (_pathCache.length > 512) {
    _pathCache.remove(_pathCache.keys.first);
  }
  return data;
}

List<double>? _parseViewBox(String source) {
  final values = source
      .trim()
      .split(RegExp(r'[\s,]+'))
      .where((e) => e.isNotEmpty)
      .map(double.tryParse)
      .toList();
  if (values.length != 4 ||
      values.any((e) => e == null || !e.isFinite) ||
      values[2]! <= 0 ||
      values[3]! <= 0) {
    return null;
  }
  return values.cast<double>();
}

double _dimension(BasValue? value, double container, double fallback) {
  if (value is! BasNumber) return math.max(0.0, fallback);
  return math.max(
    0.0,
    value.unit == BasUnit.percent ? container * value.value / 100 : value.value,
  );
}

class BasPainter extends CustomPainter {
  BasPainter({
    required this.timeline,
    required this.timeMs,
    required this.stageSize,
    this.fontScale = 1,
  });

  final BasTimeline timeline;
  final int timeMs;
  final Size stageSize;
  final double fontScale;

  late List<Matrix4?> _worlds;
  late List<Matrix4?> _screens;
  late List<double> _alphas;
  late List<bool> _alphaReady;

  @override
  void paint(Canvas canvas, Size size) {
    timeline.update(
      timeMs,
      stageSize.width,
      stageSize.height,
      _measure,
    );
    final states = timeline.states;
    _worlds = List<Matrix4?>.filled(states.length, null);
    _screens = List<Matrix4?>.filled(states.length, null);
    _alphas = List<double>.filled(states.length, 0);
    _alphaReady = List<bool>.filled(states.length, false);
    for (var i = 0; i < states.length; i++) {
      _inheritAlpha(i);
    }

    final order = _drawOrder();
    for (final index in order) {
      final state = states[index];
      if (!state.visible) continue;
      final alpha = _alphas[index];
      if (alpha <= 0.002) continue;
      final world = _worlds[index] ??= _worldOf(index);
      final screen = _screens[index] ??= Matrix4.fromFloat64List(
        _screenMatrix(world, size),
      );
      _paintState(
        canvas,
        index,
        screen,
        alpha,
      );
    }
  }

  /// 返回当前帧指定位置命中的 BAS button target。
  BasTarget? targetAt(Offset point) {
    if (_screens.isEmpty) return null;
    for (final index in _drawOrder().reversed) {
      final state = timeline.states[index];
      final target = state.element.target;
      if (target == null || state.element.type != BasElementType.button) {
        continue;
      }
      if (!state.visible || _alphas[index] <= 0.002) continue;
      final screen = _screens[index];
      if (screen == null) continue;
      final inverse = Matrix4.copy(screen);
      if (inverse.invert() == 0) continue;
      final m = inverse.storage;
      final w = m[3] * point.dx + m[7] * point.dy + m[15];
      if (w.abs() < 1e-6) continue;
      final x = (m[0] * point.dx + m[4] * point.dy + m[12]) / w;
      final y = (m[1] * point.dx + m[5] * point.dy + m[13]) / w;
      if (x >= 0 && y >= 0 && x <= state.width && y <= state.height) {
        return target;
      }
    }
    return null;
  }

  void _measure(
    BasElementState state,
    double containerWidth,
    double containerHeight,
  ) {
    final element = state.element;
    switch (element.type) {
      case BasElementType.text:
      case BasElementType.button:
        final size = math.max(
          0.01,
          math.min(1600.0, state.fontSize * fontScale),
        );
        final painter = _painterFor(
          state.content,
          size,
          // 颜色/透明度不影响排版，用常量键避免动画时反复 layout。
          0xFFFFFF,
          1,
          bold:
              basNumber(element.attributes, 'bold') != 0 &&
              element.type == BasElementType.text,
          family: basText(element.attributes, 'fontFamily', 'sans-serif'),
          shadow: false,
        );
        state.width = painter.width;
        state.height = painter.height;
        if (element.type == BasElementType.button) {
          state.width += 40;
          state.height += 20;
        } else if (element.attributes['width'] is BasNumber &&
            element.attributes['height'] is BasNumber) {
          state.width = _dimension(
            element.attributes['width'],
            containerWidth,
            state.width,
          );
          state.height = _dimension(
            element.attributes['height'],
            containerHeight,
            state.height,
          );
        }
      case BasElementType.path:
        final data = _pathData(element);
        if (data == null) {
          state.width = 0;
          state.height = 0;
          return;
        }
        final viewBox = data.viewBox;
        if (viewBox == null) {
          // 没有 viewBox 时 BAS 不缩放、不裁剪作者坐标。
          state.width = math.max(
            0.0,
            math.max(data.bounds.right, data.bounds.width),
          );
          state.height = math.max(
            0.0,
            math.max(data.bounds.bottom, data.bounds.height),
          );
        } else {
          final hasWidth = element.attributes['width'] is BasNumber;
          final hasHeight = element.attributes['height'] is BasNumber;
          state.width = _dimension(
            element.attributes['width'],
            containerWidth,
            viewBox[2],
          );
          state.height = _dimension(
            element.attributes['height'],
            containerHeight,
            viewBox[3],
          );
          if (hasWidth && !hasHeight) {
            state.height = state.width * viewBox[3] / viewBox[2];
          } else if (hasHeight && !hasWidth) {
            state.width = state.height * viewBox[2] / viewBox[3];
          }
        }
    }
  }

  double _inheritAlpha(int index) {
    if (_alphaReady[index]) return _alphas[index];
    _alphaReady[index] = true;
    final state = timeline.states[index];
    if (!state.visible) {
      _alphas[index] = 0;
      return 0;
    }
    final parent = state.parentIndex;
    final value = state.alpha * (parent >= 0 ? _inheritAlpha(parent) : 1.0);
    _alphas[index] = value;
    return value;
  }

  Matrix4 _worldOf(int index) {
    final state = timeline.states[index];
    final local = Matrix4.identity()
      ..translateByDouble(state.x, state.y, 0, 1)
      ..rotateX(state.rotateX * math.pi / 180)
      ..rotateY(state.rotateY * math.pi / 180)
      ..rotateZ(state.rotateZ * math.pi / 180)
      ..scaleByDouble(state.scale, state.scale, state.scale, 1)
      ..translateByDouble(
        -state.width * _anchor(state.element, 'anchorX'),
        -state.height * _anchor(state.element, 'anchorY'),
        0,
        1,
      );
    final parent = state.parentIndex;
    return parent >= 0
        ? (_worlds[parent] ??= _worldOf(parent)).multiplied(local)
        : local;
  }

  double _anchor(BasElement element, String name) {
    final value = basNumber(element.attributes, name);
    if (value <= 0) return 0;
    if (value <= 1) return value;
    return (value / 100).clamp(0, 1);
  }

  List<int> _drawOrder() {
    final states = timeline.states;
    final sorted = List<int>.generate(states.length, (i) => i)
      ..sort((a, b) {
        final z = basNumber(
          states[a].element.attributes,
          'zIndex',
        ).compareTo(basNumber(states[b].element.attributes, 'zIndex'));
        return z != 0 ? z : a.compareTo(b);
      });
    final children = <String?, List<int>>{};
    for (final index in sorted) {
      children
          .putIfAbsent(states[index].element.parentName, () => <int>[])
          .add(index);
    }
    final result = <int>[];
    final visited = List<bool>.filled(states.length, false);
    void append(String? parent) {
      final list = children[parent];
      if (list == null) return;
      for (final index in list) {
        if (visited[index]) continue;
        visited[index] = true;
        result.add(index);
        append(states[index].element.name);
      }
    }

    append(null);
    return result;
  }

  Float64List _screenMatrix(Matrix4 world, Size size) {
    final centerX = size.width / 2;
    final centerY = size.height / 2;
    final distance = math.max(
      1.0,
      size.width / (2 * math.tan(27.5 * math.pi / 180)),
    );
    final m = world.storage;
    final p0 = m[0] - centerX * m[2] / distance;
    final p1 = m[4] - centerX * m[6] / distance;
    final p2 = m[12] - centerX * m[14] / distance;
    final p3 = m[1] - centerY * m[2] / distance;
    final p4 = m[5] - centerY * m[6] / distance;
    final p5 = m[13] - centerY * m[14] / distance;
    final p6 = -m[2] / distance;
    final p7 = -m[6] / distance;
    final p8 = 1 - m[14] / distance;
    return Float64List.fromList([
      p0, p3, 0, p6, //
      p1, p4, 0, p7, //
      0, 0, 1, 0, //
      p2, p5, 0, p8,
    ]);
  }

  void _paintState(
    Canvas canvas,
    int index,
    Matrix4 screen,
    double alpha,
  ) {
    final state = timeline.states[index];
    final element = state.element;
    canvas.save();
    canvas.transform(screen.storage);
    switch (element.type) {
      case BasElementType.text:
        final fontSize = math.max(
          0.01,
          math.min(1600.0, state.fontSize * fontScale),
        );
        final bold = basNumber(element.attributes, 'bold') != 0;
        final family = basText(
          element.attributes,
          'fontFamily',
          'sans-serif',
        );
        final stroke = basNumber(element.attributes, 'strokeWidth');
        final shadow = basNumber(element.attributes, 'textShadow', 1) != 0;
        if (stroke > 0) {
          _painterFor(
            state.content,
            fontSize,
            basNumber(
              element.attributes,
              'strokeColor',
              0xFFFFFF,
            ).round(),
            alpha,
            bold: bold,
            family: family,
            strokeWidth: stroke,
            shadow: shadow,
          ).paint(canvas, Offset.zero);
        }
        _painterFor(
          state.content,
          fontSize,
          state.color,
          alpha,
          bold: bold,
          family: family,
          shadow: shadow,
        ).paint(canvas, Offset.zero);
      case BasElementType.button:
        final fill =
            basNumber(
              element.attributes,
              'fillColor',
              0xFFFFFF,
            ).round() &
            0xFFFFFF;
        final fillAlpha = basNumber(element.attributes, 'fillAlpha', 1);
        final textColor =
            basNumber(
              element.attributes,
              'textColor',
              0,
            ).round() &
            0xFFFFFF;
        final textAlpha = basNumber(element.attributes, 'textAlpha', 1);
        canvas.drawRRect(
          RRect.fromRectAndRadius(
            Rect.fromLTWH(0, 0, state.width, state.height),
            const Radius.circular(3),
          ),
          Paint()
            ..color = _color(
              fill,
              fillAlpha.clamp(0.0, 1.0) * alpha,
            ),
        );
        final fontSize = math.max(
          0.01,
          math.min(1600.0, state.fontSize * fontScale),
        );
        final painter = _painterFor(
          state.content,
          fontSize,
          textColor,
          textAlpha.clamp(0.0, 1.0) * alpha,
          bold: false,
          family: 'sans-serif',
          shadow: false,
        );
        painter.paint(canvas, const Offset(20, 10));
      case BasElementType.path:
        final data = _pathData(element);
        if (data == null) break;
        final viewBox = data.viewBox;
        if (viewBox != null) {
          canvas.clipRect(Rect.fromLTWH(0, 0, state.width, state.height));
          final scale = math.min(
            state.width / viewBox[2],
            state.height / viewBox[3],
          );
          canvas
            ..translate(
              (state.width - viewBox[2] * scale) / 2 - viewBox[0] * scale,
              (state.height - viewBox[3] * scale) / 2 - viewBox[1] * scale,
            )
            ..scale(scale);
        }
        final fill =
            basNumber(
              element.attributes,
              'fillColor',
              0xFFFFFF,
            ).round() &
            0xFFFFFF;
        final fillAlpha = basNumber(element.attributes, 'fillAlpha', 1);
        canvas.drawPath(
          data.path,
          Paint()
            ..style = PaintingStyle.fill
            ..color = _color(fill, fillAlpha.clamp(0.0, 1.0) * alpha),
        );
        final borderWidth = basNumber(element.attributes, 'borderWidth');
        if (borderWidth > 0) {
          final borderColor =
              basNumber(
                element.attributes,
                'borderColor',
                0,
              ).round() &
              0xFFFFFF;
          final borderAlpha = basNumber(
            element.attributes,
            'borderAlpha',
            1,
          );
          canvas.drawPath(
            data.path,
            Paint()
              ..style = PaintingStyle.stroke
              ..strokeWidth = borderWidth
              ..color = _color(
                borderColor,
                borderAlpha.clamp(0.0, 1.0) * alpha,
              ),
          );
        }
    }
    canvas.restore();
  }

  static Color _color(int rgb, double alpha) {
    final byte = (alpha.clamp(0.0, 1.0) * 255).round();
    return Color((byte << 24) | (rgb & 0xFFFFFF));
  }

  @override
  bool shouldRepaint(BasPainter oldDelegate) =>
      oldDelegate.timeMs != timeMs ||
      oldDelegate.timeline != timeline ||
      oldDelegate.stageSize != stageSize ||
      oldDelegate.fontScale != fontScale;
}

/// SVG path 解析：支持 M/L/H/V/C/S/Q/T/A/Z（绝对与相对）。
class _SvgPathParser {
  _SvgPathParser(this.source);

  final String source;
  int _offset = 0;
  late final Path path = Path();
  double _x = 0;
  double _y = 0;
  double _startX = 0;
  double _startY = 0;
  double _lastCubicX = 0;
  double _lastCubicY = 0;
  double _lastQuadX = 0;
  double _lastQuadY = 0;
  String _lastCommand = '';

  static final RegExp _numberPattern = RegExp(
    r'[-+]?(?:\d+\.?\d*|\.\d+)(?:[eE][-+]?\d+)?',
  );

  Path parse() {
    while (true) {
      _skipSeparators();
      if (_offset >= source.length) break;
      final command = source[_offset];
      if (!_isCommand(command)) {
        throw const FormatException('Expected SVG path command');
      }
      _offset++;
      final relative = command == command.toLowerCase();
      switch (command.toUpperCase()) {
        case 'M':
          var x = _number();
          var y = _number();
          if (relative) {
            x += _x;
            y += _y;
          }
          _x = x;
          _y = y;
          _startX = x;
          _startY = y;
          path.moveTo(x, y);
          if (_hasNumber()) _linePairs(relative);
          _lastCommand = command;
        case 'L':
          _linePairs(relative);
          _lastCommand = command;
        case 'H':
          _horizontal(relative);
          _lastCommand = command;
        case 'V':
          _vertical(relative);
          _lastCommand = command;
        case 'C':
          _cubic(relative);
        case 'S':
          _smoothCubic(relative);
        case 'Q':
          _quad(relative);
        case 'T':
          _smoothQuad(relative);
        case 'A':
          _arc(relative);
          _lastCommand = command;
        case 'Z':
          path.close();
          _x = _startX;
          _y = _startY;
          _lastCommand = command;
        default:
          throw FormatException('Unsupported SVG command $command');
      }
    }
    return path;
  }

  bool _hasNumber() {
    _skipSeparators();
    if (_offset >= source.length) return false;
    final code = source.codeUnitAt(_offset);
    return code == 0x2B ||
        code == 0x2D ||
        code == 0x2E ||
        (code >= 0x30 && code <= 0x39);
  }

  void _linePairs(bool relative) {
    do {
      var x = _number();
      var y = _number();
      if (relative) {
        x += _x;
        y += _y;
      }
      _x = x;
      _y = y;
      path.lineTo(x, y);
    } while (_hasNumber());
  }

  void _horizontal(bool relative) {
    do {
      var x = _number();
      if (relative) x += _x;
      _x = x;
      path.lineTo(x, _y);
    } while (_hasNumber());
  }

  void _vertical(bool relative) {
    do {
      var y = _number();
      if (relative) y += _y;
      _y = y;
      path.lineTo(_x, y);
    } while (_hasNumber());
  }

  void _cubic(bool relative) {
    do {
      var x1 = _number();
      var y1 = _number();
      var x2 = _number();
      var y2 = _number();
      var x = _number();
      var y = _number();
      if (relative) {
        x1 += _x;
        y1 += _y;
        x2 += _x;
        y2 += _y;
        x += _x;
        y += _y;
      }
      path.cubicTo(x1, y1, x2, y2, x, y);
      _lastCubicX = x2;
      _lastCubicY = y2;
      _x = x;
      _y = y;
      _lastCommand = relative ? 'c' : 'C';
    } while (_hasNumber());
  }

  void _smoothCubic(bool relative) {
    do {
      final reflect =
          _lastCommand.toUpperCase() == 'C' ||
          _lastCommand.toUpperCase() == 'S';
      final x1 = reflect ? _x * 2 - _lastCubicX : _x;
      final y1 = reflect ? _y * 2 - _lastCubicY : _y;
      var x2 = _number();
      var y2 = _number();
      var x = _number();
      var y = _number();
      if (relative) {
        x2 += _x;
        y2 += _y;
        x += _x;
        y += _y;
      }
      path.cubicTo(x1, y1, x2, y2, x, y);
      _lastCubicX = x2;
      _lastCubicY = y2;
      _x = x;
      _y = y;
      _lastCommand = relative ? 's' : 'S';
    } while (_hasNumber());
  }

  void _quad(bool relative) {
    do {
      var x1 = _number();
      var y1 = _number();
      var x = _number();
      var y = _number();
      if (relative) {
        x1 += _x;
        y1 += _y;
        x += _x;
        y += _y;
      }
      path.quadraticBezierTo(x1, y1, x, y);
      _lastQuadX = x1;
      _lastQuadY = y1;
      _x = x;
      _y = y;
      _lastCommand = relative ? 'q' : 'Q';
    } while (_hasNumber());
  }

  void _smoothQuad(bool relative) {
    do {
      final reflect =
          _lastCommand.toUpperCase() == 'Q' ||
          _lastCommand.toUpperCase() == 'T';
      final x1 = reflect ? _x * 2 - _lastQuadX : _x;
      final y1 = reflect ? _y * 2 - _lastQuadY : _y;
      var x = _number();
      var y = _number();
      if (relative) {
        x += _x;
        y += _y;
      }
      path.quadraticBezierTo(x1, y1, x, y);
      _lastQuadX = x1;
      _lastQuadY = y1;
      _x = x;
      _y = y;
      _lastCommand = relative ? 't' : 'T';
    } while (_hasNumber());
  }

  void _arc(bool relative) {
    do {
      final rx = _number();
      final ry = _number();
      final rotation = _number();
      final largeArc = _flag();
      final sweep = _flag();
      var x = _number();
      var y = _number();
      if (relative) {
        x += _x;
        y += _y;
      }
      _arcTo(rx, ry, rotation, largeArc, sweep, x, y);
      _lastCommand = relative ? 'a' : 'A';
    } while (_hasNumber());
  }

  void _arcTo(
    double rx,
    double ry,
    double rotation,
    bool largeArc,
    bool sweep,
    double x,
    double y,
  ) {
    if (_x == x && _y == y) return;
    rx = rx.abs();
    ry = ry.abs();
    if (rx == 0 || ry == 0) {
      path.lineTo(x, y);
      _x = x;
      _y = y;
      return;
    }
    final phi = rotation * math.pi / 180;
    final cosPhi = math.cos(phi);
    final sinPhi = math.sin(phi);
    final dx = (_x - x) / 2;
    final dy = (_y - y) / 2;
    final x1p = cosPhi * dx + sinPhi * dy;
    final y1p = -sinPhi * dx + cosPhi * dy;
    var rx2 = rx * rx;
    var ry2 = ry * ry;
    final lambda = x1p * x1p / rx2 + y1p * y1p / ry2;
    if (lambda > 1) {
      final scale = math.sqrt(lambda);
      rx *= scale;
      ry *= scale;
      rx2 = rx * rx;
      ry2 = ry * ry;
    }
    final numerator = rx2 * ry2 - rx2 * y1p * y1p - ry2 * x1p * x1p;
    final denominator = rx2 * y1p * y1p + ry2 * x1p * x1p;
    final factor =
        (largeArc != sweep ? 1.0 : -1.0) *
        math.sqrt(math.max(0.0, numerator / denominator));
    final cxp = factor * rx * y1p / ry;
    final cyp = -factor * ry * x1p / rx;
    final cx = cosPhi * cxp - sinPhi * cyp + (_x + x) / 2;
    final cy = sinPhi * cxp + cosPhi * cyp + (_y + y) / 2;
    final theta1 = math.atan2((y1p - cyp) / ry, (x1p - cxp) / rx);
    var delta =
        math.atan2(
          (-y1p - cyp) / ry,
          (-x1p - cxp) / rx,
        ) -
        theta1;
    if (!sweep && delta > 0) delta -= 2 * math.pi;
    if (sweep && delta < 0) delta += 2 * math.pi;
    final oval = Rect.fromCenter(
      center: Offset.zero,
      width: 2 * rx,
      height: 2 * ry,
    );
    final arcPath = Path()..addArc(oval, theta1, delta);
    final transform = Matrix4.identity()
      ..translateByDouble(cx, cy, 0, 1)
      ..rotateZ(phi);
    path.addPath(arcPath.transform(transform.storage), Offset.zero);
    _x = x;
    _y = y;
  }

  double _number() {
    _skipSeparators();
    final match = _numberPattern.matchAsPrefix(source, _offset);
    if (match == null) {
      throw const FormatException('Expected SVG number');
    }
    _offset = match.end;
    final value = double.tryParse(match.group(0)!);
    if (value == null || !value.isFinite) {
      throw const FormatException('Invalid SVG number');
    }
    return value;
  }

  bool _flag() {
    _skipSeparators();
    if (_offset >= source.length) {
      throw const FormatException('Expected SVG arc flag');
    }
    final code = source.codeUnitAt(_offset);
    if (code == 0x30) {
      _offset++;
      return false;
    }
    if (code == 0x31) {
      _offset++;
      return true;
    }
    throw const FormatException('Invalid SVG arc flag');
  }

  void _skipSeparators() {
    while (_offset < source.length) {
      final code = source.codeUnitAt(_offset);
      if (code == 0x20 ||
          code == 0x09 ||
          code == 0x0A ||
          code == 0x0D ||
          code == 0x2C) {
        _offset++;
      } else {
        break;
      }
    }
  }

  static bool _isCommand(String value) =>
      value == 'M' ||
      value == 'm' ||
      value == 'L' ||
      value == 'l' ||
      value == 'H' ||
      value == 'h' ||
      value == 'V' ||
      value == 'v' ||
      value == 'C' ||
      value == 'c' ||
      value == 'S' ||
      value == 's' ||
      value == 'Q' ||
      value == 'q' ||
      value == 'T' ||
      value == 't' ||
      value == 'A' ||
      value == 'a' ||
      value == 'Z' ||
      value == 'z';
}
