import 'dart:async' show StreamSubscription, Timer;
import 'dart:math' as math;

import 'package:PiliPlus/common/widgets/dialog/simple_dialog_option.dart';
import 'package:PiliPlus/common/widgets/progress_bar/segment_progress_bar.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/http/sponsor_block.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_model.dart';
import 'package:PiliPlus/models/common/sponsor_block/segment_type.dart';
import 'package:PiliPlus/models/common/sponsor_block/skip_type.dart';
import 'package:PiliPlus/models_new/sponsor_block/segment_item.dart';
import 'package:PiliPlus/utils/duration_utils.dart';
import 'package:PiliPlus/utils/sponsor_segment_policy.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:easy_debounce/easy_throttle.dart';
import 'package:flutter/foundation.dart' show kDebugMode;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';

mixin BlockConfigMixin {
  late final pgcSkipType = Pref.pgcSkipType;
  late final enablePgcSkip = pgcSkipType != SkipType.disable;
  late final enableSponsorBlock = Pref.enableSponsorBlock;
  late final enableBlock = enableSponsorBlock || enablePgcSkip;
  late final blockColor = Pref.blockColor;
  late final blockLimit = Pref.blockLimit * 1000;
  late final blockSettings = Pref.blockSettings;
  late final enableList = blockSettings
      .where((item) => item.second != SkipType.disable)
      .map((item) => item.first.name)
      .toSet();

  Color _getColor(SegmentType segment) => blockColor[segment.index];
}

mixin BlockMixin on GetxController {
  int? _lastBlockPos;
  BlockConfigMixin get blockConfig;
  StreamSubscription<Duration>? _blockListener;
  StreamSubscription<Duration>? get blockListener => _blockListener;
  late final List<SegmentModel> _segmentList = <SegmentModel>[];
  late final List<SegmentModel> _skipSegmentList = <SegmentModel>[];
  final SponsorSkipSession _skipSession = SponsorSkipSession();
  late final RxList<Segment> segmentProgressList = <Segment>[].obs;

  Timer? _skipTimer;
  bool _isSkipping = false;
  late final listKey = GlobalKey<AnimatedListState>();
  late final List<Object> listData = [];

  RxString? get videoLabel => null;
  Player? get player;
  bool get autoPlay;
  int? get timeLength;
  bool get preInitPlayer;
  int get currPosInMilliseconds;
  bool get isFullScreen => false;

  bool get isUgc;
  bool get isFileSource => false;
  late final isBlock = isUgc || !blockConfig.enablePgcSkip;

  Future<void> querySponsorBlock({
    required String bvid,
    required int cid,
  }) async {
    resetBlock();

    final result = await SponsorBlock.getSkipSegments(bvid: bvid, cid: cid);
    switch (result) {
      case Success<List<SegmentItemModel>>(:final response):
        handleSBData(response);
      case Error(:final code) when code != 404:
        if (kDebugMode) {
          result.toast();
        }
      default:
    }
  }

  Future<void> initSkip() async {
    if (isClosed) return;
    if (_skipSegmentList.isNotEmpty) {
      _blockListener?.cancel();
      await player?.stream.buffer.first;
      if (isClosed) return;
      _blockListener = player?.stream.position.listen(_onPosChanged);
    }
  }

  void _onPosChanged(Duration position) {
    final currentPos = position.inSeconds;
    if (currentPos != _lastBlockPos) {
      _lastBlockPos = currentPos;
      final msPos = position.inMilliseconds;
      for (SegmentModel item in _skipSegmentList) {
        // if (kDebugMode) {
        //   debugPrint(
        //       '${position.inSeconds},,${item.segment.first},,${item.segment.second},,${item.skipType.name},,${item.hasSkipped}');
        // }
        if (msPos >= item.segment.$1 && msPos < item.segment.$2) {
          if (!_skipSession.isSuppressed(_segmentKey(item))) {
            switch (item.skipType) {
              case SkipType.alwaysSkip:
                onSkip(item, fromPositionMs: msPos);
                break;
              case SkipType.skipOnce:
                if (!item.hasSkipped) {
                  _markSkippedOnce(item);
                  onSkip(item, fromPositionMs: msPos);
                }
                break;
              case SkipType.skipManually:
                if (!item.hasSkipped) {
                  item.hasSkipped = true;
                  onAddItem(item);
                }
                break;
              default:
                break;
            }
          }
          break;
        } else {
          switch (item.skipType) {
            case .skipManually:
              item.hasSkipped = false;
            default:
          }
        }
      }
    }
  }

  SponsorSegmentKey _segmentKey(SegmentModel item) => SponsorSegmentKey(
    startMs: item.segment.$1,
    endMs: item.segment.$2,
    category: item.segmentType.name,
  );

  void _markSkippedOnce(SegmentModel item) {
    item.hasSkipped = true;
    for (final source in _segmentList) {
      if (source.segment.$1 < item.segment.$2 &&
          item.segment.$1 < source.segment.$2) {
        source.hasSkipped = true;
      }
    }
  }

  SegmentModel _mergedHostOf(SegmentModel item) {
    for (final merged in _skipSegmentList) {
      if (merged.segment.$1 <= item.segment.$1 &&
          item.segment.$1 < merged.segment.$2) {
        return merged;
      }
    }
    return item;
  }

  void _rebuildSkipSegments() {
    final merged = mergeSponsorSegments<SegmentModel>(
      _segmentList.map(
        (item) => SponsorSegmentInput<SegmentModel>(
          item: item,
          startMs: item.segment.$1,
          endMs: item.segment.$2,
          category: item.segmentType.name,
        ),
      ),
    );
    _skipSegmentList
      ..clear()
      ..addAll(
        merged.map((segment) {
          final first = segment.item;
          final model = segment.sources.length == 1
              ? first
              : SegmentModel(
                  uuid: first.uuid,
                  segmentType: first.segmentType,
                  segment: (segment.startMs, segment.endMs),
                  skipType: _mergedSkipType(first, segment.lengthMs),
                );
          if (segment.sources.any((source) => source.item.hasSkipped)) {
            model.hasSkipped = true;
          }
          return model;
        }),
      );
  }

  SkipType _mergedSkipType(SegmentModel first, int lengthMs) {
    if (!isBlock) return first.skipType;
    final skipType = blockConfig.blockSettings[first.segmentType.index].second;
    if (skipType != SkipType.showOnly && lengthMs < blockConfig.blockLimit) {
      return SkipType.showOnly;
    }
    return skipType;
  }

  void handleSBData(List<SegmentItemModel> list) {
    if (isClosed) return;

    if (list.isNotEmpty) {
      try {
        final duration = list.first.videoDuration ?? timeLength!;
        // segmentList
        _segmentList.addAll(
          list
              .where(
                (item) =>
                    blockConfig.enableList.contains(item.category) &&
                    item.segment[1] >= item.segment[0],
              )
              .map(
                (item) {
                  final segmentModel = SegmentModel.fromItemModel(
                    item,
                    isBlock ? blockConfig : null,
                  );
                  if (segmentModel.segment == const (0, 0)) {
                    videoLabel?.value +=
                        '${videoLabel!.value.isNotEmpty ? '/' : ''}${segmentModel.segmentType.title}';
                  }

                  return segmentModel;
                },
              ),
        );
        _rebuildSkipSegments();

        // _segmentProgressList
        segmentProgressList
          ..clear()
          ..addAll(
            _skipSegmentList.map((e) {
              double start = (e.segment.$1 / duration).clamp(0.0, 1.0);
              double end = (e.segment.$2 / duration).clamp(0.0, 1.0);
              return Segment(
                start: start,
                end: end,
                color: blockConfig._getColor(e.segmentType),
              );
            }),
          );

        if (_blockListener == null && (autoPlay || preInitPlayer)) {
          initSkip();
        }
      } catch (e) {
        if (kDebugMode) debugPrint('failed to parse sponsorblock: $e');
      }
    }
  }

  void onAddItem(Object item) {
    if (listData.contains(item)) return;
    listData.insert(0, item);
    listKey.currentState?.insertItem(0);
    _skipTimer ??= Timer.periodic(const Duration(seconds: 4), (_) {
      if (listData.isNotEmpty) {
        onRemoveItem(listData.length - 1, listData.last);
      }
    });
  }

  void onRemoveItem(int index, Object item) {
    EasyThrottle.throttle(
      'onRemoveItem',
      const Duration(milliseconds: 500),
      () {
        try {
          listData.removeAt(index);
          if (listData.isEmpty) {
            _stopSkipTimer();
          }
          listKey.currentState?.removeItem(
            index,
            (context, animation) => buildItem(item, animation),
          );
        } catch (_) {}
      },
    );
  }

  Widget buildItem(Object item, Animation<double> animation) =>
      throw UnimplementedError();

  void _stopSkipTimer() {
    if (_skipTimer != null) {
      _skipTimer!.cancel();
      _skipTimer = null;
    }
  }

  Future<void>? seekTo(Duration duration);

  void _skipToast(SegmentModel item) {
    if (autoPlay && Pref.blockToast) {
      _showBlockToast('已跳过${item.segmentType.shortTitle}片段');
    }
    if (isBlock && Pref.blockTrack) {
      SponsorBlock.viewedVideoSponsorTime(item.uuid);
    }
  }

  Future<void> onSkip(
    SegmentModel item, {
    bool isSkip = true,
    int? fromPositionMs,
  }) async {
    if (isSkip && _isSkipping) return;
    final originalPosition = fromPositionMs ?? currPosInMilliseconds;
    if (isSkip) {
      _isSkipping = true;
      _skipSession.markSkipped(
        _segmentKey(_mergedHostOf(item)),
        originalPosition,
      );
    }
    try {
      await seekTo(Duration(milliseconds: item.segment.$2));
      if (isSkip) {
        _onSkipped(item);
      } else {
        _showBlockToast('已跳至${item.segmentType.shortTitle}');
      }
    } catch (e) {
      if (isSkip) _skipSession.clearPendingUndo();
      if (kDebugMode) debugPrint('failed to skip: $e');
      if (isSkip) {
        _showBlockToast('${item.segmentType.shortTitle}片段跳过失败');
      } else {
        _showBlockToast('跳转失败');
      }
    } finally {
      if (isSkip) _isSkipping = false;
    }
  }

  void _onSkipped(SegmentModel item) {
    if (isClosed) return;
    if (isBlock && Pref.blockTrack) {
      SponsorBlock.viewedVideoSponsorTime(item.uuid);
    }
    _showUndoBar(item);
  }

  ScaffoldMessengerState? get _scaffoldMessenger {
    final context = Get.context;
    return context == null ? null : ScaffoldMessenger.maybeOf(context);
  }

  void _showUndoBar(SegmentModel item) {
    final messenger = _scaffoldMessenger;
    if (messenger == null) {
      if (autoPlay && Pref.blockToast) {
        _showBlockToast('已跳过${item.segmentType.shortTitle}片段');
      }
      return;
    }
    messenger
      ..removeCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text('已跳过${item.segmentType.shortTitle}片段'),
          duration: const Duration(seconds: 4),
          action: SnackBarAction(label: '撤销', onPressed: _undoSkip),
        ),
      );
  }

  Future<void> _undoSkip() async {
    final positionMs = _skipSession.undo();
    if (positionMs == null) return;
    try {
      await seekTo(Duration(milliseconds: positionMs));
      if (isClosed) return;
      _showBlockToast('已撤销空降');
    } catch (e) {
      if (kDebugMode) debugPrint('failed to undo sponsor skip: $e');
      _showBlockToast('撤销失败');
    }
  }

  void _showBlockToast(String msg) {
    SmartDialog.showToast(
      msg,
      alignment: isFullScreen ? const Alignment(0, 0.7) : null,
    );
  }

  void _showVoteDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: [
          DialogOption(
            child: const Text('赞成票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 1);
            },
          ),
          DialogOption(
            child: const Text('反对票', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _doVote(segment.uuid, 0);
            },
          ),
          DialogOption(
            child: const Text('更改类别', style: TextStyle(fontSize: 14)),
            onPressed: () {
              Get.back();
              _showCategoryDialog(segment);
            },
          ),
        ],
      ),
    );
  }

  void _doVote(String uuid, int type) => SponsorBlock.voteOnSponsorTime(
    uuid: uuid,
    type: type,
  ).then((i) => SmartDialog.showToast(i.isSuccess ? '投票成功' : '投票失败: $i'));

  void _showCategoryDialog(SegmentModel segment) {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: SegmentType.values
            .map(
              (item) => ListTile(
                dense: true,
                onTap: () {
                  Get.back();
                  SponsorBlock.voteOnSponsorTime(
                    uuid: segment.uuid,
                    category: item,
                  ).then((i) {
                    SmartDialog.showToast(
                      '类别更改${i.isSuccess ? '成功' : '失败: $i'}',
                    );
                  });
                },
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.title}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void showSBDetail() {
    showDialog(
      context: Get.context!,
      builder: (context) => SimpleDialog(
        clipBehavior: .hardEdge,
        contentPadding: const .symmetric(vertical: 10),
        children: _segmentList
            .map(
              (item) => ListTile(
                onTap: () {
                  Get.back();
                  if (isBlock) {
                    _showVoteDialog(item);
                  }
                },
                dense: true,
                title: Text.rich(
                  TextSpan(
                    children: [
                      WidgetSpan(
                        alignment: PlaceholderAlignment.middle,
                        child: Container(
                          height: 10,
                          width: 10,
                          decoration: BoxDecoration(
                            shape: BoxShape.circle,
                            color: blockConfig._getColor(item.segmentType),
                          ),
                        ),
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                      TextSpan(
                        text: ' ${item.segmentType.title}',
                        style: const TextStyle(fontSize: 14, height: 1),
                      ),
                    ],
                  ),
                ),
                contentPadding: const EdgeInsets.only(left: 16, right: 8),
                subtitle: Text(
                  '${DurationUtils.formatDuration(item.segment.$1 / 1000)} 至 ${DurationUtils.formatDuration(item.segment.$2 / 1000)}',
                  style: const TextStyle(fontSize: 13),
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      item.skipType.label,
                      style: const TextStyle(fontSize: 13),
                    ),
                    if (item.segment.$2 != 0)
                      SizedBox(
                        width: 36,
                        height: 36,
                        child: IconButton(
                          tooltip: item.skipType == SkipType.showOnly
                              ? '跳至此片段'
                              : '跳过此片段',
                          onPressed: () {
                            Get.back();
                            onSkip(
                              item,
                              isSkip: item.skipType != SkipType.showOnly,
                            );
                          },
                          style: IconButton.styleFrom(
                            padding: EdgeInsets.zero,
                            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                          ),
                          icon: Icon(
                            item.skipType == SkipType.showOnly
                                ? Icons.my_location
                                : MdiIcons.debugStepOver,
                            size: 18,
                            color: ColorScheme.of(
                              context,
                            ).onSurface.withValues(alpha: 0.7),
                          ),
                        ),
                      )
                    else
                      const SizedBox(width: 10),
                  ],
                ),
              ),
            )
            .toList(),
      ),
    );
  }

  void cancelBlockListener() {
    if (_blockListener != null) {
      _blockListener!.cancel();
      _blockListener = null;
    }
  }

  void resetBlock() {
    cancelBlockListener();
    _lastBlockPos = null;
    videoLabel?.value = '';
    _segmentList.clear();
    _skipSegmentList.clear();
    _skipSession.reset();
    segmentProgressList.clear();
  }

  Duration? getFirstSegment([int pos = 0]) {
    for (var i in _skipSegmentList..sort()) {
      final (start, end) = i.segment;
      if (start == end) {
        continue;
      } else if (start - pos < 100) {
        if (switch (i.skipType) {
          .alwaysSkip => true,
          .skipOnce => !i.hasSkipped,
          _ => false,
        }) {
          _skipToast(i);
          _markSkippedOnce(i);
          pos = math.max(pos, i.segment.$2);
        }
      } else {
        break;
      }
    }
    if (pos != 0) {
      return Duration(milliseconds: pos);
    }
    return null;
  }

  @override
  void onClose() {
    _stopSkipTimer();
    if (blockConfig.enableBlock) {
      resetBlock();
    }
    super.onClose();
  }
}
