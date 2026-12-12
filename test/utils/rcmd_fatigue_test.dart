// ignore_for_file: avoid_print

import 'package:PiliPlus/utils/rcmd_resort_policy.dart';

/// 守护「推荐重排」新增的疲劳抑制 / 多样性 / MAX_SHIFT 约束。
///
/// 这个文件不依赖 flutter_test（本机 `flutter test` 被 nativeapi 的 MSVC
/// 需求挡住），可以直接：
///   dart.exe --packages=.dart_tool/package_config.json test\utils\rcmd_fatigue_test.dart
///
/// 被测对象是 lib/utils/rcmd_resort_policy.dart —— 线上 RcmdResort 使用的
/// 同一份算法，不是脚本里另抄的一份。
class _Item {
  _Item({
    required this.cid,
    required this.mid,
    required this.zone,
    required this.idx,
    this.duration = 600,
    this.followed = false,
  });

  final int cid;
  final int mid;
  final int zone;
  final int idx;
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

List<int>? _order(
  List<_Item> items, {
  Map<int, int> progress = const {},
}) {
  return RcmdResortPolicy.computeOrder(
    length: items.length,
    midOf: (index) => items[index].mid,
    followedOf: (index) => items[index].followed,
    durationOf: (index) => items[index].duration,
    progressOf: (index) => progress[items[index].cid],
    zoneOf: (index) => items[index].zone,
  );
}

/// 改动前的算法镜像，只用于验证「无信号时输出完全一致」。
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
  final distinctMids = {for (final item in items) item.mid};
  final distinctZones = {for (final item in items) item.zone};
  final midSpreadable = distinctMids.length > 1;
  final zoneSpreadable = distinctZones.length > 1;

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
      if (zoneSpreadable && lastZone != null && item.zone == lastZone) {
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
    lastZone = items[picked].zone;
  }

  for (var i = 0; i < order.length; i++) {
    if (order[i] != i) return order;
  }
  return null;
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

int _densityScore(List<int> order, List<_Item> items) {
  var score = 0;
  final counts = <int, int>{};
  for (var end = 3; end < order.length; end++) {
    counts.clear();
    for (var k = end - 3; k <= end; k++) {
      final zone = items[order[k]].zone;
      counts[zone] = (counts[zone] ?? 0) + 1;
    }
    for (final count in counts.values) {
      if (count >= 3) {
        score++;
        break;
      }
    }
  }
  return score;
}

bool _isPermutation(List<int>? order, int length) {
  if (order == null || order.length != length) return false;
  final sorted = [...order]..sort();
  return sorted.toString() == List.generate(length, (i) => i).toString();
}

void main() {
  _noSignalKeepsLegacyOrder();
  _sameUpRunIsSplit();
  _shiftNeverExceedsMaxShift();
  _cursorExtremesSurvive();
  _deterministicAcrossRuns();
  _existingAdjacencyContractStillHolds();
  _randomizedLegacyEquality();

  print('\n=== 通过 $_pass / 失败 $_fail ===');
  if (_fail > 0) throw StateError('$_fail failed');
}

void _noSignalKeepsLegacyOrder() {
  final items = [
    for (var i = 0; i < 10; i++)
      _Item(cid: i, mid: 100 + i, zone: 10 + i, idx: 1000 - i),
  ];
  _check('没有任何信号时返回 null（顺序完全不动）', _order(items) == null);

  // 只有旧的「已关注」信号、没有疲劳/多样性信号：必须保持改动前的结果。
  final followed = [
    _Item(cid: 1, mid: 1, zone: 1, idx: 30),
    _Item(cid: 2, mid: 2, zone: 2, idx: 29),
    _Item(cid: 3, mid: 3, zone: 3, idx: 28, followed: true),
  ];
  final order = _order(followed);
  _check(
    '只有旧信号时沿用旧顺序（关注项提前）',
    order != null && order.toString() == '[2, 0, 1]',
    '$order',
  );
}

void _sameUpRunIsSplit() {
  // 3 条同一 UP（都关注），另 1 条别的 UP 但已看完（分数 -1）。
  // 旧算法会因等分保持 A A A B；新算法应把 B 插到中间。
  final items = [
    _Item(cid: 1, mid: 7, zone: 1, idx: 50, followed: true),
    _Item(cid: 2, mid: 7, zone: 2, idx: 49, followed: true),
    _Item(cid: 3, mid: 7, zone: 3, idx: 48, followed: true),
    _Item(cid: 4, mid: 8, zone: 4, idx: 47, followed: true),
  ];
  final progress = {4: 600000};
  final legacy =
      _legacyOrder(items, progress) ?? List.generate(items.length, (i) => i);
  final result = _order(items, progress: progress);

  _check('有同 UP 连续信号时应重排', result != null, '$result');
  _check('结果是完整排列', _isPermutation(result, items.length), '$result');
  _check(
    '同 UP 连续被拆开（相邻对数下降）',
    result != null &&
        _adjacentSameMid(result, items) < _adjacentSameMid(legacy, items),
    'legacy=$legacy result=$result',
  );
}

void _shiftNeverExceedsMaxShift() {
  // 6 条同一 UP（都关注）+ 2 条别的 UP（都关注）：旧算法会把两条别的 UP
  // 直接提到最前（位移 6/7），新算法必须限制在 3 位以内。
  final items = [
    for (var i = 0; i < 6; i++)
      _Item(cid: i, mid: 7, zone: 4, idx: 100 - i, followed: true),
    _Item(cid: 6, mid: 106, zone: 1, idx: 94, followed: true),
    _Item(cid: 7, mid: 107, zone: 2, idx: 93, followed: true),
  ];
  final legacy = _legacyOrder(items, const {})!;
  final result = _order(items);

  _check('疲劳批次发生重排', result != null, '$result');
  _check('疲劳批次结果是完整排列', _isPermutation(result, items.length), '$result');
  final legacyFatigue = _fatigueScore(legacy, items);
  final legacyDensity = _densityScore(legacy, items);
  final resultFatigue = result == null
      ? legacyFatigue
      : _fatigueScore(result, items);
  final resultDensity = result == null
      ? legacyDensity
      : _densityScore(result, items);
  _check(
    '疲劳/分区密度至少一项改善且都不变差',
    result != null &&
        resultFatigue <= legacyFatigue &&
        resultDensity <= legacyDensity &&
        (resultFatigue < legacyFatigue || resultDensity < legacyDensity),
    'legacy=$legacy result=$result fatigue $legacyFatigue→$resultFatigue '
        'density $legacyDensity→$resultDensity',
  );
  if (result != null) {
    var maxShift = 0;
    for (var position = 0; position < result.length; position++) {
      final shift = (result[position] - position).abs();
      if (shift > maxShift) maxShift = shift;
    }
    _check(
      '单条位移 <= MAX_SHIFT(3)',
      maxShift <= RcmdResortPolicy.maxShift,
      'maxShift=$maxShift order=$result',
    );
  }
}

void _cursorExtremesSurvive() {
  // app 推荐 idx 在页内递减；重排只能换位置，不能改极值。
  final items = [
    for (var i = 0; i < 10; i++)
      _Item(
        cid: 500 + i,
        mid: i < 4 ? 7 : 100 + i,
        zone: i % 3 + 1,
        idx: 1792563274 - i,
        followed: i < 4,
      ),
  ];
  int? newest;
  int? oldest;
  for (final item in items) {
    if (newest == null || item.idx > newest) newest = item.idx;
    if (oldest == null || item.idx < oldest) oldest = item.idx;
  }

  final order = _order(items);
  final reordered = [
    for (final index in order ?? List.generate(10, (i) => i)) items[index],
  ];
  var afterNewest = reordered.first.idx;
  var afterOldest = reordered.first.idx;
  for (final item in reordered) {
    if (item.idx > afterNewest) afterNewest = item.idx;
    if (item.idx < afterOldest) afterOldest = item.idx;
  }

  _check('记录下来的最新游标不变', newest == afterNewest, '$newest vs $afterNewest');
  _check('记录下来的最旧游标不变', oldest == afterOldest, '$oldest vs $afterOldest');
}

void _deterministicAcrossRuns() {
  final items = [
    for (var i = 0; i < 12; i++)
      _Item(
        cid: i,
        mid: i < 5 ? 7 : 100 + i,
        zone: i % 4,
        idx: 900 - i,
        followed: i.isEven,
      ),
  ];
  final first = _order(items);
  final second = _order(items);
  _check('同一输入重复运行结果一致（无随机性）', first.toString() == second.toString());
}

void _existingAdjacencyContractStillHolds() {
  // 与 test/utils/rcmd_resort_test.dart 的既有断言保持一致：
  // 5 条同一 UP + 3 条别的 UP 时，同 UP 相邻对数必须 <=1。
  final items = [
    for (var i = 0; i < 5; i++)
      _Item(
        cid: i,
        mid: 7,
        zone: i % 2 + 1,
        idx: 200 - i,
        followed: true,
      ),
    for (var i = 5; i < 8; i++)
      _Item(
        cid: i,
        mid: 100 + i,
        zone: i % 2 + 1,
        idx: 200 - i,
        followed: true,
      ),
  ];
  final result = _order(items);
  _check('既有相邻契约：仍会重排', result != null, '$result');
  _check(
    '既有相邻契约：同 UP 相邻 <=1',
    result != null && _adjacentSameMid(result, items) <= 1,
    '$result',
  );

  final allSame = [
    for (var i = 0; i < 4; i++)
      _Item(cid: i, mid: 7, zone: i + 1, idx: 300 - i, followed: true),
  ];
  _check('既有契约：整批只有一个 UP 时不抖动', _order(allSame) == null);
}

void _randomizedLegacyEquality() {
  // 确定性伪随机（固定种子），覆盖大量组合：
  // 1) 没有疲劳/多样性信号时，新算法必须与旧算法逐条一致（含 null 语义）。
  // 2) 触发修正时，位移 <= 3，且疲劳/密度两项都不变差、至少一项变好。
  var seed = 123456789;
  int next() {
    seed = (seed * 1103515245 + 12345) & 0x7fffffff;
    return seed;
  }

  var unchanged = 0;
  var improved = 0;
  var violations = 0;

  for (var round = 0; round < 200; round++) {
    final length = 2 + next() % 22;
    final items = <_Item>[];
    for (var i = 0; i < length; i++) {
      final mid = next() % 5 == 0 ? 7 + next() % 3 : 100 + i;
      items.add(
        _Item(
          cid: i,
          mid: mid,
          zone: 1 + next() % 4,
          idx: 100000 - i,
          followed: next() % 5 == 0,
          duration: 60 + next() % 600,
        ),
      );
    }
    final progress = <int, int>{};
    for (final item in items) {
      if (next() % 4 == 0) {
        progress[item.cid] = next().isEven
            ? item.duration * 1000
            : item.duration * 1000 ~/ 2;
      }
    }

    final legacy = _legacyOrder(items, progress);
    final legacyOrder = legacy ?? List.generate(length, (i) => i);
    final legacyFatigue = _fatigueScore(legacyOrder, items);
    final legacyDensity = _densityScore(legacyOrder, items);
    final result = _order(items, progress: progress);

    if (legacyFatigue == 0 && legacyDensity == 0) {
      if (result.toString() != legacy.toString()) violations++;
      unchanged++;
      continue;
    }

    if (result == null || result.toString() == legacy.toString()) {
      continue;
    }
    improved++;

    if (!_isPermutation(result, length)) {
      violations++;
      continue;
    }
    for (var position = 0; position < result.length; position++) {
      if ((result[position] - position).abs() > RcmdResortPolicy.maxShift) {
        violations++;
        break;
      }
    }
    final fatigue = _fatigueScore(result, items);
    final density = _densityScore(result, items);
    final noWorse = fatigue <= legacyFatigue && density <= legacyDensity;
    final better = fatigue < legacyFatigue || density < legacyDensity;
    if (!noWorse || !better) violations++;
  }

  _check(
    '200 组伪随机批次：无信号时与旧算法完全一致',
    violations == 0,
    'violations=$violations unchanged=$unchanged improved=$improved',
  );
  _check('随机批次确实覆盖了无信号场景', unchanged > 0, 'unchanged=$unchanged');
}

int _adjacentSameMid(List<int> order, List<_Item> items) {
  var count = 0;
  for (var i = 1; i < order.length; i++) {
    if (items[order[i]].mid == items[order[i - 1]].mid) count++;
  }
  return count;
}
