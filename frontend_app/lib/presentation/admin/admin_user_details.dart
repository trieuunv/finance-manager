import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import 'admin_widgets.dart';

class AdminUserDetails extends StatefulWidget {
  final String id;
  final AdminIdentity identity;
  final AdminAccessCheck onAccessError;
  const AdminUserDetails({
    super.key,
    required this.id,
    required this.identity,
    required this.onAccessError,
  });

  @override
  State<AdminUserDetails> createState() => _AdminUserDetailsState();
}

class _AdminUserDetailsState extends State<AdminUserDetails> {
  int _historyPage = 1;

  Future<bool> _accessError(Object error) async {
    if (mounted) Navigator.pop(context);
    return widget.onAccessError(error);
  }

  Widget _actions(AdminUser user) => Wrap(
    spacing: 8,
    runSpacing: 8,
    children: [
      if (widget.identity.canManage(user)) ...[
        for (final item in {
          'edit': 'Chỉnh sửa tên hiển thị',
          'status': user.status == 'ACTIVE'
              ? 'Tạm khóa tài khoản'
              : 'Kích hoạt tài khoản',
          'revoke': 'Thu hồi phiên đăng nhập',
        }.entries)
          OutlinedButton(
            onPressed: () => Navigator.pop(context, (user, item.key)),
            child: Text(context.tr(item.value)),
          ),
      ],
      if (widget.identity.can('roles:manage') && widget.identity.id != user.id)
        OutlinedButton(
          onPressed: () => Navigator.pop(context, (user, 'role')),
          child: Text(context.tr('Đổi vai trò')),
        ),
    ],
  );

  Widget _history() => AdminLoad<AdminPage<AdminAuditEntry>>(
    queryKey: '${widget.id}:$_historyPage',
    revision: 0,
    load: () => AdminApiService.audit(
      targetType: 'USER',
      targetId: widget.id,
      page: _historyPage,
      limit: 5,
    ),
    onAccessError: _accessError,
    builder: (data) => Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (data.items.isEmpty)
          const AdminEmpty('Chưa có lịch sử xử lý tài khoản.'),
        for (final entry in data.items)
          Card(
            elevation: 0,
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    adminActionLabel(context, entry.action),
                    style: Theme.of(context).textTheme.titleSmall,
                  ),
                  Text(context.date(entry.createdAt, time: true)),
                  const SizedBox(height: 8),
                  SelectableText(
                    context.tr('Người thực hiện: {0}', [entry.actorId]),
                  ),
                  SelectableText(context.tr('Lý do: {0}', [entry.reason])),
                  if (entry.action == 'USER_STATUS_CHANGED')
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        if (entry.before?['status'] is String)
                          AdminBadge(entry.before!['status'] as String),
                        const Icon(Icons.arrow_forward, size: 18),
                        if (entry.after?['status'] is String)
                          AdminBadge(entry.after!['status'] as String),
                      ],
                    ),
                ],
              ),
            ),
          ),
        AdminPagination(
          page: data.page,
          total: data.total,
          totalPages: data.totalPages,
          onPage: (page) => setState(() => _historyPage = page),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Chi tiết tài khoản')),
    content: SizedBox(
      width: 580,
      height: 540,
      child: AdminLoad<AdminUser>(
        queryKey: widget.id,
        revision: 0,
        load: () => AdminApiService.user(widget.id),
        onAccessError: _accessError,
        builder: (user) => SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SelectableText(
                user.name,
                style: Theme.of(context).textTheme.titleLarge,
              ),
              const SizedBox(height: 12),
              SelectableText(user.email),
              SelectableText('ID: ${user.id}'),
              const SizedBox(height: 16),
              Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  AdminBadge(user.role),
                  AdminBadge(user.status),
                  AdminBadge(user.verified ? 'VERIFIED' : 'UNVERIFIED'),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                context.tr('MFA: {0}', [
                  context.tr(user.mfa ? 'Đã bật' : 'Chưa bật'),
                ]),
              ),
              Text(
                context.tr('Ngày đăng ký: {0}', [
                  context.date(user.createdAt, time: true),
                ]),
              ),
              if (user.updatedAt != null)
                Text(
                  context.tr('Cập nhật tài khoản: {0}', [
                    context.date(user.updatedAt!.toLocal(), time: true),
                  ]),
                ),
              if (user.status == 'SUSPENDED') ...[
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'Tài khoản đang bị tạm khóa. Mở khóa yêu cầu đăng nhập lại; các phiên cũ không được khôi phục.',
                  ),
                ),
              ],
              const SizedBox(height: 16),
              _actions(user),
              if (widget.identity.can('audit:read')) ...[
                const Divider(height: 32),
                Text(
                  context.tr('Lịch sử xử lý tài khoản'),
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 12),
                _history(),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Đóng')),
      ),
    ],
  );
}
