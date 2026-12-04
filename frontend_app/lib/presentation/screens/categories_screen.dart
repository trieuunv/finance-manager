import 'package:flutter/material.dart';

import '../../core/services/storage_service.dart';
import '../../core/services/finance_changes.dart';
import '../../data/models/category_model.dart';
import '../../data/services/category_api_service.dart';

class CategoriesScreen extends StatefulWidget {
  const CategoriesScreen({super.key});

  @override
  State<CategoriesScreen> createState() => _CategoriesScreenState();
}

class _CategoriesScreenState extends State<CategoriesScreen> {
  List<CategoryModel> _categories = [];
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<String> _token() async =>
      await StorageService.getToken() ??
      (throw StateError('Phiên đăng nhập đã hết hạn'));

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final categories = await CategoryApiService.getCategories(
        await _token(),
        includeArchived: true,
      );
      if (mounted) {
        setState(() {
          _categories = categories;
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

  Future<void> _edit([CategoryModel? category]) async {
    final result = await showDialog<Map<String, dynamic>>(
      context: context,
      builder: (context) =>
          _CategoryEditor(category: category, categories: _categories),
    );
    if (result == null) return;
    try {
      final token = await _token();
      if (category == null) {
        await CategoryApiService.createCategory(
          token: token,
          name: result['name'] as String,
          icon: result['icon'] as String,
          color: result['color'] as String,
          type: result['type'] as String,
          parentId: result['parentId'] as String?,
        );
      } else {
        await CategoryApiService.updateCategory(
          token: token,
          id: category.id,
          changes: result,
        );
      }
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _archive(CategoryModel category, bool archived) async {
    try {
      await CategoryApiService.updateCategory(
        token: await _token(),
        id: category.id,
        changes: {'isArchived': archived},
      );
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  Future<void> _delete(CategoryModel category) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Xóa danh mục?'),
        content: const Text(
          'Chỉ có thể xóa danh mục chưa được dùng. Lịch sử sẽ được giữ an toàn.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xóa'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    try {
      await CategoryApiService.deleteCategory(await _token(), category.id);
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Danh mục thu chi')),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: () => _edit(),
      icon: const Icon(Icons.add),
      label: const Text('Thêm danh mục'),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                TextButton(onPressed: _load, child: const Text('Thử lại')),
              ],
            ),
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: ListView(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 96),
              children: [
                for (final type in ['EXPENSE', 'INCOME']) ...[
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 12),
                    child: Text(
                      type == 'EXPENSE' ? 'CHI TIÊU' : 'THU NHẬP',
                      style: Theme.of(context).textTheme.titleSmall,
                    ),
                  ),
                  for (final category in _categories.where(
                    (c) => c.type == type,
                  ))
                    _categoryTile(category),
                ],
              ],
            ),
          ),
  );

  Widget _categoryTile(CategoryModel category) => Card(
    child: Column(
      children: [
        ListTile(
          leading: CircleAvatar(
            backgroundColor: parseCategoryColor(category.color)
                .withValues(alpha: .18),
            child: Icon(
              categoryIcon(category.icon),
              color: parseCategoryColor(category.color),
            ),
          ),
          title: Text(category.name),
          subtitle: Text(
            '${category.type == 'INCOME' ? 'Thu nhập' : 'Chi tiêu'}${category.isArchived ? ' · Đã lưu trữ' : ''}',
          ),
          trailing: PopupMenuButton<String>(
            onSelected: (value) {
              if (value == 'edit') _edit(category);
              if (value == 'archive') _archive(category, true);
              if (value == 'restore') _archive(category, false);
              if (value == 'delete') _delete(category);
            },
            itemBuilder: (_) => [
              if (!category.isDefault)
                const PopupMenuItem(value: 'edit', child: Text('Chỉnh sửa')),
              if (!category.isDefault && !category.isArchived)
                const PopupMenuItem(value: 'archive', child: Text('Lưu trữ')),
              if (!category.isDefault && category.isArchived)
                const PopupMenuItem(value: 'restore', child: Text('Khôi phục')),
              if (!category.isDefault)
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Xóa vĩnh viễn'),
                ),
            ],
          ),
        ),
        for (final child in category.subCategories)
          ListTile(
            contentPadding: const EdgeInsets.only(left: 56, right: 12),
            leading: Icon(
              categoryIcon(child.icon),
              color: parseCategoryColor(child.color),
              size: 20,
            ),
            title: Text(child.name),
            subtitle: child.isArchived ? const Text('Đã lưu trữ') : null,
            trailing: PopupMenuButton<String>(
              onSelected: (value) {
                if (value == 'edit') _edit(child);
                if (value == 'archive') _archive(child, true);
                if (value == 'restore') _archive(child, false);
                if (value == 'delete') _delete(child);
              },
              itemBuilder: (_) => [
                if (!child.isDefault)
                  const PopupMenuItem(value: 'edit', child: Text('Chỉnh sửa')),
                if (!child.isDefault && !child.isArchived)
                  const PopupMenuItem(value: 'archive', child: Text('Lưu trữ')),
                if (!child.isDefault && child.isArchived)
                  const PopupMenuItem(
                    value: 'restore',
                    child: Text('Khôi phục'),
                  ),
                if (!child.isDefault)
                  const PopupMenuItem(
                    value: 'delete',
                    child: Text('Xóa vĩnh viễn'),
                  ),
              ],
            ),
          ),
      ],
    ),
  );
}

class _CategoryEditor extends StatefulWidget {
  const _CategoryEditor({required this.category, required this.categories});
  final CategoryModel? category;
  final List<CategoryModel> categories;
  @override
  State<_CategoryEditor> createState() => _CategoryEditorState();
}

class _CategoryEditorState extends State<_CategoryEditor> {
  final _formKey = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.category?.name ?? '');
  late String _type = widget.category?.type ?? 'EXPENSE';
  late String _icon = widget.category?.icon ?? 'category';
  late String _color = widget.category?.color ?? '#38BDF8';
  late String? _parentId = widget.category?.parentId;
  static const _colors = [
    '#EF4444',
    '#F59E0B',
    '#3B82F6',
    '#EC4899',
    '#10B981',
    '#8B5CF6',
    '#06B6D4',
    '#38BDF8',
  ];
  static const _icons = [
    'category',
    'restaurant',
    'shopping_cart',
    'directions_car',
    'receipt_long',
    'home',
    'payments',
    'card_giftcard',
    'trending_up',
    'school',
    'medical_services',
    'pets',
    'flight',
    'sports_esports',
  ];

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final parents = widget.categories
        .where(
          (c) =>
              c.parentId == null &&
              c.id != widget.category?.id &&
              c.type == _type &&
              !c.isArchived &&
              !c.isDefault,
        )
        .toList();
    return AlertDialog(
      title: Text(
        widget.category == null ? 'Tạo danh mục' : 'Chỉnh sửa danh mục',
      ),
      content: Form(
        key: _formKey,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _name,
                autofocus: true,
                maxLength: 60,
                decoration: const InputDecoration(labelText: 'Tên'),
                validator: (value) => value == null || value.trim().isEmpty
                    ? 'Nhập tên danh mục'
                    : null,
              ),
              DropdownButtonFormField<String>(
                initialValue: _type,
                decoration: const InputDecoration(labelText: 'Loại'),
                items: const [
                  DropdownMenuItem(value: 'EXPENSE', child: Text('Chi tiêu')),
                  DropdownMenuItem(value: 'INCOME', child: Text('Thu nhập')),
                ],
                onChanged: (value) => setState(() {
                  _type = value!;
                  _parentId = null;
                }),
              ),
              DropdownButtonFormField<String?>(
                initialValue: parents.any((p) => p.id == _parentId)
                    ? _parentId
                    : null,
                decoration: const InputDecoration(
                  labelText: 'Danh mục cha (không bắt buộc)',
                ),
                items: [
                  const DropdownMenuItem(
                    value: null,
                    child: Text('Không có — danh mục chính'),
                  ),
                  ...parents.map(
                    (p) => DropdownMenuItem(value: p.id, child: Text(p.name)),
                  ),
                ],
                onChanged: (value) => setState(() => _parentId = value),
              ),
              DropdownButtonFormField<String>(
                initialValue: _icon,
                decoration: const InputDecoration(labelText: 'Biểu tượng'),
                items: _icons
                    .map(
                      (i) => DropdownMenuItem(
                        value: i,
                        child: Row(
                          children: [
                            Icon(categoryIcon(i)),
                            const SizedBox(width: 8),
                            Text(i),
                          ],
                        ),
                      ),
                    )
                    .toList(),
                onChanged: (value) => setState(() => _icon = value!),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                children: _colors
                    .map(
                      (color) => InkWell(
                        onTap: () => setState(() => _color = color),
                        child: CircleAvatar(
                          radius: 14,
                          backgroundColor: parseCategoryColor(color),
                          child: _color == color
                              ? const Icon(
                                  Icons.check,
                                  size: 16,
                                  color: Colors.white,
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
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Hủy'),
        ),
        FilledButton(
          onPressed: () {
            if (_formKey.currentState!.validate()) {
              Navigator.pop(context, {
                'name': _name.text.trim(),
                'type': _type,
                'icon': _icon,
                'color': _color,
                'parentId': _parentId,
              });
            }
          },
          child: const Text('Lưu'),
        ),
      ],
    );
  }
}

Color parseCategoryColor(String hex) {
  try {
    return Color(int.parse(hex.replaceFirst('#', '0xFF')));
  } catch (_) {
    return const Color(0xFF38BDF8);
  }
}

IconData categoryIcon(String name) => switch (name) {
  'restaurant' => Icons.restaurant,
  'shopping_cart' => Icons.shopping_cart,
  'directions_car' => Icons.directions_car,
  'receipt_long' => Icons.receipt_long,
  'home' => Icons.home,
  'payments' => Icons.payments,
  'card_giftcard' => Icons.card_giftcard,
  'trending_up' => Icons.trending_up,
  'school' => Icons.school,
  'medical_services' => Icons.medical_services,
  'pets' => Icons.pets,
  'flight' => Icons.flight,
  'sports_esports' => Icons.sports_esports,
  _ => Icons.category,
};
