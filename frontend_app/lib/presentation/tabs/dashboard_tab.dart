import '../widgets/adaptive_tile.dart';
import '../widgets/adaptive_row.dart';
import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/finance_changes.dart';
import '../widgets/load_error.dart';
import '../../core/services/amount_privacy.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/budget_model.dart';
import '../../data/models/report_summary_model.dart';
import '../../data/models/transaction_model.dart';
import '../../data/models/user_model.dart';
import '../../data/services/budget_api_service.dart';
import '../../data/services/report_api_service.dart';
import '../../data/services/transaction_api_service.dart';
import '../../data/services/wallet_api_service.dart';
import '../screens/groups_screen.dart';
import '../screens/savings_goals_screen.dart';
import '../screens/debts_loans_screen.dart';
import '../screens/recurring_transactions_screen.dart';
import '../widgets/add_transaction_modal.dart';

class DashboardTab extends StatefulWidget {
  final UserModel user;
  final VoidCallback onOpenAddTransaction;

  const DashboardTab({
    super.key,
    required this.user,
    required this.onOpenAddTransaction,
  });

  @override
  State<DashboardTab> createState() => _DashboardTabState();
}

class _DashboardTabState extends State<DashboardTab>
    with FinanceRefresh<DashboardTab> {
  Object? _loadError;
  int _loadGeneration = 0;
  @override
  Future<void> refreshFinance() => _loadDashboardData();
  bool _isLoading = true;
  double? _netWorth = 0.0;
  String _baseCurrency = 'VND';
  List<String> _missingRates = const [];
  ReportSummaryModel? _summary;
  List<BudgetModel> _budgets = [];
  List<TransactionModel> _recentTransactions = [];

  @override
  void initState() {
    super.initState();
    _loadDashboardData();
  }

  Future<void> _loadDashboardData() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final walletRes = await WalletApiService.getWallets(token);
      final now = DateTime.now();
      final summaryRes = await ReportApiService.getSummary(
        token: token,
        month: now.month,
        year: now.year,
      );
      final budgetsRes = await BudgetApiService.getBudgets(
        token: token,
        month: now.month,
        year: now.year,
      );
      final recentTxRes = await TransactionApiService.getTransactions(
        token: token,
        limit: 5,
      );

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _netWorth = walletRes.netWorth;
        _baseCurrency = walletRes.baseCurrency;
        _missingRates = walletRes.missingRates;
        _summary = summaryRes;
        _budgets = budgetsRes;
        _recentTransactions = recentTxRes;
        _isLoading = false;
      });
    } catch (e) {
      if (mounted && generation == _loadGeneration) {
        setState(() {
          _isLoading = false;
          _loadError = e;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    if (_loadError != null) {
      return LoadError(error: _loadError!, onRetry: _loadDashboardData);
    }
    return RefreshIndicator(
      onRefresh: _loadDashboardData,
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : SingleChildScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // User Welcome Header
                  AdaptiveRow(
                    children: [
                      CircleAvatar(
                        radius: 22,
                        backgroundColor: Theme.of(context)
                            .colorScheme
                            .primaryContainer,
                        child: Text(
                          widget.user.fullName.isNotEmpty
                              ? widget.user.fullName[0].toUpperCase()
                              : 'U',
                          style: TextStyle(
                            fontWeight: FontWeight.bold,
                            color: Theme.of(context).colorScheme.onSurface,
                            fontSize: 18,
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.tr('Xin chào, {0} 👋', [
                                widget.user.fullName,
                              ]),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                                fontSize: 16,
                              ),
                            ),
                            Text(
                              widget.user.email,
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 16),

                  Card(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    child: AdaptiveTile(
                      leading: Icon(
                        Icons.groups_outlined,
                        color: Theme.of(context).colorScheme.primary,
                      ),
                      title: Text(
                        context.tr('Gia đình & Nhóm'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                      subtitle: Text(
                        context.tr('Ví chung, ngân sách và quyết toán'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurfaceVariant,
                        ),
                      ),
                      trailing: Icon(
                        Icons.chevron_right,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => GroupsScreen(userId: widget.user.id),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(height: 12),
                  Card(
                    child: AdaptiveTile(
                      leading: const Icon(Icons.savings_outlined),
                      title: Text(context.tr('Mục tiêu tiết kiệm')),
                      subtitle: Text(
                        context.tr('Theo dõi tích lũy và lịch sử đóng góp'),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const SavingsGoalsScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: AdaptiveTile(
                      leading: const Icon(Icons.handshake_outlined),
                      title: Text(context.tr('Nợ và cho vay')),
                      subtitle: Text(
                        context.tr('Theo dõi dư nợ và các lần trả tiền'),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const DebtsLoansScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Card(
                    child: AdaptiveTile(
                      leading: const Icon(Icons.event_repeat),
                      title: Text(context.tr('Giao dịch định kỳ')),
                      subtitle: Text(
                        context.tr('Đặt lịch thu chi và xem lịch sử thực thi'),
                      ),
                      trailing: const Icon(Icons.chevron_right),
                      onTap: () => Navigator.push(
                        context,
                        MaterialPageRoute(
                          builder: (_) => const RecurringTransactionsScreen(),
                        ),
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  // Net Worth Card (Hide/Show eye toggle)
                  Card(
                    elevation: 4,
                    color: Theme.of(context).colorScheme.surface,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: Theme.of(context).colorScheme.primaryContainer,
                        width: 1.5,
                      ),
                    ),
                    child: Container(
                      padding: EdgeInsets.all(20),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(20),
                        gradient: LinearGradient(
                          colors: [
                            Theme.of(context).colorScheme.primaryContainer
                                .withValues(alpha: 0.25),
                            Theme.of(context).colorScheme.surfaceContainer,
                          ],
                          begin: Alignment.topLeft,
                          end: Alignment.bottomRight,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          AdaptiveRow(
                            mainAxisAlignment: MainAxisAlignment.spaceBetween,
                            children: [
                              AdaptiveRow(
                                children: [
                                  Icon(
                                    Icons.account_balance_wallet,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                    size: 20,
                                  ),
                                  SizedBox(width: 8),
                                  Text(
                                    context.tr('TỔNG TÀI SẢN RÒNG (NET WORTH)'),
                                    style: TextStyle(
                                      color: Color(0xFF94A3B8),
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              IconButton(
                                icon: Icon(
                                  AmountPrivacy.hidden.value
                                      ? Icons.visibility_off
                                      : Icons.visibility,
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                                onPressed: () {
                                  AmountPrivacy.setHidden(
                                    !AmountPrivacy.hidden.value,
                                  );
                                },
                              ),
                            ],
                          ),
                          SizedBox(height: 8),
                          Text(
                            _netWorth == null
                                ? '— $_baseCurrency'
                                : context.money(
                                    _netWorth!,
                                    currency: _baseCurrency,
                                  ),
                            style: TextStyle(
                              fontSize: 30,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                              letterSpacing: 0.5,
                            ),
                          ),
                          if (_missingRates.isNotEmpty) ...[
                            const SizedBox(height: 6),
                            Text(
                              context.tr(
                                'Tổng tài sản chưa đầy đủ do thiếu tỷ giá: {0}',
                                [_missingRates.join(', ')],
                              ),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                                fontSize: 12,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 16),

                  if (_summary?.isComplete == false) ...[
                    Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.errorContainer,
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Text(
                        context.tr(
                          'Báo cáo tháng chưa đầy đủ do thiếu tỷ giá: {0}',
                          [_summary!.missingRates.join(', ')],
                        ),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onErrorContainer,
                        ),
                      ),
                    ),
                    const SizedBox(height: 12),
                  ],

                  // Income & Expense Summary Cards
                  AdaptiveRow(
                    children: [
                      Expanded(
                        child: Card(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: Colors.greenAccent.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(14.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AdaptiveRow(
                                  children: [
                                    Icon(
                                      Icons.arrow_downward,
                                      color: Colors.greenAccent,
                                      size: 18,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      context.tr('Thu Nhập Tháng'),
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 8),
                                Text(
                                  _summary?.isComplete == false
                                      ? '— ${_summary!.currency}'
                                      : context.money(
                                          _summary?.totalIncome ?? 0,
                                          currency: _summary?.currency,
                                        ),
                                  style: TextStyle(
                                    color: Colors.greenAccent,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                      SizedBox(width: 12),
                      Expanded(
                        child: Card(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
                            side: BorderSide(
                              color: Colors.redAccent.withValues(alpha: 0.3),
                            ),
                          ),
                          child: Padding(
                            padding: EdgeInsets.all(14.0),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                AdaptiveRow(
                                  children: [
                                    Icon(
                                      Icons.arrow_upward,
                                      color: Colors.redAccent,
                                      size: 18,
                                    ),
                                    SizedBox(width: 6),
                                    Text(
                                      context.tr('Chi Tiêu Tháng'),
                                      style: TextStyle(
                                        color: Theme.of(context)
                                            .colorScheme
                                            .onSurfaceVariant,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                                SizedBox(height: 8),
                                Text(
                                  _summary?.isComplete == false
                                      ? '— ${_summary!.currency}'
                                      : context.money(
                                          _summary?.totalExpense ?? 0,
                                          currency: _summary?.currency,
                                        ),
                                  style: TextStyle(
                                    color: Colors.redAccent,
                                    fontWeight: FontWeight.bold,
                                    fontSize: 16,
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 24),

                  // Top Budgets Progress Card
                  if (_budgets.isNotEmpty) ...[
                    Text(
                      context.tr('Ngân Sách Nổi Bật Tháng Này'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurface,
                        fontWeight: FontWeight.bold,
                        fontSize: 16,
                      ),
                    ),
                    SizedBox(height: 10),
                    ..._budgets.take(3).map((b) {
                      final catName =
                          b.category?.name ?? context.tr('Tổng Hạn Mức');
                      final progress = (b.percentage / 100).clamp(0.0, 1.0);
                      final budgetFormatter = NumberFormat.simpleCurrency(
                        locale: context.formatLocale,
                        name: b.currency,
                      );
                      Color progressColor = Colors.greenAccent;
                      if (b.status == 'WARNING') {
                        progressColor = Colors.amberAccent;
                      }
                      if (b.status == 'DANGER') {
                        progressColor = Colors.redAccent;
                      }

                      return Card(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        margin: EdgeInsets.only(bottom: 10),
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(14.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AdaptiveRow(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    catName,
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                  Text(
                                    b.isComplete
                                        ? '${b.percentage}% (${AmountPrivacy.format(budgetFormatter, b.spent)} / ${AmountPrivacy.format(budgetFormatter, b.amount)})'
                                        : '— ${b.currency}',
                                    style: TextStyle(
                                      color: progressColor,
                                      fontSize: 12,
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ],
                              ),
                              SizedBox(height: 8),
                              if (b.isComplete)
                                LinearProgressIndicator(
                                  value: progress,
                                  backgroundColor: Theme.of(context)
                                      .colorScheme
                                      .outlineVariant,
                                  color: progressColor,
                                  minHeight: 8,
                                  borderRadius: BorderRadius.circular(4),
                                )
                              else
                                Text(
                                  context.tr('Thiếu tỷ giá: {0}', [
                                    b.missingRates.join(', '),
                                  ]),
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      );
                    }),
                    SizedBox(height: 16),
                  ],

                  // Recent Transactions Header
                  AdaptiveRow(
                    mainAxisAlignment: MainAxisAlignment.spaceBetween,
                    children: [
                      Text(
                        context.tr('Giao Dịch Gần Đây'),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontWeight: FontWeight.bold,
                          fontSize: 16,
                        ),
                      ),
                      TextButton(
                        onPressed: widget.onOpenAddTransaction,
                        child: Text(
                          context.tr('+ Thêm mới'),
                          style: TextStyle(
                            color: Theme.of(context).colorScheme.primary,
                          ),
                        ),
                      ),
                    ],
                  ),
                  SizedBox(height: 8),

                  if (_recentTransactions.isEmpty)
                    Container(
                      padding: EdgeInsets.all(24),
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        borderRadius: BorderRadius.circular(16),
                      ),
                      child: Column(
                        children: [
                          Icon(
                            Icons.receipt_long,
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            size: 40,
                          ),
                          SizedBox(height: 8),
                          Text(
                            context.tr('Chưa có giao dịch nào gần đây'),
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                          SizedBox(height: 12),
                          ElevatedButton.icon(
                            style: ElevatedButton.styleFrom(
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .primaryContainer,
                            ),
                            onPressed: widget.onOpenAddTransaction,
                            icon: Icon(
                              Icons.add,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                            label: Text(
                              context.tr('Ghi giao dịch đầu tiên'),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                              ),
                            ),
                          ),
                        ],
                      ),
                    )
                  else
                    ListView.separated(
                      shrinkWrap: true,
                      physics: NeverScrollableScrollPhysics(),
                      itemCount: _recentTransactions.length,
                      separatorBuilder: (_, _) => SizedBox(height: 8),
                      itemBuilder: (context, index) {
                        final tx = _recentTransactions[index];
                        final isExpense = tx.type == 'EXPENSE';
                        final isTransfer = tx.type == 'TRANSFER';
                        final color = isExpense
                            ? Colors.redAccent
                            : isTransfer
                            ? Colors.amberAccent
                            : Colors.greenAccent;
                        final dateStr = DateFormat.yMd(context.formatLocale)
                            .add_Hm()
                            .format(tx.transactionDate);

                        return Card(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: AdaptiveTile(
                            leading: CircleAvatar(
                              backgroundColor: color.withValues(alpha: 0.2),
                              child: Icon(
                                isExpense
                                    ? getCategoryIconData(
                                        tx.category?.icon ?? 'category',
                                      )
                                    : isTransfer
                                    ? Icons.swap_horiz
                                    : Icons.arrow_downward,
                                color: color,
                              ),
                            ),
                            title: Text(
                              isTransfer
                                  ? context.tr('Chuyển tiền ví')
                                  : (tx.category?.name ??
                                        (isExpense
                                            ? context.tr('Chi tiêu')
                                            : context.tr('Thu nhập'))),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.onSurface,
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            subtitle: Text(
                              '${tx.wallet?.name ?? context.tr('Ví')} • $dateStr${tx.note != null && tx.note!.isNotEmpty ? ' (${tx.note})' : ''}',
                              style: TextStyle(
                                color: Theme.of(context)
                                    .colorScheme
                                    .onSurfaceVariant,
                                fontSize: 12,
                              ),
                            ),
                            trailing: Text(
                              '${isExpense
                                  ? '-'
                                  : isTransfer
                                  ? ''
                                  : '+'}${context.money(tx.amount, currency: tx.wallet?.currency)}',
                              style: TextStyle(
                                color: color,
                                fontWeight: FontWeight.bold,
                                fontSize: 15,
                              ),
                            ),
                          ),
                        );
                      },
                    ),
                ],
              ),
            ),
    );
  }
}
