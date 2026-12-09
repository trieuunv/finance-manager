import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/finance_changes.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/split_bill_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/split_bill_api_service.dart';
import '../../data/services/wallet_api_service.dart';

class SplitBillsScreen extends StatefulWidget {
  const SplitBillsScreen({super.key});

  @override
  State<SplitBillsScreen> createState() => _SplitBillsScreenState();
}

class _SplitBillsScreenState extends State<SplitBillsScreen> {
  List<SplitBillModel> _bills = [];
  List<WalletModel> _wallets = [];
  bool _loading = true;
  String? _error;

  Future<String> _token() async =>
      await StorageService.getToken() ??
      (throw StateError('Please sign in again'));

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final token = await _token();
      final results = await Future.wait([
        SplitBillApiService.getBills(token),
        WalletApiService.getWallets(token),
      ]);
      if (!mounted) return;
      setState(() {
        _bills = results[0] as List<SplitBillModel>;
        _wallets = (results[1] as WalletFetchResult).wallets;
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _error = error.toString();
          _loading = false;
        });
      }
    }
  }

  Future<void> _createBill() async {
    final result = await showDialog<_NewBill>(
      context: context,
      builder: (_) => _NewBillDialog(wallets: _wallets),
    );
    if (result == null) return;
    try {
      await SplitBillApiService.create(
        token: await _token(),
        title: result.title,
        totalAmount: result.amount,
        participants: result.participants,
        includeMe: result.includeMe,
        walletId: result.walletId,
      );
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      _message(error.toString());
    }
  }

  Future<void> _settle(SplitBillModel bill, SplitShareModel share) async {
    if (_wallets.isEmpty) {
      _message(context.tr('Create a wallet before recording a payment'));
      return;
    }
    final result = await showDialog<_Payment>(
      context: context,
      builder: (_) => _PaymentDialog(share: share, wallets: _wallets),
    );
    if (result == null) return;
    try {
      await SplitBillApiService.settle(
        token: await _token(),
        billId: bill.id,
        shareId: share.id,
        walletId: result.walletId,
        amount: result.amount,
      );
      FinanceChanges.publish();
      await _load();
    } catch (error) {
      _message(error.toString());
    }
  }

  void _message(String text) {
    if (mounted) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('Split bills'))),
    floatingActionButton: FloatingActionButton.extended(
      onPressed: _createBill,
      icon: const Icon(Icons.add),
      label: Text(context.tr('New bill')),
    ),
    body: _loading
        ? const Center(child: CircularProgressIndicator())
        : _error != null
        ? Center(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(_error!),
                TextButton(onPressed: _load, child: Text(context.tr('Retry'))),
              ],
            ),
          )
        : RefreshIndicator(
            onRefresh: _load,
            child: _bills.isEmpty
                ? ListView(
                    children: [
                      const SizedBox(height: 180),
                      Center(child: Text(context.tr('No split bills yet'))),
                    ],
                  )
                : ListView.builder(
                    padding: const EdgeInsets.fromLTRB(12, 8, 12, 96),
                    itemCount: _bills.length,
                    itemBuilder: (context, index) {
                      final bill = _bills[index];
                      final currency =
                          _wallets
                              .firstWhereOrNull((w) => w.id == bill.walletId)
                              ?.currency ??
                          'VND';
                      return Card(
                        child: ExpansionTile(
                          title: Text(bill.title),
                          subtitle: Text(
                            '${context.money(bill.totalAmount, currency: currency)} · ${bill.billDate.toLocal().toString().split(' ').first}',
                          ),
                          trailing: Text(
                            context.money(bill.outstanding, currency: currency),
                            style: TextStyle(
                              color: bill.outstanding > 0
                                  ? Theme.of(context).colorScheme.error
                                  : Theme.of(context).colorScheme.primary,
                            ),
                          ),
                          children: [
                            ListTile(
                              title: Text(context.tr('My share')),
                              trailing: Text(
                                context.money(bill.myShare, currency: currency),
                              ),
                            ),
                            ...bill.shares.map(
                              (share) => ListTile(
                                title: Text(share.participantName),
                                subtitle: Text(
                                  context.tr('Paid {0} of {1}', [
                                    context.money(
                                      share.paidAmount,
                                      currency: currency,
                                    ),
                                    context.money(
                                      share.amount,
                                      currency: currency,
                                    ),
                                  ]),
                                ),
                                trailing: share.outstanding > 0
                                    ? TextButton(
                                        onPressed: () => _settle(bill, share),
                                        child: Text(
                                          context.tr('Record payment'),
                                        ),
                                      )
                                    : const Icon(
                                        Icons.check_circle,
                                        color: Colors.green,
                                      ),
                              ),
                            ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
  );
}

extension _FirstWhereOrNull<E> on Iterable<E> {
  E? firstWhereOrNull(bool Function(E) test) {
    for (final value in this) {
      if (test(value)) return value;
    }
    return null;
  }
}

class _NewBill {
  final String title;
  final double amount;
  final List<Map<String, dynamic>> participants;
  final bool includeMe;
  final String? walletId;
  const _NewBill(
    this.title,
    this.amount,
    this.participants,
    this.includeMe,
    this.walletId,
  );
}

class _NewBillDialog extends StatefulWidget {
  final List<WalletModel> wallets;
  const _NewBillDialog({required this.wallets});
  @override
  State<_NewBillDialog> createState() => _NewBillDialogState();
}

class _NewBillDialogState extends State<_NewBillDialog> {
  final _form = GlobalKey<FormState>();
  final _title = TextEditingController();
  final _amount = TextEditingController();
  final _names = [TextEditingController()];
  final _shares = [TextEditingController()];
  String? _walletId;
  bool _includeMe = true;
  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    for (final c in [..._names, ..._shares]) {
      c.dispose();
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('New split bill')),
    content: SizedBox(
      width: 440,
      child: Form(
        key: _form,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextFormField(
                controller: _title,
                decoration: InputDecoration(labelText: context.tr('Title')),
                validator: _required,
              ),
              TextFormField(
                controller: _amount,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: InputDecoration(
                  labelText: context.tr('Total amount'),
                ),
                validator: _positive,
              ),
              DropdownButtonFormField<String?>(
                initialValue: _walletId,
                decoration: InputDecoration(
                  labelText: context.tr('Paid from (optional)'),
                ),
                items: [
                  DropdownMenuItem<String?>(
                    value: null,
                    child: Text(context.tr('Do not record wallet expense')),
                  ),
                  ...widget.wallets.map(
                    (w) => DropdownMenuItem<String?>(
                      value: w.id,
                      child: Text('${w.name} (${w.currency})'),
                    ),
                  ),
                ],
                onChanged: (v) => setState(() => _walletId = v),
              ),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(context.tr('Include my share')),
                value: _includeMe,
                onChanged: (v) => setState(() => _includeMe = v),
              ),
              for (var i = 0; i < _names.length; i++)
                Row(
                  children: [
                    Expanded(
                      flex: 3,
                      child: TextFormField(
                        controller: _names[i],
                        decoration: InputDecoration(
                          labelText: context.tr('Participant'),
                        ),
                        validator: _required,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 2,
                      child: TextFormField(
                        controller: _shares[i],
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        decoration: InputDecoration(
                          labelText: context.tr('Fixed share (optional)'),
                        ),
                        validator: (v) => v != null && v.trim().isNotEmpty
                            ? _positive(v)
                            : null,
                      ),
                    ),
                    IconButton(
                      onPressed: _names.length > 1
                          ? () => setState(() {
                              _names.removeAt(i).dispose();
                              _shares.removeAt(i).dispose();
                            })
                          : null,
                      icon: const Icon(Icons.remove_circle_outline),
                    ),
                  ],
                ),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: () => setState(() {
                    _names.add(TextEditingController());
                    _shares.add(TextEditingController());
                  }),
                  icon: const Icon(Icons.add),
                  label: Text(context.tr('Add participant')),
                ),
              ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Cancel')),
      ),
      FilledButton(
        onPressed: () {
          if (!_form.currentState!.validate()) return;
          final participants = <Map<String, dynamic>>[];
          for (var i = 0; i < _names.length; i++) {
            final name = _names[i].text.trim();
            if (participants.any(
              (p) => (p['name'] as String).toLowerCase() == name.toLowerCase(),
            )) {
              ScaffoldMessenger.of(context).showSnackBar(
                SnackBar(
                  content: Text(context.tr('Participant names must be unique')),
                ),
              );
              return;
            }
            final share = double.tryParse(
              _shares[i].text.trim().replaceAll(',', '.'),
            );
            participants.add({'name': name, 'amount': ?share});
          }
          Navigator.pop(
            context,
            _NewBill(
              _title.text.trim(),
              double.parse(_amount.text.replaceAll(',', '.')),
              participants,
              _includeMe,
              _walletId,
            ),
          );
        },
        child: Text(context.tr('Create')),
      ),
    ],
  );

  String? _required(String? value) =>
      value == null || value.trim().isEmpty ? context.tr('Required') : null;
  String? _positive(String? value) {
    final amount = double.tryParse((value ?? '').replaceAll(',', '.'));
    return amount == null || amount <= 0
        ? context.tr('Enter an amount greater than zero')
        : null;
  }
}

class _Payment {
  final String walletId;
  final double? amount;
  const _Payment(this.walletId, this.amount);
}

class _PaymentDialog extends StatefulWidget {
  final SplitShareModel share;
  final List<WalletModel> wallets;
  const _PaymentDialog({required this.share, required this.wallets});
  @override
  State<_PaymentDialog> createState() => _PaymentDialogState();
}

class _PaymentDialogState extends State<_PaymentDialog> {
  final _amount = TextEditingController();
  String? _walletId;
  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(context.tr('Record payment')),
    content: Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(context.tr('Outstanding: {0}', [widget.share.outstanding])),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(
            labelText: context.tr('Amount (leave blank for full payment)'),
          ),
        ),
        DropdownButtonFormField<String>(
          decoration: InputDecoration(labelText: context.tr('Deposit into')),
          initialValue: _walletId,
          items: widget.wallets
              .map(
                (w) => DropdownMenuItem(
                  value: w.id,
                  child: Text('${w.name} (${w.currency})'),
                ),
              )
              .toList(),
          onChanged: (v) => setState(() => _walletId = v),
        ),
      ],
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: Text(context.tr('Cancel')),
      ),
      FilledButton(
        onPressed: () {
          final amount = double.tryParse(
            _amount.text.trim().replaceAll(',', '.'),
          );
          if (_amount.text.trim().isNotEmpty &&
              (amount == null ||
                  amount <= 0 ||
                  amount > widget.share.outstanding)) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(
                  context.tr(
                    'Enter a valid amount up to the outstanding balance',
                  ),
                ),
              ),
            );
            return;
          }
          if (_walletId == null) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(context.tr('Choose a wallet'))),
            );
            return;
          }
          Navigator.pop(context, _Payment(_walletId!, amount));
        },
        child: Text(context.tr('Save')),
      ),
    ],
  );
}
