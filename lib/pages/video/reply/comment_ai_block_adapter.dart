import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;
import 'package:PiliPlus/utils/comment_ai_block.dart';
import 'package:fixnum/fixnum.dart' show Int64;

/// 把 gRPC 评论映射到纯 Dart 策略，过滤后写回原对象。
List<ReplyInfo> filterCommentAiBlock(
  List<ReplyInfo> items,
  CommentAiBlockConfig config,
) {
  if (!config.isActive) return items;
  final policy = CommentAiBlockPolicy(config);
  final nodes = <CommentNode>[
    for (final item in items) _toNode(item),
  ];
  return <ReplyInfo>[
    for (final node in policy.filter(nodes)) _apply(node),
  ];
}

/// 与 [filterCommentAiBlock] 相同，但整页都被过滤时保留原页。
///
/// 分页器把空列表当作“本页没有数据”并提前返回（不会递增 page），若整页
/// 都是疑似 AI 评论，评论区会卡在同一页反复请求。保留原页比卡死分页更安全。
List<ReplyInfo> filterCommentAiBlockOrKeepPage(
  List<ReplyInfo> items,
  CommentAiBlockConfig config,
) {
  if (!config.isActive || items.isEmpty) return items;
  final filtered = filterCommentAiBlock(items, config);
  return filtered.isEmpty ? items : filtered;
}

CommentNode _toNode(ReplyInfo reply) {
  final control = reply.replyControl;
  return CommentNode(
    name: reply.member.name,
    message: reply.content.message,
    pinned: control.isUpTop || control.isAdminTop || control.isVoteTop,
    replyCount: reply.count.toInt(),
    previewReplies: <CommentNode>[
      for (final child in reply.replies) _toNode(child),
    ],
    ref: reply,
  );
}

ReplyInfo _apply(CommentNode node) {
  final reply = node.ref as ReplyInfo;
  reply.replies
    ..clear()
    ..addAll(node.previewReplies.map(_apply));
  reply.count = Int64(node.replyCount);
  return reply;
}
