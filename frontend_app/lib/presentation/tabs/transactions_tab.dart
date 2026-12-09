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
    final matchingSources = _wallets.where((w) => w.id == transaction.walletId);
    final matchingDestinations = _wallets.where(
      (w) => w.id == transaction.destinationWalletId,
    );
    WalletModel source = matchingSources.isEmpty
        ? _wallets.first
        : matchingSources.first;
    WalletModel destination = matchingDestinations.isEmpty
        ? _wallets.firstWhere((w) => w.id != source.id)
        : matchingDestinations.first;
    if (destination.id == source.id) {
      destination = _wallets.firstWhere((w) => w.id != source.id);
    }
    final token = await StorageService.getToken();
    if (token == null || !mounted) return;

    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EditTransferDialog(
        token: token,
        transaction: transaction,
        wallets: _wallets,
        initialSource: source,
        initialDestination: destination,
      ),
    );
    if (saved == true && mounted) {
      await _loadInitialData();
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
                              color: Theme.of(
                                context,
                              ).colorScheme.onSurfaceVariant,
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

class _EditTransferDialog extends StatefulWidget {
  final String token;
  final TransactionModel transaction;
  final List<WalletModel> wallets;
  final WalletModel initialSource;
  final WalletModel initialDestination;

  const _EditTransferDialog({
    required this.token,
    required this.transaction,
    required this.wallets,
    required this.initialSource,
    required this.initialDestination,
  });

  @override
  State<_EditTransferDialog> createState() => _EditTransferDialogState();
}

class _EditTransferDialogState extends State<_EditTransferDialog> {
  final _formKey = GlobalKey<FormState>();
  final _amountController = TextEditingController();
  final _feeController = TextEditingController();
  late final _noteController = TextEditingController(
    text: widget.transaction.note ?? '',
  );
  late WalletModel _source = widget.initialSource;
  late WalletModel _destination = widget.initialDestination;
  bool _initialized = false;

  String _formatEditable(double value, String currency) {
    final digits = context.currencyFractionDigits(currency);
    final pattern = digits == 0 ? '0' : '0.##';
    return NumberFormat(pattern, context.formatLocale).format(value);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    _amountController.text = _formatEditable(
      widget.transaction.amount,
      _source.currency,
    );
    _feeController.text = _formatEditable(
      widget.transaction.transferFee,
      _source.currency,
    );
  }

  @override
  void dispose() {
    _amountController.dispose();
    _feeController.dispose();
    _noteController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(context.tr('Sửa giao dịch chuyển tiền')),
      content: SingleChildScrollView(
        child: Form(
          key: _formKey,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              DropdownButtonFormField<WalletModel>(
                initialValue: _source,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.tr('Ví nguồn')),
                items: widget.wallets
                    .map(
                      (w) => DropdownMenuItem(
                        value: w,
                        child: Text('${w.name} (${w.currency})'),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value == null) return;
                  setState(() {
                    _source = value;
                    if (_destination.id == value.id) {
                      _destination = widget.wallets.firstWhere(
                        (w) => w.id != value.id,
                      );
                    }
                  });
                },
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<WalletModel>(
                key: ValueKey(_destination.id),
                initialValue: _destination,
                isExpanded: true,
                decoration: InputDecoration(labelText: context.tr('Ví đích')),
                items: widget.wallets
                    .where((w) => w.id != _source.id)
                    .map(
                      (w) => DropdownMenuItem(
                        value: w,
                        child: Text('${w.name} (${w.currency})'),
                      ),
                    )
                    .toList(),
                onChanged: (value) {
                  if (value != null) setState(() => _destination = value);
                },
              ),
              TextFormField(
                controller: _amountController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) {
                  final parsed = context.parseAmount(
                    value ?? '',
                    currency: _source.currency,
                  );
                  if (parsed == null || parsed <= 0) {
                    return context.tr('Số tiền không hợp lệ');
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: context.tr('Số tiền'),
                  suffixText: _source.currency,
                ),
              ),
              TextFormField(
                controller: _feeController,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                validator: (value) {
                  final text = (value ?? '').trim();
                  if (text.isEmpty) return null;
                  final parsed = context.parseAmount(
                    text,
                    currency: _source.currency,
                  );
                  if (parsed == null || parsed < 0) {
                    return context.tr('Số tiền không hợp lệ');
                  }
                  return null;
                },
                decoration: InputDecoration(
                  labelText: context.tr('Phí chuyển khoản'),
                  suffixText: _source.currency,
                ),
              ),
              TextField(
                controller: _noteController,
                decoration: InputDecoration(labelText: context.tr('Ghi chú')),
              ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: Text(context.tr('Hủy')),
        ),
        ElevatedButton(
          onPressed: () async {
            if (!_formKey.currentState!.validate()) return;
            final amount = context.parseAmount(
              _amountController.text,
              currency: _source.currency,
            );
            final feeText = _feeController.text.trim();
            final fee = feeText.isEmpty
                ? 0.0
                : context.parseAmount(feeText, currency: _source.currency);
            if (amount == null ||
                amount <= 0 ||
                fee == null ||
                fee < 0 ||
                _source.id == _destination.id) {
              return;
            }
            try {
              await TransactionApiService.updateTransfer(
                token: widget.token,
                id: widget.transaction.id,
                sourceWalletId: _source.id,
                destinationWalletId: _destination.id,
                amount: amount,
                transferFee: fee,
                transactionDate: widget.transaction.transactionDate,
                note: _noteController.text.trim(),
              );
              if (!context.mounted) return;
              Navigator.pop(context, true);
            } catch (error) {
              if (context.mounted) {
                ScaffoldMessenger.of(context).showSnackBar(
                  SnackBar(content: Text(errorMessage(context, error))),
                );
              }
            }
          },
          child: Text(context.tr('Lưu')),
        ),
      ],
    );
  }
}
