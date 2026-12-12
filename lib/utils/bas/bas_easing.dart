import 'dart:math' as math;

typedef BasEasing = double Function(double progress);

abstract final class BasEasings {
  static final RegExp _function = RegExp(r'^([a-z-]+)\s*\((.*)\)$');

  static BasEasing parse(String source) {
    final text = source.trim().toLowerCase();
    switch (text) {
      case 'linear':
        return _linear;
      case 'ease':
        return _bezier(.25, .1, .25, 1);
      case 'ease-in':
        return _bezier(.42, 0, 1, 1);
      case 'ease-out':
        return _bezier(0, 0, .58, 1);
      case 'ease-in-out':
        return _bezier(.42, 0, .58, 1);
      case 'step-start':
        return _steps(1, 'jump-start');
      case 'step-end':
        return _steps(1, 'jump-end');
    }
    final match = _function.firstMatch(text);
    if (match == null) _invalid(source);
    final name = match.group(1)!;
    final args = match.group(2)!.split(',').map((e) => e.trim()).toList();
    switch (name) {
      case 'cubic-bezier':
        if (args.length != 4) _invalid(source);
        final numbers = args.map((e) {
          final value = double.tryParse(e);
          if (value == null || !value.isFinite) _invalid(source);
          return value;
        }).toList();
        if (numbers[0] < 0 ||
            numbers[0] > 1 ||
            numbers[2] < 0 ||
            numbers[2] > 1) {
          _invalid(source);
        }
        return _bezier(numbers[0], numbers[1], numbers[2], numbers[3]);
      case 'steps':
        if (args.isEmpty || args.length > 2) _invalid(source);
        final count = int.tryParse(args[0]);
        if (count == null || count <= 0) _invalid(source);
        final position = args.length == 1 ? 'jump-end' : args[1];
        const allowed = {
          'start',
          'end',
          'jump-start',
          'jump-end',
          'jump-none',
          'jump-both',
        };
        if (!allowed.contains(position)) _invalid(source);
        if (position == 'jump-none' && count == 1) _invalid(source);
        return _steps(count, position);
      default:
        _invalid(source);
    }
  }

  static double _linear(double progress) => progress;

  static BasEasing _steps(int count, String position) => (progress) {
    var step = (progress * count).floor();
    final start =
        position == 'start' ||
        position == 'jump-start' ||
        position == 'jump-both';
    if (start) step++;
    final jumps = switch (position) {
      'jump-none' => count - 1,
      'jump-both' => count + 1,
      _ => count,
    };
    return math.min(jumps, math.max(0, step)) / jumps;
  };

  static BasEasing _bezier(double x1, double y1, double x2, double y2) {
    return (x) {
      if (x <= 0) return 0;
      if (x >= 1) return 1;
      var low = 0.0;
      var high = 1.0;
      for (var i = 0; i < 36; i++) {
        final t = (low + high) * .5;
        if (_curve(t, x1, x2) < x) {
          low = t;
        } else {
          high = t;
        }
      }
      return _curve((low + high) * .5, y1, y2);
    };
  }

  static double _curve(double t, double a, double b) {
    final u = 1 - t;
    return 3 * u * u * t * a + 3 * u * t * t * b + t * t * t;
  }

  static Never _invalid(String source) =>
      throw FormatException("Invalid CSS easing '$source'");
}
