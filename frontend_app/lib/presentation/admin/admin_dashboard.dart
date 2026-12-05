import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import '../widgets/adaptive_tile.dart';
import 'admin_widgets.dart';

class AdminDashboard extends StatefulWidget {
  final AdminIdentity identity;
  final int revision;
  final AdminAccessCheck onAccessError;
  final ValueChanged<String> onNavigate;
  const AdminDashboard({
    super.key,
    required this.identity,
    required this.revision,
    required this.onAccessError,
    required this.onNavigate,
  });
  @override
  State<AdminDashboard> createState() => _AdminDashboardState();
}

class _DashboardSnapshot {
  final Map<String, int> counts;
  final AdminOperations operations;
  final List<AdminAuditEntry> audit;
  const _DashboardSnapshot(this.counts, this.operations, this.audit);
}

class _AdminDashboardState extends State<AdminDashboard> {
  int _days = 7;
  Future<_DashboardSnapshot> _load() async {
    final results = await Future.wait<Object>([
      AdminApiService.overview(),
      AdminApiService.operations(_days),
      widget.identity.can('audit:read')
          ? AdminApiService.audit(limit: 5).then((page) => page.items)
          : Future.value(<AdminAuditEntry>[]),
    ]);
    return _DashboardSnapshot(
      results[0] as Map<String, int>,
      results[1] as AdminOperations,
      results[2] as List<AdminAuditEntry>,
    );
  }

  String _count(int value) =>
      NumberFormat.decimalPattern(context.formatLocale).format(value);

  Widget _stat(
    String label,
    int value,
    String detail,
    IconData icon, {
    bool warning = false,
  }) {
    final scheme = Theme.of(context).colorScheme;
    final accent = warning ? scheme.tertiary : scheme.primary;
    return Card(
      elevation: 0,
      margin: EdgeInsets.zero,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant),
      ),
      child: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Container(
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: accent.withValues(alpha: .10),
                borderRadius: BorderRadius.circular(12),
              ),
              child: Icon(icon, color: accent),
            ),
            const SizedBox(height: 18),
            Text(
              context.tr(label),
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 6),
            Text(
              _count(value),
              style: Theme.of(context).textTheme.headlineLarge
                  ?.copyWith(fontWeight: FontWeight.bold),
            ),
            const SizedBox(height: 6),
            Text(
              detail,
              style: TextStyle(color: scheme.onSurfaceVariant, fontSize: 12),
            ),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        AdminSectionTitle(
          title: 'Tổng quan vận hành',
          subtitle:
              'Theo dõi tài khoản, hoạt động quản trị và các tác vụ đang chờ.',
          action: SizedBox(
            width: 240,
            child: DropdownButton<int>(
              isExpanded: true,
              value: _days,
              items: [7, 30, 90]
                  .map(
                    (days) => DropdownMenuItem(
                      value: days,
                      child: Text(
                        context.tr('{0} ngày gần nhất', [days]),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (value) {
                if (value != null) setState(() => _days = value);
              },
            ),
          ),
        ),
        AdminLoad<_DashboardSnapshot>(
          queryKey: _days,
          revision: widget.revision,
          load: _load,
          onAccessError: widget.onAccessError,
          builder: (snapshot) {
            final c = snapshot.counts,
                ops = snapshot.operations,
                s = ops.summary;
            final cards = [
              _stat(
                'Tổng tài khoản',
                c['users']!,
                context.tr('{0} đang hoạt động · {1} tạm khóa', [
                  _count(c['activeUsers']!),
                  _count(c['suspendedUsers']!),
                ]),
                Icons.people_outline,
              ),
              _stat(
                'Phiên đăng nhập hợp lệ',
                s['validSessions']!,
                context.tr('Đã kiểm tra phiên và trạng thái tài khoản'),
                Icons.devices_outlined,
              ),
              _stat(
                'Tài khoản mới',
                s['newUsers']!,
                context.tr('Trong {0} ngày đã chọn', [_days]),
                Icons.person_add_alt,
              ),
              _stat(
                'Thông báo cần kiểm tra',
                ops.deliveries['attention']!,
                context.tr('Kết quả gửi chưa xác nhận hoặc cần xử lý'),
                Icons.notifications_active_outlined,
                warning: ops.deliveries['attention']! > 0,
              ),
            ];
            final chart = AdminPanel(
              title: 'Hoạt động theo ngày',
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Wrap(
                    spacing: 20,
                    runSpacing: 8,
                    children: [
                      _legend(
                        'Tài khoản mới',
                        Theme.of(context).colorScheme.primary,
                      ),
                      _legend(
                        'Thao tác quản trị',
                        Theme.of(context).colorScheme.tertiary,
                      ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  SizedBox(height: 230, child: _chart(ops.series)),
                  const SizedBox(height: 12),
                  Text(
                    context.tr(
                      'Ngày được tổng hợp theo UTC; ngày hiện tại chưa kết thúc.',
                    ),
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                  ExpansionTile(
                    tilePadding: EdgeInsets.zero,
                    title: Text(context.tr('Xem số liệu theo ngày')),
                    children: [
                      SizedBox(
                        height: 260,
                        child: SingleChildScrollView(
                          child: SingleChildScrollView(
                            scrollDirection: Axis.horizontal,
                            child: DataTable(
                              columns: [
                                DataColumn(label: Text(context.tr('Ngày'))),
                                DataColumn(
                                  label: Text(context.tr('Tài khoản mới')),
                                ),
                                DataColumn(
                                  label: Text(context.tr('Thao tác quản trị')),
                                ),
                              ],
                              rows: ops.series
                                  .map(
                                    (row) => DataRow(
                                      cells: [
                                        DataCell(Text(context.date(row.day))),
                                        DataCell(Text(_count(row.newUsers))),
                                        DataCell(Text(_count(row.actions))),
                                      ],
                                    ),
                                  )
                                  .toList(),
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            );
            final queue = AdminPanel(
              title: 'Trạng thái chuyển thông báo',
              child: _deliveries(ops.deliveries),
            );
            return SingleChildScrollView(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    alignment: WrapAlignment.spaceBetween,
                    children: [
                      Text(
                        context.tr('Cập nhật lúc {0}', [
                          context.date(ops.generatedAt, time: true),
                        ]),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                      Text(
                        context.tr('{0} quản trị viên đang hoạt động', [
                          _count(c['admins']!),
                        ]),
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  LayoutBuilder(
                    builder: (context, box) {
                      final columns = box.maxWidth >= 1100
                          ? 4
                          : box.maxWidth >= 560
                          ? 2
                          : 1;
                      final width =
                          (box.maxWidth - (columns - 1) * 16) / columns;
                      return Wrap(
                        spacing: 16,
                        runSpacing: 16,
                        children: cards
                            .map((card) => SizedBox(width: width, child: card))
                            .toList(),
                      );
                    },
                  ),
                  const SizedBox(height: 24),
                  LayoutBuilder(
                    builder: (context, box) => box.maxWidth >= 1000
                        ? Row(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Expanded(flex: 2, child: chart),
                              const SizedBox(width: 20),
                              Expanded(child: queue),
                            ],
                          )
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              chart,
                              const SizedBox(height: 20),
                              queue,
                            ],
                          ),
                  ),
                  const SizedBox(height: 20),
                  AdminPanel(
                    title: 'Chỉ số theo dõi',
                    child: Wrap(
                      spacing: 28,
                      runSpacing: 16,
                      children: [
                        _detailCount(
                          'Chưa xác minh email',
                          s['unverifiedUsers']!,
                        ),
                        _detailCount('Đã bật MFA', s['mfaEnabledUsers']!),
                        _detailCount(
                          'Lịch định kỳ đến hạn',
                          s['recurringDue']!,
                        ),
                        _detailCount('Thao tác quản trị', s['adminActions']!),
                        _detailCount('Ví cá nhân', c['wallets']!),
                        _detailCount('Bản ghi giao dịch', c['transactions']!),
                        _detailCount(
                          'Danh mục hệ thống',
                          c['systemCategories']!,
                        ),
                      ],
                    ),
                  ),
                  if (widget.identity.can('audit:read')) ...[
                    const SizedBox(height: 20),
                    AdminPanel(
                      title: 'Hoạt động quản trị gần đây',
                      child: Column(
                        children: [
                          if (snapshot.audit.isEmpty)
                            Padding(
                              padding: const EdgeInsets.all(16),
                              child: Text(
                                context.tr('Chưa có hoạt động quản trị.'),
                              ),
                            ),
                          for (final entry in snapshot.audit)
                            AdaptiveTile(
                              title: Text(
                                adminActionLabel(context, entry.action),
                              ),
                              subtitle: Text(
                                context.tr(
                                  'Người thực hiện: {0}\nĐối tượng: {1}',
                                  [entry.actorId, entry.targetId],
                                ),
                              ),
                              trailing: Text(
                                context.date(entry.createdAt, time: true),
                              ),
                            ),
                          TextButton.icon(
                            onPressed: () => widget.onNavigate('audit'),
                            icon: const Icon(Icons.arrow_forward),
                            label: Text(context.tr('Xem tất cả nhật ký')),
                          ),
                        ],
                      ),
                    ),
                  ],
                  const SizedBox(height: 24),
                ],
              ),
            );
          },
        ),
      ],
    ),
  );

  Widget _detailCount(String label, int value) => SizedBox(
    width: 190,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          _count(value),
          style: Theme.of(context).textTheme.titleLarge
              ?.copyWith(fontWeight: FontWeight.bold),
        ),
        const SizedBox(height: 4),
        Text(context.tr(label)),
      ],
    ),
  );
  Widget _legend(String label, Color color) => Row(
    mainAxisSize: MainAxisSize.min,
    children: [
      Container(
        width: 10,
        height: 10,
        decoration: BoxDecoration(color: color, shape: BoxShape.circle),
      ),
      const SizedBox(width: 6),
      Flexible(
        child: Text(
          context.tr(label),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ),
    ],
  );

  Widget _deliveries(Map<String, int> states) {
    final total = states.values.fold(0, (sum, value) => sum + value);
    const labels = {
      'pending': 'Chờ gửi',
      'sending': 'Đang gửi',
      'sent': 'Đã gửi',
      'local': 'Trên thiết bị',
      'skipped': 'Đã bỏ qua',
      'attention': 'Cần kiểm tra',
      'other': 'Khác',
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          context.tr('{0} bản ghi trong khoảng đã chọn', [_count(total)]),
          style: Theme.of(context).textTheme.bodySmall,
        ),
        const SizedBox(height: 16),
        for (final entry in labels.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(child: Text(context.tr(entry.value))),
                    Text(_count(states[entry.key] ?? 0)),
                  ],
                ),
                const SizedBox(height: 6),
                LinearProgressIndicator(
                  value: total == 0 ? 0 : (states[entry.key] ?? 0) / total,
                  minHeight: 5,
                  borderRadius: BorderRadius.circular(4),
                  color: entry.key == 'attention'
                      ? Theme.of(context).colorScheme.tertiary
                      : null,
                ),
              ],
            ),
          ),
        Text(
          context.tr(
            'Không bao gồm lịch đã hủy. Trạng thái chờ không khẳng định tiến trình gửi đang chạy.',
          ),
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    );
  }

  Widget _chart(List<AdminActivityPoint> points) {
    if (points.isEmpty) return const AdminEmpty('Chưa có dữ liệu hoạt động.');
    final maximum = points.fold<int>(
      0,
      (value, row) => math.max(value, math.max(row.newUsers, row.actions)),
    );
    return LineChart(
      LineChartData(
        minY: 0,
        maxY: math.max(1, (maximum * 1.2).ceil()).toDouble(),
        minX: 0,
        maxX: math.max(1, points.length - 1).toDouble(),
        gridData: const FlGridData(drawVerticalLine: false),
        borderData: FlBorderData(show: false),
        titlesData: FlTitlesData(
          topTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          rightTitles: const AxisTitles(
            sideTitles: SideTitles(showTitles: false),
          ),
          leftTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 48,
              getTitlesWidget: (value, _) => Text(
                value == value.roundToDouble()
                    ? NumberFormat.compact(locale: context.formatLocale)
                          .format(value)
                    : '',
                style: const TextStyle(fontSize: 10),
              ),
            ),
          ),
          bottomTitles: AxisTitles(
            sideTitles: SideTitles(
              showTitles: true,
              reservedSize: 34,
              interval: math
                  .max(1, ((points.length - 1) / 4).ceil())
                  .toDouble(),
              getTitlesWidget: (value, _) => Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text(
                  DateFormat.Md(context.formatLocale).format(
                    points[value.round().clamp(0, points.length - 1)].day,
                  ),
                  style: const TextStyle(fontSize: 10),
                ),
              ),
            ),
          ),
        ),
        lineTouchData: LineTouchData(
          touchTooltipData: LineTouchTooltipData(
            getTooltipColor: (_) =>
                Theme.of(context).colorScheme.inverseSurface,
            getTooltipItems: (spots) => spots
                .map(
                  (spot) => LineTooltipItem(
                    '${context.date(points[spot.x.round().clamp(0, points.length - 1)].day)}\n${context.tr(spot.barIndex == 0 ? 'Tài khoản mới' : 'Thao tác quản trị')}: ${_count(spot.y.round())}',
                    TextStyle(
                      color: Theme.of(context).colorScheme.onInverseSurface,
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                )
                .toList(),
          ),
        ),
        lineBarsData: [
          for (var index = 0; index < 2; index++)
            LineChartBarData(
              spots: [
                for (var i = 0; i < points.length; i++)
                  FlSpot(
                    i.toDouble(),
                    (index == 0 ? points[i].newUsers : points[i].actions)
                        .toDouble(),
                  ),
              ],
              color: index == 0
                  ? Theme.of(context).colorScheme.primary
                  : Theme.of(context).colorScheme.tertiary,
              barWidth: 2.5,
              dotData: const FlDotData(show: false),
              isCurved: false,
            ),
        ],
      ),
    );
  }
}
