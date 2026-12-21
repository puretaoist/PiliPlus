class LiveWebListPayload {
  final List<Map<String, dynamic>> cards;
  final int count;

  const LiveWebListPayload({
    required this.cards,
    required this.count,
  });
}

bool shouldFallbackLiveFeed({
  required bool appSuccess,
  required bool moduleSelect,
  required bool hasCards,
  required bool hasTopContent,
}) {
  if (!appSuccess) return true;
  return moduleSelect ? !hasTopContent : !hasCards;
}

bool shouldFallbackLiveSecondList({
  required bool appSuccess,
  required bool hasCards,
}) => !appSuccess || !hasCards;

bool shouldFallbackLiveAreaList({
  required bool appSuccess,
  required bool hasAreas,
}) => !appSuccess || !hasAreas;

LiveWebListPayload? extractWebLiveList(Map<String, dynamic> body) {
  if (body['code'] != null && _asInt(body['code']) != 0) return null;
  final data = body['data'];
  if (data is! Map) return null;
  final rawList = data['list'];
  if (rawList is! List) return null;
  final cards = <Map<String, dynamic>>[];
  for (final item in rawList) {
    if (item is Map) {
      cards.add(normalizeWebLiveCardJson(item));
    }
  }
  final count =
      _asPositiveInt(data['count']) ??
      _asPositiveInt(data['total']) ??
      cards.length;
  return LiveWebListPayload(cards: cards, count: count);
}

List<Map<String, dynamic>>? extractWebAreaItems(
  Map<String, dynamic> body,
) {
  if (body['code'] != null && _asInt(body['code']) != 0) return null;
  final raw = body['data'];
  if (raw is! List) return null;
  final result = <Map<String, dynamic>>[];
  for (final item in raw) {
    if (item is! Map) continue;
    final id = _asPositiveInt(item['id']);
    final name = _stringOrNull(item['name']);
    if (id == null || name == null) continue;
    result.add({
      'id': id,
      'name': name,
      'pic': _stringOrNull(item['pic']),
      'parent_id': _asPositiveInt(item['parent_id']) ?? 0,
      'parent_name': _stringOrNull(item['parent_name']),
    });
  }
  return result;
}

Map<String, dynamic> normalizeWebLiveCardJson(Map raw) {
  final json = Map<String, dynamic>.from(raw);
  json['roomid'] = _asPositiveInt(raw['roomid']) ?? _asPositiveInt(raw['id']);
  json['id'] = _asPositiveInt(raw['id']);
  json['uid'] = _asPositiveInt(raw['uid']);
  json['uname'] = _stringOrNull(raw['uname']);
  json['face'] = _stringOrNull(raw['face']);
  json['cover'] = _stringOrNull(raw['cover']);
  json['system_cover'] = _stringOrNull(raw['system_cover']);
  json['title'] = _stringOrNull(raw['title']);
  json['area_name'] = _stringOrNull(raw['area_name']);
  json['area_v2_id'] = _asPositiveInt(raw['area_v2_id']);
  json['area_v2_parent_id'] = _asPositiveInt(raw['area_v2_parent_id']);
  json['watched_show'] = raw['watched_show'] is Map
      ? Map<String, dynamic>.from(raw['watched_show'] as Map)
      : null;
  json['feedback'] = raw['feedback'] is List
      ? [
          for (final item in raw['feedback'] as List)
            if (item is Map) Map<String, dynamic>.from(item),
        ]
      : null;
  return json;
}

int? _asPositiveInt(dynamic value) {
  final parsed = switch (value) {
    int number => number,
    num number => number.toInt(),
    String text => int.tryParse(text),
    _ => null,
  };
  return parsed != null && parsed > 0 ? parsed : null;
}

int _asInt(dynamic value) => switch (value) {
  int number => number,
  num number => number.toInt(),
  String text => int.tryParse(text) ?? 0,
  _ => 0,
};

String? _stringOrNull(dynamic value) {
  final text = value?.toString().trim();
  return text == null || text.isEmpty ? null : text;
}
