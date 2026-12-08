import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/services/finance_changes.dart';
import '../../data/models/recurring_schedule_model.dart';
import '../../data/services/recurring_api_service.dart';
import '../widgets/load_error.dart';
import '../widgets/recurring_schedule_form.dart';

String recurringStatus(BuildContext context, String status) =>
    context.tr(switch (status) {
      'PAUSED' => 'Đã tạm dừng',
      'FINISHED' => 'Đã kết thúc',
      _ => 'Đang hoạt động',
    });
String executionReason(BuildContext context, String? code) =>
    context.tr(switch (code) {
      'INSUFFICIENT_BALANCE' => 'Số dư trong ví không đủ',
      'INVALID_CATEGORY' => 'Danh mục không còn phù hợp hoặc đã lưu trữ',
      'WALLET_CURRENCY_CHANGED' => 'Tiền tệ ví đã thay đổi',
      'ACCOUNT_INACTIVE' => 'Tài khoản đang bị tạm ngưng',
      'BALANCE_LIMIT' => 'Số dư ví vượt giới hạn',
      'INVALID_AMOUNT' => 'Số tiền không hợp lệ',
      'WALLET_NOT_FOUND' => 'Ví không tồn tại',
      _ => 'Lần thực thi thất bại; có thể thử lại kỳ này',
    });

class RecurringTransactionsScreen extends StatefulWidget {
  const RecurringTransactionsScreen({super.key});
  @override
  State<RecurringTransactionsScreen> createState() =>
      _RecurringTransactionsScreenState();
}

class _RecurringTransactionsScreenState
    extends State<RecurringTransactionsScreen>
    with FinanceRefresh<RecurringTransactionsScreen>, WidgetsBindingObserver {
  List<RecurringSchedule> _rows = [];
  bool _loading = true;
  Object? _error;
  int _generation = 0;
  String _status = 'ALL', _type = 'ALL';
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshFinance();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshFinance();
  }

  @override
  Future<void> refreshFinance() async {
    final generation = ++_generation;
    try {
      final rows = await RecurringApiService.list();
      if (mounted && generation == _generation) {
        setState(() {
          _rows = rows;
          _loading = false;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = e;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final visible = _rows.where(
      (r) =>
          (_status == 'ALL' || r.status == _status) &&
          (_type == 'ALL' || r.type == _type),
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Giao dịch định kỳ')),
        actions: [
          IconButton(
            onPressed: refreshFinance,
            tooltip: context.tr('Làm mới'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        icon: const Icon(Icons.add),
        label: Text(context.tr('Tạo lịch giao dịch')),
        onPressed: () async {
          if (await showDialog<bool>(
                context: context,
                builder: (_) => const RecurringScheduleForm(),
              ) ==
              true) {
            await refreshFinance();
          }
        },
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? LoadError(error: _error!, onRetry: refreshFinance)
          : RefreshIndicator(
              onRefresh: refreshFinance,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 110),
                children: [
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final status in [
                        'ALL',
                        'ACTIVE',
                        'PAUSED',
                        'FINISHED',
                      ])
                        ChoiceChip(
                          label: Text(
                            status == 'ALL'
                                ? context.tr('Mọi trạng thái')
                                : recurringStatus(context, status),
                          ),
                          selected: _status == status,
                          onSelected: (_) => setState(() => _status = status),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final type in ['ALL', 'EXPENSE', 'INCOME'])
                        ChoiceChip(
                          label: Text(
                            context.tr(
                              type == 'ALL'
                                  ? 'Tất cả'
                                  : type == 'EXPENSE'
                                  ? 'Chi tiêu'
                                  : 'Thu nhập',
                            ),
                          ),
                          selected: _type == type,
                          onSelected: (_) => setState(() => _type = type),
                        ),
                    ],
                  ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        context.tr(
                          _rows.isEmpty
                              ? 'Chưa có lịch giao dịch.'
                              : 'Không có lịch phù hợp bộ lọc.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final row in visible)
                    Card(
                      child: InkWell(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  RecurringDetailScreen(scheduleId: row.id),
                            ),
                          );
                          await refreshFinance();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: RecurringSummary(schedule: row),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class RecurringSummary extends StatelessWidget {
  const RecurringSummary({super.key, required this.schedule});
  final RecurringSchedule schedule;
  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final r = schedule;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(r.name, style: Theme.of(context).textTheme.titleLarge),
        Text(
          '${context.tr(r.type == 'EXPENSE' ? 'Chi tiêu' : 'Thu nhập')} • ${recurringStatus(context, r.status)}',
        ),
        Text(context.money(r.amount, currency: r.currency)),
        Text('${r.walletName} • ${r.categoryName}'),
        Text('${recurringFrequency(context, r.frequency)} • ${r.timeZone}'),
        Text(
          context.tr('Kỳ tiếp theo: {0}', [
            context.date(recurringLocal(r.next, r.timeZone), time: true),
          ]),
        ),
        if (r.end != null)
          Text(
            context.tr('Kết thúc: {0}', [
              context.date(recurringLocal(r.end!, r.timeZone)),
            ]),
          ),
        if (r.due)
          Text(
            context.tr('Đã đến hạn'),
            style: TextStyle(color: Theme.of(context).colorScheme.primary),
          ),
      ],
    );
  }
}

class RecurringDetailScreen extends StatefulWidget {
  const RecurringDetailScreen({super.key, required this.scheduleId});
  final String scheduleId;
  @override
  State<RecurringDetailScreen> createState() => _RecurringDetailScreenState();
}

class _RecurringDetailScreenState extends State<RecurringDetailScreen>
    with FinanceRefresh<RecurringDetailScreen>, WidgetsBindingObserver {
  RecurringSchedule? _row;
  List<RecurringExecution> _history = [];
  Object? _error, _historyError;
  String? _cursor;
  bool _busy = false, _loadingMore = false;
  int _generation = 0;
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    refreshFinance();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) refreshFinance();
  }

  @override
  Future<void> refreshFinance() async {
    final generation = ++_generation;
    try {
      final values = await Future.wait([
        RecurringApiService.detail(widget.scheduleId),
        RecurringApiService.history(widget.scheduleId),
      ]);
      if (!mounted || generation != _generation) return;
      final page = values[1] as Map<String, dynamic>;
      setState(() {
        _row = values[0] as RecurringSchedule;
        _history = (page['data'] as List)
            .map(
              (j) => RecurringExecution.fromJson(Map<String, dynamic>.from(j)),
            )
            .toList();
        _cursor = page['nextCursor'] as String?;
        _error = null;
        _historyError = null;
        _loadingMore = false;
      });
    } catch (e) {
      if (mounted && generation == _generation) setState(() => _error = e);
    }
  }

  Future<void> _more() async {
    final generation = _generation, cursor = _cursor;
    if (cursor == null || _loadingMore) return;
    setState(() {
      _loadingMore = true;
      _historyError = null;
    });
    try {
      final page = await RecurringApiService.history(
        widget.scheduleId,
        cursor: cursor,
      );
      if (!mounted || generation != _generation) return;
      setState(() {
        _history.addAll(
          (page['data'] as List).map(
            (j) => RecurringExecution.fromJson(Map<String, dynamic>.from(j)),
          ),
        );
        _cursor = page['nextCursor'] as String?;
      });
    } catch (e) {
      if (mounted && generation == _generation) {
        setState(() => _historyError = e);
      }
    } finally {
      if (mounted && generation == _generation) {
        setState(() => _loadingMore = false);
      }
    }
  }

  Future<void> _change({bool delete = false}) async {
    final row = _row!;
    if (delete &&
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(c.tr('Xóa lịch giao dịch?')),
                content: Text(c.tr('Lịch chưa có lịch sử sẽ được xóa.')),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(c.tr('Đóng')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(c.tr('Xóa')),
                  ),
                ],
              ),
            ) !=
            true) {
      return;
    }
    if (!mounted) return;
    setState(() => _busy = true);
    try {
      await RecurringApiService.request(
        row.id,
        method: delete ? 'DELETE' : 'PUT',
        body: delete ? null : {'version': row.version, 'isActive': !row.active},
      );
      if (!mounted) return;
      if (delete) {
        Navigator.pop(context);
      } else {
        await refreshFinance();
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(context, e))));
        await refreshFinance();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _execute() async {
    final row = _row!, key = 'run/${widget.scheduleId}';
    final pending = RecurringApiService.pending[key];
    if (pending == null &&
        await showDialog<bool>(
              context: context,
              builder: (c) => AlertDialog(
                title: Text(c.tr('Thực thi kỳ đến hạn?')),
                content: Text(
                  '${row.name}\n${c.money(row.amount, currency: row.currency)}\n${c.date(recurringLocal(row.next, row.timeZone), time: true)} • ${row.timeZone}',
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(c, false),
                    child: Text(c.tr('Đóng')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(c, true),
                    child: Text(c.tr('Thực thi')),
                  ),
                ],
              ),
            ) !=
            true) {
      return;
    }
    if (!mounted) return;
    final payload =
        pending ??
        {
          'scheduledFor': row.next.toUtc().toIso8601String(),
          'version': row.version,
          'requestId': RecurringApiService.requestId(),
        };
    RecurringApiService.pending[key] = payload;
    setState(() => _busy = true);
    try {
      final result = Map<String, dynamic>.from(
        await RecurringApiService.request(
          '${row.id}/execute',
          method: 'POST',
          body: payload,
          pendingKey: key,
        ),
      );
      if (!mounted) return;
      final execution = Map<String, dynamic>.from(result['execution']);
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            execution['status'] == 'SUCCEEDED'
                ? context.tr('Đã ghi nhận giao dịch')
                : executionReason(context, execution['errorCode'] as String?),
          ),
        ),
      );
      await refreshFinance();
    } catch (e) {
      if (mounted) {
        setState(() => _busy = false);
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(errorMessage(context, e))));
        await refreshFinance();
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final row = _row;
    final pending = RecurringApiService.pending.containsKey(
      'run/${widget.scheduleId}',
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Chi tiết lịch giao dịch')),
        actions: [
          IconButton(
            onPressed: refreshFinance,
            tooltip: context.tr('Làm mới'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _error != null
          ? LoadError(error: _error!, onRetry: refreshFinance)
          : row == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: refreshFinance,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  RecurringSummary(schedule: row),
                  if (row.note.isNotEmpty) Text(row.note),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (row.due || pending)
                        FilledButton.icon(
                          onPressed: _busy ? null : _execute,
                          icon: const Icon(Icons.play_arrow),
                          label: Text(
                            context.tr(
                              pending
                                  ? 'Thử lại thực thi'
                                  : 'Thực thi kỳ đến hạn',
                            ),
                          ),
                        ),
                      if (!row.finished)
                        OutlinedButton(
                          onPressed: _busy ? null : _change,
                          child: Text(
                            context.tr(
                              row.active ? 'Tạm dừng lịch' : 'Tiếp tục lịch',
                            ),
                          ),
                        ),
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                if (await showDialog<bool>(
                                      context: context,
                                      builder: (_) =>
                                          RecurringScheduleForm(schedule: row),
                                    ) ==
                                    true) {
                                  await refreshFinance();
                                }
                              },
                        child: Text(context.tr('Chỉnh sửa')),
                      ),
                      if (row.executionCount == 0)
                        TextButton(
                          onPressed: _busy ? null : () => _change(delete: true),
                          child: Text(context.tr('Xóa')),
                        ),
                    ],
                  ),
                  if (pending)
                    Text(
                      context.tr(
                        'Yêu cầu chưa được xác nhận. Thử lại sẽ dùng cùng mã yêu cầu để tránh ghi nhận hai lần.',
                      ),
                    ),
                  const SizedBox(height: 24),
                  Text(
                    context.tr('Lịch sử thực thi'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (_history.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(context.tr('Chưa có lần thực thi.')),
                    ),
                  for (final h in _history)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr(
                                h.status == 'SUCCEEDED'
                                    ? 'Thành công'
                                    : 'Thất bại',
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              '${context.money(h.amount, currency: h.currency)} • ${context.tr(h.type == 'EXPENSE' ? 'Chi tiêu' : 'Thu nhập')}',
                            ),
                            Text('${h.walletName} • ${h.categoryName}'),
                            Text(
                              context.tr('Kỳ đã định: {0}', [
                                context.date(
                                  recurringLocal(h.scheduled, row.timeZone),
                                  time: true,
                                ),
                              ]),
                            ),
                            Text(
                              context.tr('Lần thử: {0}', [
                                context.date(
                                  recurringLocal(h.attempted, row.timeZone),
                                  time: true,
                                ),
                              ]),
                            ),
                            Text(
                              context.tr(
                                h.source == 'MANUAL'
                                    ? 'Chạy thủ công'
                                    : 'Chạy tự động',
                              ),
                            ),
                            if (h.errorCode != null)
                              Text(executionReason(context, h.errorCode)),
                            if (h.status == 'SUCCEEDED' &&
                                h.transactionId == null)
                              Text(
                                context.tr(
                                  'Giao dịch đã tạo đã được xóa khỏi sổ thu chi.',
                                ),
                              ),
                            if (h.note.isNotEmpty) Text(h.note),
                          ],
                        ),
                      ),
                    ),
                  if (_historyError != null)
                    Text(errorMessage(context, _historyError!)),
                  if (_cursor != null)
                    TextButton(
                      onPressed: _loadingMore ? null : _more,
                      child: Text(
                        context.tr(
                          _loadingMore
                              ? 'Đang tải...'
                              : _historyError != null
                              ? 'Thử lại'
                              : 'Xem lịch sử cũ hơn',
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
