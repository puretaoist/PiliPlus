import 'dart:math' as math;

/// BAS 播放时钟，移植自 bbspace/Hermes 的 `PlaybackClock`。
///
/// 媒体位置更新通常比屏幕刷新粗（100–500ms），直接用它驱动动画会跳。
/// 这里用“本地外推 + 相位锁”的方式逼近媒体时间：偏差小于 20ms 忽略，
/// 大偏差按 4%/12.5% 的速率追赶，超过 2s 直接吸附。
class BasPlaybackClock {
  BasPlaybackClock({required int nowUs}) : _anchorUs = nowUs;

  static const int _phaseDeadbandUs = 20000;
  static const int _largePhaseUs = 500000;
  static const int _snapForwardUs = 2000000;
  static const int _maxPauseFreezeBackUs = 100000;
  static const double _normalSlewRatio = 0.04;
  static const double _catchupSlewRatio = 0.125;

  int _anchorUs;
  int _positionUs = 0;
  int _lastFrameUs = 0;
  double _phaseUs = 0;
  double _speed = 1;
  bool _playing = false;

  /// 每个 tick 调用；[mediaUs] 是播放器当前毫秒位置换算出的微秒。
  void update({
    required int nowUs,
    int? mediaUs,
    required bool playing,
    required double speed,
  }) {
    final current = positionUs(nowUs);
    if (_playing && playing) {
      _positionUs = current;
    } else if (_playing && current - _lastFrameUs > _maxPauseFreezeBackUs) {
      // 静默休眠期间没有渲染帧，优先按媒体进度冻结，避免暂停回退。
      final freezeUs = math.max(mediaUs ?? current, _lastFrameUs);
      _lastFrameUs = freezeUs;
      _positionUs = freezeUs;
    } else {
      _positionUs = _lastFrameUs;
    }
    _anchorUs = nowUs;
    _phaseUs = 0;
    final media = mediaUs;
    if (media != null) {
      final diff = media - _positionUs;
      if (diff > _snapForwardUs) {
        _positionUs = media;
        _lastFrameUs = media;
        _phaseUs = 0;
      } else if (diff.abs() <= _phaseDeadbandUs) {
        _phaseUs = 0;
      } else {
        _phaseUs = diff.toDouble();
      }
    }
    _playing = playing;
    _speed = speed.isFinite && speed > 0 ? speed : 1;
  }

  int positionUs(int nowUs) {
    if (!_playing) return math.max(_positionUs, _lastFrameUs);
    if (nowUs < _anchorUs) {
      final backUs = (_anchorUs - nowUs) / 1000000 * _speed * 1000000;
      return math.max(_positionUs - backUs.round(), _lastFrameUs);
    }
    final travelUs = (nowUs - _anchorUs) / 1000000 * _speed * 1000000;
    final slewRatio = _phaseUs.abs() > _largePhaseUs
        ? _catchupSlewRatio
        : _normalSlewRatio;
    final slewLimit = travelUs * slewRatio;
    final deltaUs = (travelUs + _phaseUs.clamp(-slewLimit, slewLimit)).round();
    return math.max(_positionUs + math.max(0, deltaUs), _lastFrameUs);
  }

  int frame(int nowUs) {
    _lastFrameUs = positionUs(nowUs);
    return _lastFrameUs;
  }

  void seek({required int nowUs, required int positionUs}) {
    _anchorUs = nowUs;
    _positionUs = positionUs;
    _lastFrameUs = positionUs;
    _phaseUs = 0;
  }
}
