import 'dart:io';

import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, Emote, Member, ReplyControl, ReplyInfo;
import 'package:PiliPlus/pages/video/reply/local_comment_block_adapter.dart';
import 'package:PiliPlus/utils/local_comment_block.dart';
import 'package:fixnum/fixnum.dart' show Int64;

void main() {
  var failures = 0;
  void check(String label, bool ok) {
    if (!ok) {
      failures++;
      print('FAIL $label');
    }
  }

  ReplyInfo reply({
    int mid = 1,
    String name = 'normal',
    String message = 'normal comment',
    Map<String, Emote>? emotes,
    bool pinned = false,
    int count = 0,
    List<ReplyInfo> children = const [],
  }) => ReplyInfo(
    mid: Int64(mid),
    content: Content(message: message, emotes: emotes?.entries),
    member: Member(name: name),
    replyControl: ReplyControl(isUpTop: pinned),
    count: Int64(count),
    replies: children,
  );

  final rules = LocalCommentBlockRules(
    authors: {'42'},
    nicknames: {'spam'},
    keywords: {'blocked'},
    pureEmotionOnly: true,
  );

  final filtered = filterLocalCommentBlockOrKeepPage(
    [
      reply(mid: 42, name: 'normal', message: 'hello'),
      reply(mid: 1, name: 'normal', message: 'blocked keyword'),
      reply(mid: 1, name: 'normal', message: 'keep me'),
    ],
    rules,
  );
  check(
    'top-level filtering',
    filtered.length == 1 && filtered.single.content.message == 'keep me',
  );

  final nested = filterLocalCommentBlockOrKeepPage(
    [
      reply(
        count: 2,
        children: [
          reply(message: 'blocked child'),
          reply(message: '[doge] 哈哈', emotes: {'[doge]': Emote()}),
        ],
      ),
    ],
    rules,
  );
  check(
    'nested filtering and count update',
    nested.length == 1 &&
        nested.single.replies.length == 1 &&
        nested.single.count == Int64(1),
  );

  final pinned = reply(mid: 42, message: 'blocked', pinned: true);
  check(
    'pinned item is preserved',
    identical(
      filterLocalCommentBlockOrKeepPage([pinned], rules).single,
      pinned,
    ),
  );

  final allBlocked = [
    reply(mid: 42),
    reply(mid: 1, message: 'blocked'),
  ];
  final keptPage = filterLocalCommentBlockOrKeepPage(allBlocked, rules);
  check(
    'all-blocked page falls back to original list',
    identical(keptPage, allBlocked) && keptPage.length == 2,
  );

  if (failures != 0) {
    print('FAIL local_comment_adapter ($failures checks)');
    exitCode = 1;
    return;
  }
  print('PASS local_comment_adapter');
}
