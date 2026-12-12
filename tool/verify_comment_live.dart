// ignore_for_file: avoid_print, prefer_const_constructors

import 'dart:convert';
import 'dart:io';

import 'package:PiliPlus/utils/comment_ai_block.dart';

const _ua =
    'Mozilla/5.0 BiliDroid/8.62.0 os/android model/android '
    'mobi_app/android build/8620300 channel/master';

Future<void> main() async {
  final client = HttpClient();
  try {
    final popular = await _getJson(
      client,
      'https://api.bilibili.com/x/web-interface/popular?ps=10&pn=1',
    );
    _check(popular['code'] == 0, 'popular api failed: ${popular['message']}');
    final videos = (popular['data']['list'] as List).take(6);

    final nodes = <CommentNode>[];
    for (final video in videos) {
      final aid = video['aid'];
      for (var page = 1; page <= 2; page++) {
        final json = await _getJson(
          client,
          'https://api.bilibili.com/x/v2/reply?type=1&oid=$aid'
          '&pn=$page&ps=20&sort=2',
        );
        if (json['code'] != 0) continue;
        final replies = json['data']?['replies'] as List?;
        if (replies == null) continue;
        for (final reply in replies) {
          final node = _node(reply);
          if (node != null) nodes.add(node);
        }
      }
    }
    _check(nodes.isNotEmpty, 'live comment sample must not be empty');

    final counts = <int, int>{};
    for (final strength in [
      commentAiBlockStrengthCup,
      commentAiBlockStrengthStandard,
      commentAiBlockStrengthKill,
      commentAiBlockStrengthAtOnly,
    ]) {
      final policy = CommentAiBlockPolicy(
        CommentAiBlockConfig(enabled: true, strength: strength, replyMode: 0),
      );
      final kept = policy.filter(nodes);
      counts[strength] = nodes.length - kept.length;
      final blocked = nodes.where(policy.isBlocked).take(3);
      for (final node in blocked) {
        print(
          '  strength=$strength blocked name=${node.name} '
          'message=${node.message.replaceAll('\n', ' ')}',
        );
      }
      _check(kept.length <= nodes.length, 'filter must not add comments');
      for (final node in nodes.where((node) => node.pinned)) {
        _check(
          kept.any((candidate) => identical(candidate, node)),
          'pinned comment must survive every strength',
        );
      }
    }

    final spam = CommentNode(
      name: '大肥鱼',
      message: '回复 @user : 本鲸来啦',
      previewReplies: const [
        CommentNode(name: '路人', message: '普通回复'),
        CommentNode(name: '鱼', message: '我是鱼'),
      ],
      replyCount: 2,
    );
    final standard = CommentAiBlockPolicy(
      const CommentAiBlockConfig(
        enabled: true,
        strength: commentAiBlockStrengthStandard,
      ),
    );
    _check(standard.isBlocked(spam), 'brand-name spam must be blocked');

    print(
      'live comments=${nodes.length} blocked cup=${counts[1]} '
      'standard=${counts[2]} kill=${counts[3]} atOnly=${counts[4]}',
    );
    print('PASS comment_live');
  } finally {
    client.close(force: true);
  }
}

CommentNode? _node(Object? raw) {
  if (raw is! Map) return null;
  final member = raw['member'];
  final content = raw['content'];
  if (member is! Map || content is! Map) return null;
  final control = raw['reply_control'];
  final previews = <CommentNode>[];
  if (raw['replies'] case final List children) {
    for (final child in children) {
      final node = _node(child);
      if (node != null) previews.add(node);
    }
  }
  return CommentNode(
    name: '${member['uname'] ?? ''}',
    message: '${content['message'] ?? ''}',
    pinned:
        control is Map &&
        (control['is_up_top'] == true ||
            control['is_admin_top'] == true ||
            control['is_top'] == true),
    replyCount: raw['count'] is int ? raw['count'] as int : 0,
    previewReplies: previews,
  );
}

Future<Map> _getJson(HttpClient client, String url) async {
  final request = await client.getUrl(Uri.parse(url));
  request.headers.set(HttpHeaders.userAgentHeader, _ua);
  request.headers.set(HttpHeaders.acceptHeader, '*/*');
  final response = await request.close().timeout(const Duration(seconds: 15));
  final body = await response.transform(utf8.decoder).join();
  return jsonDecode(body) as Map;
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}
