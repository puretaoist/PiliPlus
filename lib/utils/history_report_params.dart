import 'package:PiliPlus/utils/bili_report_sign.dart';
import 'package:PiliPlus/utils/network/bili_app_profile.dart';

/// App 身份的历史上报参数。
///
/// PiliPlus 的 access_key 由 HD appkey 签发，因此这里必须使用 [BiliAppProfile.hd]
/// 的 appkey/appsec/build/mobi_app/statistics。此前用手机 appkey 给 HD token
/// 验签，服务端对 `/x/v2/history/report` 恒定返回 -400。
abstract final class HistoryReportParams {
  static const String source = 'player-old';
  static const String scene = 'front';

  /// 返回带 `appkey` 与 `sign` 的完整表单参数。
  static Map<String, dynamic> app({
    required int aid,
    required int cid,
    required int durationSec,
    required int progressSec,
    required int type,
    required int deviceTs,
    required int startTs,
    required int ts,
    required String accessKey,
    int sid = 0,
    int epid = 0,
    int subType = 0,
    int? realtimeSec,
  }) {
    const profile = BiliAppProfile.hd;
    final params = <String, dynamic>{
      'aid': aid,
      'cid': cid,
      'duration': durationSec,
      'progress': progressSec,
      'type': type,
      'device_ts': deviceTs,
      'start_ts': startTs,
      'source': source,
      'scene': scene,
      'sid': sid,
      'epid': epid,
      'sub_type': subType,
      'realtime': ?realtimeSec,
      'build': int.parse(profile.build),
      'mobi_app': profile.mobiApp,
      'platform': 'android',
      'c_locale': 'zh-Hans_CN',
      's_locale': 'zh-Hans_CN',
      'channel': '360',
      'disable_rcmd': 0,
      'statistics': profile.statistics,
      'ts': ts,
      'access_key': accessKey,
      'appkey': profile.appKey,
    };
    params['sign'] = BiliReportSign.sign(
      params,
      appKey: profile.appKey,
      appSec: profile.appSec,
    );
    return params;
  }

  static Map<String, String> get headers {
    const profile = BiliAppProfile.hd;
    return {
      'accept': '*/*',
      'app-key': profile.appKeyName,
      'user-agent': profile.userAgent,
    };
  }
}
