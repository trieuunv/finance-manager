import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import '../widgets/adaptive_tile.dart';
import 'admin_widgets.dart';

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
  String? _role, _status;
  Future<void> _details(AdminUser user) => showDialog(
    context: context,
    builder: (dialogContext) => AlertDialog(
      title: Text(context.tr('Chi tiết tài khoản')),
      content: SizedBox(
        width: 460,
        height: 380,
        child: AdminLoad<AdminUser>(
          queryKey: user.id,
          revision: 0,
          load: () => AdminApiService.user(user.id),
          onAccessError: (error) async {
            Navigator.pop(dialogContext);
            return widget.onAccessError(error);
          },
          builder: (item) => SingleChildScrollView(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                SelectableText(
                  item.name,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 12),
                SelectableText(item.email),
                const SizedBox(height: 12),
                SelectableText('ID: ${item.id}'),
                const SizedBox(height: 16),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    AdminBadge(item.role),
                    AdminBadge(item.status),
                    AdminBadge(item.verified ? 'VERIFIED' : 'UNVERIFIED'),
                  ],
                ),
                const SizedBox(height: 16),
                Text(
                  context.tr('MFA: {0}', [
                    context.tr(item.mfa ? 'Đã bật' : 'Chưa bật'),
                  ]),
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr('Ngày đăng ký: {0}', [
                    context.date(item.createdAt, time: true),
                  ]),
                ),
              ],
            ),
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(dialogContext),
          child: Text(context.tr('Đóng')),
        ),
      ],
    ),
  );

  Future<void> _action(AdminUser user, String action) async {
    if (action == 'detail') {
      await _details(user);
      return;
    }
    var role = user.role;
    final title = action == 'role'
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
        explanation: context.tr(
          'Tài khoản: {0}\nEmail: {1}\nThao tác này sẽ đăng xuất tất cả thiết bị của tài khoản.',
          [user.name, user.email],
        ),
        onAccessError: widget.onAccessError,
        fields: (context, enabled) => action != 'role'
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
            'admin/users/$id/${action == 'revoke'
                ? 'revoke-sessions'
                : action == 'role'
                ? 'role'
                : 'status'}',
            method: action == 'revoke' ? 'POST' : 'PATCH',
            body: {
              'reason': reason,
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
                label: 'Tìm tên hoặc email',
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
          queryKey: '$_page:$_search:$_role:$_status',
          revision: widget.revision,
          load: () => AdminApiService.users(
            page: _page,
            search: _search,
            role: _role,
            status: _status,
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
