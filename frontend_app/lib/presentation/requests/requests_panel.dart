import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/notifications/notification_coordinator.dart';
import '../../data/models/admin_models.dart';
import '../../data/models/service_request.dart';
import '../../data/services/requests_api_service.dart';
import '../admin/admin_widgets.dart';
import '../admin/admin_change_history.dart';
import '../widgets/adaptive_tile.dart';

const requestTypes = {
  'SUPPORT': 'Hỗ trợ',
  'DATA_EXPORT': 'Xuất dữ liệu cá nhân',
  'ACCOUNT_DELETION': 'Xóa tài khoản',
};
const requestStatuses = {
  'OPEN': 'Mới gửi',
  'IN_PROGRESS': 'Đang xử lý',
  'RESOLVED': 'Đã giải quyết',
  'REJECTED': 'Đã từ chối',
};

class RequestsPanel extends StatefulWidget {
  final AdminIdentity? identity;
  final int revision;
  final AdminAccessCheck onAccessError;
  final Future<void> Function(AdminMutationOutcome?) onChanged;
  const RequestsPanel({
    super.key,
    this.identity,
    required this.revision,
    required this.onAccessError,
    required this.onChanged,
  });
  @override
  State<RequestsPanel> createState() => _RequestsPanelState();
}

class _RequestsPanelState extends State<RequestsPanel> {
  int _page = 1;
  String? _type, _status, _assignment;
  String _search = '';
  bool get _admin => widget.identity != null;

  Future<void> _create() async {
    final subject = TextEditingController(),
        description = TextEditingController();
    final requestId = notificationUuid();
    var type = 'SUPPORT';
    try {
      final outcome = await showAdminMutation(
        context,
        AdminMutationDialog(
          title: 'Gửi yêu cầu',
          requireReason: false,
          explanation: context.tr(
            'Mô tả vấn đề cần hỗ trợ. Không gửi mật khẩu, mã xác thực hoặc thông tin thẻ.',
          ),
          onAccessError: widget.onAccessError,
          fields: (context, enabled) => StatefulBuilder(
            builder: (context, update) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                _dropdown(
                  context,
                  'Loại yêu cầu',
                  type,
                  requestTypes,
                  enabled ? (value) => update(() => type = value!) : null,
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'Yêu cầu dữ liệu cần email đã xác minh. Gửi yêu cầu không tự động xuất dữ liệu hoặc xóa tài khoản. Bạn có thể thực hiện các thao tác này trong Hồ sơ cá nhân.',
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: subject,
                  enabled: enabled,
                  maxLength: 150,
                  decoration: InputDecoration(
                    labelText: context.tr('Tiêu đề yêu cầu'),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 3
                      ? context.tr('Nhập ít nhất 3 ký tự')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: description,
                  enabled: enabled,
                  maxLength: 5000,
                  minLines: 4,
                  maxLines: 8,
                  decoration: InputDecoration(
                    labelText: context.tr('Nội dung yêu cầu'),
                  ),
                  validator: (value) => (value?.trim().length ?? 0) < 10
                      ? context.tr('Nhập ít nhất 10 ký tự')
                      : null,
                ),
              ],
            ),
          ),
          submit: (_) => RequestsApiService.create({
            'clientRequestId': requestId,
            'type': type,
            'subject': subject.text.trim(),
            'description': description.text.trim(),
          }),
        ),
      );
      await widget.onChanged(outcome);
    } finally {
      // Dialog routes may still animate while their controllers are attached.
      await Future<void>.delayed(const Duration(milliseconds: 300));
      subject.dispose();
      description.dispose();
    }
  }

  Future<void> _open(ServiceRequest request) async {
    await showDialog<void>(
      context: context,
      builder: (_) => _RequestDetails(
        id: request.id,
        admin: _admin,
        canManage: widget.identity?.can('requests:manage') ?? false,
        canReadAudit: widget.identity?.can('audit:read') ?? false,
        revision: widget.revision,
        onAccessError: widget.onAccessError,
        onChanged: widget.onChanged,
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminSectionTitle(
          title: _admin ? 'Hỗ trợ và dữ liệu cá nhân' : 'Yêu cầu của tôi',
          subtitle: _admin
              ? 'Tiếp nhận và phản hồi yêu cầu của người dùng.'
              : 'Gửi yêu cầu và theo dõi phản hồi từ đội ngũ hỗ trợ.',
          action: !_admin
              ? FilledButton.icon(
                  onPressed: _create,
                  icon: const Icon(Icons.add),
                  label: Text(context.tr('Gửi yêu cầu')),
                )
              : null,
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            SizedBox(
              width: 280,
              child: AdminSearchField(
                value: _search,
                label: _admin
                    ? 'Tìm tiêu đề, ID yêu cầu hoặc tài khoản'
                    : 'Tìm tiêu đề hoặc ID yêu cầu',
                onSearch: (value) => setState(() {
                  _search = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 230,
              child: _dropdown(
                context,
                'Loại yêu cầu',
                _type,
                {null: 'Tất cả loại yêu cầu', ...requestTypes},
                (value) => setState(() {
                  _type = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 230,
              child: _dropdown(
                context,
                'Trạng thái yêu cầu',
                _status,
                {null: 'Tất cả trạng thái', ...requestStatuses},
                (value) => setState(() {
                  _status = value;
                  _page = 1;
                }),
              ),
            ),
            if (_admin)
              SizedBox(
                width: 230,
                child: _dropdown(
                  context,
                  'Người xử lý',
                  _assignment,
                  {
                    null: 'Tất cả người xử lý',
                    'mine': 'Tôi phụ trách',
                    'unassigned': 'Chưa tiếp nhận',
                  },
                  (value) => setState(() {
                    _assignment = value;
                    _page = 1;
                  }),
                ),
              ),
          ],
        ),
        const SizedBox(height: 20),
        AdminLoad<AdminPage<ServiceRequest>>(
          queryKey: '$_page:$_type:$_status:$_assignment:$_search',
          revision: widget.revision,
          onAccessError: widget.onAccessError,
          load: () => RequestsApiService.list(
            admin: _admin,
            page: _page,
            type: _type,
            status: _status,
            assignment: _assignment,
            search: _search,
          ),
          builder: (data) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (data.items.isEmpty)
                const AdminEmpty('Chưa có yêu cầu phù hợp.'),
              for (final request in data.items)
                Card(
                  key: ValueKey(request.id),
                  child: AdaptiveTile(
                    title: Text(
                      request.subject,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                    ),
                    subtitle: Text(
                      '${context.tr(requestTypes[request.type] ?? request.type)} · ${context.tr(requestStatuses[request.status] ?? request.status)}\n${context.date(request.createdAt, time: true)}',
                    ),
                    trailing: const Icon(Icons.chevron_right),
                    onTap: () => _open(request),
                  ),
                ),
              AdminPagination(
                page: _page,
                total: data.total,
                totalPages: data.totalPages,
                onPage: (page) => setState(() => _page = page),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

Widget _dropdown(
  BuildContext context,
  String label,
  String? value,
  Map<String?, String> values,
  ValueChanged<String?>? onChanged,
) => DropdownButtonFormField<String>(
  key: ValueKey('$label:$value'),
  initialValue: value,
  isExpanded: true,
  decoration: InputDecoration(labelText: context.tr(label)),
  items: values.entries
      .map(
        (item) => DropdownMenuItem(
          value: item.key,
          child: Text(context.tr(item.value), overflow: TextOverflow.ellipsis),
        ),
      )
      .toList(),
  onChanged: onChanged,
);

class _RequestDetails extends StatefulWidget {
  final String id;
  final bool admin, canManage, canReadAudit;
  final int revision;
  final AdminAccessCheck onAccessError;
  final Future<void> Function(AdminMutationOutcome?) onChanged;
  const _RequestDetails({
    required this.id,
    required this.admin,
    required this.canManage,
    required this.canReadAudit,
    required this.revision,
    required this.onAccessError,
    required this.onChanged,
  });
  @override
  State<_RequestDetails> createState() => _RequestDetailsState();
}

class _RequestDetailsState extends State<_RequestDetails> {
  int _revision = 0;
  Future<void> _edit(ServiceRequest request) async {
    final response = TextEditingController();
    var status = request.closed ? 'IN_PROGRESS' : request.status;
    var takeOwnership = false;
    try {
      final outcome = await showAdminMutation(
        context,
        AdminMutationDialog(
          title: 'Xử lý yêu cầu',
          explanation: context.tr(
            'Phản hồi hiển thị cho người gửi. Đã giải quyết chỉ xác nhận việc xử lý; không tự động xuất dữ liệu hoặc xóa tài khoản.',
          ),
          onAccessError: widget.onAccessError,
          fields: (context, enabled) => StatefulBuilder(
            builder: (context, update) => Column(
              children: [
                _dropdown(
                  context,
                  'Trạng thái yêu cầu',
                  status,
                  request.closed
                      ? {'IN_PROGRESS': 'Đang xử lý'}
                      : requestStatuses,
                  enabled ? (value) => update(() => status = value!) : null,
                ),
                const SizedBox(height: 12),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('Tôi tiếp nhận yêu cầu này')),
                  value: takeOwnership,
                  onChanged: enabled
                      ? (value) => update(() => takeOwnership = value!)
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: response,
                  enabled: enabled,
                  maxLength: 5000,
                  minLines: 3,
                  maxLines: 8,
                  decoration: InputDecoration(
                    labelText: context.tr('Phản hồi cho người gửi'),
                  ),
                  validator: (value) {
                    final length = value?.trim().length ?? 0;
                    return ((status == 'RESOLVED' ||
                                status == 'REJECTED' ||
                                length > 0) &&
                            length < 3)
                        ? context.tr('Nhập ít nhất 3 ký tự')
                        : null;
                  },
                ),
              ],
            ),
          ),
          submit: (reason) => RequestsApiService.update(request, {
            'status': status,
            'reason': reason,
            'takeOwnership': takeOwnership,
            if (response.text.trim().isNotEmpty)
              'response': response.text.trim(),
          }),
        ),
      );
      if (mounted &&
          outcome != null &&
          outcome != AdminMutationOutcome.cancelled) {
        setState(() => _revision++);
      }
      await widget.onChanged(outcome);
    } finally {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      response.dispose();
    }
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Chi tiết yêu cầu')),
    content: SizedBox(
      width: 600,
      child: SingleChildScrollView(
        child: AdminLoad<ServiceRequest>(
          queryKey: widget.id,
          revision: widget.revision + _revision,
          onAccessError: widget.onAccessError,
          load: () => RequestsApiService.detail(widget.id, admin: widget.admin),
          builder: (request) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              SelectableText(
                request.subject,
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 12),
              Text(
                '${context.tr(requestTypes[request.type] ?? request.type)} · ${context.tr(requestStatuses[request.status] ?? request.status)}',
              ),
              SelectableText('ID: ${request.id}'),
              if (widget.admin) ...[
                SelectableText(
                  context.tr('ID người gửi: {0}', [request.userId]),
                ),
                SelectableText(
                  context.tr('Người xử lý: {0}', [
                    request.assignedToId ?? context.tr('Chưa tiếp nhận'),
                  ]),
                ),
              ],
              Text(
                context.tr('Cập nhật: {0}', [
                  context.date(request.updatedAt, time: true),
                ]),
              ),
              const SizedBox(height: 20),
              SelectableText(request.description ?? ''),
              const SizedBox(height: 20),
              Text(
                context.tr('Phản hồi cho người gửi'),
                style: Theme.of(context).textTheme.titleSmall,
              ),
              const SizedBox(height: 8),
              SelectableText(
                request.response ?? context.tr('Chưa có phản hồi.'),
              ),
              if (widget.canManage) ...[
                const SizedBox(height: 20),
                FilledButton.icon(
                  onPressed: () => _edit(request),
                  icon: const Icon(Icons.edit_outlined),
                  label: Text(
                    context.tr(
                      request.closed ? 'Mở lại yêu cầu' : 'Xử lý yêu cầu',
                    ),
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
    ),
    actions: [
      if (widget.canReadAudit)
        TextButton.icon(
          onPressed: () => showAdminChangeHistory(
            context,
            targetType: 'SERVICE_REQUEST',
            targetId: widget.id,
            onAccessError: (error) async {
              if (mounted) Navigator.pop(context);
              return widget.onAccessError(error);
            },
          ),
          icon: const Icon(Icons.history),
          label: Text(context.tr('Lịch sử thay đổi')),
        ),
      TextButton(
        onPressed: () => setState(() => _revision++),
        child: Text(context.tr('Làm mới')),
      ),
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Đóng')),
      ),
    ],
  );
}
