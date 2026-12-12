import 'package:PiliPlus/utils/comment_ai_block.dart';

void main() {
  const standard = CommentAiBlockConfig(
    enabled: true,
    strength: commentAiBlockStrengthStandard,
  );
  const cup = CommentAiBlockConfig(
    enabled: true,
    strength: commentAiBlockStrengthCup,
  );
  const kill = CommentAiBlockConfig(
    enabled: true,
    strength: commentAiBlockStrengthKill,
  );
  const atOnly = CommentAiBlockConfig(
    enabled: true,
    strength: commentAiBlockStrengthAtOnly,
  );

  _case('account name contains 肥鱼', () {
    _check(
      CommentAiBlockPolicy(standard).isBlocked(
        _node(name: '一只大肥鱼', message: '今天天气不错'),
      ),
      'name hit should block',
    );
  });

  _case('brand word hit', () {
    _check(
      CommentAiBlockPolicy(cup).isBlocked(_node(message: '大肥鱼来打卡')),
      'brand hit should block at cup',
    );
  });

  _case('real @ mention versus email-like @', () {
    final policy = CommentAiBlockPolicy(standard);
    _check(
      policy.isBlocked(_node(message: '请看 @张三 这个')),
      'real mention should block',
    );
    _check(
      policy.isBlocked(_node(message: '@张三 看这个')),
      'start-of-text mention should block',
    );
    _check(
      !policy.isBlocked(_node(message: '联系 foo@example.com')),
      'email-like @ must not count',
    );
    _check(
      !policy.isBlocked(_node(message: '回复 @小明 ： 今天天气不错')),
      'quote prefix mention must not count',
    );
    _check(
      policy.isBlocked(_node(message: '回复 @小明 ： 真的 @张三 好看')),
      'mention after quote prefix should count',
    );
  });

  _case('tier behavior', () {
    final cupPolicy = CommentAiBlockPolicy(cup);
    _check(
      !cupPolicy.isBlocked(_node(message: '请看 @张三 这个')),
      'cup should ignore real @',
    );
    _check(
      !cupPolicy.isBlocked(_node(message: '这条鱼真好看')),
      'cup should ignore single char',
    );

    final standardPolicy = CommentAiBlockPolicy(standard);
    _check(
      standardPolicy.isBlocked(_node(message: '请看 @张三 这个')),
      'standard should block real @',
    );
    _check(
      !standardPolicy.isBlocked(_node(message: '这条鱼真好看')),
      'standard should ignore single char',
    );
    _check(
      !standardPolicy.isBlocked(_node(message: '结论如下：好看')),
      'standard should ignore kill punctuation',
    );

    final killPolicy = CommentAiBlockPolicy(kill);
    _check(
      killPolicy.isBlocked(_node(message: '这条鱼真好看')),
      'kill should block single 鱼',
    );
    _check(
      killPolicy.isBlocked(_node(message: '结论如下：好看')),
      'kill should block full-width punctuation',
    );
    _check(
      killPolicy.isBlocked(_node(message: '「好看」')),
      'kill should block corner quotes',
    );

    final atOnlyPolicy = CommentAiBlockPolicy(atOnly);
    _check(
      !atOnlyPolicy.isBlocked(_node(message: '大肥鱼来打卡')),
      'at-only should ignore brand words',
    );
    _check(
      atOnlyPolicy.isBlocked(_node(message: '请看 @张三 这个')),
      'at-only should block real @',
    );
    _check(
      atOnlyPolicy.isBlocked(_node(name: '肥鱼', message: '今天天气不错')),
      'name hit applies to every tier',
    );
  });

  _case('pinned comments are preserved unconditionally', () {
    final pinned = _node(
      name: '大肥鱼',
      message: '大肥鱼：『置顶』',
      pinned: true,
      replyCount: 2,
      previewReplies: [_node(message: '大肥鱼 preview')],
    );
    final result = CommentAiBlockPolicy(kill).filter([pinned]);
    _check(
      result.length == 1 && identical(result.first, pinned),
      'pinned kept',
    );
    _check(result.first.replyCount == 2, 'pinned reply count untouched');
    _check(
      result.first.previewReplies.length == 1,
      'pinned previews untouched',
    );
  });

  _case('only mode filters preview and decrements reply count', () {
    final parent = _node(
      message: '普通评论',
      replyCount: 5,
      previewReplies: [
        _node(message: '大肥鱼来打卡'),
        _node(message: '正常回复'),
      ],
    );
    final result = CommentAiBlockPolicy(standard).filter([parent]);
    _check(result.length == 1, 'parent kept');
    _check(result.first.replyCount == 4, 'reply count decremented');
    _check(result.first.previewReplies.length == 1, 'blocked preview removed');
    _check(result.first.previewReplies.first.message == '正常回复', 'kept reply');
  });

  _case('whole mode drops the parent', () {
    final parent = _node(
      message: '普通评论',
      replyCount: 2,
      previewReplies: [
        _node(message: '大肥鱼来打卡'),
        _node(message: '正常回复'),
      ],
    );
    final result = CommentAiBlockPolicy(
      standard.copyWith(replyMode: commentAiBlockReplyWhole),
    ).filter([parent]);
    _check(result.isEmpty, 'parent dropped when preview is blocked');
  });

  _case('none mode leaves previews untouched', () {
    final parent = _node(
      message: '普通评论',
      replyCount: 2,
      previewReplies: [
        _node(message: '大肥鱼来打卡'),
        _node(message: '正常回复'),
      ],
    );
    final result = CommentAiBlockPolicy(
      standard.copyWith(replyMode: commentAiBlockReplyNone),
    ).filter([parent]);
    _check(result.length == 1, 'parent kept');
    _check(result.first.replyCount == 2, 'reply count untouched');
    _check(result.first.previewReplies.length == 2, 'previews untouched');
  });

  _case('traditional variants', () {
    _check(
      CommentAiBlockPolicy(cup).isBlocked(_node(message: '大肥魚来打卡')),
      'traditional 魚 brand',
    );
    _check(
      CommentAiBlockPolicy(cup).isBlocked(_node(message: '鯨魚娘来打卡')),
      'traditional 鯨魚 brand',
    );
    _check(
      CommentAiBlockPolicy(kill).isBlocked(_node(message: '这条鯨真好看')),
      'traditional 鯨 single char',
    );
    _check(
      CommentAiBlockPolicy(standard).isBlocked(
        _node(name: '肥魚', message: '今天天气不错'),
      ),
      'traditional 魚 in account name',
    );
    _check(
      CommentAiBlockPolicy(cup).isBlocked(_node(message: '本鯨来打卡')),
      'traditional 鯨 brand word',
    );
  });

  _case('disabled config does nothing', () {
    final result = CommentAiBlockPolicy(
      const CommentAiBlockConfig(enabled: false),
    ).filter([_node(name: '大肥鱼', message: '大肥鱼：『』')]);
    _check(result.length == 1, 'disabled policy keeps everything');
  });
}

CommentNode _node({
  String name = '普通用户',
  required String message,
  bool pinned = false,
  int replyCount = 0,
  List<CommentNode> previewReplies = const [],
}) => CommentNode(
  name: name,
  message: message,
  pinned: pinned,
  replyCount: replyCount,
  previewReplies: previewReplies,
);

void _case(String name, void Function() body) {
  try {
    body();
  } catch (error) {
    throw StateError('FAIL $name: $error');
  }
}

void _check(bool condition, String message) {
  if (!condition) throw StateError(message);
}
