import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/tag_model.dart';

Color tagColor(String value) {
  try {
    return Color(int.parse(value.replaceFirst('#', '0xFF')));
  } catch (_) {
    return const Color(0xFF2196F3);
  }
}

class TagPicker extends StatelessWidget {
  final List<TagModel> tags;
  final Set<String> selectedIds;
  final ValueChanged<Set<String>> onChanged;

  const TagPicker({
    super.key,
    required this.tags,
    required this.selectedIds,
    required this.onChanged,
  });

  @override
  Widget build(BuildContext context) {
    if (tags.isEmpty) {
      return Text(context.tr('Chưa có nhãn. Hãy tạo nhãn trước.'));
    }
    return Wrap(
      spacing: 8,
      runSpacing: 4,
      children: tags.map((tag) {
        final color = tagColor(tag.color);
        final selected = selectedIds.contains(tag.id);
        return FilterChip(
          avatar: CircleAvatar(backgroundColor: color, radius: 7),
          label: Text(tag.name),
          selected: selected,
          onSelected: (value) {
            final next = {...selectedIds};
            if (value) {
              next.add(tag.id);
            } else {
              next.remove(tag.id);
            }
            onChanged(next);
          },
          selectedColor: color.withValues(alpha: .2),
          side: BorderSide(color: color.withValues(alpha: .65)),
          visualDensity: VisualDensity.compact,
        );
      }).toList(),
    );
  }
}

class TagSelectionDialog extends StatefulWidget {
  final List<TagModel> tags;
  final List<String> selectedIds;

  const TagSelectionDialog({
    super.key,
    required this.tags,
    required this.selectedIds,
  });

  @override
  State<TagSelectionDialog> createState() => _TagSelectionDialogState();
}

class _TagSelectionDialogState extends State<TagSelectionDialog> {
  late Set<String> _selected = widget.selectedIds.toSet();

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Chọn nhãn giao dịch')),
    content: SizedBox(
      width: 420,
      child: SingleChildScrollView(
        child: TagPicker(
          tags: widget.tags,
          selectedIds: _selected,
          onChanged: (ids) => setState(() => _selected = ids),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Hủy')),
      ),
      FilledButton(
        onPressed: () => Navigator.pop(context, _selected.toList()),
        child: Text(context.tr('Áp dụng')),
      ),
    ],
  );
}
