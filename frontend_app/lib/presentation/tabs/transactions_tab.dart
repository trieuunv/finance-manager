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
import '../../data/models/category_model.dart';
import '../../data/models/transaction_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/category_api_service.dart';
import '../../data/services/transaction_api_service.dart';
import '../../data/services/wallet_api_service.dart';
import '../widgets/add_transaction_modal.dart';

class TransactionsTab extends StatefulWidget {
  const TransactionsTab({super.key});

  @override
  State<TransactionsTab> createState() => _TransactionsTabState();
}

class _TransactionsTabState extends State<TransactionsTab>
    with FinanceRefresh<TransactionsTab> {
  Object? _loadError;
  int _loadGeneration = 0;
  @override
  Future<void> refreshFinance() => _loadInitialData();
  bool _isLoading = true;
  List<TransactionModel> _transactions = [];
  List<WalletModel> _wallets = [];
  List<CategoryModel> _categories = [];

  final TextEditingController _searchController = TextEditingController();
  String? _selectedWalletId;
  String? _selectedCategoryId;
  String? _selectedType; // EXPENSE, INCOME, TRANSFER

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final walletRes = await WalletApiService.getWallets(token);
      final catRes = await CategoryApiService.getCategories(token);
      final txs = await TransactionApiService.getTransactions(
        token: token,
        search: _searchController.text.trim(),
        walletId: _selectedWalletId,
        categoryId: _selectedCategoryId,
        type: _selectedType,
      );

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _wallets = walletRes.wallets;
        _categories = catRes;
        _transactions = txs;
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

  Future<void> _fetchTransactions() => _loadInitialData();

  Future<void> _deleteTransaction(String id) async {
    final token = await StorageService.getToken();
    if (token == null) return;

    try {
      await TransactionApiService.deleteTransaction(token, id);
      _fetchTransactions();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(context.tr('Đã xóa giao dịch thành công')),
            backgroundColor: Colors.green,
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(errorMessage(context, e)),
            backgroundColor: Colors.red,
          ),
        );
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    if (_loadError != null) {
      return LoadError(error: _loadError!, onRetry: _loadInitialData);
    }

    return RefreshIndicator(
      onRefresh: _fetchTransactions,
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(
        children: [
          // Search & Filter Header
          Padding(
            padding: EdgeInsets.all(16.0),
            child: Column(
              children: [
                TextField(
                  controller: _searchController,
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                  ),
                  onChanged: (_) => _fetchTransactions(),
                  decoration: InputDecoration(
                    hintText: context.tr('Tìm kiếm giao dịch theo ghi chú...'),
                    hintStyle: TextStyle(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
                    prefixIcon: Icon(
                      Icons.search,
                      color: Theme.of(context).colorScheme.primary,
                    ),
                    suffixIcon: _searchController.text.isNotEmpty
                        ? IconButton(
                            icon: Icon(
                              Icons.clear,
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                            onPressed: () {
                              _searchController.clear();
                              _fetchTransactions();
                            },
                          )
                        : null,
                    filled: true,
                    fillColor: Theme.of(context).colorScheme.surfaceContainer,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(16),
                      borderSide: BorderSide.none,
                    ),
                  ),
                ),
                SizedBox(height: 10),

                // Filter chips row
                SingleChildScrollView(
                  scrollDirection: Axis.horizontal,
                  child: AdaptiveRow(
                    children: [
                      // Type Filter
                      DropdownButton<String?>(
                        value: _selectedType,
                        dropdownColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainer,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 13,
                        ),
                        underline: SizedBox(),
                        hint: Text(
                          context.tr('Loại Thu/Chi'),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: null,
                            child: Text(context.tr('Tất cả loại')),
                          ),
                          DropdownMenuItem(
                            value: 'EXPENSE',
                            child: Text(context.tr('Chi tiêu (EXPENSE)')),
                          ),
                          DropdownMenuItem(
                            value: 'INCOME',
                            child: Text(context.tr('Thu nhập (INCOME)')),
                          ),
                          DropdownMenuItem(
                            value: 'TRANSFER',
                            child: Text(context.tr('Chuyển khoản (TRANSFER)')),
                          ),
                        ],
                        onChanged: (val) {
                          setState(() => _selectedType = val);
                          _fetchTransactions();
                        },
                      ),
                      SizedBox(width: 12),

                      // Wallet Filter
                      DropdownButton<String?>(
                        value: _selectedWalletId,
                        dropdownColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainer,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 13,
                        ),
                        underline: SizedBox(),
                        hint: Text(
                          context.tr('Tất cả ví'),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: null,
                            child: Text(context.tr('Tất cả ví')),
                          ),
                          ..._wallets.map(
                            (w) => DropdownMenuItem(
                              value: w.id,
                              child: Text(w.name),
                            ),
                          ),
                        ],
                        onChanged: (val) {
                          setState(() => _selectedWalletId = val);
                          _fetchTransactions();
                        },
                      ),
                      SizedBox(width: 12),

                      // Category Filter
                      DropdownButton<String?>(
                        value: _selectedCategoryId,
                        dropdownColor: Theme.of(context)
                            .colorScheme
                            .surfaceContainer,
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.onSurface,
                          fontSize: 13,
                        ),
                        underline: SizedBox(),
                        hint: Text(
                          context.tr('Tất cả danh mục'),
                          style: TextStyle(
                            color: Theme.of(context)
                                .colorScheme
                                .onSurfaceVariant,
                            fontSize: 13,
                          ),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: null,
                            child: Text(context.tr('Tất cả danh mục')),
                          ),
                          ..._categories
                              .expand(
                                (parent) => [parent, ...parent.subCategories],
                              )
                              .map(
                                (c) => DropdownMenuItem(
                                  value: c.id,
                                  child: Text(
                                    c.parentId == null
                                        ? c.name
                                        : '${_categories.firstWhere((parent) => parent.id == c.parentId).name} · ${c.name}',
                                  ),
                                ),
                              ),
                        ],
                        onChanged: (val) {
                          setState(() => _selectedCategoryId = val);
                          _fetchTransactions();
                        },
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          // Transactions List
          Expanded(
            child: _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  )
                : _transactions.isEmpty
                ? Center(
                    child: Text(
                      context.tr('Không tìm thấy giao dịch nào'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  )
                : ListView.separated(
                    padding: EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                    itemCount: _transactions.length,
                    separatorBuilder: (_, _) => SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final tx = _transactions[index];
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

                      return Dismissible(
                        key: Key(tx.id),
                        direction: DismissDirection.endToStart,
                        background: Container(
                          alignment: Alignment.centerRight,
                          padding: EdgeInsets.only(right: 20),
                          decoration: BoxDecoration(
                            color: Colors.redAccent,
                            borderRadius: BorderRadius.circular(16),
                          ),
                          child: Icon(
                            Icons.delete,
                            color: Theme.of(context).colorScheme.onSurface,
                          ),
                        ),
                        confirmDismiss: (_) async {
                          return await showDialog(
                            context: context,
                            builder: (ctx) => AlertDialog(
                              backgroundColor: Theme.of(context)
                                  .colorScheme
                                  .surfaceContainer,
                              title: Text(
                                context.tr('Xác nhận xóa'),
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                ),
                              ),
                              content: Text(
                                context.tr(
                                  'Bạn có chắc muốn xóa giao dịch này? Số dư ví sẽ được tự động khôi phục.',
                                ),
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurfaceVariant,
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(ctx, false),
                                  child: Text(
                                    context.tr('Hủy'),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                    ),
                                  ),
                                ),
                                ElevatedButton(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Colors.redAccent,
                                  ),
                                  onPressed: () => Navigator.pop(ctx, true),
                                  child: Text(
                                    context.tr('Xóa'),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          );
                        },
                        onDismissed: (_) => _deleteTransaction(tx.id),
                        child: Card(
                          color: Theme.of(context).colorScheme.surfaceContainer,
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(16),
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
                                  ? context.tr('Chuyển tiền nội bộ')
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
                              context.tr('Ví: {0}\nNgày: {1}{2}', [
                                tx.wallet?.name ?? '',
                                dateStr,
                                tx.note != null && tx.note!.isNotEmpty
                                    ? context.tr('\nGhi chú: {0}', [tx.note])
                                    : '',
                              ]),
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
                                fontSize: 14,
                              ),
                            ),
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
