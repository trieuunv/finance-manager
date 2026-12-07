import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/amount_privacy.dart';
import '../../data/models/admin_models.dart';
import '../../data/services/admin_api_service.dart';
import '../widgets/adaptive_tile.dart';
import 'admin_widgets.dart';
import 'admin_change_history.dart';

double? parseAdminRate(BuildContext context, String text) {
  final english = context.formatLocale == 'en_US', value = text.trim();
  final pattern = english
      ? RegExp(r'^(\d+|\d{1,3}(,\d{3})+)(\.\d{1,6})?$')
      : RegExp(r'^(\d+|\d{1,3}(\.\d{3})+)(,\d{1,6})?$');
  if (!pattern.hasMatch(value)) return null;
  final number = double.tryParse(
    english
        ? value.replaceAll(',', '')
        : value.replaceAll('.', '').replaceAll(',', '.'),
  );
  return number != null &&
          number.isFinite &&
          number >= .000001 &&
          number <= 999999999999
      ? number
      : null;
}

class AdminRates extends StatefulWidget {
  final AdminIdentity identity;
  final int revision;
  final AdminAccessCheck onAccessError;
  final Future<void> Function(AdminMutationOutcome?) onChanged;
  const AdminRates({
    super.key,
    required this.identity,
    required this.revision,
    required this.onAccessError,
    required this.onChanged,
  });
  @override
  State<AdminRates> createState() => _AdminRatesState();
}

class _AdminRatesState extends State<AdminRates> {
  static const _currencies = [
    'VND',
    'USD',
    'EUR',
    'JPY',
    'GBP',
    'SGD',
    'AUD',
    'CAD',
  ];
  String? _from, _to;
  int _page = 1;
  DateTimeRange? _dates;

  Future<void> _pickDates() async {
    final value = await showDateRangePicker(
      context: context,
      initialDateRange: _dates,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (value != null && mounted) {
      setState(() {
        _dates = value;
        _page = 1;
      });
    }
  }

  Future<void> _edit([AdminRate? initial]) async {
    var from = initial?.from ?? 'USD', to = initial?.to ?? 'VND';
    var date = initial?.effectiveDate ?? DateTime.now();
    final input = TextEditingController(
      text: initial == null
          ? ''
          : NumberFormat('0.######', context.formatLocale).format(initial.rate),
    );
    try {
      final result = await showAdminMutation(
        context,
        AdminMutationDialog(
          title: initial == null ? 'Đặt tỷ giá mới' : 'Sửa tỷ giá',
          explanation: context.tr(
            'Tỷ giá này được dùng chung cho mọi tài khoản và được ghi vào nhật ký quản trị.',
          ),
          onAccessError: widget.onAccessError,
          fields: (context, enabled) => StatefulBuilder(
            builder: (context, update) => Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                for (final source in [true, false])
                  Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: DropdownButtonFormField<String>(
                      initialValue: source ? from : to,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr(
                          source ? 'Tiền tệ nguồn' : 'Tiền tệ đích',
                        ),
                      ),
                      items: {..._currencies, from, to}
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                      validator: (_) => !source && from == to
                          ? context.tr('Chọn hai tiền tệ khác nhau')
                          : null,
                      onChanged: enabled && initial == null
                          ? (value) => update(() {
                              if (source) {
                                from = value!;
                              } else {
                                to = value!;
                              }
                            })
                          : null,
                    ),
                  ),
                TextFormField(
                  controller: input,
                  enabled: enabled,
                  obscureText: AmountPrivacy.hidden.value,
                  maxLength: 28,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: InputDecoration(
                    labelText: context.tr('Tỷ giá'),
                    helperText: context.tr(
                      'Tối đa 6 chữ số thập phân. Ví dụ: {0}',
                      [
                        context.formatLocale == 'en_US'
                            ? '25,000.123456'
                            : '25.000,123456',
                      ],
                    ),
                  ),
                  validator: (value) =>
                      parseAdminRate(context, value ?? '') == null
                      ? context.tr(
                          'Nhập tỷ giá dương, tối đa 6 chữ số thập phân',
                        )
                      : null,
                ),
                const SizedBox(height: 12),
                TextButton.icon(
                  icon: const Icon(Icons.calendar_today_outlined),
                  label: Text(
                    context.tr('Ngày áp dụng: {0}', [context.date(date)]),
                  ),
                  onPressed: !enabled || initial != null
                      ? null
                      : () async {
                          final value = await showDatePicker(
                            context: context,
                            initialDate: date,
                            firstDate: DateTime(1900),
                            lastDate: DateTime(2200),
                          );
                          if (value != null && context.mounted) {
                            update(() => date = value);
                          }
                        },
                ),
              ],
            ),
          ),
          submit: (reason) async {
            await AdminApiService.request(
              'admin/exchange-rates',
              method: 'POST',
              body: {
                'fromCurrency': from,
                'toCurrency': to,
                'rate': parseAdminRate(context, input.text),
                'effectiveDate': DateFormat('yyyy-MM-dd').format(date),
                'reason': reason,
                if (initial?.updatedAt != null)
                  'expectedUpdatedAt': initial!.updatedAt!.toIso8601String(),
              },
            );
          },
        ),
      );
      await widget.onChanged(result);
    } finally {
      input.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return SingleChildScrollView(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          AdminSectionTitle(
            title: 'Tỷ giá',
            subtitle: 'Quản lý tỷ giá quy đổi dùng chung theo ngày áp dụng.',
            action: widget.identity.can('rates:manage')
                ? FilledButton.icon(
                    onPressed: _edit,
                    icon: const Icon(Icons.add),
                    label: Text(context.tr('Đặt tỷ giá mới')),
                  )
                : null,
          ),
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              for (final source in [true, false])
                SizedBox(
                  width: 210,
                  child: DropdownButtonFormField<String>(
                    initialValue: source ? _from : _to,
                    isExpanded: true,
                    decoration: InputDecoration(
                      labelText: context.tr(
                        source ? 'Tiền tệ nguồn' : 'Tiền tệ đích',
                      ),
                    ),
                    items: [
                      DropdownMenuItem(
                        value: null,
                        child: Text(context.tr('Tất cả tiền tệ')),
                      ),
                      ..._currencies.map(
                        (value) =>
                            DropdownMenuItem(value: value, child: Text(value)),
                      ),
                    ],
                    onChanged: (value) => setState(() {
                      _page = 1;
                      if (source) {
                        _from = value;
                      } else {
                        _to = value;
                      }
                    }),
                  ),
                ),
              OutlinedButton.icon(
                onPressed: _pickDates,
                icon: const Icon(Icons.date_range),
                label: Text(
                  _dates == null
                      ? context.tr('Khoảng ngày áp dụng')
                      : '${context.date(_dates!.start)} – ${context.date(_dates!.end)}',
                ),
              ),
              if (_dates != null)
                TextButton.icon(
                  onPressed: () => setState(() {
                    _dates = null;
                    _page = 1;
                  }),
                  icon: const Icon(Icons.clear),
                  label: Text(context.tr('Xóa lọc ngày')),
                ),
            ],
          ),
          const SizedBox(height: 20),
          AdminLoad<AdminPage<AdminRate>>(
            queryKey: '$_page:$_from:$_to:$_dates',
            revision: widget.revision,
            onAccessError: widget.onAccessError,
            load: () => AdminApiService.rates(
              page: _page,
              from: _from,
              to: _to,
              startDate: _dates == null
                  ? null
                  : DateFormat('yyyy-MM-dd').format(_dates!.start),
              endDate: _dates == null
                  ? null
                  : DateFormat('yyyy-MM-dd').format(_dates!.end),
            ),
            builder: (data) => Column(
              children: [
                if (data.items.isEmpty)
                  const AdminEmpty('Chưa có tỷ giá phù hợp.'),
                for (final rate in data.items)
                  Card(
                    elevation: 0,
                    child: AdaptiveTile(
                      leading: const Icon(Icons.currency_exchange),
                      title: Text(
                        '${rate.from} → ${rate.to}',
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      subtitle: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const SizedBox(height: 8),
                          Text(
                            '1 ${rate.from} = ${hidden ? AmountPrivacy.mask : NumberFormat('#,##0.######', context.formatLocale).format(rate.rate)} ${rate.to}',
                            style: Theme.of(context).textTheme.titleLarge,
                          ),
                          const SizedBox(height: 8),
                          Text(
                            context.tr('Ngày áp dụng: {0}', [
                              context.date(rate.effectiveDate),
                            ]),
                          ),
                          if (widget.identity.can('audit:read'))
                            TextButton.icon(
                              onPressed: () => showAdminChangeHistory(
                                context,
                                targetType: 'EXCHANGE_RATE',
                                targetId: rate.id,
                                onAccessError: widget.onAccessError,
                              ),
                              icon: const Icon(Icons.history),
                              label: Text(context.tr('Lịch sử thay đổi')),
                            ),
                        ],
                      ),
                      trailing: widget.identity.can('rates:manage')
                          ? OutlinedButton.icon(
                              onPressed: () => _edit(rate),
                              icon: const Icon(Icons.edit_outlined),
                              label: Text(context.tr('Sửa tỷ giá')),
                            )
                          : null,
                    ),
                  ),
                AdminPagination(
                  page: data.page,
                  total: data.total,
                  totalPages: data.totalPages,
                  onPage: (value) => setState(() => _page = value),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
