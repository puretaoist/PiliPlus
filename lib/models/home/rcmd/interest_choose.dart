import 'package:PiliPlus/models/home/rcmd/result.dart';

class RcmdFeedResult {
  final List<RcmdVideoItemAppModel> items;
  final InterestChoose? interestChoose;
  final FeedToast? toast;

  const RcmdFeedResult({
    required this.items,
    this.interestChoose,
    this.toast,
  });
}

class FeedToast {
  final bool hasToast;
  final String message;

  const FeedToast(this.hasToast, this.message);
}

class InterestChoose {
  final int style;
  final int uniqueId;
  final String title;
  final String subTitle;
  final String confirmText;
  final List<InterestOption> genders;
  final String genderTitle;
  final List<InterestOption> ages;
  final String ageTitle;
  final List<InterestItem> items;

  const InterestChoose({
    required this.style,
    required this.uniqueId,
    required this.title,
    required this.subTitle,
    required this.confirmText,
    required this.genders,
    required this.genderTitle,
    required this.ages,
    required this.ageTitle,
    required this.items,
  });

  factory InterestChoose.fromJson(Map<String, dynamic> json) {
    final genders = json['genders'] as List?;
    final ages = json['ages'] as List?;
    final items = json['items'] as List?;
    return InterestChoose(
      style: (json['style'] as num?)?.toInt() ?? 0,
      uniqueId: (json['unique_id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
      subTitle: json['sub_title'] as String? ?? '',
      confirmText: json['confirm_text'] as String? ?? '',
      genders:
          genders
              ?.whereType<Map>()
              .map((e) => InterestOption.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      genderTitle: json['gender_title'] as String? ?? '',
      ages:
          ages
              ?.whereType<Map>()
              .map((e) => InterestOption.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
      ageTitle: json['age_title'] as String? ?? '',
      items:
          items
              ?.whereType<Map>()
              .map((e) => InterestItem.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
    );
  }
}

class InterestOption {
  final int id;
  final String title;

  const InterestOption({required this.id, required this.title});

  factory InterestOption.fromJson(Map<String, dynamic> json) {
    return InterestOption(
      id: (json['id'] as num?)?.toInt() ?? 0,
      title: json['title'] as String? ?? '',
    );
  }
}

class InterestItem {
  final int id;
  final String name;
  final String icon;
  final List<InterestSubItem> subItems;

  const InterestItem({
    required this.id,
    required this.name,
    required this.icon,
    required this.subItems,
  });

  factory InterestItem.fromJson(Map<String, dynamic> json) {
    final subs = json['sub_items'] as List?;
    return InterestItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
      icon: json['icon'] as String? ?? '',
      subItems:
          subs
              ?.whereType<Map>()
              .map((e) => InterestSubItem.fromJson(e.cast<String, dynamic>()))
              .toList() ??
          const [],
    );
  }
}

class InterestSubItem {
  final int id;
  final String name;

  const InterestSubItem({required this.id, required this.name});

  factory InterestSubItem.fromJson(Map<String, dynamic> json) {
    return InterestSubItem(
      id: (json['id'] as num?)?.toInt() ?? 0,
      name: json['name'] as String? ?? '',
    );
  }
}
