import 'dart:collection';
import 'dart:math' as math;

import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_timeline.dart';
import 'package:material_ui/material_ui.dart';

final LinkedHashMap<String, TextPainter> _textCache = LinkedHashMap();

TextPainter _painterFor(
  String text,
  double fontSize,
  int color,
  double alpha, {
  required bool bold,
  required String family,
}) {
  final alphaByte = (alpha.clamp(0, 1) * 255).round();
  final key =
      '$text|${fontSize.toStringAsFixed(2)}|$color|$alphaByte|$bold|$family';
  final cached = _textCache.remove(key);
  if (cached != null) {
    _textCache[key] = cached;
    return cached;
  }
  final argb = (alphaByte << 24) | (color & 0xFFFFFF);
  final painter = TextPainter(
    text: TextSpan(
      text: text,
      style: TextStyle(
        color: Color(argb),
        fontSize: fontSize,
        fontWeight: bold ? FontWeight.bold : FontWeight.normal,
        fontFamily: family,
        height: 1.15,
      ),
    ),
    textDirection: TextDirection.ltr,
  )..layout();
  _textCache[key] = painter;
  if (_textCache.length > 256) {
    _textCache.remove(_textCache.keys.first);
  }
  return painter;
}

void measureBasState(
  BasElementState state,
  double containerWidth,
  double containerHeight,
) {
  switch (state.element.type) {
    case BasElementType.text:
      final painter = _painterFor(
        state.content,
        math.max(1, state.fontSize),
        state.color,
        state.alpha,
        bold: basNumber(state.element.attributes, 'bold') != 0,
        family: basText(state.element.attributes, 'fontFamily', 'sans-serif'),
      );
      state.width = painter.width;
      state.height = painter.height;
    case BasElementType.button:
      final painter = _painterFor(
        state.content,
        math.max(1, state.fontSize),
        state.color,
        state.alpha,
        bold: false,
        family: 'sans-serif',
      );
      state.width = painter.width + 16;
      state.height = painter.height + 8;
    case BasElementType.path:
      state.width = basNumber(state.element.attributes, 'width');
      state.height = basNumber(state.element.attributes, 'height');
  }
}

class BasPainter extends CustomPainter {
  BasPainter({
    required this.timeline,
    required this.timeMs,
    required this.stageSize,
  });

  final BasTimeline timeline;
  final int timeMs;
  final Size stageSize;

  @override
  void paint(Canvas canvas, Size size) {
    timeline.update(
      timeMs,
      stageSize.width,
      stageSize.height,
      measureBasState,
    );
    final visible = <int>[];
    for (var i = 0; i < timeline.states.length; i++) {
      if (timeline.states[i].visible) visible.add(i);
    }
    visible.sort((a, b) {
      final z = timeline.states[a].zIndex.compareTo(
        timeline.states[b].zIndex,
      );
      return z != 0 ? z : a.compareTo(b);
    });
    for (final index in visible) {
      _paintState(canvas, index);
    }
  }

  void _paintState(Canvas canvas, int index) {
    final state = timeline.states[index];
    final element = state.element;
    var dx = state.x;
    var dy = state.y;
    var parent = state.parentIndex;
    var depth = 0;
    while (parent >= 0 && depth < 32) {
      dx += timeline.states[parent].x;
      dy += timeline.states[parent].y;
      parent = timeline.states[parent].parentIndex;
      depth++;
    }

    switch (element.type) {
      case BasElementType.text:
        final bold = basNumber(element.attributes, 'bold') != 0;
        final family = basText(element.attributes, 'fontFamily', 'sans-serif');
        final painter = _painterFor(
          state.content,
          math.max(1, state.fontSize),
          state.color,
          state.alpha,
          bold: bold,
          family: family,
        );
        final anchorX = _anchor(
          basNumber(element.attributes, 'anchorX'),
        );
        final anchorY = _anchor(
          basNumber(element.attributes, 'anchorY'),
        );
        _withTransform(
          canvas,
          dx + state.width * anchorX,
          dy + state.height * anchorY,
          state,
          () => painter.paint(canvas, Offset.zero),
        );
      case BasElementType.button:
        final fill =
            basNumber(element.attributes, 'fillColor', 0xFFFFFF).round() &
            0xFFFFFF;
        final fillAlpha = basNumber(element.attributes, 'fillAlpha', 1);
        final textAlpha = basNumber(element.attributes, 'textAlpha', 1);
        final textColor =
            basNumber(element.attributes, 'textColor', 0).round() & 0xFFFFFF;
        final rect = Rect.fromLTWH(0, 0, state.width, state.height);
        _withTransform(canvas, dx, dy, state, () {
          canvas.drawRRect(
            RRect.fromRectAndRadius(rect, const Radius.circular(6)),
            Paint()
              ..color = Color(
                ((fillAlpha.clamp(0, 1) * state.alpha * 255).round() << 24) |
                    fill,
              ),
          );
          final painter = _painterFor(
            state.content,
            math.max(1, state.fontSize),
            textColor,
            textAlpha * state.alpha,
            bold: false,
            family: 'sans-serif',
          );
          painter.paint(
            canvas,
            Offset(
              (state.width - painter.width) / 2,
              (state.height - painter.height) / 2,
            ),
          );
        });
      case BasElementType.path:
        final d = basText(element.attributes, 'd');
        if (d.isEmpty) return;
        final fill =
            basNumber(element.attributes, 'fillColor', 0xFFFFFF).round() &
            0xFFFFFF;
        final fillAlpha = basNumber(element.attributes, 'fillAlpha', 1);
        final path = _parseSvgPath(d);
        if (path == null) return;
        _withTransform(canvas, dx, dy, state, () {
          canvas.drawPath(
            path,
            Paint()
              ..style = PaintingStyle.fill
              ..color = Color(
                ((fillAlpha.clamp(0, 1) * state.alpha * 255).round() << 24) |
                    fill,
              ),
          );
        });
    }
  }

  double _anchor(double value) {
    if (value <= 0) return 0;
    if (value <= 1) return value;
    return (value / 100).clamp(0, 1);
  }

  void _withTransform(
    Canvas canvas,
    double x,
    double y,
    BasElementState state,
    VoidCallback paint,
  ) {
    canvas.save();
    canvas.translate(x, y);
    if (state.scale != 1) {
      canvas.translate(state.width / 2, state.height / 2);
      canvas.scale(state.scale);
      canvas.translate(-state.width / 2, -state.height / 2);
    }
    if (state.rotateZ != 0) {
      canvas.translate(state.width / 2, state.height / 2);
      canvas.rotate(state.rotateZ * math.pi / 180);
      canvas.translate(-state.width / 2, -state.height / 2);
    }
    paint();
    canvas.restore();
  }

  @override
  bool shouldRepaint(BasPainter oldDelegate) =>
      oldDelegate.timeMs != timeMs ||
      oldDelegate.timeline != timeline ||
      oldDelegate.stageSize != stageSize;
}

/// 极简 SVG path：支持 M/L/H/V/C/Q/Z（大小写、绝对/相对）。
Path? _parseSvgPath(String d) {
  final tokens = RegExp(r'[MmLlHhVvCcQqZz]|-?\d*\.?\d+(?:[eE][+-]?\d+)?')
      .allMatches(d)
      .map((e) => e.group(0)!)
      .toList();
  if (tokens.isEmpty) return null;
  final path = Path();
  var i = 0;
  var cx = 0.0;
  var cy = 0.0;
  var startX = 0.0;
  var startY = 0.0;
  var command = '';
  double next() => i < tokens.length ? double.parse(tokens[i++]) : 0;

  while (i < tokens.length) {
    final token = tokens[i];
    if (RegExp(r'^[A-Za-z]$').hasMatch(token)) {
      command = token;
      i++;
      if (command == 'Z' || command == 'z') {
        path.close();
        cx = startX;
        cy = startY;
        continue;
      }
    }
    final relative = command == command.toLowerCase();
    switch (command.toUpperCase()) {
      case 'M':
        final x = next();
        final y = next();
        cx = relative ? cx + x : x;
        cy = relative ? cy + y : y;
        startX = cx;
        startY = cy;
        path.moveTo(cx, cy);
        command = relative ? 'l' : 'L';
      case 'L':
        final x = next();
        final y = next();
        cx = relative ? cx + x : x;
        cy = relative ? cy + y : y;
        path.lineTo(cx, cy);
      case 'H':
        final x = next();
        cx = relative ? cx + x : x;
        path.lineTo(cx, cy);
      case 'V':
        final y = next();
        cy = relative ? cy + y : y;
        path.lineTo(cx, cy);
      case 'C':
        final x1 = next();
        final y1 = next();
        final x2 = next();
        final y2 = next();
        final x = next();
        final y = next();
        final c1x = relative ? cx + x1 : x1;
        final c1y = relative ? cy + y1 : y1;
        final c2x = relative ? cx + x2 : x2;
        final c2y = relative ? cy + y2 : y2;
        cx = relative ? cx + x : x;
        cy = relative ? cy + y : y;
        path.cubicTo(c1x, c1y, c2x, c2y, cx, cy);
      case 'Q':
        final x1 = next();
        final y1 = next();
        final x = next();
        final y = next();
        final c1x = relative ? cx + x1 : x1;
        final c1y = relative ? cy + y1 : y1;
        cx = relative ? cx + x : x;
        cy = relative ? cy + y : y;
        path.quadraticBezierTo(c1x, c1y, cx, cy);
      default:
        return path;
    }
  }
  return path;
}
