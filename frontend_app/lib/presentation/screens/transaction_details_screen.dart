import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/finance_changes.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/category_model.dart';
import '../../data/models/transaction_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/transaction_api_service.dart';
import '../widgets/tag_picker.dart';
import 'transaction_edit_screen.dart';

class TransactionDetailsScreen extends StatefulWidget {
  final TransactionModel transaction;
  final List<WalletModel> wallets;
  final List<CategoryModel> categories;

  const TransactionDetailsScreen({
    super.key,
    required this.transaction,
    required this.wallets,
    required this.categories,
  });

  @override
  State<TransactionDetailsScreen> createState() =>
      _TransactionDetailsScreenState();
}

class _TransactionDetailsScreenState extends State<TransactionDetailsScreen> {
  late TransactionModel _transaction = widget.transaction;
  bool _loading = false;
  bool _deleting = false;

  Future<void> _refresh() async {
    final token = await StorageService.getToken();
    if (token == null) return;
    setState(() => _loading = true);
    try {
      final transaction = await TransactionApiService.getTransaction(
        token: token,
        id: widget.transaction.id,
      );
      if (mounted) setState(() => _transaction = transaction);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _edit() async {
    final saved = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => TransactionEditScreen(
          transaction: _transaction,
          wallets: widget.wallets,
          categories: widget.categories,
        ),
      ),
    );
    if (saved == true && mounted) {
      FinanceChanges.publish();
      await _refresh();
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text(context.tr('Xác nhận xóa')),
        content: Text(
          context.tr(
            'Xóa giao dịch sẽ cập nhật lại số dư ví. Bạn có muốn tiếp tục?',
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(dialogContext, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(dialogContext, true),
            child: Text(context.tr('Xóa')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleting = true);
    try {
      final loginAgainMessage = context.tr('Vui lòng đăng nhập lại');
      final token = await StorageService.getToken();
      if (token == null) throw Exception(loginAgainMessage);
      await TransactionApiService.deleteTransaction(token, _transaction.id);
      FinanceChanges.publish();
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _deleting = false);
    }
  }

  Widget _row(String label, String value, IconData icon) => ListTile(
    leading: Icon(icon),
    title: Text(label),
    subtitle: Text(value.isEmpty ? '—' : value),
  );

  String _typeLabel(BuildContext context) => switch (_transaction.type) {
    'INCOME' => context.tr('Thu nhập'),
    'TRANSFER' => context.tr('Chuyển tiền nội bộ'),
    _ => context.tr('Chi tiêu'),
  };

  String _amountText(BuildContext context) {
    final sign = _transaction.type == 'EXPENSE'
        ? '-'
        : _transaction.type == 'TRANSFER'
        ? ''
        : '+';
    return '$sign${context.money(_transaction.amount, currency: _transaction.wallet?.currency)}';
  }

  @override
  Widget build(BuildContext context) {
    final date = DateFormat.yMMMMd(context.formatLocale)
        .add_Hm()
        .format(_transaction.transactionDate);
    return Scaffold(
      appBar: AppBar(
        title: Text(context.tr('Chi tiết giao dịch')),
        actions: [
          IconButton(
            tooltip: context.tr('Tải lại'),
            onPressed: _loading ? null : _refresh,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 32),
              children: [
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      children: [
                        Icon(
                          _transaction.type == 'TRANSFER'
                              ? Icons.swap_horiz
                              : _transaction.type == 'INCOME'
                              ? Icons.arrow_downward
                              : Icons.arrow_upward,
                          size: 36,
                        ),
                        const SizedBox(height: 12),
                        Text(
                          _amountText(context),
                          style: Theme.of(context).textTheme.headlineMedium,
                        ),
                        const SizedBox(height: 4),
                        Text(_typeLabel(context)),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                Card(
                  child: Column(
                    children: [
                      _row(context.tr('Ngày giao dịch'), date, Icons.event),
                      _row(
                        context.tr(
                          _transaction.type == 'TRANSFER' ? 'Ví nguồn' : 'Ví',
                        ),
                        '${_transaction.wallet?.name ?? ''} (${_transaction.wallet?.currency ?? ''})',
                        Icons.account_balance_wallet_outlined,
                      ),
                      if (_transaction.type == 'TRANSFER') ...[
                        _row(
                          context.tr('Ví đích'),
                          '${_transaction.toWallet?.name ?? ''} (${_transaction.toWallet?.currency ?? ''})',
                          Icons.savings_outlined,
                        ),
                        _row(
                          context.tr('Phí chuyển khoản'),
                          context.money(
                            _transaction.transferFee,
                            currency: _transaction.wallet?.currency,
                          ),
                          Icons.receipt_long_outlined,
                        ),
                        if (_transaction.destinationAmount != null)
                          _row(
                            context.tr('Số tiền nhận'),
                            context.money(
                              _transaction.destinationAmount!,
                              currency: _transaction.toWallet?.currency,
                            ),
                            Icons.currency_exchange,
                          ),
                      ] else
                        _row(
                          context.tr('Danh mục'),
                          _transaction.category?.name ?? '',
                          Icons.category_outlined,
                        ),
                      _row(
                        context.tr('Ghi chú'),
                        _transaction.note ?? '',
                        Icons.notes,
                      ),
                      if (_transaction.tags.isNotEmpty)
                        ListTile(
                          leading: const Icon(Icons.sell_outlined),
                          title: Text(context.tr('Nhãn')),
                          subtitle: Wrap(
                            spacing: 6,
                            children: _transaction.tags
                                .map(
                                  (tag) => Chip(
                                    label: Text(tag.name),
                                    backgroundColor: tagColor(tag.color)
                                        .withValues(alpha: .16),
                                  ),
                                )
                                .toList(),
                          ),
                        ),
                    ],
                  ),
                ),
                if (_transaction.isLinkedToManagedRecord) ...[
                  const SizedBox(height: 12),
                  Card(
                    color: Theme.of(context).colorScheme.surfaceContainerHigh,
                    child: ListTile(
                      leading: const Icon(Icons.link),
                      title: Text(context.tr('Giao dịch được liên kết')),
                      subtitle: Text(
                        context.tr(
                          'Hãy chỉnh sửa giao dịch từ tính năng chia hóa đơn hoặc giao dịch định kỳ để giữ số liệu đồng bộ.',
                        ),
                      ),
                    ),
                  ),
                ],
                const SizedBox(height: 16),
                if (!_transaction.isLinkedToManagedRecord)
                  FilledButton.icon(
                    onPressed: _edit,
                    icon: const Icon(Icons.edit_outlined),
                    label: Text(context.tr('Chỉnh sửa giao dịch')),
                  ),
                if (!_transaction.isLinkedToManagedRecord)
                  OutlinedButton.icon(
                    onPressed: _deleting ? null : _delete,
                    icon: const Icon(Icons.delete_outline),
                    label: Text(context.tr('Xóa giao dịch')),
                  ),
              ],
            ),
    );
  }
}
