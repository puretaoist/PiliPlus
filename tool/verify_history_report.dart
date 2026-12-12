// ignore_for_file: avoid_print

import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/common/constants.dart';
import 'package:PiliPlus/utils/history_report_params.dart';
import 'package:PiliPlus/utils/network/bili_app_profile.dart';
import 'package:crypto/crypto.dart';

Future<void> main(List<String> args) async {
  final params = HistoryReportParams.app(
    aid: 2,
    cid: 1,
    durationSec: 120,
    progressSec: 30,
    type: 3,
    deviceTs: 1700000000,
    startTs: 1699999990,
    ts: 1700000000,
    accessKey: 'test-token',
  );

  _check(params['appkey'] == Constants.appKey, 'body appkey must be HD key');
  _check(
    params['mobi_app'] == BiliAppProfile.hd.mobiApp,
    'mobi_app must match HD token',
  );
  _check(
    params['build'] == int.parse(BiliAppProfile.hd.build),
    'build must be HD build',
  );
  _check(
    params['statistics'] == BiliAppProfile.hd.statistics,
    'statistics must be HD statistics',
  );
  _check(
    HistoryReportParams.headers['app-key'] == BiliAppProfile.hd.appKeyName,
    'app-key header must be the HD key name',
  );

  final expectedSign = _sign(
    params,
    appKey: Constants.appKey,
    appSec: Constants.appSec,
  );
  _check(params['sign'] == expectedSign, 'signature mismatch');

  final accessKey = Platform.environment['BILI_ACCESS_KEY'];
  final allowWrite = Platform.environment['BILI_ALLOW_HISTORY_WRITE'] == '1';
  if (accessKey == null || accessKey.isEmpty) {
    print('SKIP live history report: BILI_ACCESS_KEY is not set');
  } else if (!allowWrite) {
    print(
      'SKIP live history report: set BILI_ALLOW_HISTORY_WRITE=1 to actually '
      'write one history entry',
    );
  } else {
    final live = HistoryReportParams.app(
      aid: 2,
      cid: 1,
      durationSec: 120,
      progressSec: 30,
      type: 3,
      deviceTs: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      startTs: DateTime.now().millisecondsSinceEpoch ~/ 1000 - 10,
      ts: DateTime.now().millisecondsSinceEpoch ~/ 1000,
      accessKey: accessKey,
    );
    final client = HttpClient();
    try {
      final request = await client.postUrl(
        Uri.parse('https://api.bilibili.com/x/v2/history/report'),
      );
      for (final entry in HistoryReportParams.headers.entries) {
        request.headers.set(entry.key, entry.value);
      }
      request.headers.contentType = ContentType(
        'application',
        'x-www-form-urlencoded',
      );
      request.write(
        Uri(
          queryParameters: {
            for (final entry in live.entries) entry.key: '${entry.value}',
          },
        ).query,
      );
      final response = await request.close();
      final body = await response.transform(utf8.decoder).join();
      final json = jsonDecode(body) as Map;
      print('history report code=${json['code']} message=${json['message']}');
      _check(json['code'] == 0, 'live history report must return code=0');
    } finally {
      client.close(force: true);
    }
  }

  print('PASS history_report_params');
}

String _sign(
  Map<String, dynamic> params, {
  required String appKey,
  required String appSec,
}) {
  final values = <String, String>{
    for (final entry in params.entries)
      if (entry.key != 'sign') entry.key: '${entry.value}',
  };
  values['appkey'] = appKey;
  final keys = values.keys.toList()..sort();
  final query = keys
      .map((key) => '$key=${Uri.encodeQueryComponent(values[key]!)}')
      .join('&');
  return md5.convert(utf8.encode('$query$appSec')).toString();
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}
