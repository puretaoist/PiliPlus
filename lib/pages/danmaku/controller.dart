import 'dart:collection';
import 'dart:io' show File;

import 'package:PiliPlus/grpc/bilibili/community/service/dm/v1.pb.dart';
import 'package:PiliPlus/grpc/dm.dart';
import 'package:PiliPlus/http/loading_state.dart';
import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/plugin/pl_player/models/data_source.dart';
import 'package:PiliPlus/utils/accounts.dart';
import 'package:PiliPlus/utils/bas/bas_models.dart';
import 'package:PiliPlus/utils/bas/bas_parser.dart';
import 'package:PiliPlus/utils/bas/bas_special.dart';
import 'package:PiliPlus/utils/danmaku_utils.dart';
import 'package:PiliPlus/utils/path_utils.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:path/path.dart' as path;

class PlDanmakuController {
  PlDanmakuController(
    this._cid,
    this._plPlayerController,
    this._isFileSource,
  ) : _mergeDanmaku = _plPlayerController.mergeDanmaku;

  final bool _mergeDanmaku;
  final bool _isFileSource;
  late final _isLogin = Accounts.main.isLogin;
  final PlPlayerController _plPlayerController;

  late int _cid;
  late final Map<int, List<DanmakuElem>> _dmSegMap = HashMap();
  late final Set<int> _requestedSeg = HashSet();
  List<BasDanmaku> _basDanmaku = [];
  final Set<int> _basIds = HashSet();
  late BasSpecialDanmaku? _specialDanmaku = _isFileSource
      ? null
      : BasSpecialDanmaku(cid: _cid, aid: _plPlayerController.aid);
  int _lastSpecialCheckMs = 0;
  int _lastSpecialPositionMs = -100000;
  bool _disposed = false;

  List<BasDanmaku> get basDanmaku => _basDanmaku;

  void dispose() {
    _dmSegMap.clear();
    _basDanmaku.clear();
    _basIds.clear();
    _disposed = true;
    _specialDanmaku?.dispose();
    _requestedSeg.clear();
  }

  void reset(int cid) {
    _cid = cid;
    _dmSegMap.clear();
    _requestedSeg.clear();
    _basDanmaku = [];
    _basIds.clear();
    _lastSpecialCheckMs = 0;
    _lastSpecialPositionMs = -100000;
    _specialDanmaku?.dispose();
    _specialDanmaku = _isFileSource
        ? null
        : BasSpecialDanmaku(cid: _cid, aid: _plPlayerController.aid);
  }

  Future<void> queryDanmaku(int segmentIndex) async {
    if (_isFileSource) {
      return;
    }
    if (_requestedSeg.contains(segmentIndex)) {
      return;
    }
    _requestedSeg.add(segmentIndex);
    final res = await DmGrpc.dmSegMobile(
      cid: _cid,
      segmentIndex: segmentIndex + 1,
    );

    if (res case Success(:final response)) {
      if (response.state == 1) {
        _plPlayerController.dmState.add(_cid);
      }
      handleDanmaku(response.elems);
      _specialDanmaku?.startIndex();
    } else {
      _requestedSeg.remove(segmentIndex);
    }
  }

  void handleDanmaku(List<DanmakuElem> elems) {
    if (elems.isEmpty) return;
    final uniques = HashMap<String, DanmakuElem>();

    final filters = _plPlayerController.filters;
    final shouldFilter = filters.count != 0;
    for (final element in elems) {
      if (_isLogin) {
        element.isSelf = element.midHash == _plPlayerController.midHash;
      }

      if (!element.isSelf) {
        if (_mergeDanmaku) {
          final elem = uniques[element.content];
          if (elem == null) {
            uniques[element.content] = element..count = 1;
          } else {
            elem.count++;
            continue;
          }
        }

        if (shouldFilter && filters.remove(element)) {
          continue;
        }
      }

      if (element.mode == 9) {
        if (_basDanmaku.length >= 200) continue;
        try {
          final program = BasScriptParser.parse(element.content);
          if (!_basIds.add(element.id.toInt())) continue;
          _basDanmaku.add(
            BasDanmaku(
              id: element.id.toInt(),
              startTimeMs: element.progress,
              source: element.content,
              program: program,
              userHash: element.midHash,
              isSelf: element.isSelf,
              color: element.color,
              fontScale: element.fontsize.toDouble() / 25,
            ),
          );
        } catch (_) {
          // 无法解析的 BAS 脚本直接忽略，不降级成普通滚动弹幕。
        }
        continue;
      }

      final int pos = element.progress ~/ 100; //每0.1秒存储一次
      (_dmSegMap[pos] ??= []).add(element);
    }
  }

  List<DanmakuElem>? getCurrentDanmaku(int progress) {
    _touchSpecialDanmaku(progress);
    if (_isFileSource) {
      initFileDmIfNeeded();
    } else {
      final int segmentIndex = DmUtils.calcSegment(progress);
      if (!_requestedSeg.contains(segmentIndex)) {
        queryDanmaku(segmentIndex);
        return null;
      }
    }
    return _dmSegMap[progress ~/ 100];
  }

  void _touchSpecialDanmaku(int progress) {
    final special = _specialDanmaku;
    if (special == null || _disposed) return;
    final now = DateTime.now().millisecondsSinceEpoch;
    if (now - _lastSpecialCheckMs < 1000 &&
        (progress - _lastSpecialPositionMs).abs() < 1500) {
      return;
    }
    _lastSpecialCheckMs = now;
    _lastSpecialPositionMs = progress;
    special.loadWindow(progress).then((items) {
      if (_disposed || items.isEmpty) return;
      for (final item in items) {
        if (!_basIds.add(item.id)) continue;
        if (_basDanmaku.length >= 500) break;
        _basDanmaku.add(item);
      }
    });
  }

  bool _fileDmLoaded = false;

  void initFileDmIfNeeded() {
    if (_fileDmLoaded) return;
    _fileDmLoaded = true;
    _initFileDm();
  }

  @pragma('vm:notify-debugger-on-exception')
  Future<void> _initFileDm() async {
    try {
      final file = File(
        path.join(
          (_plPlayerController.dataSource as FileSource).dir,
          PathUtils.danmakuName,
        ),
      );
      if (!file.existsSync()) return;
      final bytes = await file.readAsBytes();
      if (bytes.isEmpty) return;
      final elem = DmSegMobileReply.fromBuffer(bytes).elems;
      handleDanmaku(elem);
    } catch (e, s) {
      Utils.reportError(e, s);
    }
  }
}
