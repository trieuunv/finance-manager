import '../../core/services/app_preferences.dart';
import '../widgets/adaptive_tile.dart';
import '../widgets/adaptive_row.dart';
import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/finance_changes.dart';
import '../widgets/load_error.dart';
import '../../core/services/amount_privacy.dart';

import 'package:flutter/material.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/wallet_api_service.dart';
import '../widgets/wallet_transfer_modal.dart';

class WalletsTab extends StatefulWidget {
  const WalletsTab({super.key});

  @override
  State<WalletsTab> createState() => _WalletsTabState();
}

class _WalletsTabState extends State<WalletsTab>
    with FinanceRefresh<WalletsTab> {
  Object? _loadError;
  int _loadGeneration = 0;
  @override
  Future<void> refreshFinance() => _loadWallets();
  bool _isLoading = true;
  List<WalletModel> _wallets = [];
  double? _netWorth = 0.0;
  String _baseCurrency = 'VND';
  List<String> _missingRates = const [];

  @override
  void initState() {
    super.initState();
    _loadWallets();
  }

  Future<void> _loadWallets() async {
    final generation = ++_loadGeneration;
    setState(() {
      _isLoading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw AppFailure(FailureKind.authentication);
      final res = await WalletApiService.getWallets(token);
      if (!mounted || generation != _loadGeneration) return;
      setState(() {
        _wallets = res.wallets;
        _netWorth = res.netWorth;
        _baseCurrency = res.baseCurrency;
        _missingRates = res.missingRates;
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

  void _openAddWalletDialog() {
    final nameCtrl = TextEditingController();
    final balanceCtrl = TextEditingController();
    String selectedType = 'CASH';
    String currency = AppPreferences.shared.baseCurrency;
    bool isExcluded = false;

    showDialog(
      context: context,
      builder: (ctx) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
          title: Text(
            context.tr('Thêm Ví Mới'),
            style: TextStyle(color: Theme.of(context).colorScheme.onSurface),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: nameCtrl,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('Tên ví (Ví dụ: Momo, Vietcombank...)'),
                  labelStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: selectedType,
                dropdownColor: Theme.of(context).colorScheme.surface,
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('Loại ví'),
                  labelStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'CASH',
                    child: Text(context.tr('Tiền mặt')),
                  ),
                  DropdownMenuItem(
                    value: 'BANK',
                    child: Text(context.tr('Tài khoản Ngân hàng')),
                  ),
                  DropdownMenuItem(
                    value: 'E_WALLET',
                    child: Text(context.tr('Ví điện tử')),
                  ),
                ],
                onChanged: (val) {
                  if (val != null) setDialogState(() => selectedType = val);
                },
              ),
              SizedBox(height: 12),
              TextField(
                controller: balanceCtrl,
                obscureText: AmountPrivacy.hidden.value,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('Số dư ban đầu'),
                  suffixText: currency,
                  helperText: context.amountHintForCurrency(currency),
                  labelStyle: TextStyle(
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
              ),
              SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: currency,
                items: ['VND', 'USD', 'EUR', 'JPY', 'GBP', 'SGD', 'AUD', 'CAD']
                    .map(
                      (value) =>
                          DropdownMenuItem(value: value, child: Text(value)),
                    )
                    .toList(),
                onChanged: (value) => setDialogState(() => currency = value!),
              ),
              SwitchListTile(
                title: Text(
                  context.tr('Ẩn khỏi Tổng tài sản'),
                  style: TextStyle(
                    color: Theme.of(context).colorScheme.onSurface,
                    fontSize: 13,
                  ),
                ),
                value: isExcluded,
                activeThumbColor: Theme.of(context).colorScheme.primary,
                onChanged: (val) => setDialogState(() => isExcluded = val),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx),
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
                final name = nameCtrl.text.trim();
                final balance = balanceCtrl.text.trim().isEmpty
                    ? 0.0
                    : context.parseAmount(balanceCtrl.text, currency: currency);
                if (name.isEmpty || balance == null) return;

                final token = await StorageService.getToken();
                if (token == null) return;

                try {
                  await WalletApiService.createWallet(
                    token: token,
                    name: name,
                    type: selectedType,
                    balance: balance,
                    currency: currency,
                    isExcludedFromTotal: isExcluded,
                  );
                  if (!mounted || !context.mounted) return;
                  Navigator.pop(ctx);
                  _loadWallets();
                  ScaffoldMessenger.of(context).showSnackBar(
                    SnackBar(
                      content: Text(context.tr('Tạo ví mới thành công')),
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
                context.tr('Tạo Ví'),
                style: TextStyle(
                  color: Theme.of(context).colorScheme.onSurface,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }

  void _openTransferModal() {
    showDialog(
      context: context,
      builder: (_) => WalletTransferModal(
        wallets: _wallets,
        onTransferSuccess: _loadWallets,
      ),
    );
  }

  IconData _getWalletIcon(String type) {
    switch (type) {
      case 'BANK':
        return Icons.account_balance;
      case 'E_WALLET':
        return Icons.account_balance_wallet;
      default:
        return Icons.payments;
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    if (_loadError != null) {
      return LoadError(error: _loadError!, onRetry: _loadWallets);
    }

    return RefreshIndicator(
      onRefresh: _loadWallets,
      color: Theme.of(context).colorScheme.primary,
      backgroundColor: Theme.of(context).colorScheme.surfaceContainer,
      child: _isLoading
          ? Center(
              child: CircularProgressIndicator(
                color: Theme.of(context).colorScheme.primary,
              ),
            )
          : SingleChildScrollView(
              physics: AlwaysScrollableScrollPhysics(),
              padding: EdgeInsets.all(16.0),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  // Total Net Worth Summary Header Card
                  Card(
                    color: Theme.of(context).colorScheme.surfaceContainer,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(20),
                      side: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant,
                      ),
                    ),
                    child: Padding(
                      padding: EdgeInsets.all(20.0),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            context.tr('TỔNG SỐ DƯ TÍNH THUẾ & RÒNG'),
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          SizedBox(height: 6),
                          Text(
                            _netWorth == null
                                ? '— $_baseCurrency'
                                : context.money(
                                    _netWorth!,
                                    currency: _baseCurrency,
                                  ),
                            style: TextStyle(
                              fontSize: 26,
                              fontWeight: FontWeight.bold,
                              color: Theme.of(context).colorScheme.onSurface,
                            ),
                          ),
                          if (_missingRates.isNotEmpty)
                            Text(
                              context.tr('Thiếu tỷ giá cho: {0}', [
                                _missingRates.join(', '),
                              ]),
                              style: TextStyle(
                                color: Theme.of(context).colorScheme.error,
                              ),
                            ),
                          SizedBox(height: 16),
                          AdaptiveRow(
                            children: [
                              Expanded(
                                child: ElevatedButton.icon(
                                  style: ElevatedButton.styleFrom(
                                    backgroundColor: Theme.of(context)
                                        .colorScheme
                                        .primaryContainer,
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: _openAddWalletDialog,
                                  icon: Icon(
                                    Icons.add,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurface,
                                  ),
                                  label: Text(
                                    context.tr('Thêm Ví Mới'),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurface,
                                    ),
                                  ),
                                ),
                              ),
                              SizedBox(width: 12),
                              Expanded(
                                child: OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    side: BorderSide(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                    shape: RoundedRectangleBorder(
                                      borderRadius: BorderRadius.circular(12),
                                    ),
                                  ),
                                  onPressed: _wallets.length >= 2
                                      ? _openTransferModal
                                      : null,
                                  icon: Icon(
                                    Icons.swap_horiz,
                                    color: Theme.of(context)
                                        .colorScheme
                                        .primary,
                                  ),
                                  label: Text(
                                    context.tr('Chuyển Khoản'),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .primary,
                                    ),
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  SizedBox(height: 24),

                  Text(
                    context.tr('Danh Sách Ví & Tài Khoản'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.onSurface,
                      fontWeight: FontWeight.bold,
                      fontSize: 16,
                    ),
                  ),
                  SizedBox(height: 12),

                  if (_wallets.isEmpty)
                    Padding(
                      padding: EdgeInsets.all(24),
                      child: Text(
                        context.tr('Chưa có ví. Tạo ví đầu tiên để bắt đầu.'),
                      ),
                    ),
                  ListView.separated(
                    shrinkWrap: true,
                    physics: NeverScrollableScrollPhysics(),
                    itemCount: _wallets.length,
                    separatorBuilder: (_, _) => SizedBox(height: 10),
                    itemBuilder: (context, index) {
                      final wallet = _wallets[index];
                      return Card(
                        color: Theme.of(context).colorScheme.surfaceContainer,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(16),
                          side: BorderSide(
                            color: wallet.isExcludedFromTotal
                                ? Theme.of(context)
                                      .colorScheme
                                      .surfaceContainerHighest
                                : Theme.of(context).colorScheme.outlineVariant,
                          ),
                        ),
                        child: AdaptiveTile(
                          leading: CircleAvatar(
                            backgroundColor: Theme.of(context)
                                .colorScheme
                                .primaryContainer
                                .withValues(alpha: 0.2),
                            child: Icon(
                              _getWalletIcon(wallet.type),
                              color: Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          title: AdaptiveRow(
                            children: [
                              Text(
                                wallet.name,
                                style: TextStyle(
                                  color: Theme.of(context)
                                      .colorScheme
                                      .onSurface,
                                  fontWeight: FontWeight.bold,
                                ),
                              ),
                              if (wallet.isExcludedFromTotal) ...[
                                SizedBox(width: 6),
                                Container(
                                  padding: EdgeInsets.symmetric(
                                    horizontal: 6,
                                    vertical: 2,
                                  ),
                                  decoration: BoxDecoration(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .surfaceContainerHighest,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                  child: Text(
                                    context.tr('Ẩn khỏi tổng'),
                                    style: TextStyle(
                                      color: Theme.of(context)
                                          .colorScheme
                                          .onSurfaceVariant,
                                      fontSize: 10,
                                    ),
                                  ),
                                ),
                              ],
                            ],
                          ),
                          subtitle: Text(
                            context.tr('Loại: {0}', [wallet.type]),
                            style: TextStyle(
                              color: Theme.of(context)
                                  .colorScheme
                                  .onSurfaceVariant,
                              fontSize: 12,
                            ),
                          ),
                          trailing: Text(
                            context.money(
                              wallet.balance,
                              currency: wallet.currency,
                            ),
                            style: TextStyle(
                              color: Theme.of(context).colorScheme.onSurface,
                              fontWeight: FontWeight.bold,
                              fontSize: 16,
                            ),
                          ),
                        ),
                      );
                    },
                  ),
                ],
              ),
            ),
    );
  }
}
