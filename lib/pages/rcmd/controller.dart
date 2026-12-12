import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/account_type.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/home/rcmd/interest_choose.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/pages/rcmd/interest_sheet.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/diag_log.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/network/bili_app_profile.dart';
import 'package:PiliPlus/utils/network/page_action_tracker.dart';
import 'package:PiliPlus/utils/playback_progress_store.dart';
import 'package:PiliPlus/utils/rcmd_resort.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_ui/material_ui.dart';

enum _RcmdTrigger {
  normal(0, true),
  interest(3, true),
  pullDown(6, true),
  pullUp(8, false);

  final int flush;
  final bool pull;
  const _RcmdTrigger(this.flush, this.pull);
}

class RcmdController extends CommonListController with RefreshImplMixin {
  late bool enableSaveLastData = Pref.enableSaveLastData;

  /// 可在设置页切换后立即生效，无需重启
  RcmdSource rcmdSource = Pref.rcmdSource;

  int? lastRefreshAt;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  _RcmdTrigger _trigger = _RcmdTrigger.normal;
  bool _loaded = false;
  int? _interestId;
  String? _interestResult;
  String? _interestPosIds;
  bool _isRefresh = true;
  bool _interestShown = false;

  /// 原始续推游标（必须在任何重排之前读取）。
  ///
  /// app 推荐接口的 `idx` 在同一页内**递减**，所以"刷新取首条、加载更多取末条"
  /// 依赖列表顺序。一旦我们在客户端重排，`list.first/last` 就不再是原始的首/末
  /// 条 —— 直接读会把错误的 idx 回传给服务端，导致反复拿到同一批内容或跳页。
  /// 因此这里单独缓存收到数据时的真实极值，重排只影响展示顺序。
  int? _idxNewest;
  int? _idxOldest;

  @override
  bool get isEnd => false;

  @override
  void onInit() {
    super.onInit();
    page = 0;
    queryData();
  }

  @override
  Future<void> queryData([bool isRefresh = true]) {
    _isRefresh = isRefresh;
    if (_loaded) {
      _trigger = isRefresh ? _RcmdTrigger.pullDown : _RcmdTrigger.pullUp;
    }
    _loaded = true;
    return super.queryData(isRefresh);
  }

  // 刷新取列表首条的 idx、加载更多取末条的 idx
  int _cursor({required bool first}) {
    if (rcmdSource == RcmdSource.app) {
      final cached = first ? _idxNewest : _idxOldest;
      if (cached != null) return cached;
    }
    final list = loadingState.value.dataOrNull;
    if (list == null || list.isEmpty) {
      return 0;
    }
    final item = first ? list.first : list.last;
    return item is RcmdVideoItemAppModel ? (item.idx ?? 0) : 0;
  }

  /// 记录本批数据的原始 idx 极值（重排前调用）
  void _cacheCursor(List dataList) {
    if (rcmdSource != RcmdSource.app) return;
    int? maxIdx;
    int? minIdx;
    for (final e in dataList) {
      if (e is! RcmdVideoItemAppModel) continue;
      final idx = e.idx;
      if (idx == null) continue;
      if (maxIdx == null || idx > maxIdx) maxIdx = idx;
      if (minIdx == null || idx < minIdx) minIdx = idx;
    }
    if (maxIdx != null) {
      // 刷新时取本批最大（最新）游标；加载更多不会更新它
      if (_isRefresh || _idxNewest == null || maxIdx > _idxNewest!) {
        _idxNewest = maxIdx;
      }
    }
    // 加载更多是向下推进，最小值每次都会被刷新
    if (minIdx != null) _idxOldest = minIdx;
  }

  @override
  Future<LoadingState> customGetData() async {
    // PiliPlus 的登录 access_key 绑定 HD appkey（114c...）。登录后走
    // `android_i`（HD 签名 + 手机推荐池），未登录才走纯匿名 `android`。
    var profile = BiliAppProfile.hd;
    if (!Pref.hdFeed) {
      final loggedIn = Accounts.get(AccountType.recommend).isLogin;
      if (!loggedIn) {
        profile = BiliAppProfile.app;
      } else if (await VideoHttp.appProfileAuthValid()) {
        profile = BiliAppProfile.appAuth;
      } else {
        // 验签失败时宁可留在 HD 保留个性化，也不静默降级成匿名。
        DiagLog.once('rcmd.appAuth.hdFallback', 'App 身份验签失败，本次使用 HD 推荐池');
      }
    }
    return switch (rcmdSource) {
      // app 接口靠 idx/flush/pull 续推，重排后必须用缓存的原始极值
      RcmdSource.app => VideoHttp.rcmdVideoListApp(
        idx: _cursor(first: _isRefresh),
        flush: _trigger.flush,
        pull: _trigger.pull,
        profile: profile,
        interestId: _interestId,
        interestResult: _interestResult,
        interestPosIds: _interestPosIds,
      ),
      // 桌面端：与官方 Windows 客户端一致，每次请求 30 条
      RcmdSource.desktop => VideoHttp.rcmdVideoList(
        freshIdx: page,
        ps: 30,
        desktop: true,
      ),
      RcmdSource.web => VideoHttp.rcmdVideoList(freshIdx: page, ps: 20),
    };
  }

  @override
  bool handleError(String? errMsg) {
    // enableSaveLastData 的语义是"失败时保留旧数据"；
    // 但首次加载/无旧数据时吞掉错误会让首页永远空白，此时应显示错误
    final hasData = loadingState.value.dataOrNull?.isNotEmpty == true;
    final keep = enableSaveLastData && hasData;
    DiagLog.log(
      'rcmd.error',
      '首页推荐请求失败：${keep ? '保留旧数据' : '无旧数据 → 直接显示错误'}'
          '（$errMsg）',
    );
    return keep;
  }

  @override
  bool customHandleResponse(bool isRefresh, Success response) {
    if (response.response case final RcmdFeedResult data) {
      final toast = data.toast;
      if (toast != null && toast.hasToast && toast.message.isNotEmpty) {
        SmartDialog.showToast(
          toast.message,
          displayTime: const Duration(seconds: 2),
        );
      }
      final interest = data.interestChoose;
      if (interest != null && !_interestShown && interest.items.isNotEmpty) {
        _interestShown = true;
        _showInterest(interest);
      }
    }
    return false;
  }

  @override
  List<RcmdVideoItemAppModel>? getDataList(dynamic response) {
    return response is RcmdFeedResult ? response.items : null;
  }

  void _showInterest(InterestChoose interest) {
    final context = Get.key.currentContext;
    if (context == null) {
      _interestShown = false;
      return;
    }
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      backgroundColor: ColorScheme.of(context).surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (_) => InterestSheet(
        data: interest,
        onConfirm: (id, result, posIds) {
          Navigator.of(context).pop();
          applyInterest(id: id, result: result, posIds: posIds);
        },
      ),
    );
  }

  @override
  void handleListResponse(List dataList) {
    // 游标必须在重排之前固定（见 _idxNewest 注释）
    _cacheCursor(dataList);

    // 本批新到的条数。下面可能把上次的内容拼到尾部，重排只能作用于这一段，
    // 否则会把已经显示过的旧内容也打乱，且会让「上次看到这里」标记错位
    final freshLength = dataList.length;

    if (enableSaveLastData && page == 0) {
      if (loadingState.value case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          if (savedRcmdTip) {
            lastRefreshAt = dataList.length;
          }
          if (response.length > 200) {
            // upstream bug 修复（行为等价）：take(50) 返回 Iterable<dynamic>，
            // 而 dataList 运行时是 List<RcmdVideoItemXxx>，addAll 触发集合类型
            // 检查抛异常 → loadingState 不更新 → 刷新失败（保留数据 >200 条时
            // 必现，真机日志已证实）。逐元素写入规避。
            for (final e in response.take(50)) {
              dataList.add(e);
            }
          } else {
            dataList.addAll(response);
          }
        }
      }
    }

    _resort(dataList, freshLength);

    if (_trigger == _RcmdTrigger.interest) {
      _interestId = null;
      _interestResult = null;
      _interestPosIds = null;
    }
  }

  /// 在客户端重排本批新内容（只在用户开启「推荐重排」时生效）
  void _resort(List dataList, int freshLength) {
    if (!RcmdResort.enabled) return;
    if (freshLength < 2 || freshLength > dataList.length) return;

    final batch = <BaseRcmdVideoItemModel>[];
    for (var i = 0; i < freshLength; i++) {
      final e = dataList[i];
      if (e is! BaseRcmdVideoItemModel) {
        // 首页出现非视频卡片时不做重排（不要在混合类型上猜顺序）
        DiagLog.once('rcmd.resort.skip', '首页推荐含非视频卡片，本轮跳过重排');
        return;
      }
      batch.add(e);
    }

    final order = RcmdResort.computeOrder(
      batch,
      progressMs: _progressOf,
      progressOfItem: _progressOfItem,
      zoneOf: RcmdResort.zoneOfItem,
    );
    if (order == null) return;

    final reordered = [for (final index in order) batch[index]];
    for (var i = 0; i < freshLength; i++) {
      dataList[i] = reordered[i];
    }
    // 不记成功日志：重排效果在界面上直接可见，且本项目约定只记失败/降级
  }

  /// 优先用条目自带的 bvid+cid 精确查 scoped key。
  static int? _progressOfItem(BaseRcmdVideoItemModel item) {
    final cid = item.cid;
    if (cid == null || cid <= 0) return null;
    final bvid = item.bvid;
    if (bvid != null && bvid.isNotEmpty) {
      return PlaybackProgressStorage.getFor(bvid: bvid, cid: cid);
    }
    return _progressOf(cid);
  }

  /// 只有 cid 时的有界兜底（最多扫描 4096 条 scoped 进度）。
  static int? _progressOf(int cid) =>
      PlaybackProgressStorage.getByCidSuffix(cid);

  @override
  Future<void> onRefresh() {
    page = 0;
    isEnd = false;
    PageActionTracker.instance.refresh();
    return queryData();
  }

  Future<void> applyInterest({
    required int id,
    required String result,
    required String posIds,
  }) {
    _interestId = id;
    _interestResult = result;
    _interestPosIds = posIds;
    _trigger = _RcmdTrigger.interest;
    page = 0;
    isEnd = false;
    _isRefresh = true;
    _idxNewest = null;
    _idxOldest = null;
    return super.queryData(true);
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}
