import 'package:PiliPlus/common/constants.dart';

const _appUserAgent =
    'Mozilla/5.0 BiliDroid/8.62.0 (bbcallen@gmail.com) os/android '
    'model/android mobi_app/android build/8620300 channel/master '
    'innerVer/8620300 osVer/15 network/2';
const _appStatistics =
    '{"appId":1,"platform":3,"version":"8.62.0","abtest":""}';
const _hdPhoneUserAgent =
    'Mozilla/5.0 BiliDroid/8.43.0 (bbcallen@gmail.com) os/android '
    'model/android mobi_app/android build/8430300 channel/master '
    'innerVer/8430300 osVer/15 network/2';
const _hdPhoneStatistics =
    '{"appId":1,"platform":3,"version":"8.43.0","abtest":""}';

/// 首页推荐请求里与身份配套的参数。
///
/// 同一套 appkey/token 下，`mobi_app/build/device/fnval/force_host/qn`
/// 会改变服务端返回的推荐池。这里把「身份」和「推荐池参数」绑在一起，
/// 避免再出现手机端参数配 HD token 的混合形态。
enum BiliFeedFlavor {
  phone(
    device: 'phone',
    fnval: 272,
    forceHost: 0,
    fourk: 0,
    qn: 80,
    voiceBalance: 1,
  ),

  /// HD 签名 + 手机推荐池。参考 BiliPai 的 `android_i`：
  /// 服务端接受 HD access_key，但返回手机端 1.333 封面的推荐流。
  hdSignedPhone(
    device: 'phone',
    fnval: 976,
    forceHost: 2,
    fourk: 1,
    qn: 32,
    voiceBalance: 0,
  ),

  /// HD 平板推荐池，保留 PiliPlus 原有行为。
  hdPad(
    device: 'pad',
    fnval: 976,
    forceHost: 2,
    fourk: 1,
    qn: 80,
    voiceBalance: 1,
  );

  final String device;
  final int fnval;
  final int forceHost;
  final int fourk;
  final int qn;
  final int voiceBalance;

  const BiliFeedFlavor({
    required this.device,
    required this.fnval,
    required this.forceHost,
    required this.fourk,
    required this.qn,
    required this.voiceBalance,
  });
}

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
    feed: BiliFeedFlavor.phone,
  ),

  /// 手机推荐池 + HD appkey 验签。
  ///
  /// `mobi_app=android_i` 是 BiliPai 实测使用的「HD 签名手机推荐」标识；
  /// 匿名实测同样会返回 `column=2`、1.333 封面的手机池，而不是
  /// `android_hd` 的 `column=1`、1.777 平板池。
  appAuth(
    appKey: Constants.appKey,
    appSec: Constants.appSec,
    // 头里的 app-key 与验签用的 HD appkey 保持一致，避免服务端把登录态
    // 当成异常客户端；推荐池仍由下面的手机端参数决定。
    appKeyName: 'android_hd',
    build: '8430300',
    mobiApp: 'android_i',
    statistics: _hdPhoneStatistics,
    userAgent: _hdPhoneUserAgent,
    feed: BiliFeedFlavor.hdSignedPhone,
  ),
  hd(
    appKey: Constants.appKey,
    appSec: Constants.appSec,
    appKeyName: 'android_hd',
    build: '2031100',
    mobiApp: 'android_hd',
    statistics: Constants.statistics,
    userAgent: Constants.userAgent,
    feed: BiliFeedFlavor.hdPad,
  );

  final String appKey;
  final String appSec;
  final String appKeyName;
  final String build;
  final String mobiApp;
  final String statistics;
  final String userAgent;
  final BiliFeedFlavor feed;

  const BiliAppProfile({
    required this.appKey,
    required this.appSec,
    required this.appKeyName,
    required this.build,
    required this.mobiApp,
    required this.statistics,
    required this.userAgent,
    required this.feed,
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
