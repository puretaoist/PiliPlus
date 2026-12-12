/// 推荐重排的纯 Dart 策略层。
///
/// 这一层不依赖 Flutter、Hive 或具体模型：输入是下标与回调，输出是下标
/// 顺序。这样 `dart.exe`（没有 Flutter SDK）也能直接跑回归脚本，验证的
/// 就是线上同一份算法，而不是脚本里另抄的一份。
///
/// 保守原则：先按改动前的算法算一遍；只有结果里真的出现「同一 UP 连续」
/// 或「同一分区过密」时才启用疲劳/多样性修正，否则原样返回旧结果。
abstract final class RcmdResortPolicy {
  /// 关注的 UP：明显提权
  static const double followedBonus = 3.0;

  /// 已看完（进度到达片尾）：明显降权
  static const double completedPenalty = -4.0;

  /// 看过一部分：轻微降权（可能还想继续看，不能压太狠）
  static const double openedPenalty = -1.0;

  /// 与「上一条」同 UP 的惩罚
  static const double adjacentSameMidPenalty = 4.0;

  /// 与「上一条」同分区的惩罚（弱于同 UP：同分区连着看通常无所谓）
  static const double adjacentSameZonePenalty = 0.8;

  /// 单条最多位移（需求中的 MAX_SHIFT=3）。
  ///
  /// 只在触发疲劳/多样性修正时启用：窗口选择保证上移不超过 3，
  /// overdue 出队保证下移不超过 3。没有信号时直接返回旧算法结果，
  /// 首页顺序与改动前逐条一致。
  static const int maxShift = 3;

  /// 同一 UP 连续第 2 次出现的额外疲劳惩罚；第 3 次起线性递增。
  static const double fatigueStepPenalty = 0.6;

  /// 疲劳惩罚的额外上限，避免同一 UP 的连续条目被无限压低。
  static const double fatigueMaxExtraPenalty = 1.8;

  /// 最近 3 条里同一分区已出现 2 次时，再选该分区的密度惩罚。
  static const double zoneDensityPenalty = 0.3;

  /// 「已看完」判定：进度距片尾不足 5 秒。
  /// 时长未知时不做判断（`durationSec <= 0`）—— 宁可不动顺序。
  static bool isCompleted(int progressMs, int durationSec) {
    if (durationSec <= 0 || progressMs <= 0) return false;
    return durationSec * 1000 - progressMs <= 5000;
  }

  /// 计算重排后的下标顺序；不需要调整时返回 null。
  ///
  /// [midOf] / [followedOf] / [durationOf] / [progressOf] 按原始下标取字段；
  /// [zoneOf] 可为 null（web 推荐没有分区）。
  static List<int>? computeOrder({
    required int length,
    required int? Function(int index) midOf,
    required bool Function(int index) followedOf,
    required int Function(int index) durationOf,
    required int? Function(int index) progressOf,
    int? Function(int index)? zoneOf,
  }) {
    if (length < 2) return null;

    final mids = List<int?>.filled(length, null);
    final zones = List<int?>.filled(length, null);
    final scores = List<double>.filled(length, 0);
    final distinctMids = <int>{};
    final distinctZones = <int>{};

    for (var i = 0; i < length; i++) {
      final mid = midOf(i);
      mids[i] = mid;
      if (mid != null) distinctMids.add(mid);

      final zone = zoneOf?.call(i);
      zones[i] = zone;
      if (zone != null) distinctZones.add(zone);

      scores[i] = _score(
        followed: followedOf(i),
        durationSec: durationOf(i),
        progress: progressOf(i),
      );
    }

    // 整批只有一个 UP / 只有一个分区时，"错开"无处可去，只按分数排即可，
    // 否则邻接惩罚会在同分条目之间制造无意义的顺序抖动。
    final midSpreadable = distinctMids.length > 1;
    final zoneSpreadable = distinctZones.length > 1;

    // 1) 先按改动前的算法算一遍。没有疲劳/多样性信号时原样返回，
    //    保证「没有任何信号 → 输出顺序与改动前完全一致」。
    final legacy = _legacyOrder(
      length,
      scores,
      mids,
      zones,
      midSpreadable,
      zoneSpreadable,
    );
    final legacyOrder = legacy ?? List<int>.generate(length, (i) => i);
    final legacyFatigue = _fatigueScore(legacyOrder, mids);
    final legacyDensity = _zoneDensityScore(legacyOrder, zones);
    if (!midSpreadable || (legacyFatigue == 0 && legacyDensity == 0)) {
      return legacy;
    }

    // 2) 有信号才启用疲劳递增 + 分区密度 + MAX_SHIFT 位移约束。
    //    候选顺序只有在两项指标都不变差、且至少一项变好时才采用；
    //    否则退回旧结果，避免为了"多样性"破坏已验证的重排。
    final candidate = _constrainedOrder(
      length,
      scores,
      mids,
      zones,
      midSpreadable,
      zoneSpreadable,
    );
    final candidateFatigue = _fatigueScore(candidate, mids);
    final candidateDensity = _zoneDensityScore(candidate, zones);
    final noWorse =
        candidateFatigue <= legacyFatigue && candidateDensity <= legacyDensity;
    final better =
        candidateFatigue < legacyFatigue ||
        (candidateFatigue == legacyFatigue && candidateDensity < legacyDensity);
    if (!noWorse || !better) return legacy;

    for (var i = 0; i < candidate.length; i++) {
      if (candidate[i] != i) return candidate;
    }
    return null;
  }

  /// 改动前的贪心顺序，逐行保留原逻辑（含"顺序没变返回 null"）。
  static List<int>? _legacyOrder(
    int length,
    List<double> scores,
    List<int?> mids,
    List<int?> zones,
    bool midSpreadable,
    bool zoneSpreadable,
  ) {
    final remaining = List<int>.generate(length, (i) => i);
    final order = <int>[];
    int? lastMid;
    int? lastZone;

    while (remaining.isNotEmpty) {
      var bestPos = 0;
      var bestValue = double.negativeInfinity;
      for (var pos = 0; pos < remaining.length; pos++) {
        final index = remaining[pos];
        var value = scores[index];
        if (midSpreadable && lastMid != null && mids[index] == lastMid) {
          value -= adjacentSameMidPenalty;
        }
        final zone = zones[index];
        if (zoneSpreadable && lastZone != null && zone == lastZone) {
          value -= adjacentSameZonePenalty;
        }
        // 严格大于：等分保持原有相对顺序（稳定）
        if (value > bestValue) {
          bestValue = value;
          bestPos = pos;
        }
      }

      final picked = remaining.removeAt(bestPos);
      order.add(picked);
      lastMid = mids[picked];
      lastZone = zones[picked];
    }

    for (var i = 0; i < order.length; i++) {
      if (order[i] != i) return order;
    }
    // 顺序没变就不返回，让调用方完全跳过写入
    return null;
  }

  /// 带 MAX_SHIFT 位移约束的贪心顺序。
  ///
  /// - 上移：候选原始下标必须 <= 当前位置 + maxShift；
  /// - 下移：原始下标 + maxShift <= 当前位置的条目必须立即出队。
  ///
  /// 两者合起来保证最终位置与原始位置之差不超过 [maxShift]。
  static List<int> _constrainedOrder(
    int length,
    List<double> scores,
    List<int?> mids,
    List<int?> zones,
    bool midSpreadable,
    bool zoneSpreadable,
  ) {
    final remaining = List<int>.generate(length, (i) => i);
    final order = <int>[];
    int? lastMid;
    var sameMidRun = 0;
    int? lastZone;

    while (remaining.isNotEmpty) {
      final position = order.length;
      var pickPos = -1;

      // 再不放就会下移超过 MAX_SHIFT 的条目必须先出队。
      for (var pos = 0; pos < remaining.length; pos++) {
        if (remaining[pos] + maxShift <= position) {
          pickPos = pos;
          break;
        }
      }

      if (pickPos < 0) {
        var bestValue = double.negativeInfinity;
        for (var pos = 0; pos < remaining.length; pos++) {
          final index = remaining[pos];
          // 上移也不超过 MAX_SHIFT。
          if (index > position + maxShift) continue;

          var value = scores[index];

          final mid = mids[index];
          if (midSpreadable && lastMid != null && mid == lastMid) {
            final nextRun = sameMidRun + 1;
            var extra = fatigueStepPenalty * (nextRun - 1);
            if (extra > fatigueMaxExtraPenalty) {
              extra = fatigueMaxExtraPenalty;
            }
            value -= adjacentSameMidPenalty + extra;
          }

          final zone = zones[index];
          if (zoneSpreadable && zone != null) {
            if (lastZone != null && zone == lastZone) {
              value -= adjacentSameZonePenalty;
            }
            var recentSame = 0;
            for (
              var k = order.length - 1;
              k >= 0 && k >= order.length - 3;
              k--
            ) {
              if (zones[order[k]] == zone) recentSame++;
            }
            if (recentSame >= 2) value -= zoneDensityPenalty;
          }

          // 严格大于：等分保持原有相对顺序（稳定）
          if (value > bestValue) {
            bestValue = value;
            pickPos = pos;
          }
        }
      }

      // 兜底：理论上窗口内一定有候选（下标与位置同步推进），这里只保证
      // 即使出现意外也不会死循环或丢条目。
      if (pickPos < 0) pickPos = 0;

      final picked = remaining.removeAt(pickPos);
      order.add(picked);

      final mid = mids[picked];
      if (lastMid != null && mid == lastMid) {
        sameMidRun++;
      } else {
        sameMidRun = mid == null ? 0 : 1;
      }
      lastMid = mid;
      lastZone = zones[picked];
    }

    return order;
  }

  static double _score({
    required bool followed,
    required int durationSec,
    required int? progress,
  }) {
    var score = 0.0;
    if (followed) score += followedBonus;
    if (progress != null && progress > 0) {
      score += isCompleted(progress, durationSec)
          ? completedPenalty
          : openedPenalty;
    }
    return score;
  }

  /// 同一 UP 连续第 2/3/4... 次出现的疲劳总量（用于比较新旧顺序）。
  static double _fatigueScore(List<int> order, List<int?> mids) {
    var score = 0.0;
    var run = 0;
    for (var i = 1; i < order.length; i++) {
      final mid = mids[order[i]];
      if (mid != null && mid == mids[order[i - 1]]) {
        run++;
        var extra = fatigueStepPenalty * run;
        if (extra > fatigueMaxExtraPenalty) {
          extra = fatigueMaxExtraPenalty;
        }
        score += extra;
      } else {
        run = 0;
      }
    }
    return score;
  }

  /// 任意连续 4 条里同一分区出现 >=3 次的窗口数（分区密度）。
  static int _zoneDensityScore(List<int> order, List<int?> zones) {
    var score = 0;
    final counts = <int, int>{};
    for (var end = 3; end < order.length; end++) {
      counts.clear();
      for (var k = end - 3; k <= end; k++) {
        final zone = zones[order[k]];
        if (zone != null) counts[zone] = (counts[zone] ?? 0) + 1;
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
}
