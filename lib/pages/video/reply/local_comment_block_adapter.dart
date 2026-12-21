import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show Content, ReplyInfo;
import 'package:PiliPlus/utils/comment_author_mid.dart';
import 'package:PiliPlus/utils/comment_text_decoder.dart';
import 'package:PiliPlus/utils/local_comment_block.dart';
import 'package:fixnum/fixnum.dart' show Int64;

List<ReplyInfo> filterLocalCommentBlockOrKeepPage(
  List<ReplyInfo> items,
  LocalCommentBlockRules rules,
) {
  if (!rules.active || items.isEmpty) return items;
  final nodes = [for (final item in items) _buildNode(item, rules)];
  final kept = _filterNodes(nodes);
  if (kept.isEmpty) return items;
  return [for (final node in kept) _apply(node)];
}

class _LocalCommentNode {
  const _LocalCommentNode({
    required this.reply,
    required this.replies,
    required this.removedPreviewCount,
    required this.blocked,
  });

  final ReplyInfo reply;
  final List<_LocalCommentNode> replies;
  final int removedPreviewCount;
  final bool blocked;
}

_LocalCommentNode _buildNode(
  ReplyInfo reply,
  LocalCommentBlockRules rules,
) {
  final control = reply.replyControl;
  final pinned =
      control.isUpTop || control.isAdminTop || control.isVoteTop;
  if (pinned) {
    final replies = [
      for (final child in reply.replies) _buildNode(child, rules),
    ];
    final removedPreviewCount = reply.replies.length - replies.length;
    return _LocalCommentNode(
      reply: reply,
      replies: replies,
      removedPreviewCount: removedPreviewCount < 0
          ? 0
          : removedPreviewCount,
      blocked: false,
    );
  }

  final memberV2 = reply.memberV2;
  final basic = memberV2.basic;
  final nickname = basic.name.isNotEmpty ? basic.name : reply.member.name;
  final content = reply.content;
  final blocked = rules.blocks(
    mid: commentAuthorMid(reply),
    nickname: nickname,
    body: decodeCommentText(content.message),
    emoteKeys: content.emotes.keys.toSet(),
    hasAttachments: _hasAttachments(content),
  );
  final replies = [
    for (final child in reply.replies) _buildNode(child, rules),
  ];
  return _LocalCommentNode(
    reply: reply,
    replies: replies,
    removedPreviewCount: 0,
    blocked: blocked,
  );
}

bool _hasAttachments(Content content) =>
    content.pictures.isNotEmpty || content.hasVote();

List<_LocalCommentNode> _filterNodes(List<_LocalCommentNode> nodes) {
  final filtered = <_LocalCommentNode>[];
  for (final node in nodes) {
    if (node.blocked) continue;
    final replies = _filterNodes(node.replies);
    final removed = node.replies.length - replies.length;
    filtered.add(
      _LocalCommentNode(
        reply: node.reply,
        replies: replies,
        removedPreviewCount: removed < 0 ? 0 : removed,
        blocked: false,
      ),
    );
  }
  return filtered;
}

ReplyInfo _apply(_LocalCommentNode node) {
  final reply = node.reply;
  reply.replies
    ..clear()
    ..addAll(node.replies.map(_apply));
  final count = reply.count.toInt() - node.removedPreviewCount;
  reply.count = Int64(count < 0 ? 0 : count);
  return reply;
}
