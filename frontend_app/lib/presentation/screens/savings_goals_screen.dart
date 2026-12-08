import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/services/finance_changes.dart';
import '../../data/models/savings_goal_model.dart';
import '../../data/services/savings_goal_api_service.dart';
import '../widgets/load_error.dart';
import '../widgets/savings_goal_dialogs.dart';

String goalStatus(BuildContext context, String status) =>
    context.tr(switch (status) {
      'ACHIEVED' => 'Đã hoàn thành',
      'CANCELLED' => 'Đã hủy',
      _ => 'Đang thực hiện',
    });

class SavingsGoalsScreen extends StatefulWidget {
  const SavingsGoalsScreen({super.key});
  @override
  State<SavingsGoalsScreen> createState() => _SavingsGoalsScreenState();
}

class _SavingsGoalsScreenState extends State<SavingsGoalsScreen>
    with FinanceRefresh<SavingsGoalsScreen>, WidgetsBindingObserver {
  List<SavingsGoal> _goals = [];
  Object? _error;
  bool _loading = true;
  String _filter = 'ALL';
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
      final goals = await SavingsGoalApiService.list();
      if (!mounted || generation != _generation) return;
      setState(() {
        _goals = goals;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _error = error;
          _loading = false;
        });
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final visible = _goals
        .where((g) => _filter == 'ALL' || g.status == _filter)
        .toList();
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Mục tiêu tiết kiệm')),
        actions: [
          IconButton(
            onPressed: refreshFinance,
            tooltip: context.tr('Làm mới'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () async {
          if (await showDialog<bool>(
                context: context,
                builder: (_) => const SavingsGoalForm(),
              ) ==
              true) {
            await refreshFinance();
          }
        },
        icon: const Icon(Icons.add),
        label: Text(context.tr('Tạo mục tiêu')),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : _error != null
          ? LoadError(error: _error!, onRetry: refreshFinance)
          : RefreshIndicator(
              onRefresh: refreshFinance,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
                children: [
                  Text(
                    context.tr('Tích lũy cho những kế hoạch của bạn'),
                    style: Theme.of(context).textTheme.headlineSmall,
                  ),
                  const SizedBox(height: 12),
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final filter in [
                        'ALL',
                        'IN_PROGRESS',
                        'ACHIEVED',
                        'CANCELLED',
                      ])
                        ChoiceChip(
                          label: Text(
                            filter == 'ALL'
                                ? context.tr('Tất cả')
                                : goalStatus(context, filter),
                          ),
                          selected: _filter == filter,
                          onSelected: (_) => setState(() => _filter = filter),
                        ),
                    ],
                  ),
                  if (visible.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 48),
                      child: Text(
                        context.tr(
                          _goals.isEmpty
                              ? 'Chưa có mục tiêu tiết kiệm. Tạo mục tiêu để bắt đầu.'
                              : 'Không có mục tiêu trong trạng thái này.',
                        ),
                        textAlign: TextAlign.center,
                      ),
                    ),
                  for (final goal in visible)
                    Card(
                      child: InkWell(
                        onTap: () async {
                          await Navigator.push(
                            context,
                            MaterialPageRoute(
                              builder: (_) =>
                                  SavingsGoalDetailScreen(goalId: goal.id),
                            ),
                          );
                          await refreshFinance();
                        },
                        child: Padding(
                          padding: const EdgeInsets.all(16),
                          child: GoalSummary(goal: goal),
                        ),
                      ),
                    ),
                ],
              ),
            ),
    );
  }
}

class GoalSummary extends StatelessWidget {
  const GoalSummary({super.key, required this.goal});
  final SavingsGoal goal;
  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(goal.name, style: Theme.of(context).textTheme.titleLarge),
        Text('${goalStatus(context, goal.status)} • ${goal.currency}'),
        const SizedBox(height: 12),
        Text(
          '${context.money(goal.current, currency: goal.currency)} / ${context.money(goal.target, currency: goal.currency)}',
        ),
        const SizedBox(height: 8),
        if (!hidden) ...[
          LinearProgressIndicator(
            value: goal.progress,
            semanticsLabel: context.tr('Tiến độ tiết kiệm'),
          ),
          Text('${(goal.progress * 100).toStringAsFixed(1)}%'),
        ],
        Text(
          context.tr('Còn lại: {0}', [
            context.money(goal.remaining, currency: goal.currency),
          ]),
        ),
        if (goal.targetDate != null)
          Text(
            context.tr('Ngày mục tiêu: {0}', [context.date(goal.targetDate!)]),
          ),
        if (goal.overdue)
          Text(
            context.tr('Đã qua ngày mục tiêu'),
            style: TextStyle(color: Theme.of(context).colorScheme.error),
          ),
      ],
    );
  }
}

class SavingsGoalDetailScreen extends StatefulWidget {
  const SavingsGoalDetailScreen({super.key, required this.goalId});
  final String goalId;
  @override
  State<SavingsGoalDetailScreen> createState() =>
      _SavingsGoalDetailScreenState();
}

class _SavingsGoalDetailScreenState extends State<SavingsGoalDetailScreen>
    with FinanceRefresh<SavingsGoalDetailScreen>, WidgetsBindingObserver {
  SavingsGoal? _goal;
  Object? _error;
  bool _busy = false;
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
      final goal = await SavingsGoalApiService.detail(widget.goalId);
      if (!mounted || generation != _generation) return;
      setState(() {
        _goal = goal;
        _error = null;
      });
    } catch (error) {
      if (mounted && generation == _generation) setState(() => _error = error);
    }
  }

  Future<void> _change(String action) async {
    final deleting = action == 'delete';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(
          context.tr(
            deleting
                ? 'Xóa mục tiêu?'
                : action == 'cancel'
                ? 'Hủy mục tiêu?'
                : 'Tiếp tục mục tiêu?',
          ),
        ),
        content: Text(
          context.tr(
            deleting
                ? 'Mục tiêu chưa có tiền và lịch sử sẽ được xóa.'
                : 'Số dư và lịch sử đóng góp được giữ lại.',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Đóng')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Xác nhận')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await SavingsGoalApiService.request(
        widget.goalId,
        method: deleting ? 'DELETE' : 'PUT',
        body: deleting
            ? null
            : {'status': action == 'cancel' ? 'CANCELLED' : 'IN_PROGRESS'},
      );
      if (!mounted) return;
      if (deleting) {
        Navigator.pop(context);
      } else {
        await refreshFinance();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage(context, error))));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final goal = _goal;
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Chi tiết mục tiêu')),
        actions: [
          IconButton(
            onPressed: _busy ? null : refreshFinance,
            tooltip: context.tr('Làm mới'),
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _error != null
          ? LoadError(error: _error!, onRetry: refreshFinance)
          : goal == null
          ? const Center(child: CircularProgressIndicator())
          : RefreshIndicator(
              onRefresh: refreshFinance,
              child: ListView(
                physics: const AlwaysScrollableScrollPhysics(),
                padding: const EdgeInsets.all(16),
                children: [
                  GoalSummary(goal: goal),
                  const SizedBox(height: 16),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      if (goal.canDeposit ||
                          SavingsGoalApiService.pendingDeposits.containsKey(
                            goal.id,
                          ))
                        FilledButton.icon(
                          onPressed: _busy
                              ? null
                              : () async {
                                  if (await showDialog<bool>(
                                        context: context,
                                        barrierDismissible: false,
                                        builder: (_) =>
                                            SavingsDepositForm(goal: goal),
                                      ) ==
                                      true) {
                                    await refreshFinance();
                                  }
                                },
                          icon: const Icon(Icons.savings_outlined),
                          label: Text(context.tr('Nạp tiền')),
                        ),
                      OutlinedButton(
                        onPressed: _busy
                            ? null
                            : () async {
                                if (await showDialog<bool>(
                                      context: context,
                                      builder: (_) =>
                                          SavingsGoalForm(goal: goal),
                                    ) ==
                                    true) {
                                  await refreshFinance();
                                }
                              },
                        child: Text(context.tr('Chỉnh sửa')),
                      ),
                      TextButton(
                        onPressed: _busy
                            ? null
                            : () => _change(
                                goal.status == 'CANCELLED'
                                    ? 'resume'
                                    : 'cancel',
                              ),
                        child: Text(
                          context.tr(
                            goal.status == 'CANCELLED'
                                ? 'Tiếp tục mục tiêu'
                                : 'Hủy mục tiêu',
                          ),
                        ),
                      ),
                      if (goal.current == 0 && goal.contributions.isEmpty)
                        TextButton(
                          onPressed: _busy ? null : () => _change('delete'),
                          child: Text(context.tr('Xóa mục tiêu')),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(
                    context.tr(
                      'Tiền nạp được trừ khỏi ví nguồn và giữ trong mục tiêu. Đây là ghi nhận nội bộ, không thực hiện chuyển tiền qua ngân hàng.',
                    ),
                  ),
                  const SizedBox(height: 24),
                  Text(
                    context.tr('Lịch sử đóng góp'),
                    style: Theme.of(context).textTheme.titleLarge,
                  ),
                  if (goal.opening != 0)
                    ListTile(
                      title: Text(context.tr('Số tiền tích lũy ban đầu')),
                      subtitle: Text(context.tr('Không trừ từ ví nguồn')),
                      trailing: Text(
                        context.money(goal.opening, currency: goal.currency),
                      ),
                    ),
                  if (goal.contributions.isEmpty)
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 24),
                      child: Text(context.tr('Chưa có đóng góp nào.')),
                    ),
                  for (final contribution in goal.contributions)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(12),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              context.money(
                                contribution.amount,
                                currency: goal.currency,
                              ),
                              style: Theme.of(context).textTheme.titleMedium,
                            ),
                            Text(
                              context.tr('Ví nguồn: {0}', [
                                contribution.walletName,
                              ]),
                            ),
                            Text(
                              context.date(
                                contribution.date.toLocal(),
                                time: true,
                              ),
                            ),
                            if (contribution.note?.isNotEmpty == true)
                              Text(contribution.note!),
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
