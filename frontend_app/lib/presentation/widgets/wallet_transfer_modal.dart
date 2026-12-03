import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/wallet_api_service.dart';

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
  bool _isLoading = false;

  @override
  void dispose() {
    _amountController.dispose();
    _noteController.dispose();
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
  }

  Future<void> _handleTransfer() async {
    final amount = context.parseAmount(_amountController.text);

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

    if (_fromWallet!.balance < amount) {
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
        note: _noteController.text.trim(),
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
                        '${w.name} (${AmountPrivacy.format(NumberFormat('#,##0.##', context.formatLocale), w.balance)})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) => setState(() => _fromWallet = val),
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
                        '${w.name} (${AmountPrivacy.format(NumberFormat('#,##0.##', context.formatLocale), w.balance)})',
                      ),
                    ),
                  )
                  .toList(),
              onChanged: (val) => setState(() => _toWallet = val),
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
                helperText: context.amountHint,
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

            // Note
            TextField(
              controller: _noteController,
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
