import 'dart:async';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/notifications/notification_coordinator.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/wallet_model.dart';
import '../../data/models/tag_model.dart';
import '../../data/services/wallet_api_service.dart';
import '../../data/services/tag_api_service.dart';
import 'tag_picker.dart';

class WalletTransferModal extends StatefulWidget {
  final List<WalletModel> wallets;
  final VoidCallback onTransferSuccess;

  const WalletTransferModal({
    super.key,
    required this.wallets,
    required this.onTransferSuccess,
  });

  @override
  State<WalletTransferModal> createState() => _WalletTransferModalState();
}

class _WalletTransferModalState extends State<WalletTransferModal> {
  WalletModel? _fromWallet;
  WalletModel? _toWallet;
  final TextEditingController _amountController = TextEditingController();
  final TextEditingController _noteController = TextEditingController();
  final TextEditingController _feeController = TextEditingController(text: '0');
  bool _isLoading = false;
  bool _quoteLoading = false;
  TransferQuote? _quote;
  String? _quoteError;
  List<TagModel> _tags = [];
  Set<String> _selectedTagIds = {};
  Timer? _quoteTimer;
  String _requestId = notificationUuid();
  late final DateTime _transferDate = DateTime.now();

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
    _feeController.dispose();
    _quoteTimer?.cancel();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    if (widget.wallets.length >= 2) {
      _fromWallet = widget.wallets[0];
      _toWallet = widget.wallets[1];
    } else if (widget.wallets.isNotEmpty) {
      _fromWallet = widget.wallets[0];
    }
    _amountController.addListener(_scheduleQuote);
    _loadTags();
  }

  Future<void> _loadTags() async {
    try {
      final token = await StorageService.getToken();
      if (token == null) return;
      final tags = await TagApiService.getTags(token);
      if (mounted) setState(() => _tags = tags);
    } catch (_) {
      // Transfers remain available if the optional tag list cannot be loaded.
    }
  }

  void _scheduleQuote() {
    _requestId = notificationUuid();
    _quoteTimer?.cancel();
    final from = _fromWallet;
    final to = _toWallet;
    final amount = context.parseAmount(
      _amountController.text,
      currency: from?.currency,
    );
    if (from == null || to == null || amount == null || amount <= 0) {
      setState(() {
        _quote = null;
        _quoteError = null;
        _quoteLoading = false;
      });
      return;
    }
    setState(() {
      _quote = null;
      _quoteError = null;
      _quoteLoading = true;
    });
    _quoteTimer = Timer(const Duration(milliseconds: 350), _loadQuote);
  }

  Future<void> _loadQuote() async {
    final from = _fromWallet;
    final to = _toWallet;
    final amount = context.parseAmount(
      _amountController.text,
      currency: from?.currency,
    );
    if (from == null || to == null || amount == null) return;
    try {
      final token = await StorageService.getToken();
      if (token == null) throw const AppFailure(FailureKind.authentication);
      final quote = await WalletApiService.quoteTransfer(
        token: token,
        amount: amount,
        fromCurrency: from.currency,
        toCurrency: to.currency,
        date: _transferDate,
      );
      if (mounted) {
        setState(() {
          _quote = quote;
          _quoteLoading = false;
          _quoteError = null;
        });
      }
    } catch (error) {
      if (mounted) {
        setState(() {
          _quote = null;
          _quoteLoading = false;
          _quoteError = errorMessage(context, error);
        });
      }
    }
  }

  Future<void> _handleTransfer() async {
    final amount = context.parseAmount(
      _amountController.text,
      currency: _fromWallet?.currency,
    );
    final fee =
        context.parseAmount(
          _feeController.text,
          currency: _fromWallet?.currency,
        ) ??
        0;

    if (_fromWallet == null || _toWallet == null) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Vui lòng chọn ví nguồn và ví đích')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (_fromWallet!.id == _toWallet!.id) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Ví nguồn và ví đích phải khác nhau')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (amount == null || amount <= 0) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Vui lòng nhập số tiền hợp lệ (> 0)')),
          backgroundColor: Colors.orange,
        ),
      );
      return;
    }

    if (_fromWallet!.balance < amount + fee) {
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Số dư trong ví nguồn không đủ')),
          backgroundColor: Colors.red,
        ),
      );
      return;
    }

    setState(() => _isLoading = true);
    try {
      final token = await StorageService.getToken();
      if (token == null) throw const AppFailure(FailureKind.authentication);
      await WalletApiService.transfer(
        token: token,
        fromWalletId: _fromWallet!.id,
        toWalletId: _toWallet!.id,
        amount: amount,
        transferFee: fee,
        requestId: _requestId,
        transferDate: _transferDate,
        note: _noteController.text.trim(),
        tagIds: _selectedTagIds.toList(),
      );

      if (!mounted) return;
      Navigator.pop(context);
      widget.onTransferSuccess();
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(context.tr('Chuyển tiền giữa các ví thành công!')),
          backgroundColor: Colors.green,
        ),
      );
    } catch (e) {
      if (mounted) {
        setState(() => _isLoading = false);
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
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    return AlertDialog(
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      title: Wrap(
        children: [
          Icon(Icons.swap_horiz, color: Theme.of(context).colorScheme.primary),
          SizedBox(width: 8),
          Text(
            context.tr('Chuyển Tiền Nội Bộ'),
            style: TextStyle(
              color: Theme.of(context).colorScheme.onSurface,
              fontSize: 18,
            ),
          ),
        ],
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // From Wallet Dropdown
            Text(
              context.tr('Ví Nguồn (Trừ tiền)'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            SizedBox(height: 4),
            DropdownButtonFormField<WalletModel>(
              isExpanded: true,
              initialValue: _fromWallet,
              dropdownColor: Theme.of(context).colorScheme.surface,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              items: widget.wallets
                  .map(
                    (w) => DropdownMenuItem(
                      value: w,
                      child: Text(
                        '${w.name} (${AmountPrivacy.format(NumberFormat('#,##0.##', context.formatLocale), w.balance)} ${w.currency})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                setState(() => _fromWallet = val);
                _scheduleQuote();
              },
            ),
            SizedBox(height: 12),

            // To Wallet Dropdown
            Text(
              context.tr('Ví Đích (Cộng tiền)'),
              style: TextStyle(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
                fontSize: 13,
              ),
            ),
            SizedBox(height: 4),
            DropdownButtonFormField<WalletModel>(
              isExpanded: true,
              initialValue: _toWallet,
              dropdownColor: Theme.of(context).colorScheme.surface,
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
              items: widget.wallets
                  .map(
                    (w) => DropdownMenuItem(
                      value: w,
                      child: Text(
                        '${w.name} (${AmountPrivacy.format(NumberFormat('#,##0.##', context.formatLocale), w.balance)} ${w.currency})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) {
                setState(() => _toWallet = val);
                _scheduleQuote();
              },
            ),
            SizedBox(height: 12),

            // Amount
            TextField(
              controller: _amountController,
              obscureText: AmountPrivacy.hidden.value,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                labelText: context.tr('Số tiền'),
                suffixText: _fromWallet?.currency,
                helperText: context.amountHintForCurrency(
                  _fromWallet?.currency,
                ),
                labelStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            SizedBox(height: 12),

            TextField(
              controller: _feeController,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              onChanged: (_) => _requestId = notificationUuid(),
              decoration: InputDecoration(
                labelText: context.tr('Phí chuyển khoản'),
                suffixText: _fromWallet?.currency,
                helperText: context.amountHintForCurrency(
                  _fromWallet?.currency,
                ),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 12),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: Theme.of(context).colorScheme.surface,
                borderRadius: BorderRadius.circular(12),
              ),
              child: _quoteLoading
                  ? const LinearProgressIndicator()
                  : _quoteError != null
                  ? Text(
                      _quoteError!,
                      style: const TextStyle(color: Colors.redAccent),
                    )
                  : _quote == null
                  ? Text(context.tr('Nhập số tiền để xem tỷ giá chuyển đổi'))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          context.tr('Tỷ giá: 1 {0} = {1} {2}', [
                            _fromWallet!.currency,
                            NumberFormat(
                              '#,##0.########',
                              context.formatLocale,
                            ).format(_quote!.rate),
                            _toWallet!.currency,
                          ]),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          context.tr('Ngày áp dụng tỷ giá: {0}', [
                            context.date(_quote!.effectiveDate),
                          ]),
                        ),
                        Text(
                          context.tr('Ví đích nhận: {0}', [
                            context.money(
                              _quote!.result,
                              currency: _toWallet!.currency,
                            ),
                          ]),
                        ),
                        Text(
                          context.tr('Tổng trừ ví nguồn: {0}', [
                            context.money(
                              (context.parseAmount(
                                        _amountController.text,
                                        currency: _fromWallet!.currency,
                                      ) ??
                                      0) +
                                  (context.parseAmount(
                                        _feeController.text,
                                        currency: _fromWallet!.currency,
                                      ) ??
                                      0),
                              currency: _fromWallet!.currency,
                            ),
                          ]),
                        ),
                      ],
                    ),
            ),
            SizedBox(height: 12),

            // Note
            TextField(
              controller: _noteController,
              onChanged: (_) => _requestId = notificationUuid(),
              style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
              decoration: InputDecoration(
                labelText: context.tr('Ghi chú (Không bắt buộc)'),
                labelStyle: TextStyle(
                  color: Theme.of(context).colorScheme.onSurfaceVariant,
                ),
                filled: true,
                fillColor: Theme.of(context).colorScheme.surface,
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                  borderSide: BorderSide.none,
                ),
              ),
            ),
            const SizedBox(height: 10),
            Text(
              context.tr('Nhãn'),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
            TagPicker(
              tags: _tags,
              selectedIds: _selectedTagIds,
              onChanged: (ids) => setState(() {
                _selectedTagIds = ids;
                _requestId = notificationUuid();
              }),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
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
            shape: RoundedRectangleBorder(
              borderRadius: BorderRadius.circular(12),
            ),
          ),
          onPressed: _isLoading ? null : _handleTransfer,
          child: _isLoading
              ? SizedBox(
                  width: 20,
                  height: 20,
                  child: CircularProgressIndicator(
                    color: Theme.of(context).colorScheme.onSurface,
                    strokeWidth: 2,
                  ),
                )
              : Text(
                  context.tr('Chuyển tiền'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontWeight: FontWeight.bold,
                  ),
                ),
        ),
      ],
    );
  }
}
