import 'dart:io' show Platform;

import 'package:PiliPlus/common/style.dart' show Style;
import 'package:PiliPlus/common/widgets/icon/custom_icons.dart';
import 'package:PiliPlus/grpc/reply.dart';
import 'package:PiliPlus/models/common/reply/reply_sort_type.dart';
import 'package:PiliPlus/pages/setting/models/model.dart';
import 'package:PiliPlus/pages/setting/widgets/select_dialog.dart';
import 'package:PiliPlus/pages/setting/widgets/slider_dialog.dart';
import 'package:PiliPlus/pages/video/reply/widgets/reply_item_grpc.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/storage_key.dart';
import 'package:PiliPlus/utils/storage_pref.dart';
import 'package:flutter/services.dart' show FilteringTextInputFormatter;
import 'package:flutter_smart_dialog/flutter_smart_dialog.dart';
import 'package:font_awesome_flutter/font_awesome_flutter.dart';
import 'package:get/get.dart';
import 'package:material_design_icons_flutter/material_design_icons_flutter.dart';
import 'package:material_ui/material_ui.dart' hide RefreshIndicator;

List<SettingsModel> get replySettings => [
  const SwitchModel(
    title: '显示视频评论',
    leading: Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showVideoReply,
    defaultVal: true,
  ),
  const SwitchModel(
    title: '显示番剧评论',
    leading: Icon(MdiIcons.commentTextOutline),
    setKey: SettingBoxKey.showBangumiReply,
    defaultVal: true,
  ),
  NormalModel(
    title: '评论折叠行数',
    subtitle: '0行为不折叠',
    leading: const Icon(Icons.compress),
    getTrailing: (theme) => Text(
      '${ReplyItemGrpc.replyLengthLimit}行',
      style: theme.textTheme.titleSmall,
    ),
    onTap: _showReplyLengthDialog,
  ),
  const SwitchModel(
    title: '记录评论',
    leading: Icon(Icons.message_outlined),
    setKey: SettingBoxKey.saveReply,
    defaultVal: true,
    needReboot: true,
  ),
  const SwitchModel(
    title: '发评反诈',
    subtitle: '发送评论后检查评论是否可见',
    leading: Icon(CustomIcons.shield_reply),
    setKey: SettingBoxKey.enableCommAntifraud,
    defaultVal: false,
  ),
  if (Platform.isAndroid)
    const SwitchModel(
      title: '使用「哔哩发评反诈」检查评论',
      leading: Icon(
        FontAwesomeIcons.b,
        size: 22,
      ),
      setKey: SettingBoxKey.biliSendCommAntifraud,
      defaultVal: false,
    ),
  SwitchModel(
    title: '屏蔽带货评论',
    leading: const Icon(CustomIcons.shopping_bag_not_interested),
    setKey: SettingBoxKey.antiGoodsReply,
    defaultVal: false,
    onChanged: (value) => ReplyGrpc.antiGoodsReply = value,
  ),
  const NormalModel(
    title: '屏蔽评论@数量',
    getSubtitle: _replyAtBlockSubtitle,
    leading: Icon(Icons.pin_outlined),
    onTap: _showReplyAtBlockDialog,
  ),
  const SwitchModel(
    title: '屏蔽只包含@的评论',
    leading: Icon(Icons.alternate_email),
    setKey: SettingBoxKey.blockAtOnlyReply,
    onChanged: _onBlockAtOnlyReplyChanged,
  ),
  const SwitchModel(
    title: '屏蔽复制简介评论',
    leading: Icon(Icons.summarize),
    setKey: SettingBoxKey.filterIntro,
    defaultVal: false,
  ),
  NormalModel(
    title: '本地屏蔽评论作者',
    getSubtitle: () => _localRuleSubtitle(
      SettingBoxKey.localCommentBlockAuthors,
      '点击添加作者 mid，每行一个',
    ),
    leading: const Icon(Icons.person_off_outlined),
    onTap: (context, setState) => _showLocalRuleLinesDialog(
      context,
      setState,
      key: SettingBoxKey.localCommentBlockAuthors,
      title: '本地屏蔽评论作者',
      hint: '作者 mid，每行一个',
    ),
  ),
  NormalModel(
    title: '本地屏蔽评论昵称',
    getSubtitle: () => _localRuleSubtitle(
      SettingBoxKey.localCommentBlockNicknames,
      '点击添加包含匹配的昵称，每行一个',
    ),
    leading: const Icon(Icons.badge_outlined),
    onTap: (context, setState) => _showLocalRuleLinesDialog(
      context,
      setState,
      key: SettingBoxKey.localCommentBlockNicknames,
      title: '本地屏蔽评论昵称',
      hint: '包含这些文字的昵称，每行一个',
    ),
  ),
  NormalModel(
    title: '本地精确屏蔽评论昵称',
    getSubtitle: () => _localRuleSubtitle(
      SettingBoxKey.localCommentBlockExactNicknames,
      '点击添加精确昵称，每行一个',
    ),
    leading: const Icon(Icons.person_search_outlined),
    onTap: (context, setState) => _showLocalRuleLinesDialog(
      context,
      setState,
      key: SettingBoxKey.localCommentBlockExactNicknames,
      title: '本地精确屏蔽评论昵称',
      hint: '完整昵称，每行一个',
    ),
  ),
  NormalModel(
    title: '本地屏蔽评论关键词',
    getSubtitle: () => _localRuleSubtitle(
      SettingBoxKey.localCommentBlockKeywords,
      '点击添加关键词，每行一个',
    ),
    leading: const Icon(Icons.filter_alt_off_outlined),
    onTap: (context, setState) => _showLocalRuleLinesDialog(
      context,
      setState,
      key: SettingBoxKey.localCommentBlockKeywords,
      title: '本地屏蔽评论关键词',
      hint: '正文包含即屏蔽，忽略大小写，每行一个',
    ),
  ),
  const NormalModel(
    title: '评论 @ 屏蔽模式',
    getSubtitle: _localMentionModeSubtitle,
    leading: const Icon(Icons.alternate_email),
    onTap: _showLocalMentionModeDialog,
  ),
  const SwitchModel(
    title: '屏蔽纯表情评论',
    subtitle: '仅在正文只有已知表情时生效，保留含文字、图片或投票的评论',
    leading: Icon(Icons.emoji_emotions_outlined),
    setKey: SettingBoxKey.localCommentBlockPureEmotion,
  ),
  getBanWordModel(
    title: '评论关键词过滤',
    key: SettingBoxKey.banWordForReply,
    onChanged: (value) {
      ReplyGrpc.replyRegExp = value;
      ReplyGrpc.enableFilter = value.pattern.isNotEmpty;
    },
  ),
  NormalModel(
    title: '线程式评论折叠阈值',
    getSubtitle: () => '当前：「${Pref.foldDepth}」，0为不折叠',
    leading: const Icon(Icons.compress),
    onTap: _showReplyDepthDialog,
  ),
  SwitchModel(
    title: '评论区搜索关键词',
    subtitle: '展示评论区搜索关键词',
    leading: const Icon(Icons.search_outlined),
    setKey: SettingBoxKey.enableWordRe,
    defaultVal: false,
    onChanged: (value) => ReplyItemGrpc.enableWordRe = value,
  ),
  const SwitchModel(
    title: '默认展示评论区',
    subtitle: '在视频详情页默认切换至评论区页（仅Tab型布局）',
    leading: Icon(Icons.mode_comment_outlined),
    setKey: SettingBoxKey.defaultShowComment,
    defaultVal: false,
  ),
  PopupModel(
    title: '评论展示',
    leading: const Icon(Icons.whatshot_outlined),
    value: () => Pref.replySortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.replySortType, value.index)
        .whenComplete(setState),
  ),
  PopupModel(
    title: '楼中楼评论展示',
    leading: const Icon(Icons.subdirectory_arrow_right_outlined),
    value: () => Pref.reply2SortType,
    items: ReplySortType.values.take(2),
    onSelected: (value, setState) => GStorage.setting
        .put(SettingBoxKey.reply2SortType, value.index)
        .whenComplete(setState),
  ),
];

String _localRuleSubtitle(String key, String emptyLabel) {
  final value = GStorage.setting.get(key, defaultValue: '') as String;
  final items = value
      .split(RegExp(r'[\r\n]+'))
      .map((item) => item.trim())
      .where((item) => item.isNotEmpty)
      .toList();
  if (items.isEmpty) return emptyLabel;
  final preview = items.take(3).join('、');
  return '${items.length}项：$preview${items.length > 3 ? '…' : ''}';
}

Future<void> _showLocalRuleLinesDialog(
  BuildContext context,
  VoidCallback setState, {
  required String key,
  required String title,
  required String hint,
}) async {
  var value = GStorage.setting.get(key, defaultValue: '') as String;
  await showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      constraints: Style.dialogFixedConstraints,
      title: Text(title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(hint),
          const SizedBox(height: 12),
          TextFormField(
            autofocus: true,
            initialValue: value,
            minLines: 3,
            maxLines: 8,
            textInputAction: TextInputAction.newline,
            onChanged: (input) => value = input,
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            Get.back();
            await GStorage.setting.put(key, value);
            setState();
          },
          child: const Text('保存'),
        ),
      ],
    ),
  );
}

String _localMentionModeSubtitle() =>
    switch (Pref.localCommentBlockRules.mentionMode.value) {
      1 => '只屏蔽纯 @ 评论',
      2 => '屏蔽纯 @ 或包含两个及以上 @ 的评论',
      3 => '屏蔽包含任意 @ 的评论',
      _ => '关闭',
    };

Future<void> _showLocalMentionModeDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<int>(
    context: context,
    builder: (context) => SelectDialog<int>(
      title: '评论 @ 屏蔽模式',
      value: Pref.localCommentBlockRules.mentionMode.value,
      values: const [
        (0, '关闭'),
        (1, '只屏蔽纯 @ 评论'),
        (2, '屏蔽两个及以上 @'),
        (3, '屏蔽包含任意 @'),
      ],
    ),
  );
  if (res != null) {
    await GStorage.setting.put(
      SettingBoxKey.localCommentBlockMentionMode,
      res,
    );
    setState();
  }
}

void _showReplyLengthDialog(BuildContext context, VoidCallback setState) {
  String replyLengthLimit = ReplyItemGrpc.replyLengthLimit.toString();
  showDialog(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('评论折叠行数'),
      content: TextFormField(
        autofocus: true,
        initialValue: replyLengthLimit,
        keyboardType: TextInputType.number,
        onChanged: (value) => replyLengthLimit = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
        decoration: const InputDecoration(suffixText: '行'),
      ),
      actions: [
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () async {
            try {
              final val = int.parse(replyLengthLimit);
              Get.back();
              ReplyItemGrpc.replyLengthLimit = val == 0 ? null : val;
              await GStorage.setting.put(SettingBoxKey.replyLengthLimit, val);
              setState();
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: const Text('确定'),
        ),
      ],
    ),
  );
}

String _replyAtBlockSubtitle() {
  final blockReplyAtCount = Pref.blockReplyAtCount;
  if (blockReplyAtCount == null) {
    return '禁用';
  }
  return '屏蔽$blockReplyAtCount个@及以上的评论';
}

Future<void> _showReplyAtBlockDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  void onChanged([int? value]) {
    Get.back();
    ReplyGrpc.blockReplyAtCount = value;
    GStorage.setting
        .put(SettingBoxKey.blockReplyAtCount, value)
        .whenComplete(setState);
  }

  var countStr = Pref.blockReplyAtCount?.toString();
  await showDialog<String>(
    context: context,
    builder: (context) => AlertDialog(
      title: const Text('屏蔽@的数量'),
      content: TextFormField(
        autofocus: true,
        keyboardType: .number,
        initialValue: countStr,
        onChanged: (value) => countStr = value,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      ),
      actions: [
        TextButton(
          onPressed: onChanged,
          child: const Text('禁用'),
        ),
        TextButton(
          onPressed: Get.back,
          child: Text(
            '取消',
            style: TextStyle(color: ColorScheme.of(context).outline),
          ),
        ),
        TextButton(
          onPressed: () {
            try {
              final count = int.parse(countStr!);
              onChanged(count > 0 ? count : null);
            } catch (e) {
              SmartDialog.showToast(e.toString());
            }
          },
          child: const Text('确认'),
        ),
      ],
    ),
  );
}

void _onBlockAtOnlyReplyChanged(bool value) =>
    ReplyGrpc.blockAtOnlyReply = value;

Future<void> _showReplyDepthDialog(
  BuildContext context,
  VoidCallback setState,
) async {
  final res = await showDialog<double>(
    context: context,
    builder: (context) => SliderDialog(
      title: const Text('线程式评论折叠阈值'),
      min: 0,
      max: 18,
      divisions: 19,
      precise: 0,
      value: Pref.foldDepth.toDouble(),
    ),
  );
  if (res != null) {
    GStorage.setting.put(SettingBoxKey.foldDepth, res.toInt());
    setState();
  }
}
