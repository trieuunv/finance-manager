import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/finance_changes.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/tag_model.dart';
import '../../data/services/tag_api_service.dart';
import '../widgets/tag_picker.dart' show tagColor;

class TagsScreen extends StatefulWidget {
  const TagsScreen({super.key});

  @override
  State<TagsScreen> createState() => _TagsScreenState();
}

class _TagsScreenState extends State<TagsScreen> {
  static const _colors = [
    '#2196F3',
    '#EF4444',
    '#F59E0B',
    '#10B981',
    '#8B5CF6',
    '#EC4899',
    '#06B6D4',
    '#64748B',
  ];

  List<TagModel> _tags = [];
  bool _loading = true;
  String? _error;

  Future<String> _token() async {
    final message = context.tr('Vui lòng đăng nhập lại');
    return await StorageService.getToken() ?? (throw StateError(message));
  }

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final tags = await TagApiService.getTags(await _token());
      if (mounted) {
        setState(() {
          _tags = tags;
          _loading = false;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _edit([TagModel? tag]) async {
    final result = await showDialog<Map<String, String>>(
      context: context,
      builder: (_) => _TagEditor(tag: tag, colors: _colors),
    );
    if (result == null) return;
    try {
      final token = await _token();
      if (tag == null) {
        await TagApiService.create(
          token: token,
          name: result['name']!,
          color: result['color']!,
        );
      } else {
        await TagApiService.update(
          token: token,
          id: tag.id,
          name: result['name']!,
          color: result['color']!,
        );
      }
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  Future<void> _delete(TagModel tag) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Xóa nhãn?')),
        content: Text(
          context.tr(
            'Nhãn sẽ bị gỡ khỏi {0} giao dịch. Các giao dịch vẫn được giữ lại.',
            [tag.usageCount],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('Xóa')),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await TagApiService.delete(token: await _token(), id: tag.id);
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      if (mounted) _message(error.toString());
    }
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('Quản lý nhãn'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _edit(),
      icon: const Icon(Icons.add),
      label: Text(context.tr('Tạo nhãn')),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                TextButton(
                  onPressed: _load,
                  child: Text(context.tr('Thử lại')),
                ),
              ],
            ),
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: _tags.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 160),
                      Center(child: Text(context.tr('Bạn chưa tạo nhãn nào'))),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
                    itemCount: _tags.length,
                    itemBuilder: (context, index) {
                      final tag = _tags[index];
                      return Card(
                        child: ListTile(
                          leading: CircleAvatar(
                            backgroundColor: tagColor(tag.color),
                          ),
                          title: Text(tag.name),
                          subtitle: Text(
                            context.tr('Được dùng trong {0} giao dịch', [
                              tag.usageCount,
                            ]),
                          ),
                          trailing: PopupMenuButton<String>(
                            onSelected: (action) =>
                                action == 'edit' ? _edit(tag) : _delete(tag),
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text(context.tr('Chỉnh sửa')),
                              ),
                              PopupMenuItem(
                                value: 'delete',
                                child: Text(context.tr('Xóa')),
                              ),
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
  );
}

class _TagEditor extends StatefulWidget {
  final TagModel? tag;
  final List<String> colors;
  const _TagEditor({required this.tag, required this.colors});

  @override
  State<_TagEditor> createState() => _TagEditorState();
}

class _TagEditorState extends State<_TagEditor> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.tag?.name ?? '');
  late String _color = widget.tag?.color ?? widget.colors.first;

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr(widget.tag == null ? 'Tạo nhãn' : 'Chỉnh sửa nhãn')),
    content: Form(
      key: _formKey,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            autofocus: true,
            maxLength: 50,
            decoration: InputDecoration(labelText: context.tr('Tên nhãn')),
            validator: (value) => value == null || value.trim().isEmpty
                ? context.tr('Tên nhãn không được để trống')
                : null,
          ),
          const SizedBox(height: 8),
          Align(
            alignment: Alignment.centerLeft,
            child: Text(context.tr('Màu nhãn')),
          ),
          const SizedBox(height: 8),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: widget.colors
                .map(
                  (color) => InkWell(
                    onTap: () => setState(() => _color = color),
                    child: CircleAvatar(
                      radius: 17,
                      backgroundColor: tagColor(color),
                      child: _color == color
                          ? const Icon(
                              Icons.check,
                              color: Colors.white,
                              size: 18,
                            )
                          : null,
                    ),
                  ),
                )
                .toList(),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Hủy')),
      ),
      FilledButton(
        onPressed: () {
          if (!_formKey.currentState!.validate()) return;
          Navigator.pop(context, {'name': _name.text.trim(), 'color': _color});
        },
        child: Text(context.tr('Lưu')),
      ),
    ],
  );
}
