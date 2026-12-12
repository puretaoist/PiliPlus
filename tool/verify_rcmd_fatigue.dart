// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/rcmd_resort_policy.dart';

/// 验证推荐重排新增的疲劳抑制 / 分区密度 / MAX_SHIFT 位移限制。
///
/// 直接跑（不需要 Flutter）：
///   dart.exe --packages=.dart_tool/package_config.json tool\verify_rcmd_fatigue.dart
///
/// 被测算法就是 lib/utils/rcmd_resort.dart 使用的 RcmdResortPolicy。
class _Item {
  _Item({
    required this.cid,
    required this.bvid,
    required this.idx,
    required this.mid,
    required this.tid,
    required this.duration,
    required this.followed,
  });

  final int cid;
  final String bvid;
  final int idx;
  final int mid;
  final int tid;
  final int duration;
  final bool followed;
}

var _pass = 0;
var _fail = 0;

void _check(String name, bool ok, [String detail = '']) {
  if (ok) {
    _pass++;
    print('  PASS  $name');
  } else {
    _fail++;
    print('  FAIL  $name  $detail');
  }
}

List<int>? _order(List<_Item> items, {Map<int, int> progress = const {}}) {
  return RcmdResortPolicy.computeOrder(
    length: items.length,
    midOf: (index) => items[index].mid,
    followedOf: (index) => items[index].followed,
    durationOf: (index) => items[index].duration,
    progressOf: (index) => progress[items[index].cid],
    zoneOf: (index) => items[index].tid,
  );
}

List<int>? _legacyOrder(List<_Item> items, Map<int, int> progress) {
  final length = items.length;
  if (length < 2) return null;

  double scoreOf(_Item item) {
    var score = 0.0;
    if (item.followed) score += RcmdResortPolicy.followedBonus;
    final p = progress[item.cid];
    if (p != null && p > 0) {
      score += RcmdResortPolicy.isCompleted(p, item.duration)
          ? RcmdResortPolicy.completedPenalty
          : RcmdResortPolicy.openedPenalty;
    }
    return score;
  }

  final scores = [for (final item in items) scoreOf(item)];
  final mids = {for (final item in items) item.mid};
  final zones = {for (final item in items) item.tid};
  final midSpreadable = mids.length > 1;
  final zoneSpreadable = zones.length > 1;

  final remaining = List<int>.generate(length, (i) => i);
  final order = <int>[];
  int? lastMid;
  int? lastZone;
  while (remaining.isNotEmpty) {
    var bestPos = 0;
    var bestValue = double.negativeInfinity;
    for (var pos = 0; pos < remaining.length; pos++) {
      final index = remaining[pos];
      final item = items[index];
      var value = scores[index];
      if (midSpreadable && lastMid != null && item.mid == lastMid) {
        value -= RcmdResortPolicy.adjacentSameMidPenalty;
      }
      if (zoneSpreadable && lastZone != null && item.tid == lastZone) {
        value -= RcmdResortPolicy.adjacentSameZonePenalty;
      }
      if (value > bestValue) {
        bestValue = value;
        bestPos = pos;
      }
    }
    final picked = remaining.removeAt(bestPos);
    order.add(picked);
    lastMid = items[picked].mid;
    lastZone = items[picked].tid;
  }
  for (var i = 0; i < order.length; i++) {
    if (order[i] != i) return order;
  }
  return null;
}

bool _isPermutation(List<int>? order, int length) {
  if (order == null || order.length != length) return false;
  final sorted = [...order]..sort();
  return sorted.toString() == List.generate(length, (i) => i).toString();
}

int _adjacentSameMid(List<int> order, List<_Item> items) {
  var count = 0;
  for (var i = 1; i < order.length; i++) {
    if (items[order[i]].mid == items[order[i - 1]].mid) count++;
  }
  return count;
}

double _fatigueScore(List<int> order, List<_Item> items) {
  var score = 0.0;
  var run = 0;
  for (var i = 1; i < order.length; i++) {
    if (items[order[i]].mid == items[order[i - 1]].mid) {
      run++;
      var extra = RcmdResortPolicy.fatigueStepPenalty * run;
      if (extra > RcmdResortPolicy.fatigueMaxExtraPenalty) {
        extra = RcmdResortPolicy.fatigueMaxExtraPenalty;
      }
      score += extra;
    } else {
      run = 0;
    }
  }
  return score;
}

List<_Item> _genericBatch(int length) => [
  for (var i = 0; i < length; i++)
    _Item(
      cid: 5000 + i,
      bvid: 'BV1fatigue$i',
      idx: 1792563274 - i,
      mid: 1000 + i,
      tid: i % 3 + 1,
      duration: 600,
      followed: false,
    ),
];

void main() {
  print('=== RcmdResort 疲劳抑制 / 多样性 / MAX_SHIFT 验证 ===\n');

  // 1) 无信号：必须与改动前完全一致（返回 null，调用方一个字都不改）。
  final plain = _genericBatch(20);
  _check('无信号时返回 null（顺序完全不变）', _order(plain) == null);
  _check(
    '无信号时与旧的贪心算法一致',
    _order(plain).toString() == _legacyOrder(plain, const {}).toString(),
  );

  // 2) 同 UP 连续：旧算法会保留 A A A B，新算法应把 B 插进去。
  final run = [
    _Item(
      cid: 1,
      bvid: 'BV1a',
      idx: 90,
      mid: 7,
      tid: 1,
      duration: 600,
      followed: true,
    ),
    _Item(
      cid: 2,
      bvid: 'BV1b',
      idx: 89,
      mid: 7,
      tid: 2,
      duration: 600,
      followed: true,
    ),
    _Item(
      cid: 3,
      bvid: 'BV1c',
      idx: 88,
      mid: 7,
      tid: 3,
      duration: 600,
      followed: true,
    ),
    _Item(
      cid: 4,
      bvid: 'BV1d',
      idx: 87,
      mid: 8,
      tid: 4,
      duration: 600,
      followed: true,
    ),
  ];
  final runProgress = {4: 600000};
  final runLegacy =
      _legacyOrder(run, runProgress) ?? List.generate(run.length, (i) => i);
  final runOrder = _order(run, progress: runProgress);
  _check('同 UP 连续时发生重排', runOrder != null, '$runOrder');
  _check(
    '同 UP 连续被拆开',
    runOrder != null &&
        _adjacentSameMid(runOrder, run) < _adjacentSameMid(runLegacy, run),
    '旧=$runLegacy 新=$runOrder',
  );
  _check('同 UP 批次不丢条目', _isPermutation(runOrder, run.length), '$runOrder');

  // 3) 位移上限：6 条同一 UP + 2 条别的 UP，旧算法会把它们提到最前。
  final shiftItems = [
    for (var i = 0; i < 6; i++)
      _Item(
        cid: i,
        bvid: 'BV1same$i',
        idx: 100 - i,
        mid: 7,
        tid: 4,
        duration: 600,
        followed: true,
      ),
    _Item(
      cid: 6,
      bvid: 'BV1x',
      idx: 94,
      mid: 106,
      tid: 1,
      duration: 600,
      followed: true,
    ),
    _Item(
      cid: 7,
      bvid: 'BV1y',
      idx: 93,
      mid: 107,
      tid: 2,
      duration: 600,
      followed: true,
    ),
  ];
  final shiftLegacy = _legacyOrder(shiftItems, const {})!;
  final shiftOrder = _order(shiftItems);
  _check('疲劳批次发生重排', shiftOrder != null, '$shiftOrder');
  _check('疲劳批次不丢条目', _isPermutation(shiftOrder, shiftItems.length));
  final shiftLegacyFatigue = _fatigueScore(shiftLegacy, shiftItems);
  final shiftResultFatigue = shiftOrder == null
      ? shiftLegacyFatigue
      : _fatigueScore(shiftOrder, shiftItems);
  _check(
    '疲劳总量未变差',
    shiftOrder != null && shiftResultFatigue <= shiftLegacyFatigue,
    '旧=$shiftLegacy 新=$shiftOrder 疲劳 $shiftLegacyFatigue→$shiftResultFatigue',
  );
  if (shiftOrder != null) {
    var maxShift = 0;
    for (var position = 0; position < shiftOrder.length; position++) {
      final shift = (shiftOrder[position] - position).abs();
      if (shift > maxShift) maxShift = shift;
    }
    _check(
      '单条位移 <= MAX_SHIFT(3)',
      maxShift <= RcmdResortPolicy.maxShift,
      'maxShift=$maxShift 顺序=$shiftOrder',
    );
  }

  // 4) 游标极值：idx 递减，重排前后 min/max 必须不变。
  final cursorItems = [
    for (var i = 0; i < 20; i++)
      _Item(
        cid: 900 + i,
        bvid: 'BV1cursor$i',
        idx: 1792563274 - i,
        mid: i < 5 ? 7 : 2000 + i,
        tid: i % 4 + 1,
        duration: 900,
        followed: i < 5,
      ),
  ];
  int cacheMax(List<_Item> items) =>
      items.map((e) => e.idx).reduce((a, b) => a > b ? a : b);
  int cacheMin(List<_Item> items) =>
      items.map((e) => e.idx).reduce((a, b) => a < b ? a : b);
  final newest = cacheMax(cursorItems);
  final oldest = cacheMin(cursorItems);
  final cursorOrder =
      _order(cursorItems) ?? List.generate(cursorItems.length, (i) => i);
  final reordered = [for (final index in cursorOrder) cursorItems[index]];
  _check(
    '重排前后 idx 最大极值不变',
    newest == cacheMax(reordered),
    '$newest vs ${cacheMax(reordered)}',
  );
  _check(
    '重排前后 idx 最小极值不变',
    oldest == cacheMin(reordered),
    '$oldest vs ${cacheMin(reordered)}',
  );
  _check('缓存的新游标仍是原始最大值', newest == 1792563274);
  _check('缓存的老游标仍是原始最小值', oldest == 1792563274 - 19);

  // 5) 确定性：同一输入两次结果一致（无随机性）。
  _check(
    '重复运行结果一致',
    _order(cursorItems).toString() == _order(cursorItems).toString(),
  );

  // 6) 旧脚本的大样本（20 条，偶数下标同一个 UP）：如果触发疲劳修正，
  //    位移仍必须 <=3；旧脚本里"已看完的必须沉到 15 名以后"的断言在
  //    MAX_SHIFT 下不再成立，这里只验证新约束本身。
  final big = [
    for (var i = 0; i < 20; i++)
      _Item(
        cid: i,
        bvid: 'BV1big$i',
        idx: 1792563274 - i,
        mid: i.isEven ? 5 : 100 + i,
        tid: i % 3,
        duration: 600,
        followed: i == 7 || i == 13,
      ),
  ];
  final bigProgress = {0: 600000, 1: 30000, 5: 600000};
  final bigLegacy = _legacyOrder(big, bigProgress);
  final bigOrder = _order(big, progress: bigProgress);
  final bigChanged =
      bigOrder != null && bigOrder.toString() != bigLegacy.toString();
  if (bigOrder != null && bigChanged) {
    _check('旧大样本仍是不丢条目的排列', _isPermutation(bigOrder, big.length));
    var maxShift = 0;
    for (var position = 0; position < bigOrder.length; position++) {
      final shift = (bigOrder[position] - position).abs();
      if (shift > maxShift) maxShift = shift;
    }
    _check(
      '旧大样本触发修正时位移仍 <=3',
      maxShift <= RcmdResortPolicy.maxShift,
      'maxShift=$maxShift 新=$bigOrder 旧=$bigLegacy',
    );
  } else {
    // 旧结果本身就有超过 3 位的位移；候选顺序没有同时改善疲劳/密度，
    // 保守起见退回旧结果（以现有已验证行为为准）。
    _check(
      '旧大样本未触发修正（与旧结果完全一致）',
      bigOrder.toString() == bigLegacy.toString(),
      '新=$bigOrder 旧=$bigLegacy',
    );
  }

  print('\n=== 通过 $_pass / 失败 $_fail ===');
  if (_fail > 0) throw StateError('$_fail failed');
}
