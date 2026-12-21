// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_api_fallback_policy.dart';

void main() {
  _verifyFallbackConditions();
  _verifyWebListNormalization();
  _verifyWebAreaNormalization();
  print('PASS live_api_fallback');
}

void _verifyFallbackConditions() {
  _expect(
    shouldFallbackLiveFeed(
      appSuccess: false,
      moduleSelect: false,
      hasCards: false,
      hasTopContent: false,
    ),
    'failed feed request must fall back',
  );
  _expect(
    shouldFallbackLiveFeed(
      appSuccess: true,
      moduleSelect: false,
      hasCards: false,
      hasTopContent: true,
    ),
    'empty feed cards must fall back even with top content',
  );
  _expect(
    !shouldFallbackLiveFeed(
      appSuccess: true,
      moduleSelect: true,
      hasCards: false,
      hasTopContent: true,
    ),
    'module-select response with top content must not be replaced',
  );
  _expect(
    shouldFallbackLiveSecondList(appSuccess: true, hasCards: false),
    'empty second-page response must fall back',
  );
  _expect(
    !shouldFallbackLiveAreaList(appSuccess: true, hasAreas: true),
    'non-empty area response must stay on app data',
  );
}

void _verifyWebListNormalization() {
  final payload = extractWebLiveList({
    'code': 0,
    'data': {
      'count': '45',
      'list': [
        {
          'roomid': '100',
          'uid': '7',
          'uname': 'up',
          'title': 'live',
          'cover': 'https://i0.hdslb.com/a.jpg',
          'area_v2_id': '86',
          'area_v2_parent_id': '2',
          'watched_show': 'bad-value',
        },
      ],
    },
  });
  _expect(payload != null, 'valid web payload must parse');
  _expect(payload!.count == 45, 'string count must normalize');
  final card = payload.cards.single;
  _expect(
    card['roomid'] == 100 &&
        card['uid'] == 7 &&
        card['area_v2_id'] == 86 &&
        card['area_v2_parent_id'] == 2,
    'numeric card fields must normalize to int',
  );
  _expect(
    card['watched_show'] == null,
    'malformed watched_show must be dropped instead of crashing parser',
  );
  _expect(
    extractWebLiveList({'code': -400, 'data': {}}) == null,
    'non-zero web response must be rejected',
  );
}

void _verifyWebAreaNormalization() {
  final items = extractWebAreaItems({
    'code': 0,
    'data': [
      {
        'id': '1',
        'name': '娱乐',
        'parent_id': '0',
        'pic': '',
      },
      {'id': 0, 'name': 'invalid'},
    ],
  });
  _expect(items != null && items.length == 1, 'invalid area rows must drop');
  _expect(
    items!.single['id'] == 1 &&
        items.single['name'] == '娱乐' &&
        items.single['parent_id'] == 0,
    'web root area must normalize for AreaItem',
  );
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
