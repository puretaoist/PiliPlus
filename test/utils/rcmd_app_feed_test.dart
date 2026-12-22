// ignore_for_file: avoid_print

import 'package:PiliPlus/models/common/rcmd_app_trigger.dart';
import 'package:PiliPlus/utils/rcmd_app_feed_policy.dart';
import 'package:PiliPlus/utils/rcmd_app_request.dart';

class _IndexedTestItem implements RcmdIndexedItem {
  _IndexedTestItem(this.bvid, this.rcmdIdx);

  final String? bvid;
  @override
  final int? rcmdIdx;
}

void _check(bool condition, String message) {
  if (!condition) {
    throw StateError(message);
  }
}

void _eq(Object? actual, Object? expected, String message) {
  if (actual != expected) {
    throw StateError('$message: expected $expected, got $actual');
  }
}

String? _bvidOf(dynamic item) => (item as _IndexedTestItem).bvid;

List<String> _bvids(List<_IndexedTestItem> items) {
  return [for (final item in items) item.bvid ?? '<null>'];
}

void _testParseIdx() {
  _eq(RcmdAppFeedPolicy.parseIdx(1797933096), 1797933096, 'int idx');
  _eq(RcmdAppFeedPolicy.parseIdx('1797933095'), 1797933095, 'string idx');
  _eq(RcmdAppFeedPolicy.parseIdx(12.9), 12, 'num idx');
  _eq(RcmdAppFeedPolicy.parseIdx('bad'), null, 'invalid idx');
}

void _testCursor() {
  final items = <_IndexedTestItem>[
    _IndexedTestItem('BV1first', null),
    _IndexedTestItem('BV1new', 1797933096),
    _IndexedTestItem('BV1old', 1797933087),
    _IndexedTestItem('BV1last', null),
  ];
  _eq(RcmdAppFeedPolicy.cursor(items, newest: true), 1797933096, 'newest');
  _eq(RcmdAppFeedPolicy.cursor(items, newest: false), 1797933087, 'oldest');
  _eq(RcmdAppFeedPolicy.cursor(const [], newest: true), 0, 'empty cursor');
  _eq(
    RcmdAppFeedPolicy.lastIdx([
      _IndexedTestItem('BV1new', 100),
      _IndexedTestItem('BV1last', null),
    ]),
    100,
    'last idx skips missing',
  );
}

void _testDedupe() {
  final current = <_IndexedTestItem>[
    _IndexedTestItem('BV1a', 100),
    _IndexedTestItem('BV1b', 99),
  ];
  final incoming = <_IndexedTestItem>[
    _IndexedTestItem('BV1b', 99),
    _IndexedTestItem('BV1c', 98),
    _IndexedTestItem('BV1c', 98),
  ];
  final result = RcmdAppFeedPolicy.dedupeAgainstCurrent(
    current: current,
    incoming: incoming,
    bvidOf: _bvidOf,
  );
  _eq(_bvids(result).join(','), 'BV1c', 'dedupe against current and batch');
}

void _testMergeRefresh() {
  final existing = <_IndexedTestItem>[
    _IndexedTestItem('BV1old0', 100),
    _IndexedTestItem('BV1old1', 99),
    _IndexedTestItem('BV1old2', 98),
  ];
  final incoming = <_IndexedTestItem>[
    _IndexedTestItem('BV1new', 101),
    _IndexedTestItem('BV1old1', 99),
  ];
  final merged = RcmdAppFeedPolicy.mergeRefresh(
    existing: existing,
    incoming: incoming,
    bvidOf: _bvidOf,
    saveLastData: true,
  );
  _eq(merged.freshLength, 2, 'fresh length');
  _eq(
    _bvids(merged.items).join(','),
    'BV1new,BV1old1,BV1old0,BV1old2',
    'refresh merge dedupe',
  );

  final noSave = RcmdAppFeedPolicy.mergeRefresh(
    existing: existing,
    incoming: incoming,
    bvidOf: _bvidOf,
    saveLastData: false,
  );
  _eq(
    _bvids(noSave.items).join(','),
    'BV1new,BV1old1',
    'refresh without old data',
  );

  final emptyFresh = RcmdAppFeedPolicy.mergeRefresh(
    existing: existing,
    incoming: const <_IndexedTestItem>[],
    bvidOf: _bvidOf,
    saveLastData: true,
  );
  _eq(emptyFresh.freshLength, 0, 'empty fresh length');
  _eq(
    _bvids(emptyFresh.items).join(','),
    'BV1old0,BV1old1,BV1old2',
    'preserve old on empty fresh',
  );

  final largeExisting = <_IndexedTestItem>[
    for (var i = 0; i < 205; i++) _IndexedTestItem('BV1old$i', i),
  ];
  final capped = RcmdAppFeedPolicy.mergeRefresh(
    existing: largeExisting,
    incoming: [_IndexedTestItem('BV1new', 999)],
    bvidOf: _bvidOf,
    saveLastData: true,
  );
  _eq(capped.items.length, 51, 'old data capped at 50');
  _eq(capped.items.first.bvid, 'BV1new', 'new item first');
}

void _testRequestParams() {
  void verify({
    required RcmdAppTrigger trigger,
    required bool bbs,
    required bool login,
    required int flush,
    required String pull,
    required String openEvent,
    required int loginEvent,
  }) {
    final params = RcmdAppRequestBuilder.build(
      idx: 1234,
      trigger: trigger,
      useBbsParams: bbs,
      loggedIn: login,
      deviceName: 'device-x',
    );
    _eq(params['idx'], 1234, '${trigger.name}/$bbs idx');
    _eq(params['flush'], flush, '${trigger.name}/$bbs flush');
    _eq(params['pull'], pull, '${trigger.name}/$bbs pull');
    _eq(params['open_event'], openEvent, '${trigger.name}/$bbs open_event');
    _eq(params['login_event'], loginEvent, '${trigger.name}/$bbs login_event');
    _check(!params.containsKey('access_key'), 'must not add access_key');
  }

  for (final bbs in [false, true]) {
    verify(
      trigger: RcmdAppTrigger.initial,
      bbs: bbs,
      login: true,
      flush: 0,
      pull: 'true',
      openEvent: 'cold',
      loginEvent: 2,
    );
    verify(
      trigger: RcmdAppTrigger.initial,
      bbs: bbs,
      login: false,
      flush: 0,
      pull: 'true',
      openEvent: 'cold',
      loginEvent: 1,
    );
    verify(
      trigger: RcmdAppTrigger.refresh,
      bbs: bbs,
      login: true,
      flush: 6,
      pull: 'true',
      openEvent: 'hot',
      loginEvent: 0,
    );
    verify(
      trigger: RcmdAppTrigger.loadMore,
      bbs: bbs,
      login: true,
      flush: 8,
      pull: 'false',
      openEvent: 'hot',
      loginEvent: 0,
    );
  }
}

void main() {
  _testParseIdx();
  _testCursor();
  _testDedupe();
  _testMergeRefresh();
  _testRequestParams();
  print('PASS rcmd_app_feed_test');
}
