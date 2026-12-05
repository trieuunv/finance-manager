import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import '../widgets/adaptive_tile.dart';
import 'admin_widgets.dart';
import 'admin_user_details.dart';

class AdminUsers extends StatefulWidget {
  final AdminIdentity identity;
  final int revision;
  final AdminAccessCheck onAccessError;
  final Future<void> Function(AdminMutationOutcome?) onChanged;
  const AdminUsers({
    super.key,
    required this.identity,
    required this.revision,
    required this.onAccessError,
    required this.onChanged,
  });
  @override
  State<AdminUsers> createState() => _AdminUsersState();
}

class _AdminUsersState extends State<AdminUsers> {
  int _page = 1;
  String _search = '';
  String? _role, _status, _verified;
  String _sort = 'newest';
  Future<void> _details(AdminUser user) async {
    final result = await showDialog<(AdminUser, String)>(
      context: context,
      builder: (_) => AdminUserDetails(
        id: user.id,
        identity: widget.identity,
        onAccessError: widget.onAccessError,
      ),
    );
    if (result != null && mounted) await _action(result.$1, result.$2);
  }

  Future<void> _action(AdminUser user, String action) async {
    if (action == 'detail') {
      await _details(user);
      return;
    }
    var role = user.role;
    var fullName = user.name;
    final title = action == 'edit'
        ? 'Chỉnh sửa tên hiển thị'
        : action == 'role'
        ? 'Đổi vai trò'
        : action == 'revoke'
        ? 'Thu hồi phiên đăng nhập'
        : user.status == 'ACTIVE'
        ? 'Tạm khóa tài khoản'
        : 'Kích hoạt tài khoản';
    final result = await showAdminMutation(
      context,
      AdminMutationDialog(
        title: title,
        explanation: action == 'edit'
            ? context.tr(
                'Chỉ cập nhật tên hiển thị. Email và thông tin đăng nhập giữ nguyên.',
              )
            : context.tr(
                'Tài khoản: {0}\nEmail: {1}\nThao tác này sẽ đăng xuất tất cả thiết bị của tài khoản.',
                [user.name, user.email],
              ),
        onAccessError: widget.onAccessError,
        fields: (context, enabled) => action == 'edit'
            ? TextFormField(
                initialValue: fullName,
                enabled: enabled,
                maxLength: 100,
                decoration: InputDecoration(
                  labelText: context.tr('Tên hiển thị'),
                ),
                onChanged: (value) => fullName = value,
                validator: (value) => value == null || value.trim().isEmpty
                    ? context.tr('Nhập tên hiển thị')
                    : value.trim() == user.name
                    ? context.tr('Tên hiển thị chưa thay đổi')
                    : null,
              )
            : action != 'role'
            ? const SizedBox.shrink()
            : DropdownButtonFormField<String>(
                initialValue: role,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Vai trò mới'),
                ),
                items: ['USER', 'ADMIN', 'SUPER_ADMIN']
                    .map(
                      (value) => DropdownMenuItem(
                        value: value,
                        enabled:
                            value == 'USER' ||
                            (user.verified && user.status == 'ACTIVE'),
                        child: Text(value),
                      ),
                    )
                    .toList(),
                validator: (value) => value == user.role
                    ? context.tr('Chọn vai trò khác vai trò hiện tại')
                    : null,
                onChanged: enabled ? (value) => role = value! : null,
              ),
        submit: (reason) async {
          final id = Uri.encodeComponent(user.id);
          await AdminApiService.request(
            action == 'edit'
                ? 'admin/users/$id'
                : 'admin/users/$id/${action == 'revoke'
                      ? 'revoke-sessions'
                      : action == 'role'
                      ? 'role'
                      : 'status'}',
            method: action == 'revoke' ? 'POST' : 'PATCH',
            body: {
              'reason': reason,
              if (action == 'edit') 'fullName': fullName.trim(),
              if ((action == 'edit' || action == 'status') &&
                  user.updatedAt != null)
                'expectedUpdatedAt': user.updatedAt!.toIso8601String(),
              if (action == 'status') 'expectedStatus': user.status,
              if (action == 'role') 'role': role,
              if (action == 'status')
                'status': user.status == 'ACTIVE' ? 'SUSPENDED' : 'ACTIVE',
            },
          );
        },
      ),
    );
    await widget.onChanged(result);
  }

  Widget _menu(AdminUser user) => PopupMenuButton<String>(
    tooltip: context.tr('Thao tác với {0}', [user.name]),
    onSelected: (action) => _action(user, action),
    itemBuilder: (_) => [
      PopupMenuItem(
        value: 'detail',
        child: Text(context.tr('Chi tiết tài khoản')),
      ),
      if (widget.identity.canManage(user)) ...[
        PopupMenuItem(
          value: 'edit',
          child: Text(context.tr('Chỉnh sửa tên hiển thị')),
        ),
        PopupMenuItem(
          value: 'status',
          child: Text(
            context.tr(
              user.status == 'ACTIVE'
                  ? 'Tạm khóa tài khoản'
                  : 'Kích hoạt tài khoản',
            ),
          ),
        ),
        PopupMenuItem(
          value: 'revoke',
          child: Text(context.tr('Thu hồi phiên đăng nhập')),
        ),
      ],
      if (widget.identity.can('roles:manage') && widget.identity.id != user.id)
        PopupMenuItem(value: 'role', child: Text(context.tr('Đổi vai trò'))),
    ],
  );

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AdminSectionTitle(
          title: 'Tài khoản',
          subtitle: 'Tra cứu tài khoản và quản lý quyền truy cập.',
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
                label: 'Tìm tên, email hoặc ID',
                onSearch: (value) => setState(() {
                  _search = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 190,
              child: DropdownButtonFormField<String>(
                initialValue: _role,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.tr('Vai trò')),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.tr('Tất cả vai trò')),
                  ),
                  ...['USER', 'ADMIN', 'SUPER_ADMIN'].map(
                    (value) =>
                        DropdownMenuItem(value: value, child: Text(value)),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _role = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 210,
              child: DropdownButtonFormField<String>(
                initialValue: _status,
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
                    value: 'ACTIVE',
                    child: Text(context.tr('Đang hoạt động')),
                  ),
                  DropdownMenuItem(
                    value: 'SUSPENDED',
                    child: Text(context.tr('Tạm khóa')),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _status = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 220,
              child: DropdownButtonFormField<String>(
                initialValue: _verified,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Trạng thái xác minh'),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.tr('Tất cả xác minh')),
                  ),
                  DropdownMenuItem(
                    value: 'true',
                    child: Text(context.tr('Đã xác minh')),
                  ),
                  DropdownMenuItem(
                    value: 'false',
                    child: Text(context.tr('Chưa xác minh')),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _verified = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 240,
              child: DropdownButtonFormField<String>(
                initialValue: _sort,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Sắp xếp tài khoản'),
                ),
                items: [
                  for (final item in {
                    'newest': 'Mới nhất trước',
                    'oldest': 'Cũ nhất trước',
                    'name_asc': 'Tên A–Z',
                    'name_desc': 'Tên Z–A',
                  }.entries)
                    DropdownMenuItem(
                      value: item.key,
                      child: Text(context.tr(item.value)),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _sort = value!;
                  _page = 1;
                }),
              ),
            ),
          ],
        ),
        const SizedBox(height: 16),
        Text(
          context.tr(
            widget.identity.role == 'SUPER_ADMIN'
                ? 'SUPER_ADMIN quản lý vai trò và các tài khoản khác; không thể tự thay đổi quyền.'
                : 'ADMIN quản lý tài khoản USER; thay đổi vai trò cần SUPER_ADMIN.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        AdminLoad<AdminPage<AdminUser>>(
          queryKey: '$_page:$_search:$_role:$_status:$_verified:$_sort',
          revision: widget.revision,
          load: () => AdminApiService.users(
            page: _page,
            search: _search,
            role: _role,
            status: _status,
            verified: _verified,
            sort: _sort,
          ),
          onAccessError: widget.onAccessError,
          builder: (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.items.isEmpty)
                const AdminEmpty('Không tìm thấy tài khoản phù hợp.')
              else
                LayoutBuilder(
                  builder: (context, box) =>
                      box.maxWidth >= 850 &&
                          MediaQuery.textScalerOf(context).scale(14) < 21
                      ? SingleChildScrollView(
                          scrollDirection: Axis.horizontal,
                          child: ConstrainedBox(
                            constraints: BoxConstraints(minWidth: box.maxWidth),
                            child: DataTable(
                              columnSpacing: 20,
                              horizontalMargin: 12,
                              dataRowMinHeight: 76,
                              dataRowMaxHeight: 96,
                              columns: [
                                for (final label in [
                                  'Tài khoản',
                                  'Vai trò',
                                  'Trạng thái',
                                  'Bảo mật',
                                  'Ngày đăng ký',
                                  'Thao tác',
                                ])
                                  DataColumn(label: Text(context.tr(label))),
                              ],
                              rows: data.items
                                  .map(
                                    (user) => DataRow(
                                      cells: [
                                        DataCell(
                                          SizedBox(
                                            width: 220,
                                            child: Column(
                                              mainAxisAlignment:
                                                  MainAxisAlignment.center,
                                              crossAxisAlignment:
                                                  CrossAxisAlignment.start,
                                              children: [
                                                Text(
                                                  user.name,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: const TextStyle(
                                                    fontWeight: FontWeight.w600,
                                                  ),
                                                ),
                                                Text(
                                                  user.email,
                                                  maxLines: 1,
                                                  overflow:
                                                      TextOverflow.ellipsis,
                                                  style: Theme.of(context)
                                                      .textTheme
                                                      .bodySmall,
                                                ),
                                              ],
                                            ),
                                          ),
                                          onTap: () => _details(user),
                                        ),
                                        DataCell(AdminBadge(user.role)),
                                        DataCell(AdminBadge(user.status)),
                                        DataCell(
                                          Text(
                                            context.tr('{0}\nMFA: {1}', [
                                              context.tr(
                                                user.verified
                                                    ? 'Đã xác minh'
                                                    : 'Chưa xác minh',
                                              ),
                                              context.tr(
                                                user.mfa
                                                    ? 'Đã bật'
                                                    : 'Chưa bật',
                                              ),
                                            ]),
                                          ),
                                        ),
                                        DataCell(
                                          Text(context.date(user.createdAt)),
                                        ),
                                        DataCell(_menu(user)),
                                      ],
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        )
                      : Column(
                          children: [
                            for (final user in data.items)
                              Card(
                                elevation: 0,
                                child: AdaptiveTile(
                                  title: Text(
                                    user.name,
                                    style: Theme.of(context)
                                        .textTheme
                                        .titleMedium,
                                  ),
                                  subtitle: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    children: [
                                      SelectableText(user.email),
                                      const SizedBox(height: 10),
                                      Wrap(
                                        spacing: 6,
                                        runSpacing: 6,
                                        children: [
                                          AdminBadge(user.role),
                                          AdminBadge(user.status),
                                          AdminBadge(
                                            user.verified
                                                ? 'VERIFIED'
                                                : 'UNVERIFIED',
                                          ),
                                        ],
                                      ),
                                      const SizedBox(height: 8),
                                      Text(
                                        context.tr('MFA: {0}', [
                                          context.tr(
                                            user.mfa ? 'Đã bật' : 'Chưa bật',
                                          ),
                                        ]),
                                      ),
                                    ],
                                  ),
                                  trailing: Align(
                                    alignment: AlignmentDirectional.centerEnd,
                                    child: _menu(user),
                                  ),
                                ),
                              ),
                          ],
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
