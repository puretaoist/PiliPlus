import 'package:PiliPlus/utils/local_comment_block.dart';

void expect(bool condition, String message) {
  if (!condition) throw StateError(message);
}

void main() {
  final rules = LocalCommentBlockRules(
    authors: {'12345 sample'},
    nicknames: {'广告号'},
    exactNicknames: {'机器人'},
    keywords: {'优惠码'},
    mentionMode: LocalCommentMentionMode.twoOrMore,
    pureEmotionOnly: true,
  );

  expect(
    rules.blocks(mid: 12345, nickname: 'normal', body: 'hello'),
    'should block by mid',
  );
  expect(
    rules.blocks(mid: 1, nickname: '我是广告号', body: 'hello'),
    'should block by nickname substring',
  );
  expect(
    rules.blocks(mid: 1, nickname: '机器人', body: 'hello'),
    'should block exact nickname',
  );
  expect(
    rules.blocks(mid: 1, nickname: 'normal', body: '这里有优惠码'),
    'should block keyword',
  );
  expect(
    rules.blocks(mid: 1, nickname: 'normal', body: '@Alice @Bob'),
    'should block two mentions',
  );
  expect(
    !rules.blocks(mid: 1, nickname: 'normal', body: '回复 @Alice：@Bob 你说得对'),
    'reply prefix and one mention should not count as two',
  );
  expect(
    !rules.blocks(
      mid: 1,
      nickname: 'normal',
      body: 'user@example.com',
    ),
    'email address is not a mention',
  );
  expect(
    rules.blocks(
      mid: 1,
      nickname: 'normal',
      body: '[doge]',
      emoteKeys: {'[doge]'},
    ),
    'pure known emote should be blocked',
  );
  expect(
    !rules.blocks(
      mid: 1,
      nickname: 'normal',
      body: '[doge] 哈哈',
      emoteKeys: {'[doge]'},
    ),
    'mixed text must not be treated as pure emote',
  );

  final pure = LocalCommentBlockRules(
    mentionMode: LocalCommentMentionMode.pureOnly,
  );
  expect(
    pure.blocks(mid: 1, nickname: 'n', body: '@Alice @Bob'),
    'pure mention mode should block mention-only comments',
  );
  expect(
    !pure.blocks(mid: 1, nickname: 'n', body: '@Alice 你好'),
    'pure mention mode should keep normal comments',
  );

  final disabled = LocalCommentBlockRules(
    enabled: false,
    keywords: {'blocked'},
  );
  expect(
    !disabled.blocks(mid: 1, nickname: 'n', body: 'blocked'),
    'disabled rules must not block',
  );

  print('PASS local_comment_block');
}
