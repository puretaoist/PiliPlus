import 'package:PiliPlus/common/constants.dart';

/// RESTful 请求使用的 App 身份。
///
/// appkey/appsec、mobi_app、build、statistics 必须成套出现；混用会被服务端
/// 当成异常客户端，表现为推荐池变化或签名校验失败。
enum BiliAppProfile {
  app(
    appKey: '1d8b6e7d45233436',
    appSec: '560c52ccd288fed045859ed18bffd973',
    appKeyName: 'android64',
    build: '8620300',
    mobiApp: 'android',
    statistics: '{"appId":1,"platform":3,"version":"8.62.0","abtest":""}',
    userAgent:
        'Mozilla/5.0 BiliDroid/8.62.0 (bbcallen@gmail.com) os/android '
        'model/android mobi_app/android build/8620300 channel/master '
        'innerVer/8620300 osVer/15 network/2',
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
