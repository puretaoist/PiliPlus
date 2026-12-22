import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/video.dart';
import 'package:PiliPlus/models/common/rcmd_app_trigger.dart';
import 'package:PiliPlus/models/common/rcmd_source.dart';
import 'package:PiliPlus/models/home/rcmd/result.dart';
import 'package:PiliPlus/models/model_rec_video_item.dart';
import 'package:PiliPlus/pages/common/common_controller.dart'
    show RefreshImplMixin;
import 'package:PiliPlus/pages/common/common_list_controller.dart';
import 'package:PiliPlus/utils/diag_log.dart';
import 'package:PiliPlus/utils/extension/scroll_controller_ext.dart';
import 'package:PiliPlus/utils/network/page_action_tracker.dart';
import 'package:PiliPlus/utils/rcmd_app_feed_policy.dart';
import 'package:PiliPlus/utils/storage_pref.dart';

class RcmdController extends CommonListController with RefreshImplMixin {
  late bool enableSaveLastData = Pref.enableSaveLastData;

  /// 可在设置页切换后立即生效，无需重启
  RcmdSource rcmdSource = Pref.rcmdSource;

  int? lastRefreshAt;
  late bool savedRcmdTip = Pref.savedRcmdTip;

  bool _isRefresh = true;
  bool _appUseWebFallback = false;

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
    return super.queryData(isRefresh);
  }

  @override
  Future<LoadingState> customGetData() {
    return switch (rcmdSource) {
      RcmdSource.app => _getAppData(),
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
  List? getDataList(dynamic response) {
    if (response is RcmdAppFeedResult) {
      return response.items;
    }
    final list = super.getDataList(response);
    if (list == null) return null;
    return <BaseRcmdVideoItemModel>[
      for (final item in list)
        if (item is BaseRcmdVideoItemModel) item,
    ];
  }

  RcmdAppTrigger get _appTrigger {
    if (!_isRefresh) {
      return RcmdAppTrigger.loadMore;
    }
    final hasData = loadingState.value.dataOrNull?.isNotEmpty == true;
    return hasData ? RcmdAppTrigger.refresh : RcmdAppTrigger.initial;
  }

  int _appCursor(RcmdAppTrigger trigger) {
    if (trigger == RcmdAppTrigger.initial) {
      return 0;
    }
    final list = loadingState.value.dataOrNull;
    if (list == null || list.isEmpty) {
      return 0;
    }
    return RcmdAppFeedPolicy.cursor(
      list,
      newest: trigger == RcmdAppTrigger.refresh,
    );
  }

  Future<LoadingState> _getAppData() async {
    final trigger = _appTrigger;
    final requestIdx = _appCursor(trigger);
    if (trigger == RcmdAppTrigger.loadMore && _appUseWebFallback) {
      return _fallbackToWeb(
        trigger,
        requestIdx,
        '沿用 Web 回退',
        logReuse: true,
      );
    }

    const maxAttempts = 3;
    var cursor = requestIdx;
    var fallbackReason = '空结果';
    for (var attempt = 1; attempt <= maxAttempts; attempt++) {
      final res = await VideoHttp.rcmdVideoListApp(
        idx: cursor,
        trigger: trigger,
      );
      final feed = switch (res) {
        Success(:final response) => response,
        Error() || Loading() => null,
      };
      if (feed == null) {
        final errMsg = res is Error ? res.errMsg : null;
        fallbackReason = '请求失败：${errMsg ?? '未知错误'}';
        break;
      }

      var items = feed.items;
      if (trigger == RcmdAppTrigger.loadMore) {
        items = RcmdAppFeedPolicy.dedupeAgainstCurrent(
          current: loadingState.value.dataOrNull ?? const [],
          incoming: items,
          bvidOf: _bvidOf,
        );
      }
      if (items.isNotEmpty) {
        _appUseWebFallback = false;
        return Success(
          RcmdAppFeedResult(
            items: items,
            rawCount: feed.rawCount,
            rawFirstIdx: feed.rawFirstIdx,
            rawLastIdx: feed.rawLastIdx,
          ),
        );
      }

      fallbackReason = feed.items.isEmpty ? '过滤后为空' : '整页重复';
      final nextCursor =
          feed.rawLastIdx ?? RcmdAppFeedPolicy.lastIdx(feed.items);
      if (trigger == RcmdAppTrigger.loadMore &&
          attempt < maxAttempts &&
          nextCursor != null &&
          nextCursor != cursor) {
        DiagLog.log(
          'rcmd.loadMore.retry',
          '推荐加载更多$fallbackReason，使用新游标重试：'
              'attempt=${attempt + 1} from=$cursor to=$nextCursor',
        );
        cursor = nextCursor;
        continue;
      }
      break;
    }
    return _fallbackToWeb(trigger, cursor, fallbackReason);
  }

  Future<LoadingState> _fallbackToWeb(
    RcmdAppTrigger trigger,
    int appIdx,
    String reason, {
    bool logReuse = false,
  }) async {
    final freshIdx = trigger == RcmdAppTrigger.loadMore ? page : 0;
    final res = await VideoHttp.rcmdVideoList(freshIdx: freshIdx, ps: 20);
    if (res case Success(:final response)) {
      final items = <BaseRcmdVideoItemModel>[...response];
      final result = trigger == RcmdAppTrigger.loadMore
          ? RcmdAppFeedPolicy.dedupeAgainstCurrent(
              current: loadingState.value.dataOrNull ?? const [],
              incoming: items,
              bvidOf: _bvidOf,
            )
          : items;
      if (trigger == RcmdAppTrigger.loadMore && result.isEmpty) {
        page++;
      }
      _appUseWebFallback = true;
      if (logReuse) {
        DiagLog.log(
          'rcmd.fallback.web.reuse',
          '继续使用 Web 推荐回退：trigger=${trigger.name} '
              'freshIdx=$freshIdx raw=${response.length} kept=${result.length}',
          maxTimes: 2,
        );
      } else {
        DiagLog.log(
          'rcmd.fallback.web',
          'App 推荐$reason，已回退 Web：trigger=${trigger.name} '
              'appIdx=$appIdx freshIdx=$freshIdx '
              'raw=${response.length} kept=${result.length}',
        );
      }
      return Success(
        RcmdAppFeedResult(
          items: result,
          rawCount: response.length,
        ),
      );
    }

    DiagLog.log(
      'rcmd.fallback.web.fail',
      'App 推荐$reason，Web 回退也失败：trigger=${trigger.name} '
          'appIdx=$appIdx freshIdx=$freshIdx',
    );
    return res;
  }

  static String? _bvidOf(dynamic item) {
    return item is BaseRcmdVideoItemModel ? item.bvid : null;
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
  void handleListResponse(List dataList) {
    if (rcmdSource == RcmdSource.app) {
      _handleAppListResponse(dataList);
      return;
    }
    if (enableSaveLastData && page == 0) {
      if (loadingState.value case Success(:final response)) {
        if (response != null && response.isNotEmpty) {
          final incoming = <BaseRcmdVideoItemModel>[];
          for (final item in dataList) {
            if (item is BaseRcmdVideoItemModel) {
              incoming.add(item);
            }
          }
          final merged = RcmdAppFeedPolicy.mergeRefresh(
            existing: response,
            incoming: incoming,
            bvidOf: _bvidOf,
            saveLastData: true,
          );
          if (savedRcmdTip && merged.freshLength > 0) {
            lastRefreshAt = merged.freshLength;
          }
          dataList
            ..clear()
            ..addAll(merged.items);
        }
      }
    }
  }

  void _handleAppListResponse(List dataList) {
    final existing = loadingState.value.dataOrNull ?? const [];
    final isRefresh = page == 0;
    final incoming = <BaseRcmdVideoItemModel>[];
    for (final item in dataList) {
      if (item is BaseRcmdVideoItemModel) {
        incoming.add(item);
      }
    }

    final List<BaseRcmdVideoItemModel> result;
    if (isRefresh) {
      final merged = RcmdAppFeedPolicy.mergeRefresh(
        existing: existing,
        incoming: incoming,
        bvidOf: _bvidOf,
        saveLastData: enableSaveLastData,
      );
      if (enableSaveLastData &&
          existing.isNotEmpty &&
          merged.freshLength > 0 &&
          savedRcmdTip) {
        lastRefreshAt = merged.freshLength;
      }
      result = merged.items;
    } else {
      result = RcmdAppFeedPolicy.dedupeAgainstCurrent(
        current: existing,
        incoming: incoming,
        bvidOf: _bvidOf,
      );
    }

    dataList
      ..clear()
      ..addAll(result);
  }

  @override
  Future<void> onRefresh() {
    page = 0;
    isEnd = false;
    _appUseWebFallback = false;
    PageActionTracker.instance.refresh();
    return queryData();
  }

  void toTopAndRefresh() {
    scrollController.jumpToTop();
    showRefresh();
  }
}
