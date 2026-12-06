import 'package:PiliPlus/common/style.dart';
import 'package:material_ui/material_ui.dart';

class PressableScale extends StatefulWidget {
  const PressableScale({
    super.key,
    required this.child,
    this.pressedScale = 0.96,
  });

  final Widget child;
  final double pressedScale;

  @override
  State<PressableScale> createState() => _PressableScaleState();
}

class _PressableScaleState extends State<PressableScale> {
  static const _moveTolerance = 12.0;

  bool _pressed = false;
  Offset? _origin;

  void _setPressed(bool value) {
    if (_pressed == value) {
      return;
    }
    setState(() => _pressed = value);
  }

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (event) {
        _origin = event.position;
        _setPressed(true);
      },
      onPointerMove: (event) {
        final origin = _origin;
        if (origin != null &&
            (event.position - origin).distance > _moveTolerance) {
          _setPressed(false);
        }
      },
      onPointerUp: (_) => _setPressed(false),
      onPointerCancel: (_) => _setPressed(false),
      child: TweenAnimationBuilder<double>(
        tween: Tween<double>(begin: 1, end: _pressed ? widget.pressedScale : 1),
        duration: _pressed ? Style.durationFast : Style.durationBase,
        curve: _pressed ? Style.curveStandard : Style.curveEmphasized,
        builder: (context, scale, child) =>
            Transform.scale(scale: scale, child: child),
        child: widget.child,
      ),
    );
  }
}
