import 'package:PiliPlus/models/home/rcmd/interest_choose.dart';
import 'package:material_ui/material_ui.dart';

class InterestSheet extends StatefulWidget {
  final InterestChoose data;
  final void Function(int id, String result, String posIds) onConfirm;

  const InterestSheet({
    super.key,
    required this.data,
    required this.onConfirm,
  });

  @override
  State<InterestSheet> createState() => _InterestSheetState();
}

class _InterestSheetState extends State<InterestSheet> {
  int? _genderId;
  int? _ageId;
  final _selected = <String>{};

  late final String _posIds = widget.data.items
      .expand(
        (item) => item.subItems.isEmpty
            ? ['${item.id}']
            : item.subItems.map((sub) => '${item.id}.${sub.id}'),
      )
      .join(',');

  String _result() {
    final parts = <String>[];
    for (final item in widget.data.items) {
      if (item.subItems.isEmpty) {
        if (_selected.contains('${item.id}')) parts.add('${item.id}');
      } else {
        for (final sub in item.subItems) {
          final key = '${item.id}.${sub.id}';
          if (_selected.contains(key)) parts.add(key);
        }
      }
    }
    if (_genderId case final id?) parts.add('$id');
    if (_ageId case final id?) parts.add('$id');
    return parts.join(',');
  }

  bool get _canConfirm =>
      _selected.isNotEmpty || _genderId != null || _ageId != null;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return ConstrainedBox(
      constraints: BoxConstraints(
        maxHeight: MediaQuery.sizeOf(context).height * 0.86,
      ),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 12, 8),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    widget.data.title.isEmpty ? '选择感兴趣的内容' : widget.data.title,
                    style: theme.textTheme.titleLarge,
                  ),
                ),
                IconButton(
                  onPressed: () => Navigator.of(context).pop(),
                  icon: const Icon(Icons.close),
                  tooltip: '关闭',
                ),
              ],
            ),
          ),
          Expanded(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.data.subTitle.isNotEmpty)
                    Text(
                      widget.data.subTitle,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  if (widget.data.genders.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      widget.data.genderTitle.isEmpty
                          ? '性别'
                          : widget.data.genderTitle,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in widget.data.genders)
                          FilterChip(
                            label: Text(item.title),
                            selected: _genderId == item.id,
                            onSelected: (_) => setState(
                              () => _genderId = _genderId == item.id
                                  ? null
                                  : item.id,
                            ),
                          ),
                      ],
                    ),
                  ],
                  if (widget.data.ages.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Text(
                      widget.data.ageTitle.isEmpty
                          ? '年龄'
                          : widget.data.ageTitle,
                      style: theme.textTheme.titleSmall,
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final item in widget.data.ages)
                          FilterChip(
                            label: Text(item.title),
                            selected: _ageId == item.id,
                            onSelected: (_) => setState(
                              () => _ageId = _ageId == item.id ? null : item.id,
                            ),
                          ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 16),
                  Text('你想看什么', style: theme.textTheme.titleSmall),
                  for (final item in widget.data.items) ...[
                    const SizedBox(height: 10),
                    Text(item.name, style: theme.textTheme.labelLarge),
                    const SizedBox(height: 6),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (item.subItems.isEmpty)
                          FilterChip(
                            label: Text(item.name),
                            selected: _selected.contains('${item.id}'),
                            onSelected: (_) => setState(() {
                              final key = '${item.id}';
                              if (!_selected.remove(key)) _selected.add(key);
                            }),
                          )
                        else
                          for (final sub in item.subItems)
                            FilterChip(
                              label: Text(sub.name),
                              selected: _selected.contains(
                                '${item.id}.${sub.id}',
                              ),
                              onSelected: (_) => setState(() {
                                final key = '${item.id}.${sub.id}';
                                if (!_selected.remove(key)) _selected.add(key);
                              }),
                            ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(
                  onPressed: _canConfirm
                      ? () => widget.onConfirm(
                          widget.data.uniqueId,
                          _result(),
                          _posIds,
                        )
                      : null,
                  child: Text(
                    widget.data.confirmText.isEmpty
                        ? '确认'
                        : widget.data.confirmText,
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
