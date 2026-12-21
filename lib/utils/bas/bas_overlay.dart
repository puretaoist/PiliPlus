import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/http/search.dart';
import 'package:PiliPlus/utils/bas/bas_clock.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_painter.dart';
import 'package:PiliPlus/utils/bas/bas_timeline.dart';
import 'package:PiliPlus/utils/id_utils.dart';
import 'package:PiliPlus/utils/page_utils.dart';
import 'package:flutter/scheduler.dart' show Ticker;
import 'package:get/get.dart' show Worker, ever;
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
  late Worker _positionWorker;
  late final BasPlaybackClock _clockModel;
  int _lastTickUs = 0;
  int _lastMediaUs = -1;
  int? _pointer;
  Offset? _downPosition;
  bool _moved = false;
  _BasMultiPainter? _lastPainter;

  BasTimeline _timeline(BasDanmaku script) =>
      _cache.putIfAbsent(script.id, () => BasTimeline(script.program));

  @override
  void initState() {
    super.initState();
    _clockModel = BasPlaybackClock(nowUs: 0);
    _clock.value = widget.playerController.positionInMilliseconds;
    _ticker = createTicker(_onTick);
    _positionWorker = _listenPosition();
    _syncTicker();
  }

  Worker _listenPosition() =>
      ever<int>(widget.playerController.position, (_) => _syncTicker());

  bool _hasActiveScript(int mediaMs) {
    for (final script in widget.scripts) {
      if (mediaMs >= script.startTimeMs &&
          mediaMs < script.startTimeMs + script.durationMs) {
        return true;
      }
    }
    return false;
  }

  bool _hasScriptStartingSoon(int mediaMs) {
    for (final script in widget.scripts) {
      if (script.startTimeMs > mediaMs &&
          script.startTimeMs - mediaMs <= 1000) {
        return true;
      }
    }
    return false;
  }

  void _syncTicker() {
    final mediaMs = widget.playerController.positionInMilliseconds;
    final playing =
        widget.playerController.playerStatus.isPlaying &&
        !widget.playerController.isBuffering.value;
    final shouldRun =
        widget.enabled &&
        widget.scripts.isNotEmpty &&
        playing &&
        (_hasActiveScript(mediaMs) || _hasScriptStartingSoon(mediaMs));
    if (shouldRun) {
      if (!_ticker.isActive) _ticker.start();
      return;
    }
    if (_ticker.isActive) _ticker.stop();
    if (_clock.value != mediaMs) _clock.value = mediaMs;
  }

  void _onTick(Duration elapsed) {
    if (!widget.enabled || widget.scripts.isEmpty) {
      _syncTicker();
      return;
    }
    final nowUs = elapsed.inMicroseconds;
    final mediaUs = widget.playerController.positionInMilliseconds * 1000;
    final playing = widget.playerController.playerStatus.isPlaying;
    if (nowUs < _lastTickUs) {
      _clockModel.seek(nowUs: nowUs, positionUs: mediaUs);
    }
    _lastTickUs = nowUs;
    if ((!playing && mediaUs != _lastMediaUs) ||
        (mediaUs - _clockModel.positionUs(nowUs)).abs() > 2000000) {
      _clockModel.seek(nowUs: nowUs, positionUs: mediaUs);
    }
    _clockModel.update(
      nowUs: nowUs,
      mediaUs: mediaUs,
      playing: playing,
      speed: widget.playerController.playbackSpeed,
    );
    _lastMediaUs = mediaUs;
    final nowMs = _clockModel.frame(nowUs) ~/ 1000;
    if (nowMs != _clock.value) _clock.value = nowMs;
    _syncTicker();
  }

  @override
  void didUpdateWidget(BasOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled) {
      _syncTicker();
    }
    if (oldWidget.scripts != widget.scripts && widget.scripts.isEmpty) {
      _cache.clear();
    }
    if (oldWidget.playerController != widget.playerController) {
      _positionWorker.dispose();
      _positionWorker = _listenPosition();
    }
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.scripts != widget.scripts ||
        oldWidget.playerController != widget.playerController) {
      _syncTicker();
    }
  }

  @override
  void dispose() {
    _positionWorker.dispose();
    _ticker.dispose();
    _clock.dispose();
    _cache.clear();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    if (!widget.enabled) {
      _lastPainter = null;
      return const SizedBox.shrink();
    }
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: _onPointerDown,
      onPointerMove: _onPointerMove,
      onPointerUp: _onPointerUp,
      onPointerCancel: _onPointerCancel,
      child: ClipRect(
        child: ValueListenableBuilder<int>(
          valueListenable: _clock,
          builder: (context, time, _) {
            final scripts = widget.scripts;
            if (scripts.isEmpty) {
              _lastPainter = null;
              return const SizedBox.shrink();
            }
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
            }
            if (active.isEmpty) {
              _lastPainter = null;
              return const SizedBox.shrink();
            }
            active.sort((a, b) => a.start.compareTo(b.start));
            if (active.length > 4) active.removeRange(4, active.length);
            final painter = _BasMultiPainter(
              timelines: active,
              timeMs: time,
              stageSize: widget.size,
            );
            _lastPainter = painter;
            return CustomPaint(
              size: widget.size,
              painter: painter,
            );
          },
        ),
      ),
    );
  }

  void _onPointerDown(PointerDownEvent event) {
    if (_pointer != null) return;
    _pointer = event.pointer;
    _downPosition = event.localPosition;
    _moved = false;
    final controller = widget.playerController;
    controller.consumeBasTap =
        controller.enableShowDanmaku.value &&
        !controller.showControls.value &&
        _lastPainter?.targetAt(event.localPosition) != null;
  }

  void _onPointerMove(PointerMoveEvent event) {
    final down = _downPosition;
    if (event.pointer != _pointer || down == null) return;
    if ((event.localPosition - down).distance > 12) _moved = true;
  }

  void _onPointerUp(PointerUpEvent event) {
    if (event.pointer != _pointer) return;
    final moved = _moved;
    _pointer = null;
    _downPosition = null;
    if (moved || !widget.playerController.enableShowDanmaku.value) {
      widget.playerController.consumeBasTap = false;
      return;
    }
    final target = _lastPainter?.targetAt(event.localPosition);
    if (target == null) {
      widget.playerController.consumeBasTap = false;
      return;
    }
    _handleTarget(target);
  }

  void _onPointerCancel(PointerCancelEvent event) {
    if (event.pointer != _pointer) return;
    _pointer = null;
    _downPosition = null;
    widget.playerController.consumeBasTap = false;
  }

  Future<void> _handleTarget(BasTarget target) async {
    switch (target) {
      case BasSeekTarget(:final timeMs):
        await widget.playerController.seekTo(
          Duration(milliseconds: timeMs),
        );
      case BasVideoTarget(:final aid, :final bvid, :final page, :final timeMs):
        final resolved = bvid?.isNotEmpty == true
            ? bvid
            : (aid != null ? IdUtils.av2bv(aid) : null);
        if (resolved == null) return;
        final part = await SearchHttp.ab2cWithDimension(
          bvid: resolved,
          part: page,
        );
        if (part == null) return;
        await PageUtils.toVideoPage(
          bvid: resolved,
          cid: part.cid,
          progress: timeMs,
          dimension: part.dimension,
        );
      case BasBangumiTarget(:final seasonId, :final episodeId, :final timeMs):
        final uri = episodeId != null
            ? 'ep$episodeId'
            : (seasonId != null ? 'ss$seasonId' : null);
        if (uri != null) {
          PageUtils.viewPgcFromUri(uri, progress: timeMs);
        }
    }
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
  final List<BasPainter> _painters = [];

  @override
  void paint(Canvas canvas, Size size) {
    _painters.clear();
    for (final item in timelines) {
      final painter = BasPainter(
        timeline: item.timeline,
        timeMs: timeMs - item.start,
        stageSize: stageSize,
        fontScale: item.fontScale,
      );
      _painters.add(painter);
      painter.paint(canvas, size);
    }
  }

  BasTarget? targetAt(Offset point) {
    for (final painter in _painters.reversed) {
      final target = painter.targetAt(point);
      if (target != null) return target;
    }
    return null;
  }

  @override
  bool shouldRepaint(_BasMultiPainter oldDelegate) =>
      oldDelegate.timeMs != timeMs ||
      oldDelegate.timelines != timelines ||
      oldDelegate.stageSize != stageSize;
}
