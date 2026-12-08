import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/services/app_preferences.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/debt_loan_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/debt_loan_api_service.dart';
import '../../data/services/wallet_api_service.dart';

String debtAmountText(BuildContext context, double amount, String currency) =>
    NumberFormat.decimalPatternDigits(
      locale: context.formatLocale,
      decimalDigits: context.currencyFractionDigits(currency),
    ).format(amount);

// Creation and repayments share the wallet, date, validation and retry controls.
class DebtLoanForm extends StatefulWidget {
  const DebtLoanForm({super.key, this.debt, this.payment = false});
  final DebtLoan? debt;
  final bool payment;
  @override
  State<DebtLoanForm> createState() => _DebtLoanFormState();
}

class _DebtLoanFormState extends State<DebtLoanForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _interest = TextEditingController(text: '0');
  final _note = TextEditingController();
  late String _currency =
      widget.debt?.currency ?? AppPreferences.shared.baseCurrency;
  late String _type = widget.debt?.type ?? 'BORROWED';
  DateTime? _date;
  String _walletId = '';
  List<WalletModel> _wallets = [];
  bool _loading = true, _busy = false, _initialized = false;
  Object? _loadError, _error;
  bool get _edit => widget.debt != null && !widget.payment;
  String get _key => widget.payment ? 'pay/${widget.debt!.id}' : 'create';
  Map<String, dynamic>? get _pending =>
      _edit ? null : DebtLoanApiService.pending[_key];
  bool get _locked => _busy || _pending != null;
  List<WalletModel> get _eligible => _wallets
      .where((w) => w.currency == _currency || w.id == _pending?['walletId'])
      .toList();

  @override
  void initState() {
    super.initState();
    if (_edit) {
      _loading = false;
    } else {
      _load();
    }
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final debt = widget.debt;
    if (_edit) {
      _name.text = debt!.personName;
      _interest.text = debtAmountText(context, debt.interestRate, 'USD');
      _date = debt.dueDate;
    }
    final p = _pending;
    if (p != null) {
      _currency = p['currency'] as String? ?? _currency;
      _type = p['type'] as String? ?? _type;
      _name.text = p['personName'] as String? ?? '';
      _amount.text = debtAmountText(
        context,
        (p[widget.payment ? 'amount' : 'totalAmount'] as num).toDouble(),
        _currency,
      );
      _interest.text = debtAmountText(
        context,
        (p['interestRate'] as num? ?? 0).toDouble(),
        'USD',
      );
      _walletId = p['walletId'] as String? ?? '';
      _note.text = p['note'] as String? ?? '';
      _date = DateTime.tryParse(
        p[widget.payment ? 'paymentDate' : 'dueDate'] as String? ?? '',
      );
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _interest.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    try {
      final token = await StorageService.getToken();
      if (token == null) throw const AppFailure(FailureKind.authentication);
      final result = await WalletApiService.getWallets(token);
      if (!mounted) return;
      setState(() {
        _wallets = result.wallets;
        if (widget.payment && _walletId.isEmpty && _pending == null) {
          _walletId = _eligible.firstOrNull?.id ?? '';
        }
        _loading = false;
      });
    } catch (e) {
      if (mounted) {
        setState(() {
          _loadError = e;
          _loading = false;
        });
      }
    }
  }

  String? _validAmount(String? value) {
    final amount = context.parseAmount(value ?? '', currency: _currency);
    if (amount == null || amount <= 0 || amount > 999999999999) {
      return context.tr('Vui lòng nhập số tiền hợp lệ (> 0)');
    }
    if (widget.payment && amount > widget.debt!.remaining) {
      return context.tr('Số tiền vượt quá dư nợ còn lại');
    }
    final wallet = _eligible.where((w) => w.id == _walletId).firstOrNull;
    if (widget.payment && wallet == null) return context.tr('Vui lòng chọn ví');
    final debit = widget.payment ? _type == 'BORROWED' : _type == 'LENT';
    if (debit && wallet != null && amount > wallet.balance) {
      return context.tr('Số dư trong ví không đủ');
    }
    return null;
  }

  Future<void> _save() async {
    if (_pending == null && !_form.currentState!.validate()) return;
    final date = _date == null
        ? null
        : DateTime.utc(_date!.year, _date!.month, _date!.day).toIso8601String();
    final payload =
        _pending ??
        (widget.payment
            ? <String, dynamic>{
                'walletId': _walletId,
                'amount': context.parseAmount(
                  _amount.text,
                  currency: _currency,
                ),
                'note': _note.text.trim(),
                'paymentDate': ?date,
                'requestId': DebtLoanApiService.requestId(),
              }
            : <String, dynamic>{
                'personName': _name.text.trim(),
                'dueDate': date,
                'interestRate': context.parseAmount(
                  _interest.text,
                  currency: 'USD',
                ),
                if (!_edit) ...{
                  'type': _type,
                  'currency': _currency,
                  'totalAmount': context.parseAmount(
                    _amount.text,
                    currency: _currency,
                  ),
                  if (_walletId.isNotEmpty) 'walletId': _walletId,
                  'requestId': DebtLoanApiService.requestId(),
                },
              });
    if (!_edit) DebtLoanApiService.pending[_key] = payload;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await DebtLoanApiService.request(
        widget.payment ? '${widget.debt!.id}/payments' : widget.debt?.id ?? '',
        method: _edit ? 'PUT' : 'POST',
        body: payload,
        pendingKey: _edit ? null : _key,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final title = widget.payment
        ? (_type == 'BORROWED' ? 'Trả nợ' : 'Nhận tiền trả')
        : _edit
        ? 'Chỉnh sửa khoản nợ'
        : 'Tạo khoản nợ / cho vay';
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(context.tr(title)),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (widget.payment)
                    Text(widget.debt!.personName)
                  else ...[
                    TextFormField(
                      controller: _name,
                      enabled: !_locked,
                      maxLength: 100,
                      decoration: InputDecoration(
                        labelText: context.tr('Tên người liên quan'),
                      ),
                      validator: (v) => v == null || v.trim().isEmpty
                          ? context.tr('Vui lòng nhập tên')
                          : null,
                    ),
                    if (!_edit) ...[
                      DropdownButtonFormField<String>(
                        initialValue: _type,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr('Loại khoản nợ'),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: 'BORROWED',
                            child: Text(context.tr('Đi vay')),
                          ),
                          DropdownMenuItem(
                            value: 'LENT',
                            child: Text(context.tr('Cho vay')),
                          ),
                        ],
                        onChanged: _locked
                            ? null
                            : (v) => setState(() => _type = v!),
                      ),
                      DropdownButtonFormField<String>(
                        initialValue: _currency,
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr('Tiền tệ'),
                        ),
                        items:
                            [
                                  'VND',
                                  'USD',
                                  'EUR',
                                  'JPY',
                                  'GBP',
                                  'SGD',
                                  'AUD',
                                  'CAD',
                                ]
                                .map(
                                  (c) => DropdownMenuItem(
                                    value: c,
                                    child: Text(c),
                                  ),
                                )
                                .toList(),
                        onChanged: _locked
                            ? null
                            : (v) => setState(() {
                                _currency = v!;
                                _walletId = '';
                                _amount.clear();
                              }),
                      ),
                    ],
                  ],
                  if (!_edit) ...[
                    TextFormField(
                      controller: _amount,
                      enabled: !_locked,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr(
                          widget.payment ? 'Số tiền thanh toán' : 'Tiền gốc',
                        ),
                        helperText: context.amountHintForCurrency(_currency),
                      ),
                      validator: _validAmount,
                    ),
                    if (widget.payment)
                      TextButton(
                        onPressed: _locked
                            ? null
                            : () => setState(
                                () => _amount.text = debtAmountText(
                                  context,
                                  widget.debt!.remaining,
                                  _currency,
                                ),
                              ),
                        child: Text(context.tr('Điền số tiền còn lại')),
                      ),
                    if (_loading)
                      const CircularProgressIndicator()
                    else if (_loadError != null) ...[
                      Text(errorMessage(context, _loadError!)),
                      TextButton(
                        onPressed: _load,
                        child: Text(context.tr('Thử lại')),
                      ),
                    ] else ...[
                      if (_eligible.isEmpty && widget.payment)
                        Text(
                          context.tr(
                            'Chưa có ví cùng tiền tệ. Hãy tạo ví để thanh toán.',
                          ),
                        ),
                      DropdownButtonFormField<String>(
                        key: ValueKey('wallet-$_currency-$_walletId'),
                        initialValue: _eligible.any((w) => w.id == _walletId)
                            ? _walletId
                            : '',
                        isExpanded: true,
                        decoration: InputDecoration(
                          labelText: context.tr(
                            widget.payment
                                ? (_type == 'BORROWED'
                                      ? 'Ví trả tiền'
                                      : 'Ví nhận tiền')
                                : 'Ví giải ngân (tùy chọn)',
                          ),
                        ),
                        items: [
                          DropdownMenuItem(
                            value: '',
                            child: Text(
                              context.tr(
                                widget.payment
                                    ? 'Chọn ví'
                                    : 'Chỉ theo dõi khoản có sẵn',
                              ),
                            ),
                          ),
                          for (final w in _eligible)
                            DropdownMenuItem(
                              value: w.id,
                              child: Text(
                                '${w.name} • ${context.money(w.balance, currency: w.currency)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                        ],
                        onChanged: _locked
                            ? null
                            : (v) => setState(() => _walletId = v ?? ''),
                        validator: (v) =>
                            widget.payment && (v == null || v.isEmpty)
                            ? context.tr('Vui lòng chọn ví')
                            : null,
                      ),
                    ],
                    Text(
                      context.tr(
                        widget.payment
                            ? (_type == 'BORROWED'
                                  ? 'Thanh toán trừ tiền khỏi ví đã chọn.'
                                  : 'Tiền trả được cộng vào ví đã chọn.')
                            : _walletId.isEmpty
                            ? 'Khoản có sẵn không điều chỉnh số dư ví.'
                            : _type == 'BORROWED'
                            ? 'Tiền vay được cộng vào ví đã chọn.'
                            : 'Tiền cho vay được trừ khỏi ví đã chọn.',
                      ),
                    ),
                  ],
                  if (!widget.payment) ...[
                    if (_edit)
                      Text(
                        '${context.tr('Tiền gốc')}: ${context.money(widget.debt!.total, currency: _currency)} • $_currency',
                      ),
                    TextFormField(
                      controller: _interest,
                      enabled: !_locked,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr('Lãi suất tham khảo (%)'),
                      ),
                      validator: (v) {
                        final n = context.parseAmount(v ?? '', currency: 'USD');
                        return n == null || n < 0 || n > 999.99
                            ? context.tr('Lãi suất không hợp lệ')
                            : null;
                      },
                    ),
                    Text(
                      context.tr(
                        'Lãi suất chỉ để tham khảo, không tự cộng vào dư nợ.',
                      ),
                    ),
                  ],
                  Wrap(
                    crossAxisAlignment: WrapCrossAlignment.center,
                    children: [
                      TextButton.icon(
                        icon: const Icon(Icons.calendar_today),
                        label: Text(
                          _date == null
                              ? context.tr(
                                  widget.payment
                                      ? 'Ngày thanh toán: hôm nay'
                                      : 'Chọn hạn trả (tùy chọn)',
                                )
                              : context.date(_date!),
                        ),
                        onPressed: _locked
                            ? null
                            : () async {
                                final selected = await showDatePicker(
                                  context: context,
                                  initialDate: _date ?? DateTime.now(),
                                  firstDate: DateTime(1900),
                                  lastDate: DateTime(2200),
                                );
                                if (selected != null && mounted) {
                                  setState(() => _date = selected);
                                }
                              },
                      ),
                      if (_date != null)
                        IconButton(
                          tooltip: context.tr('Xóa ngày'),
                          onPressed: _locked
                              ? null
                              : () => setState(() => _date = null),
                          icon: const Icon(Icons.clear),
                        ),
                    ],
                  ),
                  if (widget.payment)
                    TextFormField(
                      controller: _note,
                      enabled: !_locked,
                      maxLength: 500,
                      decoration: InputDecoration(
                        labelText: context.tr('Ghi chú (tùy chọn)'),
                      ),
                    ),
                  if (_pending != null && !_busy)
                    Text(
                      context.tr(
                        'Yêu cầu chưa được xác nhận. Thử lại sẽ dùng cùng mã yêu cầu để tránh ghi nhận hai lần.',
                      ),
                    ),
                  if (_error != null)
                    Text(
                      errorMessage(context, _error!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                ],
              ),
            ),
          ),
        ),
        actions: [
          TextButton(
            onPressed: _busy ? null : () => Navigator.pop(context),
            child: Text(context.tr('Đóng')),
          ),
          FilledButton(
            onPressed:
                _busy ||
                    (!_edit &&
                        _pending == null &&
                        (_loading ||
                            (widget.payment &&
                                (_loadError != null || _eligible.isEmpty))))
                ? null
                : _save,
            child: Text(
              context.tr(
                _busy
                    ? 'Đang lưu...'
                    : _pending != null
                    ? 'Thử lại'
                    : 'Lưu',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
