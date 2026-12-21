import 'package:PiliPlus/grpc/bilibili/main/community/reply/v1.pb.dart'
    show ReplyInfo;

int commentAuthorMid(ReplyInfo reply) {
  final mid = reply.mid.toInt();
  if (mid > 0) return mid;
  final v2Mid = reply.memberV2.basic.mid.toInt();
  if (v2Mid > 0) return v2Mid;
  return reply.member.mid.toInt();
}
