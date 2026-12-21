/// 本地评论屏蔽规则。
///
/// 只处理调用方明确配置的作者、昵称、关键词、@ 模式和纯表情规则，不访问网络，
/// 也不把评论正文当作 HTML 或脚本解析。
library;

enum LocalCommentMentionMode {
  off(0),
  pureOnly(1),
  twoOrMore(2),
  any(3);

  const LocalCommentMentionMode(this.value);
  final int value;

  static LocalCommentMentionMode fromValue(int value) =>
      LocalCommentMentionMode.values.firstWhere(
        (mode) => mode.value == value,
        orElse: () => LocalCommentMentionMode.off,
      );
}

class LocalCommentBlockRules {
  LocalCommentBlockRules({
    Set<String> authors = const {},
    Set<String> nicknames = const {},
    Set<String> exactNicknames = const {},
    Set<String> keywords = const {},
    this.mentionMode = LocalCommentMentionMode.off,
    this.pureEmotionOnly = false,
    this.enabled = true,
  }) : authorMids = _parseAuthors(authors),
       _nicknameContains = _compileNicknames(nicknames),
       _nicknameExact = _compileNicknames(exactNicknames),
       _keywords = {
         for (final keyword in keywords)
           if (keyword.trim().isNotEmpty) keyword.trim().toLowerCase(),
       };

  final Set<int> authorMids;
  final Set<String> _nicknameContains;
  final Set<String> _nicknameExact;
  final Set<String> _keywords;
  final LocalCommentMentionMode mentionMode;
  final bool pureEmotionOnly;
  final bool enabled;

  bool get active =>
      enabled &&
      (authorMids.isNotEmpty ||
          _nicknameContains.isNotEmpty ||
          _nicknameExact.isNotEmpty ||
          _keywords.isNotEmpty ||
          mentionMode != LocalCommentMentionMode.off ||
          pureEmotionOnly);

  bool blocks({
    required int mid,
    required String nickname,
    required String body,
    Set<String> emoteKeys = const {},
    bool hasAttachments = false,
  }) {
    if (!active) return false;
    if (authorMids.contains(mid)) return true;

    final normalizedName = _normalizeNickname(nickname);
    if (normalizedName.isNotEmpty &&
        (_nicknameExact.contains(normalizedName) ||
            _nicknameContains.any(normalizedName.contains))) {
      return true;
    }

    final lowerBody = body.toLowerCase();
    if (_keywords.any(lowerBody.contains)) return true;

    final bodyWithoutReplyPrefix = _withoutReplyPrefix(body);
    if (_blocksByMentions(bodyWithoutReplyPrefix)) return true;

    return pureEmotionOnly &&
        !hasAttachments &&
        _isPureEmoteComment(bodyWithoutReplyPrefix, emoteKeys);
  }
}

Set<int> _parseAuthors(Set<String> values) => {
  for (final value in values)
    if (int.tryParse(value.trim().split(RegExp(r'\s+')).firstOrNull ?? '')
        case final mid? when mid > 0)
      mid,
};

Set<String> _compileNicknames(Set<String> values) {
  final result = <String>{};
  for (final value in values) {
    final normalized = _normalizeNickname(value);
    if (normalized.isEmpty) continue;
    result.add(normalized);
    final withoutMention =
        normalized.startsWith('@') || normalized.startsWith('＠')
        ? normalized.substring(1).trim()
        : '';
    if (withoutMention.isEmpty) continue;
    result
      ..add(withoutMention)
      ..add('@$withoutMention')
      ..add('＠$withoutMention');
  }
  return result;
}

String _normalizeNickname(String value) => value
    .replaceAll(RegExp(r'[\u200b\u200e\u200f\u2060\ufeff]'), '')
    .trim()
    .toLowerCase();

final RegExp _mentionRegExp = RegExp(
  r'[@＠][^@＠\s\[\],，。．、:：!?！？;；]+',
);
final RegExp _replyPrefixRegExp = RegExp(r'^\s*回复\s*[@＠][^@＠:：\r\n]+[:：]');
final RegExp _emailDomainRegExp = RegExp(
  r'^[@＠][a-zA-Z0-9-]+(?:\.[a-zA-Z0-9-]+)+',
);

String _withoutReplyPrefix(String body) {
  final match = _replyPrefixRegExp.firstMatch(body);
  if (match == null) return body;
  return body.substring(match.end);
}

Iterable<RegExpMatch> _mentions(String body) sync* {
  for (final match in _mentionRegExp.allMatches(body)) {
    if (match.start > 0) {
      final previous = body.codeUnitAt(match.start - 1);
      final isAsciiAlphaNumeric =
          (previous >= 0x30 && previous <= 0x39) ||
          (previous >= 0x41 && previous <= 0x5a) ||
          (previous >= 0x61 && previous <= 0x7a);
      if (isAsciiAlphaNumeric &&
          _emailDomainRegExp.hasMatch(body.substring(match.start))) {
        continue;
      }
    }
    yield match;
  }
}

bool _isPureMentionComment(String body) {
  var cursor = 0;
  var hasMention = false;
  while (cursor < body.length) {
    final current = body.codeUnitAt(cursor);
    if (current == 0x20 ||
        current == 0x09 ||
        current == 0x0A ||
        current == 0x0D ||
        current == 0x5B ||
        current == 0x5D ||
        current == 0x2C ||
        current == 0x2E ||
        current == 0x3001 ||
        current == 0x3002 ||
        current == 0xFF0C ||
        current == 0xFF0E) {
      cursor++;
      continue;
    }
    final match = _mentionRegExp.firstMatch(body.substring(cursor));
    if (match == null || match.start != 0) return false;
    cursor += match.end;
    hasMention = true;
  }
  return hasMention;
}

extension on LocalCommentBlockRules {
  bool _blocksByMentions(String body) {
    if (mentionMode == LocalCommentMentionMode.off) return false;
    if (mentionMode == LocalCommentMentionMode.pureOnly) {
      return _isPureMentionComment(body);
    }
    if (_isPureMentionComment(body)) return true;
    if (mentionMode == LocalCommentMentionMode.twoOrMore) {
      return _mentions(body).take(2).length == 2;
    }
    return _mentions(body).isNotEmpty;
  }
}

bool _isPureEmoteComment(String body, Set<String> emoteKeys) {
  final text = body.trim();
  if (text.isEmpty || emoteKeys.isEmpty) return false;
  var remainder = text;
  var matchedEmote = false;
  final keys = emoteKeys.where((key) => key.isNotEmpty).toList()
    ..sort((a, b) => b.length.compareTo(a.length));
  for (final key in keys) {
    if (!remainder.contains(key)) continue;
    matchedEmote = true;
    remainder = remainder.replaceAll(key, '');
  }
  if (!matchedEmote) return false;
  remainder = remainder.replaceAll(
    RegExp(r'[\s\[\],，。．、:：!?！？;；~～·]+'),
    '',
  );
  return remainder.isEmpty;
}
