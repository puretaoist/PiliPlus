import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_painter.dart';
import 'package:PiliPlus/utils/bas/bas_timeline.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

/// 在普通弹幕层上叠加 BAS（mode 9）脚本。
class BasOverlay extends StatefulWidget {
  const BasOverlay({
    super.key,
    required this.scripts,
    required this.playerController,
    required this.size,
  });

  final List<BasDanmaku> scripts;
  final PlPlayerController playerController;
  final Size size;

  @override
  State<BasOverlay> createState() => _BasOverlayState();
}

class _BasOverlayState extends State<BasOverlay> {
  final Map<int, BasTimeline> _cache = {};

  BasTimeline _timeline(BasDanmaku script) =>
      _cache.putIfAbsent(script.id, () => BasTimeline(script.program));

  @override
  void didUpdateWidget(BasOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.scripts != widget.scripts && widget.scripts.isEmpty) {
      _cache.clear();
    }
  }

  @override
  void dispose() {
    _cache.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return IgnorePointer(
      child: Obx(() {
        if (widget.scripts.isEmpty) return const SizedBox.shrink();
        final time = widget.playerController.position.value;
        final active = <({BasTimeline timeline, int start})>[];
        for (final script in widget.scripts) {
          if (time < script.startTimeMs) continue;
          if (time >= script.startTimeMs + script.durationMs) continue;
          active.add((timeline: _timeline(script), start: script.startTimeMs));
          if (active.length >= 4) break;
        }
        if (active.isEmpty) return const SizedBox.shrink();
        return CustomPaint(
          size: widget.size,
          painter: _BasMultiPainter(
            timelines: active,
            timeMs: time,
            stageSize: widget.size,
          ),
        );
      }),
    );
  }
}

class _BasMultiPainter extends CustomPainter {
  _BasMultiPainter({
    required this.timelines,
    required this.timeMs,
    required this.stageSize,
  });

  final List<({BasTimeline timeline, int start})> timelines;
  final int timeMs;
  final Size stageSize;

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in timelines) {
      BasPainter(
        timeline: item.timeline,
        timeMs: timeMs - item.start,
        stageSize: stageSize,
      ).paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(_BasMultiPainter oldDelegate) =>
      oldDelegate.timeMs != timeMs ||
      oldDelegate.timelines != timelines ||
      oldDelegate.stageSize != stageSize;
}
