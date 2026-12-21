/// 点播播放器的自适应缓冲水位策略。
///
/// 所有时间均以媒体时间表示；墙钟时间按当前倍速换算，最终限制在 180 秒内。
/// 字节上限仍由现有 `bufferSize` 配置控制，本策略不扩大内存占用。
library;

class AdaptiveBufferDecision {
  const AdaptiveBufferDecision({
    required this.targetMediaMs,
    required this.lowWaterMediaMs,
    required this.needsMore,
  });

  final int targetMediaMs;
  final int lowWaterMediaMs;
  final bool needsMore;

  double get targetSeconds => targetMediaMs / 1000;
  double get lowWaterSeconds => lowWaterMediaMs / 1000;
}

abstract final class AdaptiveBufferPolicy {
  static const int prewarmTargetWallMs = 1000;
  static const int pausedTargetWallMs = 30000;
  static const int rebufferTargetWallMs = 60000;
  static const int maxMediaMs = 180000;

  static int baseTargetWallMs(int watchedWallMs) {
    if (watchedWallMs < 8000) return 15000;
    if (watchedWallMs < 30000) return 35000;
    return 60000;
  }

  static AdaptiveBufferDecision decide({
    required int bufferedMediaMs,
    required int watchedWallMs,
    required double playbackSpeed,
    required bool playing,
    required bool buffering,
    required bool started,
  }) {
    final speed = playbackSpeed.isFinite && playbackSpeed > 0
        ? playbackSpeed
        : 1.0;
    final watched = watchedWallMs < 0 ? 0 : watchedWallMs;
    final buffered = bufferedMediaMs < 0 ? 0 : bufferedMediaMs;
    final rebuffering = buffering && watched >= 3000;

    int targetWallMs;
    if (!playing && !buffering) {
      targetWallMs = started ? pausedTargetWallMs : prewarmTargetWallMs;
    } else if (rebuffering) {
      targetWallMs = rebufferTargetWallMs;
    } else {
      targetWallMs = baseTargetWallMs(watched);
    }

    final targetMediaMs = (targetWallMs * speed).round().clamp(
      prewarmTargetWallMs,
      maxMediaMs,
    );
    final lowWaterMediaMs = (!playing && !buffering)
        ? targetMediaMs
        : (targetMediaMs * 3 / 4).round();

    return AdaptiveBufferDecision(
      targetMediaMs: targetMediaMs,
      lowWaterMediaMs: lowWaterMediaMs,
      needsMore: buffered < targetMediaMs,
    );
  }
}
