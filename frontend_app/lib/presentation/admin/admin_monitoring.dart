import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/models/admin_monitoring_models.dart';
import '../../data/services/admin_api_service.dart';
import 'admin_widgets.dart';

String _label(BuildContext context, String value) => context.tr(
  const {
        'RECURRING': 'Giao dịch định kỳ',
        'NOTIFICATIONS': 'Đồng bộ thông báo',
        'CSV_IMPORT': 'Nhập giao dịch CSV',
        'BACKUP_RESTORE': 'Khôi phục bản sao lưu',
        'RUNNING': 'Đang chạy',
        'SUCCEEDED': 'Thành công',
        'PARTIAL': 'Cần kiểm tra',
        'FAILED': 'Thất bại',
        'HEALTHY': 'Chạy đúng lịch',
        'ATTENTION': 'Cần kiểm tra',
        'STALE': 'Chậm hoặc gián đoạn',
        'UNOBSERVED': 'Chưa ghi nhận lần chạy',
        'INSUFFICIENT_BALANCE': 'Lịch định kỳ bị bỏ qua do không đủ số dư.',
        'RECURRING_EXECUTION_FAILED':
            'Không thể thực thi một hoặc nhiều lịch định kỳ.',
        'RECURRING_LOAD_FAILED': 'Không thể tải lịch định kỳ đến hạn.',
        'NOTIFICATION_SYNC_FAILED':
            'Không thể đồng bộ một hoặc nhiều lượt thông báo.',
        'REQUEST_REJECTED': 'Dữ liệu nhập hoặc yêu cầu không hợp lệ.',
        'EXECUTION_FAILED': 'Tác vụ không thể hoàn tất.',
        'UNKNOWN': 'Chưa xác định kết quả gửi',
        'RETRY': 'Gửi lại thất bại',
        'EXPIRED': 'Thiết bị hết hiệu lực',
        'UNCONFIGURED': 'Chưa cấu hình gửi thông báo',
        'PENDING': 'Đang chờ thử lại',
        'SENDING': 'Gửi quá thời gian chờ',
        'DAILY': 'Hằng ngày',
        'WEEKLY': 'Hằng tuần',
        'MONTHLY': 'Hằng tháng',
        'YEARLY': 'Hằng năm',
        'ENTRY': 'Nhắc ghi chép',
        'BILL': 'Nhắc hóa đơn',
        'DEBT': 'Nhắc khoản nợ',
        'BUDGET': 'Cảnh báo ngân sách',
      }[value] ??
      value,
);

class AdminMonitoring extends StatefulWidget {
  final int revision;
  final AdminAccessCheck onAccessError;
  const AdminMonitoring({
    super.key,
    required this.revision,
    required this.onAccessError,
  });
  @override
  State<AdminMonitoring> createState() => _AdminMonitoringState();
}

class _AdminMonitoringState extends State<AdminMonitoring> {
  int _days = 7, _page = 1;
  String _section = 'failures';
  String? _source, _status, _state;
  bool get _isRuns => !['recurring', 'deliveries'].contains(_section);

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        const AdminSectionTitle(
          title: 'Giám sát hệ thống',
          subtitle: 'Theo dõi lỗi, tác vụ định kỳ và đồng bộ dữ liệu.',
        ),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: SizedBox(
            width: 220,
            child: DropdownButtonFormField<int>(
              key: const ValueKey('monitor-days'),
              initialValue: _days,
              isExpanded: true,
              decoration: InputDecoration(
                labelText: context.tr('Khoảng theo dõi'),
              ),
              items: [
                for (final days in [7, 30])
                  DropdownMenuItem(
                    value: days,
                    child: Text(context.tr('{0} ngày gần nhất', [days])),
                  ),
              ],
              onChanged: (value) => setState(() {
                _days = value!;
                _page = 1;
              }),
            ),
          ),
        ),
        const SizedBox(height: 20),
        AdminLoad<AdminMonitoringSummary>(
          queryKey: _days,
          revision: widget.revision,
          onAccessError: widget.onAccessError,
          load: () => AdminApiService.monitoring(_days),
          builder: (summary) => Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                context.tr('Ảnh chụp dữ liệu: {0}', [
                  context.date(summary.generatedAt, time: true),
                ]),
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 12,
                runSpacing: 12,
                children: [
                  _counter('Lần chạy thất bại', summary.runs['FAILED'] ?? 0),
                  _counter(
                    'Lần chạy cần kiểm tra',
                    summary.runs['PARTIAL'] ?? 0,
                  ),
                  _counter(
                    'Lịch định kỳ đến hạn',
                    summary.recurring['due'] ?? 0,
                  ),
                  _counter('Thông báo cần kiểm tra', summary.deliveryAttention),
                ],
              ),
              const SizedBox(height: 16),
              for (final job in summary.jobs)
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              _label(context, job.source),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            _badge(job.health),
                          ],
                        ),
                        const SizedBox(height: 8),
                        Text(
                          context.tr('Chu kỳ: {0} phút', [
                            job.intervalSeconds ~/ 60,
                          ]),
                        ),
                        Text(
                          job.latestRun == null
                              ? context.tr('Chưa ghi nhận lần chạy')
                              : context.tr('Bắt đầu gần nhất: {0}', [
                                  context.date(
                                    job.latestRun!.startedAt,
                                    time: true,
                                  ),
                                ]),
                        ),
                        if (job.latestRun?.finishedAt != null)
                          Text(
                            context.tr('Kết thúc gần nhất: {0}', [
                              context.date(
                                job.latestRun!.finishedAt!,
                                time: true,
                              ),
                            ]),
                          ),
                      ],
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              Text(
                context.tr(
                  'Trạng thái dựa trên lần chạy được ghi nhận. Chậm quá 5 phút với thông báo hoặc 2 giờ với giao dịch định kỳ sẽ được cảnh báo.',
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final entry in const {
              'failures': 'Lỗi tác vụ',
              'jobs': 'Lịch sử tác vụ',
              'recurring': 'Lịch định kỳ',
              'sync': 'Đồng bộ dữ liệu',
              'deliveries': 'Lỗi gửi thông báo',
            }.entries)
              ChoiceChip(
                key: ValueKey('monitor-${entry.key}'),
                label: Text(context.tr(entry.value)),
                selected: _section == entry.key,
                onSelected: (_) => setState(() {
                  _section = entry.key;
                  _page = 1;
                  _source = null;
                  _status = null;
                  _state = null;
                }),
              ),
          ],
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 12,
          runSpacing: 12,
          children: [
            if (_isRuns)
              SizedBox(
                width: 260,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('monitor-source-$_section'),
                  initialValue: _source,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Nguồn tác vụ'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(context.tr('Tất cả nguồn')),
                    ),
                    for (final source
                        in [
                          'RECURRING',
                          'NOTIFICATIONS',
                          'CSV_IMPORT',
                          'BACKUP_RESTORE',
                        ].where(
                          (source) => _section == 'jobs'
                              ? ['RECURRING', 'NOTIFICATIONS'].contains(source)
                              : _section == 'sync'
                              ? source != 'RECURRING'
                              : true,
                        ))
                      DropdownMenuItem(
                        value: source,
                        child: Text(_label(context, source)),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _source = value;
                    _page = 1;
                  }),
                ),
              ),
            if (_isRuns && _section != 'failures')
              SizedBox(
                width: 220,
                child: DropdownButtonFormField<String>(
                  key: ValueKey('monitor-status-$_section'),
                  initialValue: _status,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Trạng thái tác vụ'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(context.tr('Tất cả trạng thái')),
                    ),
                    for (final status in [
                      'RUNNING',
                      'SUCCEEDED',
                      'PARTIAL',
                      'FAILED',
                    ])
                      DropdownMenuItem(
                        value: status,
                        child: Text(_label(context, status)),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _status = value;
                    _page = 1;
                  }),
                ),
              ),
            if (_section == 'recurring')
              SizedBox(
                width: 240,
                child: DropdownButtonFormField<String>(
                  key: const ValueKey('monitor-recurring-state'),
                  initialValue: _state,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Trạng thái lịch'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(context.tr('Tất cả trạng thái')),
                    ),
                    for (final entry in const {
                      'due': 'Đến hạn',
                      'active': 'Đang hoạt động',
                      'paused': 'Đã tạm dừng',
                    }.entries)
                      DropdownMenuItem(
                        value: entry.key,
                        child: Text(context.tr(entry.value)),
                      ),
                  ],
                  onChanged: (value) => setState(() {
                    _state = value;
                    _page = 1;
                  }),
                ),
              ),
          ],
        ),
        const SizedBox(height: 16),
        if (_section == 'sync')
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              context.tr(
                'Kết quả đồng bộ thông báo, nhập CSV và khôi phục bản sao lưu do máy chủ ghi nhận.',
              ),
            ),
          ),
        if (_section == 'deliveries')
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Text(
              context.tr(
                'Bao gồm kết quả gửi chưa xác định, thiết bị hết hiệu lực, lỗi cấu hình, lần thử lại và lượt gửi quá 5 phút.',
              ),
            ),
          ),
        if (_isRuns)
          AdminLoad<AdminPage<AdminRun>>(
            key: const ValueKey('monitor-runs'),
            queryKey: '$_section:$_page:$_days:$_source:$_status',
            revision: widget.revision,
            onAccessError: widget.onAccessError,
            load: () => AdminApiService.monitoringRuns(
              page: _page,
              days: _days,
              kind: _section == 'failures' ? null : _section,
              source: _source,
              status: _status,
              attention: _section == 'failures',
            ),
            builder: (data) => _list(data, (run) => _run(run)),
          ),
        if (_section == 'recurring')
          AdminLoad<AdminPage<AdminRecurringSchedule>>(
            key: const ValueKey('monitor-schedules'),
            queryKey: '$_page:$_state',
            revision: widget.revision,
            onAccessError: widget.onAccessError,
            load: () =>
                AdminApiService.monitoringRecurring(page: _page, state: _state),
            builder: (data) => _list(
              data,
              (item) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Text(_label(context, item.frequency)),
                          Text(
                            context.tr(
                              item.isDue
                                  ? 'Đến hạn'
                                  : item.isActive
                                  ? 'Đang hoạt động'
                                  : 'Đã tạm dừng',
                            ),
                          ),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SelectableText(context.tr('ID lịch: {0}', [item.id])),
                      Text(
                        context.tr('Lần thực thi tiếp theo: {0}', [
                          context.date(item.nextExecutionDate, time: true),
                        ]),
                      ),
                      if (item.endDate != null)
                        Text(
                          context.tr('Ngày kết thúc: {0}', [
                            context.date(item.endDate!),
                          ]),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        if (_section == 'deliveries')
          AdminLoad<AdminPage<AdminDeliveryIssue>>(
            key: const ValueKey('monitor-delivery-list'),
            queryKey: '$_page:$_days',
            revision: widget.revision,
            onAccessError: widget.onAccessError,
            load: () =>
                AdminApiService.monitoringDeliveries(page: _page, days: _days),
            builder: (data) => _list(
              data,
              (item) => Card(
                child: Padding(
                  padding: const EdgeInsets.all(16),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Wrap(
                        spacing: 12,
                        runSpacing: 8,
                        children: [
                          Text(_label(context, item.category)),
                          _badge(item.status),
                        ],
                      ),
                      const SizedBox(height: 8),
                      SelectableText(context.tr('ID lượt gửi: {0}', [item.id])),
                      Text(context.tr('Số lần thử: {0}', [item.attempts])),
                      Text(
                        context.tr('Lịch gửi: {0}', [
                          context.date(item.scheduledFor, time: true),
                        ]),
                      ),
                      if (item.attemptedAt != null)
                        Text(
                          context.tr('Lần thử gần nhất: {0}', [
                            context.date(item.attemptedAt!, time: true),
                          ]),
                        ),
                      if (item.status == 'PENDING')
                        Text(
                          context.tr('Thử lại sau: {0}', [
                            context.date(item.nextAttemptAt, time: true),
                          ]),
                        ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        const SizedBox(height: 16),
        Text(
          context.tr(
            'Lịch sử được lưu trong 30 ngày. Số lượng xử lý là số lần thực thi định kỳ, tài khoản đồng bộ thông báo, dòng CSV hoặc lần khôi phục tương ứng.',
          ),
        ),
      ],
    ),
  );

  Widget _counter(String label, int value) => SizedBox(
    width: 210,
    child: Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('$value', style: Theme.of(context).textTheme.headlineSmall),
            Text(context.tr(label)),
          ],
        ),
      ),
    ),
  );

  Widget _badge(String status) {
    final scheme = Theme.of(context).colorScheme;
    final warning = !['HEALTHY', 'SUCCEEDED', 'RUNNING'].contains(status);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
      decoration: BoxDecoration(
        color: warning ? scheme.tertiaryContainer : scheme.secondaryContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        _label(context, status),
        style: TextStyle(
          color: warning
              ? scheme.onTertiaryContainer
              : scheme.onSecondaryContainer,
        ),
      ),
    );
  }

  Widget _list<T>(AdminPage<T> data, Widget Function(T) item) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (data.items.isEmpty)
        const AdminEmpty('Chưa có bản ghi giám sát phù hợp.'),
      for (final row in data.items) item(row),
      AdminPagination(
        page: data.page,
        total: data.total,
        totalPages: data.totalPages,
        onPage: (page) => setState(() => _page = page),
      ),
    ],
  );

  Widget _run(AdminRun run) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(
                _label(context, run.source),
                style: Theme.of(context).textTheme.titleMedium,
              ),
              _badge(run.status),
            ],
          ),
          const SizedBox(height: 8),
          SelectableText(context.tr('ID lần chạy: {0}', [run.id])),
          Text(
            context.tr('Bắt đầu: {0}', [
              context.date(run.startedAt, time: true),
            ]),
          ),
          if (run.finishedAt != null) ...[
            Text(
              context.tr('Kết thúc: {0}', [
                context.date(run.finishedAt!, time: true),
              ]),
            ),
            Text(
              context.tr('Thời gian chạy: {0} ms', [
                run.finishedAt!.difference(run.startedAt).inMilliseconds,
              ]),
            ),
          ],
          Text(
            context.tr('Đã xử lý: {0} · Bỏ qua: {1} · Thất bại: {2}', [
              run.processed,
              run.skipped,
              run.failed,
            ]),
          ),
          if (run.errorCode != null)
            Padding(
              padding: const EdgeInsets.only(top: 8),
              child: Text(_label(context, run.errorCode!)),
            ),
        ],
      ),
    ),
  );
}
