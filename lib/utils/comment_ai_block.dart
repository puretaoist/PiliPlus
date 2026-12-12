/// 「大肥鱼」类 AI 评论屏蔽策略，移植自 bdFun 的 CommentAiBlockPolicy。
///
/// 纯 Dart 实现，不依赖 Flutter 或应用模型。调用方把评论映射成
/// [CommentNode]，过滤后再把结果写回自己的数据结构。
library;

/// 强度：1 小杯 / 2 标准 / 3 杀戮 / 4 只屏蔽 @。
const int commentAiBlockStrengthCup = 1;
const int commentAiBlockStrengthStandard = 2;
const int commentAiBlockStrengthKill = 3;
const int commentAiBlockStrengthAtOnly = 4;

/// 楼中楼：0 只删命中的预览回复 / 1 整楼删除 / 2 不管楼中楼。
const int commentAiBlockReplyOnly = 0;
const int commentAiBlockReplyWhole = 1;
const int commentAiBlockReplyNone = 2;

class CommentAiBlockConfig {
  const CommentAiBlockConfig({
    this.enabled = false,
    this.strength = commentAiBlockStrengthStandard,
    this.replyMode = commentAiBlockReplyOnly,
  });

  final bool enabled;
  final int strength;
  final int replyMode;

  bool get isActive =>
      enabled &&
      strength >= commentAiBlockStrengthCup &&
      strength <= commentAiBlockStrengthAtOnly;

  CommentAiBlockConfig copyWith({
    bool? enabled,
    int? strength,
    int? replyMode,
  }) => CommentAiBlockConfig(
    enabled: enabled ?? this.enabled,
    strength: strength ?? this.strength,
    replyMode: replyMode ?? this.replyMode,
  );
}

/// 策略与界面模型之间的中立数据结构。
///
/// [ref] 可保存原对象，供适配器写回；策略本身不会读取它。
class CommentNode {
  const CommentNode({
    required this.name,
    required this.message,
    this.pinned = false,
    this.replyCount = 0,
    this.previewReplies = const [],
    this.ref,
  });

  final String name;
  final String message;
  final bool pinned;
  final int replyCount;
  final List<CommentNode> previewReplies;
  final Object? ref;

  CommentNode copyWith({
    String? name,
    String? message,
    bool? pinned,
    int? replyCount,
    List<CommentNode>? previewReplies,
    Object? ref,
  }) => CommentNode(
    name: name ?? this.name,
    message: message ?? this.message,
    pinned: pinned ?? this.pinned,
    replyCount: replyCount ?? this.replyCount,
    previewReplies: previewReplies ?? this.previewReplies,
    ref: ref ?? this.ref,
  );
}

class CommentAiBlockPolicy {
  CommentAiBlockPolicy(this.config)
    : _strength = config.enabled ? config.strength : 0,
      _replyMode = config.replyMode;

  final CommentAiBlockConfig config;
  final int _strength;
  final int _replyMode;

  bool get active =>
      _strength >= commentAiBlockStrengthCup &&
      _strength <= commentAiBlockStrengthAtOnly;

  /// 过滤一页评论。置顶一律保留且不参与楼中楼判定。
  List<CommentNode> filter(List<CommentNode> items) {
    if (!active) return items;
    final kept = <CommentNode>[];
    for (final item in items) {
      if (item.pinned) {
        kept.add(item);
        continue;
      }
      if (isBlocked(item)) continue;
      final node = _keepWithReplies(item);
      if (node != null) kept.add(node);
    }
    return kept;
  }

  bool isBlocked(CommentNode item) {
    if (!active) return false;
    if (item.name.isNotEmpty && _nameWords.hasMatch(item.name)) return true;

    final message = item.message;
    if (_strength == commentAiBlockStrengthAtOnly) {
      return _hasRealMention(message);
    }
    if (_brandWords.hasMatch(message)) return true;
    if (_strength == commentAiBlockStrengthCup) return false;
    if (_hasRealMention(message)) return true;
    if (_strength == commentAiBlockStrengthStandard) return false;
    if (_charWords.hasMatch(message)) return true;
    return _killPunct.hasMatch(message);
  }

  /// 主楼未命中时的楼中楼处理。
  ///
  /// only 只摘掉命中的预览回复并同步递减 replyCount；whole 表示整楼丢弃；
  /// none 不处理楼中楼。
  CommentNode? _keepWithReplies(CommentNode item) {
    final previews = item.previewReplies;
    if (previews.isEmpty || _replyMode == commentAiBlockReplyNone) {
      return item;
    }
    final kept = <CommentNode>[];
    for (final preview in previews) {
      if (!isBlocked(preview)) kept.add(preview);
    }
    if (kept.length == previews.length) return item;
    if (_replyMode == commentAiBlockReplyWhole) return null;
    final removed = previews.length - kept.length;
    final remaining = item.replyCount - removed;
    return item.copyWith(
      replyCount: remaining < 0 ? 0 : remaining,
      previewReplies: kept,
    );
  }

  /// 「回复 @xxx ：」是 B 站自动拼的引用前缀，判 @ 前先剥掉。
  static bool _hasRealMention(String text) {
    var body = text;
    if (text.startsWith('回复')) {
      final match = _quotePrefix.firstMatch(text);
      if (match != null) body = text.substring(match.end);
    }
    return body.contains('@') && _realMention.hasMatch(body);
  }

  static final RegExp _nameWords = _wordsRegex(const ['肥鱼']);

  static final RegExp _brandWords = _wordsRegex(const [
    '大肥鱼',
    '肥鱼',
    '鲸鱼',
    '大肥鲸',
    '鲸鱼娘',
    '本鲸',
    '本鱼',
    '本肥鱼',
    '主人',
  ]);

  static final RegExp _charWords = _wordsRegex(const ['鱼', '鲸']);

  static final RegExp _killPunct = RegExp(
    r'[：；「」]|[\u2014\u2015\u2500]|--',
  );

  static final RegExp _realMention = RegExp(
    r'(?:^|[^\w.+-])@[\w\u4e00-\u9fa5\u3040-\u30ff\uac00-\ud7af-]',
  );

  static final RegExp _quotePrefix = RegExp(
    r'^回复\s*@[\s\S]{0,40}?\s*[:：]\s*',
  );

  static RegExp _wordsRegex(List<String> words) => RegExp(
    words.map(_expandTraditional).join('|'),
    caseSensitive: false,
  );

  static String _expandTraditional(String word) {
    final buffer = StringBuffer();
    for (final codeUnit in word.codeUnits) {
      final char = String.fromCharCode(codeUnit);
      if (char == '鱼') {
        buffer.write('[鱼魚]');
      } else if (char == '鲸') {
        buffer.write('[鲸鯨]');
      } else {
        buffer.write(char);
      }
    }
    return buffer.toString();
  }
}
