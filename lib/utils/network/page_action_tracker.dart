import 'dart:math';

/// 首页推荐交互的页面级 action_id。
///
/// 服务端用它把同一次曝光里的“不感兴趣/撤销”关联起来。取值本身不参与签名
/// 校验，只要求页面生命周期内稳定，刷新时换新。
class PageActionTracker {
  PageActionTracker._();

  static final instance = PageActionTracker._();
  final _random = Random.secure();
  String _value = '';

  String get current {
    if (_value.isEmpty) refresh();
    return _value;
  }

  void refresh() {
    _value = _random.nextInt(0x100000000).toRadixString(16).padLeft(8, '0').toUpperCase();
  }
}
