// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/utils/bili_report_sign.dart';
import 'package:PiliPlus/utils/network/bili_app_profile.dart';

Future<Map<String, dynamic>> _getJson(String url) async {
  final client = HttpClient();
  try {
    final req = await client.getUrl(Uri.parse(url));
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    return jsonDecode(body) as Map<String, dynamic>;
  } finally {
    client.close(force: true);
  }
}

Future<Map<String, dynamic>> _feed(
  BiliAppProfile profile,
  String buvid,
) async {
  final now = DateTime.now().millisecondsSinceEpoch ~/ 1000;
  final feed = profile.feed;
  final params = <String, String>{
    'appkey': profile.appKey,
    'build': profile.build,
    'c_locale': 'zh_CN',
    'channel': 'master',
    'column': '2',
    'device': feed.device,
    'device_name': 'android',
    'device_type': '0',
    'disable_rcmd': '0',
    'flush': '0',
    'fnval': '${feed.fnval}',
    'fnver': '0',
    'force_host': '${feed.forceHost}',
    'fourk': '${feed.fourk}',
    'guidance': '0',
    'https_url_req': '0',
    'idx': '0',
    'inline_danmu': '2',
    'inline_sound': '1',
    'login_event': '1',
    'mobi_app': profile.mobiApp,
    'network': 'wifi',
    'open_event': 'cold',
    'platform': 'android',
    'player_extra_content': '{"short_edge":"1080","long_edge":"1920"}',
    'player_net': '1',
    'pull': 'true',
    'qn': '${feed.qn}',
    'qn_policy': '0',
    'recsys_mode': '0',
    's_locale': 'zh_CN',
    'splash_id': '',
    'statistics': profile.statistics,
    'ts': '$now',
    'video_mode': '1',
    'voice_balance': '${feed.voiceBalance}',
  };
  params['sign'] = BiliReportSign.sign(
    params,
    appKey: profile.appKey,
    appSec: profile.appSec,
  );
  final uri = Uri.https('app.bilibili.com', '/x/v2/feed/index', params);
  final client = HttpClient();
  try {
    final req = await client.getUrl(uri);
    req.headers
      ..set('User-Agent', profile.userAgent)
      ..set('app-key', profile.appKeyName)
      ..set('buvid', buvid)
      ..set('env', 'prod')
      ..set('bili-http-engine', 'cronet');
    final res = await req.close();
    final body = await res.transform(utf8.decoder).join();
    final decoded = jsonDecode(body);
    if (decoded is! Map<String, dynamic>) {
      throw StateError('feed response is not a map: $decoded');
    }
    return decoded;
  } finally {
    client.close(force: true);
  }
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}

Future<int> _run(BiliAppProfile profile, String buvid) async {
  final res = await _feed(profile, buvid);
  _expect(res['code'] == 0, '${profile.mobiApp} code=${res['code']}');
  final data = res['data'];
  _expect(data is Map, '${profile.mobiApp} no data');
  final items = (data as Map)['items'];
  _expect(items is List && items.isNotEmpty, '${profile.mobiApp} empty items');
  final config = data['config'];
  _expect(config is Map, '${profile.mobiApp} no config');
  print(
    '${profile.mobiApp}: items=${(items as List).length} '
    'column=${(config as Map)['column']} '
    'ratio=${config['small_cover_wh_ratio']}',
  );
  return (config['column'] as num?)?.toInt() ?? -1;
}

Future<void> main() async {
  _expect(BiliAppProfile.app.mobiApp == 'android', 'anonymous profile');
  _expect(BiliAppProfile.app.feed == BiliFeedFlavor.phone, 'anonymous feed');
  _expect(BiliAppProfile.appAuth.mobiApp == 'android_i', 'appAuth mobi_app');
  _expect(BiliAppProfile.appAuth.build == '8430300', 'appAuth build');
  _expect(
    BiliAppProfile.appAuth.feed == BiliFeedFlavor.hdSignedPhone,
    'appAuth feed flavor',
  );
  _expect(BiliAppProfile.hd.mobiApp == 'android_hd', 'hd mobi_app');
  _expect(BiliAppProfile.hd.feed == BiliFeedFlavor.hdPad, 'hd feed flavor');

  final spi = await _getJson('https://api.bilibili.com/x/frontend/finger/spi');
  final buvid = (spi['data'] as Map?)?['b_3'] as String?;
  _expect(buvid != null && buvid.isNotEmpty, 'no buvid from spi');

  final androidColumn = await _run(BiliAppProfile.app, buvid!);
  final androidIColumn = await _run(BiliAppProfile.appAuth, buvid);
  final hdColumn = await _run(BiliAppProfile.hd, buvid);

  _expect(androidColumn == 2, 'android column=$androidColumn');
  _expect(androidIColumn == 2, 'android_i column=$androidIColumn');
  _expect(hdColumn == 1, 'android_hd column=$hdColumn');
  print('PASS feed_identity');
}
