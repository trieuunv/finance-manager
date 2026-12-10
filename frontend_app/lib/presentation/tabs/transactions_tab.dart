import '../widgets/adaptive_tile.dart';

import 'dart:async';

import '../../data/models/transaction_filters.dart';
import '../widgets/transaction_search_controls.dart';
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
import '../../data/models/tag_model.dart';
import '../../data/services/category_api_service.dart';
import '../../data/services/transaction_api_service.dart';
import '../../data/services/wallet_api_service.dart';
import '../../data/services/tag_api_service.dart';
import '../screens/tags_screen.dart';
import '../screens/transaction_details_screen.dart';
import '../widgets/tag_picker.dart';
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
  List<TagModel> _tags = [];

  TransactionFilters _filters = const TransactionFilters();
  Timer? _searchDebounce;

  void _changeFilters(TransactionFilters filters) {
    final typing = filters.search != _filters.search;
    _searchDebounce?.cancel();
    // Invalidate pending responses immediately, including during the debounce.
    _loadGeneration++;
    setState(() {
      _filters = filters;
      _loadError = null;
      _isLoading = true;
    });
    if (typing) {
      _searchDebounce = Timer(
        const Duration(milliseconds: 300),
        _fetchTransactions,
      );
    } else {
      _fetchTransactions();
    }
  }

  @override
  void initState() {
    super.initState();
    _loadInitialData();
  }

  Future<void> _loadInitialData() async {
    _searchDebounce?.cancel();
    final generation = ++_loadGeneration;
    var filters = _filters;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      var tagsLoaded = false;
      final tagsFuture = TagApiService.getTags(token)
          .then((tags) {
            tagsLoaded = true;
            return tags;
          })
          .catchError((_) => <TagModel>[]);
      final results = await Future.wait<Object>([
        WalletApiService.getWallets(token),
        CategoryApiService.getCategories(token),
        tagsFuture,
      ]);
      final walletRes = results[0] as WalletFetchResult;
      final catRes = results[1] as List<CategoryModel>;
      final tags = results[2] as List<TagModel>;
      // Tag support is optional for loading the transaction list.
      final availableTagIds = tags.map((tag) => tag.id).toSet();
      if (tagsLoaded &&
          filters.tagIds.any((id) => !availableTagIds.contains(id))) {
        filters = filters.change({
          'tagIds': filters.tagIds.where(availableTagIds.contains).toList(),
        });
        _filters = filters;
      }
      final txs = await TransactionApiService.getTransactions(
        token: token,
        filters: filters,
      );

      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _wallets = walletRes.wallets;
        _categories = catRes;
        _tags = tags;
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

  Future<void> _openTagManagement() async {
    await Navigator.of(context)
        .push<void>(MaterialPageRoute(builder: (_) => const TagsScreen()));
    if (mounted) await _loadInitialData();
  }

  Future<void> _openTransactionDetails(TransactionModel transaction) async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TransactionDetailsScreen(
          transaction: transaction,
          wallets: _wallets,
          categories: _categories,
        ),
      ),
    );
    if (saved == true && mounted) await _loadInitialData();
  }

  Future<void> _editTransactionTags(TransactionModel transaction) async {
    final selected = await showDialog<List<String>>(
      context: context,
      builder: (_) => TagSelectionDialog(
        tags: _tags,
        selectedIds: transaction.tags.map((tag) => tag.id).toList(),
      ),
    );
    if (selected == null) return;
    try {
      final token = await StorageService.getToken();
      if (token == null) throw const AppFailure(FailureKind.authentication);
      await TransactionApiService.updateTransactionTags(
        token: token,
        id: transaction.id,
        tagIds: selected,
      );
      FinanceChanges.publish();
      await _loadInitialData();
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text(errorMessage(context, error))));
      }
    }
  }

  Future<void> _deleteTransaction(String id) async {
    final token = await StorageService.getToken();
    if (token == null) return;

    try {
      await TransactionApiService.deleteTransaction(token, id);
      FinanceChanges.publish();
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
    _searchDebounce?.cancel();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    return RefreshIndicator(
      onRefresh: _fetchTransactions,
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: Column(
        children: [
          TransactionSearchControls(
            filters: _filters,
            wallets: _wallets,
            categories: _categories,
            tags: _tags,
            onChanged: _changeFilters,
            onManageTags: _openTagManagement,
          ),

          // Transactions List
          Expanded(
            child: _loadError != null
                ? LoadError(error: _loadError!, onRetry: _loadInitialData)
                : _isLoading
                ? Center(
                    child: CircularProgressIndicator(
                      color: Theme.of(context).colorScheme.primary,
                    ),
                  )
                : _transactions.isEmpty
                ? LayoutBuilder(
                    builder: (context, constraints) => SingleChildScrollView(
                      physics: const AlwaysScrollableScrollPhysics(),
                      child: ConstrainedBox(
                        constraints: BoxConstraints(
                          minHeight: constraints.maxHeight,
                        ),
                        child: Center(
                          child: Text(
                            context.tr('Không tìm thấy giao dịch nào'),
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                            ),
                          ),
                        ),
                      ),
                    ),
                  )
                : ListView.separated(
                    physics: const AlwaysScrollableScrollPhysics(),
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
                        direction: tx.isLinkedToManagedRecord
                            ? DismissDirection.none
                            : DismissDirection.endToStart,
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
                          if (tx.isLinkedToManagedRecord) return false;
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
                            subtitle: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  context.tr('Ví: {0}\nNgày: {1}{2}', [
                                    tx.wallet?.name ?? '',
                                    dateStr,
                                    tx.note != null && tx.note!.isNotEmpty
                                        ? context.tr('\nGhi chú: {0}', [
                                            tx.note,
                                          ])
                                        : '',
                                  ]),
                                  style: TextStyle(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                    fontSize: 12,
                                  ),
                                ),
                                if (tx.tags.isNotEmpty) ...[
                                  const SizedBox(height: 6),
                                  Wrap(
                                    spacing: 5,
                                    runSpacing: 3,
                                    children: tx.tags
                                        .map(
                                          (tag) => Chip(
                                            label: Text(
                                              tag.name,
                                              style: const TextStyle(
                                                fontSize: 11,
                                              ),
                                            ),
                                            backgroundColor: tagColor(tag.color)
                                                .withValues(alpha: .18),
                                            side: BorderSide(
                                              color: tagColor(tag.color)
                                                  .withValues(alpha: .6),
                                            ),
                                            visualDensity:
                                                VisualDensity.compact,
                                            materialTapTargetSize:
                                                MaterialTapTargetSize
                                                    .shrinkWrap,
                                          ),
                                        )
                                        .toList(),
                                  ),
                                ],
                              ],
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Flexible(
                                  child: Text(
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
                                    textAlign: TextAlign.end,
                                  ),
                                ),
                                PopupMenuButton<String>(
                                  tooltip: context.tr('Tùy chọn giao dịch'),
                                  onSelected: (value) {
                                    if (value == 'details') {
                                      _openTransactionDetails(tx);
                                    }
                                    if (value == 'tags') {
                                      _editTransactionTags(tx);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'details',
                                      child: Text(
                                        context.tr('Chi tiết giao dịch'),
                                      ),
                                    ),
                                    if (!tx.isLinkedToManagedRecord)
                                      PopupMenuItem(
                                        value: 'tags',
                                        child: Text(context.tr('Sửa nhãn')),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            onTap: () => _openTransactionDetails(tx),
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
