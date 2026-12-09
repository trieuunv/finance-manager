import '../widgets/adaptive_row.dart';
import '../../core/services/app_preferences.dart';
import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/finance_changes.dart';
import '../widgets/load_error.dart';
import '../../core/services/amount_privacy.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/budget_model.dart';
import '../../data/models/category_model.dart';
import '../../data/services/budget_api_service.dart';
import '../../data/services/category_api_service.dart';
import '../widgets/add_transaction_modal.dart';

class BudgetsTab extends StatefulWidget {
  const BudgetsTab({super.key});

  @override
  State<BudgetsTab> createState() => _BudgetsTabState();
}

class _BudgetsTabState extends State<BudgetsTab>
    with FinanceRefresh<BudgetsTab> {
  Object? _loadError;
  int _loadGeneration = 0;
  @override
  Future<void> refreshFinance() => _loadBudgets();
  bool _isLoading = true;
  int _selectedMonth = DateTime.now().month;
  int _selectedYear = DateTime.now().year;

  List<BudgetModel> _budgets = [];
  List<CategoryModel> _categories = [];

  @override
  void initState() {
    super.initState();
    _loadBudgets();
  }

  Future<void> _loadBudgets() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final budgetsRes = await BudgetApiService.getBudgets(
        token: token,
        month: _selectedMonth,
        year: _selectedYear,
      );
      final catRes = await CategoryApiService.getCategories(token);

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _budgets = budgetsRes;
        _categories = catRes.where((c) => c.type == 'EXPENSE').toList();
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

  Future<void> _openAddBudgetDialog() async {
    final categoryItems = <MapEntry<CategoryModel, String>>[
      for (final parent in _categories) ...[
        MapEntry(parent, parent.name),
        for (final child in parent.subCategories)
          MapEntry(child, '${parent.name} · ${child.name}'),
      ],
    ];
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _AddBudgetDialog(
        categoryItems: categoryItems,
        month: _selectedMonth,
        year: _selectedYear,
      ),
    );
    if (saved == true && mounted) {
      await _loadBudgets();
    }
  }

  Future<void> _deleteBudget(String id) async {
    final token = await StorageService.getToken();
    if (token == null) return;

    try {
      await BudgetApiService.deleteBudget(token, id);
      _loadBudgets();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr('Đã xóa ngân sách')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage(context, error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    if (_loadError != null) {
      return LoadError(error: _loadError!, onRetry: _loadBudgets);
    }
    NumberFormat formatterFor(String currency) => NumberFormat.simpleCurrency(
      locale: context.formatLocale,
      name: currency,
    );

    return RefreshIndicator(
      onRefresh: _loadBudgets,
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(
        children: [
          // Month Year Selector Header
          Container(
            padding: EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            color: Theme.of(context).colorScheme.surfaceContainer,
            child: AdaptiveRow(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                IconButton(
                  icon: Icon(
                    Icons.arrow_back_ios,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 18,
                  ),
                  onPressed: () {
                    setState(() {
                      if (_selectedMonth == 1) {
                        _selectedMonth = 12;
                        _selectedYear--;
                      } else {
                        _selectedMonth--;
                      }
                    });
                    _loadBudgets();
                  },
                ),
                Text(
                  context.tr('Ngân Sách Tháng {0} / {1}', [
                    _selectedMonth,
                    _selectedYear,
                  ]),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                IconButton(
                  icon: Icon(
                    Icons.arrow_forward_ios,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 18,
                  ),
                  onPressed: () {
                    setState(() {
                      if (_selectedMonth == 12) {
                        _selectedMonth = 1;
                        _selectedYear++;
                      } else {
                        _selectedMonth++;
                      }
                    });
                    _loadBudgets();
                  },
                ),
              ],
            ),
          ),

          // Action bar
          Padding(
            padding: EdgeInsets.all(16.0),
            child: AdaptiveRow(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text(
                  context.tr('Danh Sách Hạn Mức Chi'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                    fontSize: 16,
                  ),
                ),
                ElevatedButton.icon(
                  style: ElevatedButton.styleFrom(
                    backgroundColor: Theme.of(context)
                        .colorScheme
                        .primaryContainer,
                  ),
                  onPressed: _openAddBudgetDialog,
                  icon: Icon(
                    Icons.add,
                    color: Theme.of(context).colorScheme.onSurface,
                    size: 18,
                  ),
                  label: Text(
                    context.tr('Đặt Ngân Sách'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                    ),
                  ),
                ),
              ],
            ),
          ),

          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  )
                : _budgets.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: [
                              Icon(
                                Icons.pie_chart_outline,
                                color: Theme.of(
                                  context,
                                ).colorScheme.onSurfaceVariant,
                                size: 48,
                              ),
                              SizedBox(height: 12),
                              Text(
                                context.tr(
                                  'Chưa có ngân sách cho tháng {0}/{1}',
                                  [_selectedMonth, _selectedYear],
                                ),
                                style: TextStyle(
                                  color: Theme.of(
                                    context,
                                  ).colorScheme.onSurfaceVariant,
                                ),
                              ),
                              SizedBox(height: 12),
                              ElevatedButton(
                                style: ElevatedButton.styleFrom(
                                  backgroundColor: Theme.of(
                                    context,
                                  ).colorScheme.primaryContainer,
                                ),
                                onPressed: _openAddBudgetDialog,
                                child: Text(
                                  context.tr('Thêm Ngân Sách Ngay'),
                                  style: TextStyle(
                                    color: Theme.of(
                                      context,
                                    ).colorScheme.onSurface,
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    itemCount: _budgets.length,
                    separatorBuilder: (_, _) => SizedBox(height: 12),
                    itemBuilder: (context, index) {
                      final budget = _budgets[index];
                      final currencyFormatter = formatterFor(budget.currency);
                      final catName =
                          budget.category?.name ??
                          context.tr('Tổng Chi Tiêu Tất Cả Danh Mục');
                      final progress = (budget.percentage / 100).clamp(
                        0.0,
                        1.0,
                      );

                      Color statusColor = Colors.greenAccent;
                      String statusText = context.tr('An toàn (< 80%)');
                      if (budget.status == 'WARNING') {
                        statusColor = Colors.amberAccent;
                        statusText = context.tr('⚡ Cảnh báo vàng (≥ 80%)');
                      } else if (budget.status == 'DANGER') {
                        statusColor = Colors.redAccent;
                        statusText = context.tr('⚠️ Cảnh báo đỏ (≥ 100%)');
                      }

                      return Card(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: statusColor.withValues(alpha: 0.5),
                            width: 1.5,
                          ),
                        ),
                        child: Padding(
                          padding: EdgeInsets.all(16.0),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              AdaptiveRow(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  AdaptiveRow(
                                    children: [
                                      CircleAvatar(
                                        radius: 16,
                                        backgroundColor: statusColor.withValues(
                                          alpha: 0.2,
                                        ),
                                        child: Icon(
                                          getCategoryIconData(
                                            budget.category?.icon ?? 'category',
                                          ),
                                          color: statusColor,
                                          size: 18,
                                        ),
                                      ),
                                      SizedBox(width: 8),
                                      Text(
                                        catName,
                                        style: TextStyle(
                                          color: Theme.of(context)
                                              .colorScheme
                                              .onSurface,
                                          fontWeight: FontWeight.bold,
                                          fontSize: 15,
                                        ),
                                      ),
                                    ],
                                  ),
                                  IconButton(
                                    icon: Icon(
                                      Icons.delete_outline,
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      size: 20,
                                    ),
                                    onPressed: () => _deleteBudget(budget.id),
                                  ),
                                ],
                              ),
                              if (!budget.isComplete) ...[
                                const SizedBox(height: 8),
                                Text(
                                  context.tr(
                                    'Chưa thể tính đầy đủ do thiếu tỷ giá: {0}',
                                    [budget.missingRates.join(', ')],
                                  ),
                                  style: TextStyle(
                                    color: Theme.of(context).colorScheme.error,
                                    fontSize: 12,
                                  ),
                                ),
                              ],
                              SizedBox(height: 12),
                              AdaptiveRow(
                                mainAxisAlignment:
                                    MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(
                                    context.tr('Đã dùng: {0}', [
                                      budget.isComplete
                                          ? AmountPrivacy.format(
                                              currencyFormatter,
                                              budget.spent,
                                            )
                                          : '— ${budget.currency}',
                                    ]),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                                  ),
                                  Text(
                                    context.tr('Hạn mức: {0}', [
                                      AmountPrivacy.format(
                                        currencyFormatter,
                                        budget.amount,
                                      ),
                                    ]),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontSize: 13,
                                    ),
                                  ),
                                ],
                              ),
                              if (budget.isComplete) ...[
                                SizedBox(height: 8),
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(6),
                                  child: LinearProgressIndicator(
                                    value: progress,
                                    backgroundColor: Theme.of(context)
                                        .colorScheme
                                        .outlineVariant,
                                    color: statusColor,
                                    minHeight: 10,
                                  ),
                                ),
                                SizedBox(height: 8),
                                AdaptiveRow(
                                  mainAxisAlignment:
                                      MainAxisAlignment.spaceBetween,
                                  children: [
                                    Text(
                                      statusText,
                                      style: TextStyle(
                                        color: statusColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                    Text(
                                      context.tr('Còn lại: {0} ({1}%)', [
                                        AmountPrivacy.format(
                                          currencyFormatter,
                                          budget.remaining,
                                        ),
                                        budget.percentage,
                                      ]),
                                      style: TextStyle(
                                        color: statusColor,
                                        fontWeight: FontWeight.bold,
                                        fontSize: 12,
                                      ),
                                    ),
                                  ],
                                ),
                              ],
                            ],
                          ),
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

class _AddBudgetDialog extends StatefulWidget {
  final List<MapEntry<CategoryModel, String>> categoryItems;
  final int month;
  final int year;

  const _AddBudgetDialog({
    required this.categoryItems,
    required this.month,
    required this.year,
  });

  @override
  State<_AddBudgetDialog> createState() => _AddBudgetDialogState();
}

class _AddBudgetDialogState extends State<_AddBudgetDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountCtrl = TextEditingController();
  late CategoryModel? _selectedCat = widget.categoryItems.isNotEmpty
      ? widget.categoryItems.first.key
      : null;

  @override
  void dispose() {
    _amountCtrl.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      title: Text(
        context.tr('Đặt Hạn Mức Ngân Sách'),
        style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
      ),
      content: Form(
        key: _formKey,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            DropdownButtonFormField<CategoryModel>(
              initialValue: _selectedCat,
              isExpanded: true,
              dropdownColor: Theme.of(context).colorScheme.surface,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                labelText: context.tr('Chọn Danh Mục'),
                labelStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
              items: widget.categoryItems
                  .map(
                    (entry) => DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                  )
                  .toList(),
              validator: (val) => val == null
                  ? context.tr('Vui lòng chọn danh mục cho ngân sách')
                  : null,
              onChanged: (val) => setState(() => _selectedCat = val),
            ),
            const SizedBox(height: 12),
            TextFormField(
              controller: _amountCtrl,
              obscureText: AmountPrivacy.hidden.value,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              validator: (val) {
                final parsed = context.parseAmount(
                  val ?? '',
                  currency: AppPreferences.shared.baseCurrency,
                );
                if (parsed == null || parsed < 1) {
                  return context.tr('Số tiền không hợp lệ');
                }
                return null;
              },
              decoration: InputDecoration(
                labelText: context.tr(
                  'Hạn mức chi tối đa cho tháng {0}/{1} ({2})',
                  [
                    widget.month,
                    widget.year,
                    AppPreferences.shared.baseCurrency,
                  ],
                ),
                labelStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(
            context.tr('Hủy'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
          ),
        ),
        ElevatedButton(
          style: ElevatedButton.styleFrom(
            backgroundColor: Theme.of(context).colorScheme.primaryContainer,
          ),
          onPressed: () async {
            if (!_formKey.currentState!.validate()) return;
            final category = _selectedCat;
            final amount = context.parseAmount(
              _amountCtrl.text,
              currency: AppPreferences.shared.baseCurrency,
            );
            if (category == null || amount == null || amount < 1) return;

            final token = await StorageService.getToken();
            if (token == null) return;

            try {
              await BudgetApiService.createOrUpdateBudget(
                token: token,
                categoryId: category.id,
                amount: amount,
                month: widget.month,
                year: widget.year,
              );

              if (!context.mounted) return;
              Navigator.pop(context, true);
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(
                    context.tr('Cập nhật hạn mức ngân sách thành công!'),
                  ),
                  backgroundColor: Colors.green,
                ),
              );
            } catch (e) {
              if (!context.mounted) return;
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(errorMessage(context, e)),
                  backgroundColor: Colors.red,
                ),
              );
            }
          },
          child: Text(
            context.tr('Lưu Ngân Sách'),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
        ),
      ],
    );
  }
}
