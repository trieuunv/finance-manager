import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:timezone/timezone.dart' as tz;

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/recurring_schedule_model.dart';
import '../../data/models/wallet_model.dart';
import '../../data/models/category_model.dart';
import '../../data/services/recurring_api_service.dart';
import '../../data/services/wallet_api_service.dart';
import '../../data/services/category_api_service.dart';

String recurringFrequency(BuildContext context, String f) =>
    context.tr(switch (f) {
      'DAILY' => 'Hàng ngày',
      'WEEKLY' => 'Hàng tuần',
      'YEARLY' => 'Hàng năm',
      _ => 'Hàng tháng',
    });

class RecurringScheduleForm extends StatefulWidget {
  const RecurringScheduleForm({super.key, this.schedule});
  final RecurringSchedule? schedule;
  @override
  State<RecurringScheduleForm> createState() => _RecurringScheduleFormState();
}

class _RecurringScheduleFormState extends State<RecurringScheduleForm> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController(),
      _amount = TextEditingController(),
      _note = TextEditingController();
  List<WalletModel> _wallets = [];
  List<CategoryModel> _categories = [];
  String? _walletId, _categoryId;
  String _type = 'EXPENSE', _frequency = 'MONTHLY', _zone = 'Asia/Ho_Chi_Minh';
  late DateTime _start;
  DateTime? _end;
  TimeOfDay _time = const TimeOfDay(hour: 9, minute: 0);
  bool _initialized = false, _loading = true, _busy = false;
  bool _timingEdited = false, _endEdited = false;
  Object? _loadError, _error;
  Map<String, dynamic>? get _pending =>
      widget.schedule == null ? RecurringApiService.pending['create'] : null;
  bool get _locked => _busy || _pending != null;
  String get _currency =>
      widget.schedule?.currency ??
      _wallets.where((w) => w.id == _walletId).firstOrNull?.currency ??
      'VND';
  List<WalletModel> get _eligibleWallets => _wallets
      .where(
        (w) =>
            widget.schedule == null || w.currency == widget.schedule!.currency,
      )
      .toList();
  List<CategoryModel> get _eligibleCategories =>
      _categories.where((c) => !c.isArchived && c.type == _type).toList();

  @override
  void initState() {
    super.initState();
    _start = DateTime.now();
    _load();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final s = widget.schedule, p = _pending;
    if (s != null) {
      _name.text = s.name;
      _note.text = s.note;
      _zone = s.timeZone;
      _type = ['EXPENSE', 'INCOME'].contains(s.type) ? s.type : 'EXPENSE';
      _frequency = s.frequency;
      _walletId = s.walletId;
      _categoryId = s.categoryId;
      _start = recurringLocal(s.start, _zone);
      _end = s.end == null ? null : recurringLocal(s.end!, _zone);
      _amount.text = _number(s.amount, s.currency);
      _time = TimeOfDay.fromDateTime(_start);
    }
    if (p != null) {
      _name.text = p['name'] as String;
      _note.text = p['note'] as String? ?? '';
      _zone = p['timeZone'] as String;
      _type = p['type'] as String;
      _frequency = p['frequency'] as String;
      _walletId = p['walletId'] as String;
      _categoryId = p['categoryId'] as String;
      _start = recurringLocal(DateTime.parse(p['startDate'] as String), _zone);
      _end = p['endDate'] == null
          ? null
          : recurringLocal(DateTime.parse(p['endDate'] as String), _zone);
      _time = TimeOfDay.fromDateTime(_start);
    }
  }

  String _number(double n, String currency) =>
      NumberFormat.decimalPatternDigits(
        locale: context.formatLocale,
        decimalDigits: context.currencyFractionDigits(currency),
      ).format(n);
  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _loadError = null;
    });
    final generation = StorageService.generation;
    try {
      final token = await StorageService.getToken();
      if (token == null) throw const AppFailure(FailureKind.authentication);
      final data = await Future.wait([
        WalletApiService.getWallets(token),
        CategoryApiService.getCategories(token),
      ]);
      if (!mounted || generation != StorageService.generation) return;
      setState(() {
        _wallets = (data[0] as WalletFetchResult).wallets;
        final roots = data[1] as List<CategoryModel>;
        _categories = {
          for (final c in roots) c.id: c,
          for (final c in roots.expand((c) => c.subCategories)) c.id: c,
        }.values.toList();
        if (widget.schedule == null && _pending == null) {
          _walletId ??= _eligibleWallets.firstOrNull?.id;
          _categoryId ??= _eligibleCategories.firstOrNull?.id;
        }
        if (_pending != null) {
          _amount.text = _number(
            (_pending!['amount'] as num).toDouble(),
            _currency,
          );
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

  Future<void> _save() async {
    if (_pending == null && !_form.currentState!.validate()) return;
    final start = widget.schedule != null && !_timingEdited
        ? widget.schedule!.start.toUtc()
        : tz.TZDateTime(
            recurringLocation(_zone),
            _start.year,
            _start.month,
            _start.day,
            _time.hour,
            _time.minute,
          ).toUtc();
    final end = widget.schedule != null && !_endEdited && !_timingEdited
        ? widget.schedule!.end?.toUtc()
        : _end == null
        ? null
        : tz.TZDateTime(
            recurringLocation(_zone),
            _end!.year,
            _end!.month,
            _end!.day,
            23,
            59,
            59,
            999,
          ).toUtc();
    if (_pending == null && end != null && end.isBefore(start)) {
      setState(
        () => _error = AppFailure(
          FailureKind.validation,
          detail: context.tr('Ngày kết thúc phải từ ngày bắt đầu'),
        ),
      );
      return;
    }
    final payload =
        _pending ??
        <String, dynamic>{
          'name': _name.text.trim(),
          'note': _note.text.trim(),
          'walletId': _walletId,
          'categoryId': _categoryId,
          'type': _type,
          'amount': context.parseAmount(_amount.text, currency: _currency),
          'frequency': _frequency,
          'timeZone': _zone,
          'startDate': start.toIso8601String(),
          'endDate': end?.toIso8601String(),
          if (widget.schedule != null)
            'version': widget.schedule!.version
          else
            'requestId': RecurringApiService.requestId(),
        };
    if (widget.schedule == null) {
      RecurringApiService.pending['create'] = payload;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await RecurringApiService.request(
        widget.schedule?.id ?? '',
        method: widget.schedule == null ? 'POST' : 'PUT',
        body: payload,
        pendingKey: widget.schedule == null ? 'create' : null,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_busy,
    child: AlertDialog(
      title: Text(
        context.tr(
          widget.schedule == null
              ? 'Tạo lịch giao dịch'
              : 'Chỉnh sửa lịch giao dịch',
        ),
      ),
      content: SizedBox(
        width: 460,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextFormField(
                  controller: _name,
                  enabled: !_locked,
                  maxLength: 100,
                  decoration: InputDecoration(
                    labelText: context.tr('Tên lịch'),
                  ),
                  validator: (v) => v == null || v.trim().isEmpty
                      ? context.tr('Vui lòng nhập tên')
                      : null,
                ),
                DropdownButtonFormField<String>(
                  initialValue: _type,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Loại giao dịch'),
                  ),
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
                  onChanged: _locked
                      ? null
                      : (v) => setState(() {
                          _type = v!;
                          _categoryId = _eligibleCategories.firstOrNull?.id;
                        }),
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
                  DropdownButtonFormField<String>(
                    key: ValueKey('wallet-$_walletId'),
                    initialValue: _eligibleWallets.any((w) => w.id == _walletId)
                        ? _walletId
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(labelText: context.tr('Ví')),
                    items: _eligibleWallets
                        .map(
                          (w) => DropdownMenuItem(
                            value: w.id,
                            child: Text(
                              '${w.name} • ${w.currency}',
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _locked
                        ? null
                        : (v) => setState(() {
                            final old = _currency;
                            _walletId = v;
                            if (old != _currency) _amount.clear();
                          }),
                    validator: (v) =>
                        v == null ? context.tr('Vui lòng chọn ví') : null,
                  ),
                  DropdownButtonFormField<String>(
                    key: ValueKey('category-$_categoryId-$_type'),
                    initialValue:
                        _eligibleCategories.any((c) => c.id == _categoryId)
                        ? _categoryId
                        : null,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.tr('Danh mục'),
                    ),
                    items: _eligibleCategories
                        .map(
                          (c) => DropdownMenuItem(
                            value: c.id,
                            child: Text(
                              c.name,
                              overflow: TextOverflow.ellipsis,
                            ),
                          ),
                        )
                        .toList(),
                    onChanged: _locked
                        ? null
                        : (v) => setState(() => _categoryId = v),
                    validator: (v) => v == null
                        ? context.tr('Vui lòng chọn danh mục hoạt động')
                        : null,
                  ),
                  if (_eligibleWallets.isEmpty || _eligibleCategories.isEmpty)
                    Text(
                      context.tr(
                        'Hãy tạo ví và danh mục phù hợp trước khi đặt lịch.',
                      ),
                    ),
                ],
                TextFormField(
                  controller: _amount,
                  enabled: !_locked,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Số tiền'),
                    helperText: context.amountHintForCurrency(_currency),
                  ),
                  validator: (v) {
                    final n = context.parseAmount(v ?? '', currency: _currency);
                    return n == null || n <= 0 || n > 999999999999
                        ? context.tr('Vui lòng nhập số tiền hợp lệ (> 0)')
                        : null;
                  },
                ),
                DropdownButtonFormField<String>(
                  initialValue: _frequency,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Tần suất'),
                  ),
                  items: ['DAILY', 'WEEKLY', 'MONTHLY', 'YEARLY']
                      .map(
                        (f) => DropdownMenuItem(
                          value: f,
                          child: Text(recurringFrequency(context, f)),
                        ),
                      )
                      .toList(),
                  onChanged: _locked
                      ? null
                      : (v) => setState(() => _frequency = v!),
                ),
                DropdownButtonFormField<String>(
                  initialValue: _zone,
                  isExpanded: true,
                  decoration: InputDecoration(labelText: context.tr('Múi giờ')),
                  items:
                      {
                            _zone,
                            'UTC',
                            'Asia/Ho_Chi_Minh',
                            'Asia/Singapore',
                            'Asia/Tokyo',
                            'Europe/London',
                            'America/New_York',
                            'Australia/Sydney',
                          }
                          .map(
                            (z) => DropdownMenuItem(
                              value: z,
                              child: Text(z, overflow: TextOverflow.ellipsis),
                            ),
                          )
                          .toList(),
                  onChanged: _locked
                      ? null
                      : (v) => setState(() {
                          _zone = v!;
                          _timingEdited = true;
                        }),
                ),
                Wrap(
                  children: [
                    TextButton.icon(
                      icon: const Icon(Icons.calendar_today),
                      label: Text(
                        context.tr('Bắt đầu: {0}', [context.date(_start)]),
                      ),
                      onPressed: _locked
                          ? null
                          : () async {
                              final d = await showDatePicker(
                                context: context,
                                initialDate: _start,
                                firstDate: DateTime(1900),
                                lastDate: DateTime(2200),
                              );
                              if (d != null && mounted) {
                                setState(() {
                                  _start = d;
                                  _timingEdited = true;
                                });
                              }
                            },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.schedule),
                      label: Text(_time.format(context)),
                      onPressed: _locked
                          ? null
                          : () async {
                              final t = await showTimePicker(
                                context: context,
                                initialTime: _time,
                              );
                              if (t != null && mounted) {
                                setState(() {
                                  _time = t;
                                  _timingEdited = true;
                                });
                              }
                            },
                    ),
                    TextButton.icon(
                      icon: const Icon(Icons.event),
                      label: Text(
                        _end == null
                            ? context.tr('Chọn ngày kết thúc (tùy chọn)')
                            : context.tr('Kết thúc: {0}', [
                                context.date(_end!),
                              ]),
                      ),
                      onPressed: _locked
                          ? null
                          : () async {
                              final d = await showDatePicker(
                                context: context,
                                initialDate: _end ?? _start,
                                firstDate: DateTime(1900),
                                lastDate: DateTime(2200),
                              );
                              if (d != null && mounted) {
                                setState(() {
                                  _end = d;
                                  _endEdited = true;
                                });
                              }
                            },
                    ),
                    if (_end != null)
                      IconButton(
                        tooltip: context.tr('Xóa ngày kết thúc'),
                        onPressed: _locked
                            ? null
                            : () => setState(() {
                                _end = null;
                                _endEdited = true;
                              }),
                        icon: const Icon(Icons.clear),
                      ),
                  ],
                ),
                Text(
                  context.tr(
                    widget.schedule == null
                        ? 'Lịch bắt đầu trong quá khứ sẽ chạy bù các kỳ đã đến hạn.'
                        : 'Đổi ngày bắt đầu, tần suất hoặc múi giờ sẽ đặt kỳ tiếp theo từ hiện tại.',
                  ),
                ),
                Text(
                  context.tr(
                    'Giờ được hiểu theo múi giờ đã chọn. Lịch chỉ ghi nhận thu/chi trong ứng dụng.',
                  ),
                ),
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
                  (_pending == null &&
                      (_loading ||
                          _loadError != null ||
                          _eligibleWallets.isEmpty ||
                          _eligibleCategories.isEmpty))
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
