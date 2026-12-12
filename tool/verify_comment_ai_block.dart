// ignore_for_file: avoid_print

import 'dart:io';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, Member, ReplyControl, ReplyInfo;
import 'package:PiliPlus/pages/video/reply/comment_ai_block_adapter.dart';
import 'package:PiliPlus/utils/comment_ai_block.dart';
import 'package:fixnum/fixnum.dart' show Int64;

void main() {
  var failures = 0;
  void check(String label, bool ok) {
    if (!ok) {
      failures++;
      print('FAIL $label');
    }
  }

  CommentNode node({
    String name = '普通用户',
    required String message,
    bool pinned = false,
    int replyCount = 0,
    List<CommentNode> previews = const [],
  }) => CommentNode(
    name: name,
    message: message,
    pinned: pinned,
    replyCount: replyCount,
    previewReplies: previews,
  );

  final cup = CommentAiBlockPolicy(
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthCup,
    ),
  );
  final standard = CommentAiBlockPolicy(
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthStandard,
    ),
  );
  final kill = CommentAiBlockPolicy(
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthKill,
    ),
  );
  final atOnly = CommentAiBlockPolicy(
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthAtOnly,
    ),
  );

  check(
    'name hit',
    cup.isBlocked(node(name: '一只大肥鱼', message: '今天天气不错')),
  );
  check('brand hit', cup.isBlocked(node(message: '大肥鱼来打卡')));
  check(
    'real mention',
    standard.isBlocked(node(message: '请看 @张三 这个')),
  );
  check(
    'email-like mention ignored',
    !standard.isBlocked(node(message: '联系 foo@example.com')),
  );
  check(
    'quote prefix ignored',
    !standard.isBlocked(node(message: '回复 @小明 ： 今天天气不错')),
  );

  check(
    'cup ignores real mention',
    !cup.isBlocked(node(message: '请看 @张三 这个')),
  );
  check(
    'standard blocks real mention',
    standard.isBlocked(node(message: '请看 @张三 这个')),
  );
  check(
    'kill blocks single 鱼',
    kill.isBlocked(node(message: '这条鱼真好看')),
  );
  check(
    'at-only ignores brand',
    !atOnly.isBlocked(node(message: '大肥鱼来打卡')),
  );
  check(
    'at-only blocks real mention',
    atOnly.isBlocked(node(message: '请看 @张三 这个')),
  );

  final pinned = node(
    name: '大肥鱼',
    message: '大肥鱼：『置顶』',
    pinned: true,
    replyCount: 2,
    previews: [node(message: '大肥鱼 preview')],
  );
  final pinnedResult = kill.filter([pinned]);
  check(
    'pinned preserved',
    pinnedResult.length == 1 &&
        identical(pinnedResult.first, pinned) &&
        pinnedResult.first.replyCount == 2 &&
        pinnedResult.first.previewReplies.length == 1,
  );

  final onlyParent = node(
    message: '普通评论',
    replyCount: 5,
    previews: [
      node(message: '大肥鱼来打卡'),
      node(message: '正常回复'),
    ],
  );
  final onlyResult = standard.filter([onlyParent]);
  check(
    'preview count decrement',
    onlyResult.length == 1 &&
        onlyResult.first.replyCount == 4 &&
        onlyResult.first.previewReplies.length == 1,
  );

  final wholeResult =
      CommentAiBlockPolicy(
        const CommentAiBlockConfig(
          enabled: true,
          strength: commentAiBlockStrengthStandard,
          replyMode: commentAiBlockReplyWhole,
        ),
      ).filter([
        node(
          message: '普通评论',
          replyCount: 2,
          previews: [
            node(message: '大肥鱼来打卡'),
            node(message: '正常回复'),
          ],
        ),
      ]);
  check('whole-parent removal', wholeResult.isEmpty);

  check(
    'traditional brand',
    cup.isBlocked(node(message: '大肥魚来打卡')) &&
        cup.isBlocked(node(message: '鯨魚娘来打卡')),
  );
  check(
    'traditional single char',
    kill.isBlocked(node(message: '这条鯨真好看')),
  );
  check(
    'traditional name',
    standard.isBlocked(node(name: '肥魚', message: '今天天气不错')),
  );

  ReplyInfo reply({
    required String message,
    String name = '普通用户',
    bool pinned = false,
    int count = 0,
    List<ReplyInfo> children = const [],
  }) => ReplyInfo(
    content: Content(message: message),
    member: Member(name: name),
    replyControl: ReplyControl(
      isUpTop: pinned,
    ),
    count: Int64(count),
    replies: children,
  );

  final adapterFiltered = filterCommentAiBlock(
    [
      reply(message: '大肥鱼来打卡'),
      reply(message: '正常评论'),
    ],
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthStandard,
    ),
  );
  check(
    'adapter main-list filtering',
    adapterFiltered.length == 1 &&
        adapterFiltered.single.content.message == '正常评论',
  );

  final adapterPinned = reply(
    name: '大肥鱼',
    message: '大肥鱼：『置顶』',
    pinned: true,
  );
  check(
    'adapter pinned preservation',
    identical(
      filterCommentAiBlock(
        [adapterPinned],
        const CommentAiBlockConfig(
          enabled: true,
          strength: commentAiBlockStrengthKill,
        ),
      ).single,
      adapterPinned,
    ),
  );

  final adapterPreview = filterCommentAiBlock(
    [
      reply(
        message: '普通评论',
        count: 2,
        children: [
          reply(message: '大肥鱼来打卡'),
          reply(message: '正常回复'),
        ],
      ),
    ],
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthStandard,
    ),
  );
  check(
    'adapter preview count decrement',
    adapterPreview.length == 1 &&
        adapterPreview.single.count == Int64(1) &&
        adapterPreview.single.replies.length == 1,
  );

  final adapterWhole = filterCommentAiBlock(
    [
      reply(
        message: '普通评论',
        count: 2,
        children: [
          reply(message: '大肥鱼来打卡'),
          reply(message: '正常回复'),
        ],
      ),
    ],
    const CommentAiBlockConfig(
      enabled: true,
      strength: commentAiBlockStrengthStandard,
      replyMode: commentAiBlockReplyWhole,
    ),
  );
  check('adapter whole-parent removal', adapterWhole.isEmpty);

  final allBlocked = [
    reply(name: '大肥鱼', message: '普通内容一', count: 3),
    reply(name: '小肥鱼', message: '普通内容二', count: 1),
  ];
  const standardConfig = CommentAiBlockConfig(
    enabled: true,
    strength: commentAiBlockStrengthStandard,
  );
  check(
    'fully blocked page must not mutate source',
    filterCommentAiBlock(allBlocked, standardConfig).isEmpty &&
        allBlocked[0].count == Int64(3) &&
        allBlocked[1].count == Int64(1),
  );
  final keptPage = filterCommentAiBlockOrKeepPage(
    allBlocked,
    standardConfig,
  );
  check(
    'fully blocked page must be kept for pagination',
    identical(keptPage, allBlocked) && keptPage.length == 2,
  );

  if (failures != 0) {
    print('FAIL comment_ai_block ($failures checks)');
    exitCode = 1;
    return;
  }
  print('PASS comment_ai_block');
}
