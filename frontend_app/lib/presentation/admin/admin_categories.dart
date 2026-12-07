import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/models/category_model.dart';
import '../../data/services/admin_api_service.dart';
import '../widgets/adaptive_tile.dart';
import 'admin_widgets.dart';
import 'admin_change_history.dart';

class AdminCategories extends StatefulWidget {
  final AdminIdentity identity;
  final int revision;
  final AdminAccessCheck onAccessError;
  final Future<void> Function(AdminMutationOutcome?) onChanged;
  const AdminCategories({
    super.key,
    required this.identity,
    required this.revision,
    required this.onAccessError,
    required this.onChanged,
  });
  @override
  State<AdminCategories> createState() => _AdminCategoriesState();
}

class _AdminCategoriesState extends State<AdminCategories> {
  int _page = 1;
  String _search = '';
  String? _type, _archived;
  bool _roots = false;
  static const _icons = {
    'category': 'Chung',
    'restaurant': 'Ăn uống',
    'directions_car': 'Di chuyển',
    'shopping_bag': 'Mua sắm',
    'receipt_long': 'Hóa đơn',
    'payments': 'Thu nhập',
    'medical_services': 'Sức khỏe',
  };
  static const _colors = [
    '#0369A1',
    '#16A34A',
    '#D97706',
    '#DC2626',
    '#7C3AED',
    '#DB2777',
  ];

  Future<void> _edit({CategoryModel? item, CategoryModel? parent}) async {
    final name = TextEditingController(text: item?.name ?? '');
    var icon = item?.icon ?? 'category', color = item?.color ?? _colors.first;
    var type = item?.type ?? parent?.type ?? 'EXPENSE';
    try {
      final result = await showAdminMutation(
        context,
        AdminMutationDialog(
          title: item == null
              ? parent == null
                    ? 'Tạo danh mục gốc'
                    : 'Tạo danh mục con'
              : 'Sửa danh mục hệ thống',
          explanation: parent != null
              ? context.tr(
                  'Danh mục cha: {0}\nDanh mục này được dùng chung cho mọi tài khoản.',
                  [parent.name],
                )
              : context.tr(
                  'Danh mục hệ thống được dùng chung cho mọi tài khoản. Loại và danh mục cha được giữ cố định sau khi tạo.',
                ),
          onAccessError: widget.onAccessError,
          fields: (context, enabled) => StatefulBuilder(
            builder: (context, update) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextFormField(
                  controller: name,
                  enabled: enabled,
                  maxLength: 60,
                  decoration: InputDecoration(
                    labelText: context.tr('Tên danh mục'),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? context.tr('Vui lòng nhập thông tin')
                      : null,
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  initialValue: type,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Loại danh mục'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'EXPENSE',
                      child: Text(context.tr('Chi tiêu')),
                    ),
                    DropdownMenuItem(
                      value: 'INCOME',
                      child: Text(context.tr('Thu nhập')),
                    ),
                  ],
                  onChanged: enabled && item == null && parent == null
                      ? (value) => update(() => type = value!)
                      : null,
                ),
                const SizedBox(height: 16),
                DropdownButtonFormField<String>(
                  initialValue: icon,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Biểu tượng'),
                  ),
                  items: {..._icons, if (!_icons.containsKey(icon)) icon: icon}
                      .entries
                      .map(
                        (entry) => DropdownMenuItem(
                          value: entry.key,
                          child: Text(context.tr(entry.value)),
                        ),
                      )
                      .toList(),
                  onChanged: enabled
                      ? (value) => update(() => icon = value!)
                      : null,
                ),
                const SizedBox(height: 16),
                Text(context.tr('Màu hiển thị')),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final value in {..._colors, color})
                      Semantics(
                        selected: color == value,
                        child: IconButton(
                          tooltip: context.tr('Chọn màu {0}', [value]),
                          onPressed: enabled
                              ? () => update(() => color = value)
                              : null,
                          icon: Icon(
                            color == value ? Icons.check_circle : Icons.circle,
                            color: adminCategoryColor(value),
                          ),
                          iconSize: 30,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          submit: (reason) async {
            await AdminApiService.request(
              item == null
                  ? 'admin/categories'
                  : 'admin/categories/${Uri.encodeComponent(item.id)}',
              method: item == null ? 'POST' : 'PATCH',
              body: {
                'name': name.text.trim(),
                'icon': icon,
                'color': color,
                'reason': reason,
                if (item?.updatedAt != null)
                  'expectedUpdatedAt': item!.updatedAt!.toIso8601String(),
                if (item == null) 'type': type,
                if (parent != null) 'parentId': parent.id,
              },
            );
          },
        ),
      );
      await widget.onChanged(result);
    } finally {
      name.dispose();
    }
  }

  Future<void> _archive(CategoryModel item) async {
    final result = await showAdminMutation(
      context,
      AdminMutationDialog(
        title: item.isArchived ? 'Khôi phục danh mục' : 'Lưu trữ danh mục',
        explanation: context.tr('Danh mục: {0}\n{1}', [
          item.name,
          context.tr(
            item.isArchived ? 'Cần khôi phục danh mục cha trước danh mục con.' : 'Danh mục con cũng sẽ được lưu trữ. Lịch sử giao dịch vẫn được giữ.',
          ),
        ]),
        fields: (_, _) => const SizedBox.shrink(),
        onAccessError: widget.onAccessError,
        submit: (reason) async {
          await AdminApiService.request(
            'admin/categories/${Uri.encodeComponent(item.id)}',
            method: 'PATCH',
            body: {
              'isArchived': !item.isArchived,
              'reason': reason,
              if (item.updatedAt != null)
                'expectedUpdatedAt': item.updatedAt!.toIso8601String(),
            },
          );
        },
      ),
    );
    await widget.onChanged(result);
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminSectionTitle(
          title: 'Danh mục hệ thống',
          subtitle: 'Quản lý danh mục dùng chung và cấu trúc danh mục cha/con.',
          action: widget.identity.can('categories:manage')
              ? FilledButton.icon(
                  onPressed: () => _edit(),
                  icon: const Icon(Icons.add),
                  label: Text(context.tr('Tạo danh mục gốc')),
                )
              : null,
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 300,
              child: AdminSearchField(
                value: _search,
                label: 'Tìm tên danh mục',
                onSearch: (value) => setState(() {
                  _search = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 180,
              child: DropdownButtonFormField<String>(
                initialValue: _type,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Loại danh mục'),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.tr('Tất cả loại')),
                  ),
                  DropdownMenuItem(
                    value: 'EXPENSE',
                    child: Text(context.tr('Chi tiêu')),
                  ),
                  DropdownMenuItem(
                    value: 'INCOME',
                    child: Text(context.tr('Thu nhập')),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _type = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 200,
              child: DropdownButtonFormField<String>(
                initialValue: _archived,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Trạng thái'),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.tr('Tất cả trạng thái')),
                  ),
                  DropdownMenuItem(
                    value: 'false',
                    child: Text(context.tr('Đang sử dụng')),
                  ),
                  DropdownMenuItem(
                    value: 'true',
                    child: Text(context.tr('Đã lưu trữ')),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _archived = value;
                  _page = 1;
                }),
              ),
            ),
            FilterChip(
              label: Text(context.tr('Chỉ danh mục gốc')),
              selected: _roots,
              onSelected: (value) => setState(() {
                _roots = value;
                _page = 1;
              }),
            ),
          ],
        ),
        const SizedBox(height: 20),
        AdminLoad<AdminPage<CategoryModel>>(
          queryKey: '$_page:$_search:$_type:$_archived:$_roots',
          revision: widget.revision,
          onAccessError: widget.onAccessError,
          load: () => AdminApiService.categories(
            page: _page,
            search: _search,
            type: _type,
            archived: _archived,
            roots: _roots,
          ),
          builder: (data) => Column(
            children: [
              if (data.items.isEmpty)
                const AdminEmpty('Không tìm thấy danh mục phù hợp.'),
              for (final item in data.items)
                Card(
                  elevation: 0,
                  child: AdaptiveTile(
                    leading: CircleAvatar(
                      backgroundColor: adminCategoryColor(item.color)
                          .withValues(alpha: .15),
                      child: Icon(
                        item.parentId == null
                            ? Icons.folder_outlined
                            : Icons.subdirectory_arrow_right,
                      ),
                    ),
                    title: Text(
                      item.name,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                    subtitle: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            AdminBadge(
                              item.type == 'EXPENSE'
                                  ? context.tr('Chi tiêu')
                                  : context.tr('Thu nhập'),
                            ),
                            AdminBadge(
                              item.isArchived
                                  ? 'ARCHIVED'
                                  : context.tr('Đang sử dụng'),
                            ),
                          ],
                        ),
                        const SizedBox(height: 8),
                        SelectableText(
                          item.parentId == null
                              ? context.tr('Danh mục gốc')
                              : context.tr('Danh mục cha: {0}', [
                                  item.parentName ??
                                      context.tr('Danh mục cha chưa tải'),
                                ]),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        if (widget.identity.can('audit:read'))
                          TextButton.icon(
                            onPressed: () => showAdminChangeHistory(
                              context,
                              targetType: 'CATEGORY',
                              targetId: item.id,
                              onAccessError: widget.onAccessError,
                            ),
                            icon: const Icon(Icons.history),
                            label: Text(context.tr('Lịch sử thay đổi')),
                          ),
                      ],
                    ),
                    trailing: widget.identity.can('categories:manage')
                        ? PopupMenuButton<String>(
                            tooltip: context.tr('Thao tác với {0}', [
                              item.name,
                            ]),
                            onSelected: (value) {
                              if (value == 'edit') _edit(item: item);
                              if (value == 'child') _edit(parent: item);
                              if (value == 'archive') _archive(item);
                            },
                            itemBuilder: (_) => [
                              PopupMenuItem(
                                value: 'edit',
                                child: Text(
                                  context.tr('Sửa danh mục hệ thống'),
                                ),
                              ),
                              if (item.parentId == null && !item.isArchived)
                                PopupMenuItem(
                                  value: 'child',
                                  child: Text(context.tr('Tạo danh mục con')),
                                ),
                              PopupMenuItem(
                                value: 'archive',
                                child: Text(
                                  context.tr(
                                    item.isArchived
                                        ? 'Khôi phục danh mục'
                                        : 'Lưu trữ danh mục',
                                  ),
                                ),
                              ),
                            ],
                          )
                        : null,
                  ),
                ),
              AdminPagination(
                page: data.page,
                total: data.total,
                totalPages: data.totalPages,
                onPage: (value) => setState(() => _page = value),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}
