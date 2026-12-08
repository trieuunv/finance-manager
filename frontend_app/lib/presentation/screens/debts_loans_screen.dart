import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/services/finance_changes.dart';
import '../../data/models/debt_loan_model.dart';
import '../../data/services/debt_loan_api_service.dart';
import '../widgets/debt_loan_dialogs.dart';
import '../widgets/load_error.dart';

String debtStatus(BuildContext context, String status) =>
    context.tr(switch (status) {
      'FULLY_PAID' => 'Đã tất toán',
      'DEFAULTED' => 'Chưa thu xếp thanh toán',
      _ => 'Đang theo dõi',
    });

class DebtsLoansScreen extends StatefulWidget {
  const DebtsLoansScreen({super.key});
  @override
  State<DebtsLoansScreen> createState() => _DebtsLoansScreenState();
}

class _DebtsLoansScreenState extends State<DebtsLoansScreen>
    with FinanceRefresh<DebtsLoansScreen>, WidgetsBindingObserver {
  List<DebtLoan> _debts = [];
  String _type = 'ALL', _status = 'ALL';
  bool _loading = true;
  Object? _error;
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
      final rows = await DebtLoanApiService.list();
      if (mounted && generation == _generation) {
        setState(() {
          _debts = rows;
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
    final visible = _debts
        .where(
          (d) =>
              (_type == 'ALL' || d.type == _type) &&
              (_status == 'ALL' || d.status == _status),
        )
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Nợ và cho vay')),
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
        label: Text(context.tr('Tạo khoản nợ / cho vay')),
        onPressed: () async {
          if (await showDialog<bool>(
                context: context,
                builder: (_) => const DebtLoanForm(),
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
                  for (final currency in _debts.map((d) => d.currency).toSet())
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              currency,
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              context.tr('Còn phải trả: {0}', [
                                context.money(
                                  _debts
                                      .where(
                                        (d) =>
                                            d.currency == currency &&
                                            d.borrowed,
                                      )
                                      .fold<double>(
                                        0,
                                        (sum, d) => sum + d.remaining,
                                      ),
                                  currency: currency,
                                ),
                              ]),
                            ),
                            Text(
                              context.tr('Còn phải thu: {0}', [
                                context.money(
                                  _debts
                                      .where(
                                        (d) =>
                                            d.currency == currency &&
                                            !d.borrowed,
                                      )
                                      .fold<double>(
                                        0,
                                        (sum, d) => sum + d.remaining,
                                      ),
                                  currency: currency,
                                ),
                              ]),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final type in ['ALL', 'BORROWED', 'LENT'])
                        ChoiceChip(
                          label: Text(
                            context.tr(
                              type == 'ALL'
                                  ? 'Tất cả'
                                  : type == 'BORROWED'
                                  ? 'Đi vay'
                                  : 'Cho vay',
                            ),
                          ),
                          selected: _type == type,
                          onSelected: (_) => setState(() => _type = type),
                        ),
                    ],
                  ),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final status in [
                        'ALL',
                        'ACTIVE',
                        'FULLY_PAID',
                        'DEFAULTED',
                      ])
                        ChoiceChip(
                          label: Text(
                            status == 'ALL'
                                ? context.tr('Mọi trạng thái')
                                : debtStatus(context, status),
                          ),
                          selected: _status == status,
                          onSelected: (_) => setState(() => _status = status),
                        ),
                    ],
                  ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 40),
                      child: Text(
                        context.tr(
                          _debts.isEmpty
                              ? 'Chưa có khoản nợ hoặc cho vay.'
                              : 'Không có khoản nợ phù hợp bộ lọc.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final debt in visible)
                    Card(
                      child: InkWell(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  DebtLoanDetailScreen(debtId: debt.id),
                            ),
                          );
                          await refreshFinance();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: DebtSummary(debt: debt),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class DebtSummary extends StatelessWidget {
  const DebtSummary({super.key, required this.debt});
  final DebtLoan debt;
  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(debt.personName, style: Theme.of(context).textTheme.titleLarge),
        Text(
          '${context.tr(debt.borrowed ? 'Đi vay' : 'Cho vay')} • ${debtStatus(context, debt.status)} • ${debt.currency}',
        ),
        const SizedBox(height: 12),
        Text(
          context.tr('Tổng gốc: {0}', [
            context.money(debt.total, currency: debt.currency),
          ]),
        ),
        Text(
          context.tr('Đã thanh toán: {0}', [
            context.money(debt.paid, currency: debt.currency),
          ]),
        ),
        Text(
          context.tr('Còn lại: {0}', [
            context.money(debt.remaining, currency: debt.currency),
          ]),
        ),
        if (!hidden) ...[
          const SizedBox(height: 8),
          LinearProgressIndicator(
            value: debt.progress,
            semanticsLabel: context.tr('Tiến độ thanh toán'),
          ),
          Text('${(debt.progress * 100).toStringAsFixed(1)}%'),
        ],
        if (debt.dueDate != null)
          Text(context.tr('Hạn trả: {0}', [context.date(debt.dueDate!)])),
        if (debt.overdue)
          Text(
            context.tr('Đã quá hạn trả'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

class DebtLoanDetailScreen extends StatefulWidget {
  const DebtLoanDetailScreen({super.key, required this.debtId});
  final String debtId;
  @override
  State<DebtLoanDetailScreen> createState() => _DebtLoanDetailScreenState();
}

class _DebtLoanDetailScreenState extends State<DebtLoanDetailScreen>
    with FinanceRefresh<DebtLoanDetailScreen>, WidgetsBindingObserver {
  DebtLoan? _debt;
  Object? _error;
  int _generation = 0;
  bool _busy = false;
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
      final row = await DebtLoanApiService.detail(widget.debtId);
      if (mounted && generation == _generation) {
        setState(() {
          _debt = row;
          _error = null;
        });
      }
    } catch (e) {
      if (mounted && generation == _generation) setState(() => _error = e);
    }
  }

  Future<void> _mutate({bool delete = false}) async {
    final row = _debt!;
    if (delete &&
        await showDialog<bool>(
              context: context,
              builder: (context) => AlertDialog(
                title: Text(context.tr('Xóa khoản nợ?')),
                content: Text(
                  context.tr(
                    'Khoản theo dõi này sẽ bị xóa. Số dư ví không thay đổi.',
                  ),
                ),
                actions: [
                  TextButton(
                    onPressed: () => Navigator.pop(context, false),
                    child: Text(context.tr('Đóng')),
                  ),
                  FilledButton(
                    onPressed: () => Navigator.pop(context, true),
                    child: Text(context.tr('Xóa')),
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
      await DebtLoanApiService.request(
        row.id,
        method: delete ? 'DELETE' : 'PUT',
        body: delete
            ? null
            : {'status': row.status == 'DEFAULTED' ? 'ACTIVE' : 'DEFAULTED'},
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
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _form(bool payment) async {
    if (await showDialog<bool>(
          context: context,
          builder: (_) => DebtLoanForm(debt: _debt!, payment: payment),
        ) ==
        true) {
      await refreshFinance();
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final row = _debt;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Chi tiết khoản nợ / cho vay')),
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
                  DebtSummary(debt: row),
                  if (row.initialWalletName != null)
                    Text(
                      context.tr('Ví giải ngân: {0}', [row.initialWalletName!]),
                    )
                  else
                    Text(
                      context.tr(
                        row.isTrackingOnly
                            ? 'Khoản có sẵn không điều chỉnh số dư ví.'
                            : 'Dữ liệu cũ chưa lưu ví giải ngân.',
                      ),
                    ),
                  Text(
                    context.tr('Lãi suất tham khảo: {0}%', [
                      AmountPrivacy.hidden.value
                          ? '••••'
                          : debtAmountText(context, row.interestRate, 'USD'),
                    ]),
                  ),
                  Text(
                    context.tr(
                      'Lãi suất chỉ để tham khảo, không tự cộng vào dư nợ.',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (row.remaining > 0 ||
                          DebtLoanApiService.pending.containsKey(
                            'pay/${row.id}',
                          ))
                        FilledButton.icon(
                          onPressed: _busy ? null : () => _form(true),
                          icon: const Icon(Icons.payments_outlined),
                          label: Text(
                            context.tr(
                              DebtLoanApiService.pending.containsKey(
                                    'pay/${row.id}',
                                  )
                                  ? 'Thử lại thanh toán'
                                  : row.borrowed
                                  ? 'Trả nợ'
                                  : 'Nhận tiền trả',
                            ),
                          ),
                        ),
                      OutlinedButton(
                        onPressed: _busy ? null : () => _form(false),
                        child: Text(context.tr('Chỉnh sửa')),
                      ),
                      if (row.remaining > 0)
                        OutlinedButton(
                          onPressed: _busy ? null : _mutate,
                          child: Text(
                            context.tr(
                              row.status == 'DEFAULTED'
                                  ? 'Tiếp tục theo dõi'
                                  : 'Đánh dấu chưa thu xếp',
                            ),
                          ),
                        ),
                      if (row.canDelete)
                        TextButton(
                          onPressed: _busy ? null : () => _mutate(delete: true),
                          child: Text(context.tr('Xóa')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 24),
                  Text(
                    context.tr('Lịch sử trả / nhận tiền'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (row.openingPaid != 0)
                    Text(
                      context.tr('Đã thanh toán trước lịch sử: {0}', [
                        context.money(row.openingPaid, currency: row.currency),
                      ]),
                    ),
                  if (row.payments.isEmpty)
                    Padding(
                      padding: const EdgeInsets.all(16),
                      child: Text(context.tr('Chưa có thanh toán.')),
                    ),
                  for (final payment in row.payments)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.money(
                                payment.amount,
                                currency: row.currency,
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(payment.walletName),
                            Text(context.date(payment.date, time: true)),
                            if (payment.note.isNotEmpty) Text(payment.note),
                          ],
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}
