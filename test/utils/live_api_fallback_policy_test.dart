// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/live_api_fallback_policy.dart';

void main() {
  _expect(
    shouldFallbackLiveFeed(
      appSuccess: true,
      moduleSelect: false,
      hasCards: false,
      hasTopContent: true,
    ),
    'empty feed must fall back',
  );
  final payload = extractWebLiveList({
    'code': 0,
    'data': {
      'count': '20',
      'list': [
        {'roomid': '1', 'uid': '2', 'title': 'x'},
      ],
    },
  });
  _expect(payload != null && payload.cards.length == 1, 'list must parse');
  _expect(
    payload!.cards.single['roomid'] == 1 && payload.cards.single['uid'] == 2,
    'string ids must normalize',
  );
  final areas = extractWebAreaItems({
    'code': 0,
    'data': [
      {'id': 1, 'name': '娱乐', 'parent_id': 0},
    ],
  });
  _expect(areas?.single['name'] == '娱乐', 'area must normalize');
  print('PASS live_api_fallback_policy_test');
}

void _expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}
