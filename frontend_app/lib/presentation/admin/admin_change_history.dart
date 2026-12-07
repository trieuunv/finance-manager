import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import 'admin_audit.dart';
import 'admin_widgets.dart';

Future<void> showAdminChangeHistory(
  BuildContext context, {
  required String targetType,
  required String targetId,
  required AdminAccessCheck onAccessError,
}) => showDialog<void>(
  context: context,
  builder: (_) => AdminChangeHistory(
    targetType: targetType,
    targetId: targetId,
    onAccessError: onAccessError,
  ),
);

class AdminChangeHistory extends StatefulWidget {
  final String targetType, targetId;
  final AdminAccessCheck onAccessError;
  const AdminChangeHistory({
    super.key,
    required this.targetType,
    required this.targetId,
    required this.onAccessError,
  });
  @override
  State<AdminChangeHistory> createState() => _AdminChangeHistoryState();
}

class _AdminChangeHistoryState extends State<AdminChangeHistory> {
  int _page = 1;

  Future<bool> _accessError(Object error) async {
    if (mounted) Navigator.pop(context);
    return widget.onAccessError(error);
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Lịch sử thay đổi')),
    content: SizedBox(
      width: 760,
      height: 540,
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            SelectableText('${widget.targetType} · ${widget.targetId}'),
            const SizedBox(height: 12),
            AdminLoad<AdminPage<AdminAuditEntry>>(
              queryKey: '${widget.targetType}:${widget.targetId}:$_page',
              revision: 0,
              onAccessError: _accessError,
              load: () => AdminApiService.audit(
                targetType: widget.targetType,
                targetId: widget.targetId,
                page: _page,
                limit: 5,
              ),
              builder: (data) => Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (data.items.isEmpty)
                    const AdminEmpty('Không tìm thấy hoạt động phù hợp.'),
                  for (final entry in data.items) AdminAuditCard(entry: entry),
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
