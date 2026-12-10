import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/category_model.dart';
import '../../data/models/transaction_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/transaction_api_service.dart';

class TransactionEditScreen extends StatefulWidget {
  final TransactionModel transaction;
  final List<WalletModel> wallets;
  final List<CategoryModel> categories;

  const TransactionEditScreen({
    super.key,
    required this.transaction,
    required this.wallets,
    required this.categories,
  });

  @override
  State<TransactionEditScreen> createState() => _TransactionEditScreenState();
}

class _TransactionEditScreenState extends State<TransactionEditScreen> {
  final _formKey = GlobalKey<FormState>();
  late final _amount = TextEditingController();
  late final _fee = TextEditingController();
  late final _note = TextEditingController(text: widget.transaction.note ?? '');
  late String _type = widget.transaction.type;
  late String _walletId = widget.transaction.walletId;
  late String? _categoryId = widget.transaction.categoryId;
  late String? _destinationWalletId = widget.transaction.destinationWalletId;
  late DateTime _date = widget.transaction.transactionDate;
  bool _saving = false;

  bool get _isTransfer => _type == 'TRANSFER';
  WalletModel? get _wallet =>
      widget.wallets.where((wallet) => wallet.id == _walletId).firstOrNull;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_amount.text.isEmpty) {
      final locale = context.formatLocale.toString();
      _amount.text = NumberFormat(
        '0.##',
        locale,
      ).format(widget.transaction.amount);
      _fee.text = NumberFormat(
        '0.##',
        locale,
      ).format(widget.transaction.transferFee);
    }
  }

  @override
  void dispose() {
    _amount.dispose();
    _fee.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _selectDate() async {
    final selected = await showDatePicker(
      context: context,
      initialDate: _date,
      firstDate: DateTime(2000),
      lastDate: DateTime(2100),
    );
    if (selected != null && mounted) {
      setState(() {
        _date = DateTime(
          selected.year,
          selected.month,
          selected.day,
          _date.hour,
          _date.minute,
        );
      });
    }
  }

  Future<void> _save() async {
    if (_saving || !_formKey.currentState!.validate()) return;
    final wallet = _wallet;
    final amount = context.parseAmount(
      _amount.text,
      currency: wallet?.currency,
    );
    final feeText = _fee.text.trim();
    final fee = _isTransfer && feeText.isNotEmpty
        ? context.parseAmount(feeText, currency: wallet?.currency)
        : null;
    if (wallet == null ||
        amount == null ||
        (feeText.isNotEmpty && fee == null)) {
      return;
    }
    setState(() => _saving = true);
    try {
      final loginAgainMessage = context.tr('Vui lòng đăng nhập lại');
      final token = await StorageService.getToken();
      if (token == null) throw Exception(loginAgainMessage);
      if (_isTransfer) {
        await TransactionApiService.updateTransfer(
          token: token,
          id: widget.transaction.id,
          sourceWalletId: _walletId,
          destinationWalletId: _destinationWalletId!,
          amount: amount,
          transferFee: fee,
          transactionDate: _date,
          note: _note.text.trim(),
          tagIds: widget.transaction.tags.map((tag) => tag.id).toList(),
        );
      } else {
        final selectedCategoryId =
            widget.categories.any(
              (category) =>
                  category.id == _categoryId &&
                  category.type == _type &&
                  !category.isArchived,
            )
            ? _categoryId
            : null;
        await TransactionApiService.updateTransaction(
          token: token,
          id: widget.transaction.id,
          walletId: _walletId,
          categoryId: selectedCategoryId,
          amount: amount,
          type: _type,
          transactionDate: _date,
          note: _note.text.trim(),
          tagIds: widget.transaction.tags.map((tag) => tag.id).toList(),
        );
      }
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(error.toString())));
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final currency = _wallet?.currency;
    final validCategories = widget.categories
        .where((category) => category.type == _type && !category.isArchived)
        .toList();
    final categoryValue = validCategories.any((item) => item.id == _categoryId)
        ? _categoryId
        : null;
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Chỉnh sửa giao dịch'))),
      body: SafeArea(
        child: Form(
          key: _formKey,
          child: ListView(
            padding: const EdgeInsets.all(20),
            children: [
              if (!_isTransfer)
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  decoration: InputDecoration(labelText: context.tr('Loại')),
                  items: [
                    DropdownMenuItem(
                      value: 'EXPENSE',
                      child: Text(context.tr('Chi tiêu')),
                    ),
                    DropdownMenuItem(
                      value: 'INCOME',
                      child: Text(context.tr('Thu nhập')),
                    ),
                  ],
                  onChanged: (value) {
                    if (value == null) return;
                    setState(() {
                      _type = value;
                      _categoryId = null;
                    });
                  },
                ),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue:
                    widget.wallets.any((wallet) => wallet.id == _walletId)
                    ? _walletId
                    : null,
                isExpanded: true,
                decoration: InputDecoration(
                  labelText: context.tr(_isTransfer ? 'Ví nguồn' : 'Ví'),
                ),
                items: widget.wallets
                    .map(
                      (wallet) => DropdownMenuItem(
                        value: wallet.id,
                        child: Text('${wallet.name} (${wallet.currency})'),
                      ),
                    )
                    .toList(),
                validator: (value) =>
                    value == null ? context.tr('Vui lòng chọn ví') : null,
                onChanged: (value) => setState(() {
                  if (value == null) return;
                  final previousCurrency = _wallet?.currency;
                  _walletId = value;
                  if (_isTransfer &&
                      previousCurrency != null &&
                      previousCurrency != _wallet?.currency) {
                    _fee.clear();
                  }
                  if (_destinationWalletId == value) {
                    _destinationWalletId = widget.wallets
                        .where((item) => item.id != value)
                        .firstOrNull
                        ?.id;
                  }
                }),
              ),
              if (_isTransfer) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  key: ValueKey('destination-$_destinationWalletId-$_walletId'),
                  initialValue:
                      widget.wallets.any(
                        (wallet) =>
                            wallet.id == _destinationWalletId &&
                            wallet.id != _walletId,
                      )
                      ? _destinationWalletId
                      : null,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('Ví đích')),
                  items: widget.wallets
                      .where((wallet) => wallet.id != _walletId)
                      .map(
                        (wallet) => DropdownMenuItem(
                          value: wallet.id,
                          child: Text('${wallet.name} (${wallet.currency})'),
                        ),
                      )
                      .toList(),
                  validator: (value) => value == null || value == _walletId
                      ? context.tr('Chọn ví đích khác ví nguồn')
                      : null,
                  onChanged: (value) =>
                      setState(() => _destinationWalletId = value),
                ),
              ],
              if (!_isTransfer) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  initialValue: categoryValue,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Danh mục'),
                  ),
                  items: [
                    DropdownMenuItem<String?>(
                      value: null,
                      child: Text(context.tr('Không có danh mục')),
                    ),
                    ...validCategories.map(
                      (category) => DropdownMenuItem<String?>(
                        value: category.id,
                        child: Text(category.name),
                      ),
                    ),
                  ],
                  onChanged: (value) => setState(() => _categoryId = value),
                ),
              ],
              const SizedBox(height: 12),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('Số tiền'),
                  suffixText: currency,
                ),
                validator: (value) {
                  final parsed = context.parseAmount(
                    value ?? '',
                    currency: currency,
                  );
                  return parsed == null || parsed <= 0
                      ? context.tr('Số tiền không hợp lệ')
                      : null;
                },
              ),
              if (_isTransfer) ...[
                const SizedBox(height: 12),
                TextFormField(
                  controller: _fee,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Phí chuyển khoản'),
                    suffixText: currency,
                    helperText: context.tr(
                      'Để trống để giữ phí cũ và quy đổi theo ví nguồn mới.',
                    ),
                  ),
                  validator: (value) {
                    if ((value ?? '').trim().isEmpty) return null;
                    final parsed = context.parseAmount(
                      value!,
                      currency: currency,
                    );
                    return parsed == null || parsed < 0
                        ? context.tr('Số tiền không hợp lệ')
                        : null;
                  },
                ),
              ],
              const SizedBox(height: 12),
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Ngày giao dịch')),
                subtitle: Text(
                  DateFormat.yMMMd(context.formatLocale).format(_date),
                ),
                trailing: const Icon(Icons.calendar_month),
                onTap: _selectDate,
              ),
              TextFormField(
                controller: _note,
                maxLines: 3,
                decoration: InputDecoration(labelText: context.tr('Ghi chú')),
              ),
              const SizedBox(height: 24),
              FilledButton.icon(
                onPressed: _saving ? null : _save,
                icon: _saving
                    ? const SizedBox.square(
                        dimension: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : const Icon(Icons.save_outlined),
                label: Text(context.tr('Lưu thay đổi')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
