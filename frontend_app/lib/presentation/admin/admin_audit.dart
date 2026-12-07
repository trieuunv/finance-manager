import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import '../../core/services/amount_privacy.dart';
import 'admin_widgets.dart';

class AdminAudit extends StatefulWidget {
  final int revision;
  final AdminAccessCheck onAccessError;
  const AdminAudit({
    super.key,
    required this.revision,
    required this.onAccessError,
  });
  @override
  State<AdminAudit> createState() => _AdminAuditState();
}

class _AdminAuditState extends State<AdminAudit> {
  final _target = TextEditingController(), _actor = TextEditingController();
  String? _targetType, _action, _actorRole;
  String _sort = 'newest';
  DateTimeRange? _dates;
  String _targetId = '', _actorId = '';
  int _page = 1;
  @override
  void dispose() {
    _target.dispose();
    _actor.dispose();
    super.dispose();
  }

  void _filter() => setState(() {
    _page = 1;
    _targetId = _target.text.trim();
    _actorId = _actor.text.trim();
  });
  Future<void> _pickDates() async {
    final value = await showDateRangePicker(
      context: context,
      initialDateRange: _dates,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (value != null && mounted) {
      setState(() {
        _dates = value;
        _page = 1;
      });
    }
  }

  Widget _dropdown(
    String label,
    String? value,
    Map<String, String> items,
    void Function(String?) onChanged,
  ) => SizedBox(
    width: 260,
    child: DropdownButtonFormField<String>(
      key: ValueKey('$label:$value'),
      initialValue: value,
      isExpanded: true,
      decoration: InputDecoration(labelText: context.tr(label)),
      items: items.entries
          .map(
            (entry) => DropdownMenuItem(
              value: entry.key.isEmpty ? null : entry.key,
              child: Text(context.tr(entry.value)),
            ),
          )
          .toList(),
      onChanged: (value) => setState(() {
        onChanged(value);
        _page = 1;
      }),
    ),
  );
  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AdminSectionTitle(
          title: 'Nhật ký quản trị',
          subtitle: 'Theo dõi người thực hiện, lý do và thay đổi trước/sau.',
        ),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 210,
              child: DropdownButtonFormField<String>(
                key: ValueKey(_targetType),
                initialValue: _targetType,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr('Loại đối tượng'),
                ),
                items: [
                  DropdownMenuItem(
                    value: null,
                    child: Text(context.tr('Tất cả đối tượng')),
                  ),
                  ...{
                    'USER': 'Tài khoản',
                    'CATEGORY': 'Danh mục hệ thống',
                    'EXCHANGE_RATE': 'Tỷ giá',
                    'SERVICE_REQUEST': 'Yêu cầu hỗ trợ và dữ liệu',
                  }.entries.map(
                    (entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(context.tr(entry.value)),
                    ),
                  ),
                ],
                onChanged: (value) => setState(() {
                  _targetType = value;
                  _page = 1;
                }),
              ),
            ),
            SizedBox(
              width: 260,
              child: TextField(
                controller: _target,
                maxLength: 100,
                onSubmitted: (_) => _filter(),
                decoration: InputDecoration(
                  counterText: '',
                  labelText: context.tr('ID đối tượng'),
                ),
              ),
            ),
            SizedBox(
              width: 260,
              child: TextField(
                controller: _actor,
                maxLength: 100,
                onSubmitted: (_) => _filter(),
                decoration: InputDecoration(
                  counterText: '',
                  labelText: context.tr('ID người thực hiện'),
                ),
              ),
            ),
            _dropdown('Hành động', _action, {
              '': 'Tất cả hành động',
              ...adminAuditActions,
            }, (value) => _action = value),
            _dropdown('Vai trò người thực hiện', _actorRole, {
              '': 'Tất cả vai trò',
              'ADMIN': 'ADMIN',
              'SUPER_ADMIN': 'SUPER_ADMIN',
            }, (value) => _actorRole = value),
            _dropdown('Thứ tự sự kiện', _sort, {
              'newest': 'Mới nhất trước',
              'oldest': 'Cũ nhất trước',
            }, (value) => _sort = value!),
            OutlinedButton.icon(
              onPressed: _pickDates,
              icon: const Icon(Icons.date_range),
              label: Text(
                _dates == null
                    ? context.tr('Khoảng ngày ghi nhận (UTC)')
                    : '${context.date(_dates!.start)} – ${context.date(_dates!.end)} (UTC)',
              ),
            ),
            FilledButton.icon(
              onPressed: _filter,
              icon: const Icon(Icons.filter_list),
              label: Text(context.tr('Áp dụng')),
            ),
            TextButton(
              onPressed: () {
                _actor.clear();
                _target.clear();
                setState(() {
                  _targetType = null;
                  _action = null;
                  _actorRole = null;
                  _dates = null;
                  _sort = 'newest';
                  _page = 1;
                  _targetId = '';
                  _actorId = '';
                });
              },
              child: Text(context.tr('Đặt lại')),
            ),
          ],
        ),
        const SizedBox(height: 20),
        AdminLoad<AdminPage<AdminAuditEntry>>(
          queryKey:
              '$_page:$_targetType:$_targetId:$_actorId:$_action:$_actorRole:$_sort:$_dates',
          revision: widget.revision,
          onAccessError: widget.onAccessError,
          load: () => AdminApiService.audit(
            page: _page,
            targetType: _targetType,
            targetId: _targetId,
            actorId: _actorId,
            action: _action,
            actorRole: _actorRole,
            sort: _sort,
            startDate: _dates == null
                ? null
                : DateFormat('yyyy-MM-dd').format(_dates!.start),
            endDate: _dates == null
                ? null
                : DateFormat('yyyy-MM-dd').format(_dates!.end),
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
  );
}

class AdminAuditCard extends StatelessWidget {
  final AdminAuditEntry entry;
  const AdminAuditCard({super.key, required this.entry});
  @override
  Widget build(BuildContext context) => Card(
    elevation: 0,
    child: ExpansionTile(
      key: ValueKey(entry.id),
      title: Text(adminActionLabel(context, entry.action)),
      subtitle: Text(
        '${context.date(entry.createdAt, time: true)} · ${entry.actorRole}',
      ),
      childrenPadding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
      children: [
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SelectableText(context.tr('ID sự kiện: {0}', [entry.id])),
              const SizedBox(height: 8),
              SelectableText(
                context.tr('Người thực hiện: {0}', [entry.actorId]),
              ),
              const SizedBox(height: 8),
              SelectableText(
                context.tr('Đối tượng: {0} · {1}', [
                  entry.targetType,
                  entry.targetId,
                ]),
              ),
              const SizedBox(height: 12),
              SelectableText(context.tr('Lý do: {0}', [entry.reason])),
              const SizedBox(height: 16),
              LayoutBuilder(
                builder: (context, box) {
                  final before = _values(
                        context,
                        'Trước thay đổi',
                        entry.before,
                      ),
                      after = _values(context, 'Sau thay đổi', entry.after);
                  return box.maxWidth >= 640
                      ? Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Expanded(child: before),
                            const SizedBox(width: 20),
                            Expanded(child: after),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [before, const SizedBox(height: 16), after],
                        );
                },
              ),
            ],
          ),
        ),
      ],
    ),
  );
  Widget _values(
    BuildContext context,
    String title,
    Map<String, dynamic>? values,
  ) {
    const labels = {
      'assignedToId': 'ID người xử lý',
      'version': 'Phiên bản',
      'responseUpdated': 'Đã cập nhật phản hồi',
      'sourceCategoryId': 'ID danh mục gây thay đổi',
      'fields': 'Trường đã cập nhật',
      'fullName': 'Tên hiển thị',
      'role': 'Vai trò',
      'status': 'Trạng thái',
      'name': 'Tên',
      'icon': 'Biểu tượng',
      'color': 'Màu hiển thị',
      'type': 'Loại danh mục',
      'parentId': 'ID danh mục cha',
      'isArchived': 'Đã lưu trữ',
      'archivedChildren': 'Số danh mục con đã lưu trữ',
      'rate': 'Tỷ giá',
      'fromCurrency': 'Tiền tệ nguồn',
      'toCurrency': 'Tiền tệ đích',
      'effectiveDate': 'Ngày áp dụng',
    };
    return AdminPanel(
      title: title,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (values == null || values.isEmpty)
            Text(context.tr('Không có dữ liệu thay đổi.')),
          if (values != null)
            for (final entry in values.entries)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: SelectableText(
                  '${context.tr(labels[entry.key] ?? entry.key)}: ${entry.key == 'rate' && AmountPrivacy.watch(context)
                      ? AmountPrivacy.mask
                      : entry.value is List
                      ? (entry.value as List).map((field) => context.tr(labels['$field'] ?? '$field')).join(', ')
                      : entry.value is bool
                      ? context.tr(entry.value == true ? 'Có' : 'Không')
                      : entry.value ?? '—'}',
                ),
              ),
        ],
      ),
    );
  }
}
