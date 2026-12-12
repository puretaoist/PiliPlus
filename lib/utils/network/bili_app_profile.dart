import 'package:PiliPlus/common/constants.dart';

const _appUserAgent =
    'Mozilla/5.0 BiliDroid/8.62.0 (bbcallen@gmail.com) os/android '
    'model/android mobi_app/android build/8620300 channel/master '
    'innerVer/8620300 osVer/15 network/2';
const _appStatistics =
    '{"appId":1,"platform":3,"version":"8.62.0","abtest":""}';

/// RESTful 请求使用的 App 身份。
///
/// 一般情况下 appkey/appsec、mobi_app、build、statistics 必须成套出现；
/// [appAuth] 是唯一例外：登录 access_key 只能用 HD appkey 验签，但推荐
/// 参数仍保持手机端，否则切到 App 推荐池就只剩匿名内容。
enum BiliAppProfile {
  app(
    appKey: '1d8b6e7d45233436',
    appSec: '560c52ccd288fed045859ed18bffd973',
    appKeyName: 'android64',
    build: '8620300',
    mobiApp: 'android',
    statistics: _appStatistics,
    userAgent: _appUserAgent,
  ),

  /// 手机端推荐参数 + HD appkey 验签。
  ///
  /// PiliPlus 的登录 access_key 只能在 HD appkey（114c...）下验签，但推荐池
  /// 由 mobi_app/build/device/fnval 等参数决定。这样既保留账号登录态，
  /// 又能拿到手机端推荐池，而不是退回匿名。
  appAuth(
    appKey: Constants.appKey,
    appSec: Constants.appSec,
    // 头里的 app-key 与验签用的 HD appkey 保持一致，避免服务端把登录态
    // 当成异常客户端；推荐池仍由下面的手机端参数决定。
    appKeyName: 'android_hd',
    build: '8620300',
    mobiApp: 'android',
    statistics: _appStatistics,
    userAgent: _appUserAgent,
  ),
  hd(
    appKey: Constants.appKey,
    appSec: Constants.appSec,
    appKeyName: 'android_hd',
    build: '2031100',
    mobiApp: 'android_hd',
    statistics: Constants.statistics,
    userAgent: Constants.userAgent,
  );

  final String appKey;
  final String appSec;
  final String appKeyName;
  final String build;
  final String mobiApp;
  final String statistics;
  final String userAgent;

  const BiliAppProfile({
    required this.appKey,
    required this.appSec,
    required this.appKeyName,
    required this.build,
    required this.mobiApp,
    required this.statistics,
    required this.userAgent,
  });

  Map<String, String> get headers => {
    'app-key': appKeyName,
    'User-Agent': userAgent,
  };

  Map<String, String> get defaultParams => {
    'build': build,
    'mobi_app': mobiApp,
    'platform': 'android',
    'statistics': statistics,
  };
}
