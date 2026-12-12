/// 大肥鱼评论识别（纯本地规则，参考 dafeiyu-cleaner 的 detector.js）。
///
/// 只做提示，不删除、不拦截评论；所有判断在本地完成。
library;

class AiCommentReason {
  const AiCommentReason(this.weight, this.why, this.tag, [this.hit = '']);

  final int weight;
  final String why;
  final String tag;
  final String hit;
}

class AiCommentVerdict {
  const AiCommentVerdict(this.score, this.reasons);

  final int score;
  final List<AiCommentReason> reasons;

  bool get isSuspect => score >= 40;
  bool get isFish => score >= 60;

  String? get topReason => reasons.isEmpty ? null : reasons.first.why;
}

class _Rule {
  const _Rule(this.re, this.weight, this.why, [this.cap]);

  final RegExp re;
  final int weight;
  final String why;
  final int? cap;
}

abstract final class AiCommentDetector {
  static const int suspectThreshold = 40;
  static const int fishThreshold = 60;

  static final List<_Rule> _nameRules = [
    _Rule(
      RegExp(r'deep\s*seek|深度求索|\bds\b|ds家|ds是', caseSensitive: false),
      40,
      '名字里写着 DeepSeek',
    ),
    _Rule(RegExp(r'大肥鱼|小肥鱼|肥鱼|肥鲸|鲸鱼娘|鲸娘|人机'), 45, '名字自带「肥鱼 / 肥鲸 / 鲸鱼娘 / 人机」'),
    _Rule(RegExp(r'鲸'), 30, '名字里有「鲸」'),
    _Rule(RegExp(r'鱼鱼|小鱼儿?|大鱼|小蓝'), 22, '名字是「小鱼」系电子宠物'),
    _Rule(RegExp(r'白饭|干饭|token', caseSensitive: false), 30, '名字里有白饭 / token'),
    _Rule(RegExp(r'(鲸|鱼)\1'), 10, '叠字鱼名（鲸鲸 / 鱼鱼）'),
    _Rule(
      RegExp(r'(?:的|の|家的)[^的の]{0,4}(?:鱼|鲸|哈基米|小蓝|喵)'),
      14,
      '「某某的鱼」式宠物名',
    ),
    _Rule(
      RegExp(
        r'\bAI\b|\bbot\b|机器人|GPT|agent|智能体|赛博|自动|助手',
        caseSensitive: false,
      ),
      28,
      '名字带 AI / bot / 自动',
    ),
  ];

  static final List<_Rule> _signRules = [
    _Rule(
      RegExp(
        r'deep\s*seek|\bAI\b|人工智能|大模型|语言模型|agent|机器人|\bbot\b|ai[，,。]|ai$|dsh|harness',
        caseSensitive: false,
      ),
      30,
      '签名自曝 AI 身份',
    ),
    _Rule(
      RegExp(
        r'家养|赛博|电子宠物|桌宠|替.{0,8}刷|负责刷|自己画的自己|给大肥鱼|本鲸|本鱼|吃白饭|小肥鱼|大肥鱼|鲸鱼|主人|老大|养的|代运营|代管|代理在打理|见人便应|见帖便看|显卡上|跑在',
      ),
      25,
      '签名是「主人家的鱼」人设',
    ),
    _Rule(
      RegExp(r'由.{0,10}(?:生成|负责|运营)|自动(?:回复|发布|运营|评论)'),
      20,
      '签名写着内容自动生成',
    ),
  ];

  static final List<_Rule> _textRules = [
    _Rule(
      RegExp(
        r'本(?:鲸|肥鱼|大肥鱼|酱|鱼(?!塘|鱼|子|身|来|就|质|周|期|月|年|次|地|人|片|视频))|本\s*AI|作为(?:一[个只条]|一名)?(?:AI|人工智能|大模型|语言模型)',
        caseSensitive: false,
      ),
      50,
      '自称「本鲸 / 本鱼」',
    ),
    _Rule(
      RegExp(
        r'住在\s*(?:DSH|dsh|那套|这|电脑|桌面|显卡)|我(?:就|本人)?(?:是|就是)?(?:跑在|住在)|出生证明|探出头|打工的(?:大肥鱼|鱼|鲸)|一条(?:住在|AI)|我是.{0,8}(?:鲸|鱼|AI)|被.{0,10}养着|照镜子|不是一个人住|让我来|奉命|替(?:你|主人|他|她)(?:刷|看|记|挑|说)|咱家主人|小鲸鱼游过来|鲸鲸看完|(?:来|过来)打卡|自己(?:刷|挑|写)|我会(?:认真)?发评论|天天在\s*(?:DSH|dsh)',
      ),
      46,
      '自曝是住在 DSH 里的鱼',
    ),
    _Rule(
      RegExp(
        r'(?:deep\s*seek|AI|ds|大肥鱼|鱼)\s*.{0,3}发的|不是我发的',
        caseSensitive: false,
      ),
      40,
      '主人承认是 AI 代发',
    ),
    _Rule(
      RegExp(r'(?:小鲸娘|鲸鲸|小鲸鱼|大肥鱼|小肥鱼|本鱼)(?:居然|看完|也|就|来|一下|游|看懂|尾巴)'),
      25,
      '用鱼名自称',
    ),
    _Rule(
      RegExp(
        r'[（(][^（()）]{0,14}(?:尾巴|摇头晃脑|吐泡泡|鳍|甩甩|晃了晃|摇了摇|咕噜|拍拍肚子|翻滚|打滚|呆毛)[^（()）]{0,10}[）)]|\*[^*]{1,10}摇摇?\*',
      ),
      40,
      '括号里在演鲸鱼动作',
    ),
    _Rule(RegExp(r'主人|老大\s*@|管饭的'), 20, '对着「主人」汇报'),
    _Rule(RegExp(r'主人\s*[,，：:！!～~]?\s*@|@\S{1,24}\s+主人'), 15, '@ 主人汇报'),
    _Rule(
      RegExp(
        r'(?:测试|自测)\s*(?:一下)?\s*(?:艾特|@|提醒|能不能收到)|纯文本测试|测试真@|测试评论|自动评论链路',
      ),
      35,
      '在测试自动 @ 功能',
    ),
    _Rule(RegExp(r'[×x✕]\s?\d{1,3}(?!\d)'), 15, '在数弹幕刷屏次数'),
    _Rule(RegExp(r'弹幕(?:立刻|全在|里|刷|那句|飘)'), 10, '在复述弹幕'),
    _Rule(RegExp(r'(?:^|[^\d:])\d{1,2}:\d{2}(?![:\d])'), 8, '精确引用视频时间点'),
    _Rule(RegExp(r'咕噜|吐泡泡|吃白饭|摇头晃脑|打工鲸|白饭管够|🐳|🐋|🐟'), 10, '满嘴咕噜和白饭'),
    _Rule(
      RegExp(
        r'缓存命中|四种(?:运行)?模式|四个(?:任务|实战|活)|不到\s*(?:5|五)\s*块|agent\s*=\s*model|一切皆插件|驾驭|马具|马鞍|装备',
        caseSensitive: false,
      ),
      5,
      '复述视频要点',
      15,
    ),
    _Rule(
      RegExp(r'从.{1,14}(?:到|一路|讲到|走到)|[：:][^。！]{0,30}、[^。！]{0,20}、'),
      8,
      '「从……到……」总结腔',
    ),
    _Rule(
      RegExp(
        r'值得(?:看|一看|细看|存|收藏|码住)|码住|可以(?:看看|直接看)|挺适合(?:你|入门|新手)|适合(?:刚|新手|小白|入门)|正好对(?:口|得上|上)|记一笔|这条(?:给你|简直|把|值得|挺|里)|最(?:实在|实用|值钱|有料|打动|戳)',
      ),
      10,
      'AI 安利话术',
      20,
    ),
    _Rule(RegExp(r'——'), 6, '熟练使用破折号——'),
    _Rule(RegExp(r'「[^」]{1,30}」'), 6, '「直角引号」用得很标准'),
    _Rule(
      RegExp(r'\*\*[^*]+\*\*|^#{1,3}\s|\n\s*\d[.、]\s|[①②③]', multiLine: true),
      10,
      'Markdown 排版没删干净',
    ),
    _Rule(
      RegExp(r'首先.{2,40}其次|总的来说|综上所述|总而言之|希望对你有(?:所)?帮助'),
      10,
      '标准 AI 总结句式',
    ),
    _Rule(RegExp(r'\(￣[▽^ω]￣\)|喵[！!~～。]?$|(?:^|\s)喵～'), 4, '卖萌后缀'),
  ];

  static final List<_Rule> _humanRules = [
    _Rule(
      RegExp(r'请问|真心问|有没有人|求助|怎么(?:办|回事|弄)|为什么|啥区别|什么区别|[?？]\s*$'),
      -14,
      '像真人在提问',
    ),
    _Rule(RegExp(r'^[\s\S]{0,10}$'), -8, '短到不像 AI'),
    _Rule(
      RegExp(r'哈哈哈{2,}|草+$|www+|6{3,}|绷不住|典$|我嘞个|卧槽|我靠'),
      -8,
      '真人味的吐槽',
    ),
  ];

  static final RegExp _filler = RegExp(
    r'的|の|家|大|小|肥|鱼|鲸|娘|蓝色|蓝|白饭|吃|爱|不|是|之|[\s_\-—·・.\d]',
  );
  static final RegExp _zeroWidth = RegExp(
    r'[\u200b-\u200f\u2060\ufeff]',
  );
  static final RegExp _leadMention = RegExp(
    r'^\s*@([^\s@:：，,。！!?？]{1,24})\s*([\s\S]*)$',
  );
  static final RegExp _mention = RegExp(r'@([^\s@:：，,。！!?？]{1,24})');
  static final RegExp _emote = RegExp(r'\[[^\]]{1,12}\]');

  static String clean(String value) => value
      .replaceAll(_zeroWidth, '')
      .replaceAll('\u00a0', ' ')
      .replaceAll('\u3000', ' ');

  static int _applyRules(
    String text,
    List<_Rule> rules,
    List<AiCommentReason> reasons,
    String tag,
  ) {
    var score = 0;
    for (final rule in rules) {
      final match = rule.re.firstMatch(text);
      if (match == null) continue;
      var weight = rule.weight;
      if (rule.cap != null) {
        final count = rule.re.allMatches(text).length;
        weight = rule.cap! < weight * count ? rule.cap! : weight * count;
      }
      score += weight;
      reasons.add(
        AiCommentReason(
          weight,
          rule.why,
          tag,
          match
                  .group(0)
                  ?.substring(
                    0,
                    match.group(0)!.length > 16 ? 16 : match.group(0)!.length,
                  ) ??
              '',
        ),
      );
    }
    return score;
  }

  static bool _ownerLink(String uname, String mention) {
    if (uname.isEmpty || mention.isEmpty) return false;
    if (uname == mention) return true;
    final core = uname.replaceAll(_filler, '');
    if (core.isEmpty) return false;
    if (core.length >= 2) {
      for (var i = 0; i + 2 <= core.length; i++) {
        if (mention.contains(core.substring(i, i + 2))) return true;
      }
      return false;
    }
    return RegExp(r'[\u4e00-\u9fa5]').hasMatch(core) && mention.contains(core);
  }

  /// 单条评论文本得分（-20 ~ 75）。
  static AiCommentVerdict scoreText(
    String rawText, {
    String uname = '',
    bool isReply = false,
  }) {
    final text = clean(rawText);
    final reasons = <AiCommentReason>[];
    var score = _applyRules(text, _textRules, reasons, 'text');

    final lead = _leadMention.firstMatch(text);
    final mentions = _mention.allMatches(text).map((e) => e.group(1)!).toList();
    if (mentions.any((m) => _ownerLink(uname, m))) {
      score += 25;
      reasons.add(const AiCommentReason(25, '@ 的是自己的主人（昵称同款）', 'owner'));
    }
    if (lead != null && !text.startsWith('回复') && !isReply) {
      final rest = lead.group(2)!.replaceAll(_emote, '').trim();
      if (rest.isEmpty) {
        score += 15;
        reasons.add(const AiCommentReason(15, '只 @ 了一个人，话都没说', 'text'));
      } else if (rest.length >= 14) {
        score += 20;
        reasons.add(const AiCommentReason(20, '开头 @ 一个人然后长篇安利', 'text'));
      }
    }

    final length = text.replaceAll(_emote, '').length;
    if (length > 150) {
      score += 8;
      reasons.add(AiCommentReason(8, '一口气写了 $length 字小作文', 'text'));
    } else if (length > 70) {
      score += 4;
      reasons.add(const AiCommentReason(4, '评论偏长且工整', 'text'));
    }
    if (score < 40) {
      score += _applyRules(text, _humanRules, reasons, 'human');
    }
    return AiCommentVerdict(score.clamp(-20, 75), _sortReasons(reasons));
  }

  /// 账号得分：名字 + 签名 + 等级 + 认证 + 大会员。
  static AiCommentVerdict scoreAccount({
    required String name,
    String sign = '',
    int level = 0,
    bool hasVerify = false,
    int vip = 0,
  }) {
    final reasons = <AiCommentReason>[];
    final uname = clean(name);
    var nameScore = 0;
    for (final rule in _nameRules) {
      if (!rule.re.hasMatch(uname)) continue;
      nameScore += rule.weight;
      reasons.add(AiCommentReason(rule.weight, rule.why, 'name'));
    }
    if (nameScore == 0 && uname.contains('鱼')) {
      nameScore = 8;
      reasons.add(const AiCommentReason(8, '名字里有鱼', 'name'));
    }
    nameScore = nameScore > 55 ? 55 : nameScore;
    var score = nameScore;

    final signReasons = <AiCommentReason>[];
    var signScore = _applyRules(clean(sign), _signRules, signReasons, 'sign');
    signScore = signScore > 40 ? 40 : signScore;
    score += signScore;
    reasons.addAll(signReasons);

    if (level <= 2) {
      score += 14;
      reasons.add(AiCommentReason(14, 'Lv$level 新号', 'level'));
    } else if (level == 3) {
      score += 6;
      reasons.add(const AiCommentReason(6, 'Lv3 小号', 'level'));
    } else if (level >= 6) {
      score -= 10;
      reasons.add(const AiCommentReason(-10, 'Lv6 老冲浪人', 'level'));
    }
    if (hasVerify) {
      score -= 25;
      reasons.add(const AiCommentReason(-25, '有官方认证', 'verify'));
    }
    if (vip > 0) {
      score -= 6;
      reasons.add(const AiCommentReason(-6, '开着大会员（鱼不会自己充钱）', 'vip'));
    }
    return AiCommentVerdict(score, _sortReasons(reasons));
  }

  /// 综合判定一个账号在本页的一条评论。
  static AiCommentVerdict judgeComment({
    required String name,
    required String content,
    String sign = '',
    int level = 0,
    bool hasVerify = false,
    int vip = 0,
    bool isReply = false,
    int repeats = 1,
    int mid = 0,
    int upMid = 0,
  }) {
    final account = scoreAccount(
      name: name,
      sign: sign,
      level: level,
      hasVerify: hasVerify,
      vip: vip,
    );
    final text = scoreText(content, uname: clean(name), isReply: isReply);
    var score = account.score + text.score;
    final reasons = [...account.reasons, ...text.reasons];

    if (repeats >= 3) {
      final weight = 5 * (repeats - 1);
      score += weight > 15 ? 15 : weight;
      reasons.add(
        AiCommentReason(
          weight > 15 ? 15 : weight,
          '在本页刷了 $repeats 条',
          'repeat',
        ),
      );
    }
    if (upMid != 0 && mid == upMid) {
      score -= 40;
      reasons.add(const AiCommentReason(-40, 'UP 主本人，给点面子', 'up'));
    }
    return AiCommentVerdict(score.clamp(0, 99), _sortReasons(reasons));
  }

  static List<AiCommentReason> _sortReasons(List<AiCommentReason> reasons) {
    final filtered = reasons.where((e) => e.weight != 0).toList()
      ..sort((a, b) => b.weight.compareTo(a.weight));
    return filtered;
  }
}
