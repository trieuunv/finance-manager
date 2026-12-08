import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/services/app_preferences.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/savings_goal_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/services/savings_goal_api_service.dart';
import '../../data/services/wallet_api_service.dart';

String amountText(BuildContext context, double amount, String currency) =>
    NumberFormat.decimalPatternDigits(
      locale: context.formatLocale,
      decimalDigits: context.currencyFractionDigits(currency),
    ).format(amount);

class SavingsGoalForm extends StatefulWidget {
  const SavingsGoalForm({super.key, this.goal});
  final SavingsGoal? goal;
  @override
  State<SavingsGoalForm> createState() => _SavingsGoalFormState();
}

class _SavingsGoalFormState extends State<SavingsGoalForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _target = TextEditingController();
  final _opening = TextEditingController(text: '0');
  late String _currency =
      widget.goal?.currency ?? AppPreferences.shared.baseCurrency;
  DateTime? _date;
  bool _initialized = false;
  bool _busy = false;
  Object? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final goal = widget.goal;
    if (goal != null) {
      _name.text = goal.name;
      _target.text = amountText(context, goal.target, _currency);
      _date = goal.targetDate;
    }
  }

  @override
  void dispose() {
    _name.dispose();
    _target.dispose();
    _opening.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    if (!_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final goal = widget.goal;
      await SavingsGoalApiService.request(
        goal?.id ?? '',
        method: goal == null ? 'POST' : 'PUT',
        body: {
          'name': _name.text.trim(),
          'targetAmount': context.parseAmount(
            _target.text,
            currency: _currency,
          ),
          'targetDate': _date == null
              ? null
              : DateTime.utc(
                  _date!.year,
                  _date!.month,
                  _date!.day,
                ).toIso8601String(),
          if (goal == null) ...{
            'currency': _currency,
            'currentAmount': context.parseAmount(
              _opening.text,
              currency: _currency,
            ),
          },
        },
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        context.tr(widget.goal == null ? 'Tạo mục tiêu' : 'Chỉnh sửa mục tiêu'),
      ),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextFormField(
                  controller: _name,
                  enabled: !_busy,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: context.tr('Tên mục tiêu'),
                  ),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? context.tr('Vui lòng nhập tên mục tiêu')
                      : null,
                ),
                if (widget.goal == null)
                  DropdownButtonFormField<String>(
                    initialValue: _currency,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.tr('Tiền tệ'),
                    ),
                    items:
                        ['VND', 'USD', 'EUR', 'JPY', 'GBP', 'SGD', 'AUD', 'CAD']
                            .map(
                              (c) => DropdownMenuItem(value: c, child: Text(c)),
                            )
                            .toList(),
                    onChanged: _busy
                        ? null
                        : (value) => setState(() {
                            _currency = value!;
                            _target.clear();
                            _opening.text = '0';
                          }),
                  ),
                TextFormField(
                  controller: _target,
                  enabled: !_busy,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Số tiền mục tiêu'),
                    helperText: context.amountHintForCurrency(_currency),
                  ),
                  validator: (value) {
                    final amount = context.parseAmount(
                      value ?? '',
                      currency: _currency,
                    );
                    return amount == null || amount <= 0
                        ? context.tr('Vui lòng nhập số tiền hợp lệ (> 0)')
                        : null;
                  },
                ),
                if (widget.goal == null) ...[
                  TextFormField(
                    controller: _opening,
                    enabled: !_busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: context.tr('Số tiền tích lũy ban đầu'),
                    ),
                    validator: (value) =>
                        context.parseAmount(value ?? '', currency: _currency) ==
                            null
                        ? context.tr('Số tiền không hợp lệ')
                        : null,
                  ),
                  Text(
                    context.tr(
                      'Số tiền ban đầu là tiền đã để dành, không trừ từ ví.',
                    ),
                  ),
                ],
                const SizedBox(height: 12),
                Wrap(
                  crossAxisAlignment: WrapCrossAlignment.center,
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text(
                        _date == null
                            ? context.tr('Chọn ngày mục tiêu (tùy chọn)')
                            : context.date(_date!),
                      ),
                      onPressed: _busy
                          ? null
                          : () async {
                              final today = DateTime.now();
                              final selected = await showDatePicker(
                                context: context,
                                initialDate: _date ?? today,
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
                        tooltip: context.tr('Xóa ngày mục tiêu'),
                        onPressed: _busy
                            ? null
                            : () => setState(() => _date = null),
                        icon: const Icon(Icons.clear),
                      ),
                  ],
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
          onPressed: _busy ? null : _save,
          child: Text(context.tr(_busy ? 'Đang lưu...' : 'Lưu')),
        ),
      ],
    ),
  );
}

class SavingsDepositForm extends StatefulWidget {
  const SavingsDepositForm({super.key, required this.goal});
  final SavingsGoal goal;
  @override
  State<SavingsDepositForm> createState() => _SavingsDepositFormState();
}

class _SavingsDepositFormState extends State<SavingsDepositForm> {
  final _form = GlobalKey<FormState>();
  final _amount = TextEditingController();
  final _note = TextEditingController();
  List<WalletModel> _wallets = [];
  String? _walletId;
  bool _loading = true;
  bool _busy = false;
  Object? _loadError;
  Object? _error;
  Map<String, dynamic>? get _pending =>
      SavingsGoalApiService.pendingDeposits[widget.goal.id];

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final pending = _pending;
    if (pending != null) {
      _walletId = pending['walletId'] as String;
      _amount.text = amountText(
        context,
        (pending['amount'] as num).toDouble(),
        widget.goal.currency,
      );
      _note.text = pending['note'] as String? ?? '';
    }
  }

  @override
  void dispose() {
    _amount.dispose();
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
        _wallets = result.wallets
            .where(
              (w) =>
                  w.currency == widget.goal.currency ||
                  w.id == _pending?['walletId'],
            )
            .toList();
        if (!_wallets.any((w) => w.id == _walletId)) {
          _walletId = _wallets.firstOrNull?.id;
        }
        _loading = false;
      });
    } catch (error) {
      if (mounted) {
        setState(() {
          _loadError = error;
          _loading = false;
        });
      }
    }
  }

  Future<void> _save() async {
    if (_pending == null && !_form.currentState!.validate()) return;
    final payload =
        _pending ??
        {
          'walletId': _walletId,
          'amount': context.parseAmount(
            _amount.text,
            currency: widget.goal.currency,
          ),
          'note': _note.text.trim(),
          'requestId': SavingsGoalApiService.requestId(),
        };
    SavingsGoalApiService.pendingDeposits[widget.goal.id] = payload;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SavingsGoalApiService.request(
        '${widget.goal.id}/deposit',
        method: 'POST',
        body: payload,
      );
      SavingsGoalApiService.pendingDeposits.remove(widget.goal.id);
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final locked = _busy || _pending != null;
    return PopScope(
      canPop: !_busy,
      child: AlertDialog(
        title: Text(context.tr('Nạp tiền')),
        content: SizedBox(
          width: 440,
          child: SingleChildScrollView(
            child: Form(
              key: _form,
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(widget.goal.name),
                  if (_loading)
                    const CircularProgressIndicator()
                  else if (_loadError != null) ...[
                    Text(errorMessage(context, _loadError!)),
                    TextButton(
                      onPressed: _load,
                      child: Text(context.tr('Thử lại')),
                    ),
                  ] else if (_wallets.isEmpty)
                    Text(
                      context.tr(
                        'Chưa có ví cùng tiền tệ. Hãy tạo ví trước khi nạp tiền.',
                      ),
                    )
                  else ...[
                    DropdownButtonFormField<String>(
                      initialValue: _walletId,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr('Ví nguồn'),
                      ),
                      items: _wallets
                          .map(
                            (w) => DropdownMenuItem(
                              value: w.id,
                              child: Text(
                                '${w.name} • ${context.money(w.balance, currency: w.currency)}',
                                overflow: TextOverflow.ellipsis,
                              ),
                            ),
                          )
                          .toList(),
                      onChanged: locked
                          ? null
                          : (id) => setState(() => _walletId = id),
                    ),
                    TextFormField(
                      controller: _amount,
                      enabled: !locked,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr('Số tiền đóng góp'),
                        helperText: context.amountHintForCurrency(
                          widget.goal.currency,
                        ),
                      ),
                      validator: (value) {
                        final amount = context.parseAmount(
                          value ?? '',
                          currency: widget.goal.currency,
                        );
                        if (amount == null || amount <= 0) {
                          return context.tr(
                            'Vui lòng nhập số tiền hợp lệ (> 0)',
                          );
                        }
                        final wallet = _wallets
                            .where((w) => w.id == _walletId)
                            .firstOrNull;
                        if (wallet == null) {
                          return context.tr('Vui lòng chọn ví nguồn');
                        }
                        return amount > wallet.balance
                            ? context.tr('Số dư trong ví không đủ')
                            : null;
                      },
                    ),
                    TextFormField(
                      controller: _note,
                      enabled: !locked,
                      maxLength: 500,
                      decoration: InputDecoration(
                        labelText: context.tr('Ghi chú (tùy chọn)'),
                      ),
                    ),
                  ],
                  const SizedBox(height: 12),
                  Text(
                    context.tr(
                      'Tiền nạp được trừ khỏi ví nguồn và giữ trong mục tiêu. Đây là ghi nhận nội bộ, không thực hiện chuyển tiền qua ngân hàng.',
                    ),
                  ),
                  if (_pending != null && !_busy)
                    Text(
                      context.tr(
                        'Yêu cầu chưa được xác nhận. Thử lại sẽ dùng cùng mã yêu cầu để tránh trừ tiền hai lần.',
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
                    (_pending == null &&
                        (_loading || _loadError != null || _wallets.isEmpty))
                ? null
                : _save,
            child: Text(
              context.tr(
                _busy
                    ? 'Đang lưu...'
                    : _pending != null
                    ? 'Thử lại'
                    : 'Nạp tiền',
              ),
            ),
          ),
        ],
      ),
    );
  }
}
