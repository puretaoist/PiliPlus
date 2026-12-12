import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_painter.dart';
import 'package:PiliPlus/utils/bas/bas_timeline.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:material_ui/material_ui.dart';

/// 在普通弹幕层上叠加 BAS（mode 9）脚本。
///
/// 播放器暴露的 `position` 是秒，BAS 的 `duration/progress` 是毫秒；这里用
/// 播放器毫秒位置 + Ticker 外推，既保证单位正确，也保证动画不是每秒跳一次。
class BasOverlay extends StatefulWidget {
  const BasOverlay({
    super.key,
    required this.scripts,
    required this.playerController,
    required this.size,
    this.enabled = true,
  });

  final List<BasDanmaku> scripts;
  final PlPlayerController playerController;
  final Size size;
  final bool enabled;

  @override
  State<BasOverlay> createState() => _BasOverlayState();
}

class _BasOverlayState extends State<BasOverlay>
    with SingleTickerProviderStateMixin {
  final Map<int, BasTimeline> _cache = {};
  final ValueNotifier<int> _clock = ValueNotifier(0);
  late final Ticker _ticker;
  int _lastBase = -1;
  int _baseMs = 0;
  int _baseTickMs = 0;

  BasTimeline _timeline(BasDanmaku script) =>
      _cache.putIfAbsent(script.id, () => BasTimeline(script.program));

  @override
  void initState() {
    super.initState();
    _clock.value = widget.playerController.positionInMilliseconds;
    _ticker = createTicker(_onTick);
    if (widget.enabled) _ticker.start();
  }

  void _onTick(Duration elapsed) {
    if (!widget.enabled || widget.scripts.isEmpty) return;
    final tick = elapsed.inMilliseconds;
    final base = widget.playerController.positionInMilliseconds;
    final playing = widget.playerController.playerStatus.isPlaying;
    if (!playing) {
      _lastBase = base;
      if (_clock.value != base) _clock.value = base;
      return;
    }
    if (base != _lastBase) {
      _lastBase = base;
      _baseMs = base;
      _baseTickMs = tick;
    }
    final now = _baseMs + (tick - _baseTickMs);
    if (now != _clock.value) _clock.value = now;
  }

  @override
  void didUpdateWidget(BasOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      if (widget.enabled) {
        if (!_ticker.isActive) _ticker.start();
      } else if (_ticker.isActive) {
        _ticker.stop();
      }
    }
    if (oldWidget.scripts != widget.scripts && widget.scripts.isEmpty) {
      _cache.clear();
    }
  }

  @override
  void dispose() {
    _ticker.dispose();
    _clock.dispose();
    _cache.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) return const SizedBox.shrink();
    return IgnorePointer(
      child: ClipRect(
        child: ValueListenableBuilder<int>(
          valueListenable: _clock,
          builder: (context, time, _) {
            final scripts = widget.scripts;
            if (scripts.isEmpty) return const SizedBox.shrink();
            final active =
                <({BasTimeline timeline, int start, double fontScale})>[];
            for (final script in scripts) {
              if (time < script.startTimeMs) continue;
              if (time >= script.startTimeMs + script.durationMs) continue;
              active.add((
                timeline: _timeline(script),
                start: script.startTimeMs,
                fontScale: script.fontScale,
              ));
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
          },
        ),
      ),
    );
  }
}

class _BasMultiPainter extends CustomPainter {
  _BasMultiPainter({
    required this.timelines,
    required this.timeMs,
    required this.stageSize,
  });

  final List<({BasTimeline timeline, int start, double fontScale})> timelines;
  final int timeMs;
  final Size stageSize;

  @override
  void paint(Canvas canvas, Size size) {
    for (final item in timelines) {
      BasPainter(
        timeline: item.timeline,
        timeMs: timeMs - item.start,
        stageSize: stageSize,
        fontScale: item.fontScale,
      ).paint(canvas, size);
    }
  }

  @override
  bool shouldRepaint(_BasMultiPainter oldDelegate) =>
      oldDelegate.timeMs != timeMs ||
      oldDelegate.timelines != timelines ||
      oldDelegate.stageSize != stageSize;
}
