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
      final tagsFuture = TagApiService.getTags(token).then((tags) {
        tagsLoaded = true;
        return tags;
      }).catchError((_) => <TagModel>[]);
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

  Future<void> _editTransfer(TransactionModel transaction) async {
    if (_wallets.length < 2) return;
    final amountController = TextEditingController(
      text: transaction.amount.toString(),
    );
    final feeController = TextEditingController(
      text: transaction.transferFee.toString(),
    );
    final noteController = TextEditingController(text: transaction.note ?? '');
    final matchingSources = _wallets.where((w) => w.id == transaction.walletId);
    final matchingDestinations = _wallets.where(
      (w) => w.id == transaction.destinationWalletId,
    );
    WalletModel? source = matchingSources.isEmpty
        ? null
        : matchingSources.first;
    WalletModel? destination = matchingDestinations.isEmpty
        ? null
        : matchingDestinations.first;
    source ??= _wallets.first;
    destination ??= _wallets.firstWhere((w) => w.id != source!.id);
    final token = await StorageService.getToken();
    if (token == null || !mounted) return;

    await showDialog<void>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: Text(context.tr('Sửa giao dịch chuyển tiền')),
          content: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                DropdownButtonFormField<WalletModel>(
                  initialValue: source,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Ví nguồn'),
                  ),
                  items: _wallets
                      .map(
                        (w) => DropdownMenuItem(
                          value: w,
                          child: Text('${w.name} (${w.currency})'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) => setDialogState(() => source = value),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<WalletModel>(
                  initialValue: destination,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('Ví đích')),
                  items: _wallets
                      .where((w) => w.id != source?.id)
                      .map(
                        (w) => DropdownMenuItem(
                          value: w,
                          child: Text('${w.name} (${w.currency})'),
                        ),
                      )
                      .toList(),
                  onChanged: (value) =>
                      setDialogState(() => destination = value),
                ),
                TextField(
                  controller: amountController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Số tiền'),
                    suffixText: source?.currency,
                  ),
                ),
                TextField(
                  controller: feeController,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Phí chuyển khoản'),
                    suffixText: source?.currency,
                  ),
                ),
                TextField(
                  controller: noteController,
                  decoration: InputDecoration(labelText: context.tr('Ghi chú')),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(dialogContext),
              child: Text(context.tr('Hủy')),
            ),
            ElevatedButton(
              onPressed: source == null || destination == null
                  ? null
                  : () async {
                      final amount = context.parseAmount(
                        amountController.text,
                        currency: source?.currency,
                      );
                      final fee =
                          context.parseAmount(
                            feeController.text,
                            currency: source?.currency,
                          ) ??
                          0;
                      if (amount == null ||
                          amount <= 0 ||
                          fee < 0 ||
                          source!.id == destination!.id) {
                        return;
                      }
                      try {
                        await TransactionApiService.updateTransfer(
                          token: token,
                          id: transaction.id,
                          sourceWalletId: source!.id,
                          destinationWalletId: destination!.id,
                          amount: amount,
                          transferFee: fee,
                          transactionDate: transaction.transactionDate,
                          note: noteController.text.trim(),
                        );
                        if (!mounted || !dialogContext.mounted) return;
                        Navigator.pop(dialogContext);
                        await _loadInitialData();
                      } catch (error) {
                        if (mounted && dialogContext.mounted) {
                          ScaffoldMessenger.of(dialogContext).showSnackBar(
                            SnackBar(
                              content: Text(errorMessage(dialogContext, error)),
                            ),
                          );
                        }
                      }
                    },
              child: Text(context.tr('Lưu')),
            ),
          ],
        ),
      ),
    );
    amountController.dispose();
    feeController.dispose();
    noteController.dispose();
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
                ? Center(
                    child: Text(
                      context.tr('Không tìm thấy giao dịch nào'),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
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
                                    if (value == 'tags') {
                                      _editTransactionTags(tx);
                                    }
                                    if (value == 'edit' && isTransfer) {
                                      _editTransfer(tx);
                                    }
                                  },
                                  itemBuilder: (_) => [
                                    PopupMenuItem(
                                      value: 'tags',
                                      child: Text(context.tr('Sửa nhãn')),
                                    ),
                                    if (isTransfer)
                                      PopupMenuItem(
                                        value: 'edit',
                                        child: Text(
                                          context.tr('Chỉnh sửa chuyển khoản'),
                                        ),
                                      ),
                                  ],
                                ),
                              ],
                            ),
                            onTap: isTransfer ? () => _editTransfer(tx) : null,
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
