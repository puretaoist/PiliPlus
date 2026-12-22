import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/models/common/rcmd_app_trigger.dart';

abstract final class RcmdAppRequestBuilder {
  static Map<String, Object> build({
    required int idx,
    required RcmdAppTrigger trigger,
    required bool loggedIn,
  }) {
    final isCold = trigger == RcmdAppTrigger.initial;
    final loginEvent = isCold ? (loggedIn ? 2 : 1) : 0;
    final openEvent = isCold ? 'cold' : 'hot';
    final pull = trigger.pull ? 'true' : 'false';
    return <String, Object>{
      'build': 8430300,
      'c_locale': 'zh_CN',
      'channel': 'master',
      'column': 2,
      'device': 'phone',
      'device_name': 'android',
      'device_type': 0,
      'disable_rcmd': 0,
      'flush': trigger.flush,
      'fnval': 976,
      'fnver': 0,
      'force_host': 2,
      'fourk': 1,
      'guidance': 1,
      'https_url_req': 1,
      'idx': idx,
      'login_event': loginEvent,
      'mobi_app': 'android_i',
      'network': 'wifi',
      'open_event': openEvent,
      'platform': 'android',
      'player_net': 1,
      'pull': pull,
      'qn': 32,
      'recsys_mode': 0,
      's_locale': 'zh_CN',
      'splash_id': '',
      'statistics': Constants.statisticsApp,
      'voice_balance': 0,
    };
  }
}
