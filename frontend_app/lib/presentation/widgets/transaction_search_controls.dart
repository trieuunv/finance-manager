import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/localization/app_strings.dart';
import '../../core/services/amount_privacy.dart';
import '../../data/models/category_model.dart';
import '../../data/models/transaction_filters.dart';
import '../../data/models/wallet_model.dart';
import '../../data/models/tag_model.dart';
import 'saved_search_dialog.dart';
import 'tag_picker.dart';

const transactionSortLabels = {
  'transactionDate:desc': 'Mới nhất trước',
  'transactionDate:asc': 'Cũ nhất trước',
  'amount:desc': 'Số tiền giảm dần',
  'amount:asc': 'Số tiền tăng dần',
};

class TransactionSearchControls extends StatefulWidget {
  final TransactionFilters filters;
  final List<WalletModel> wallets;
  final List<CategoryModel> categories;
  final List<TagModel> tags;
  final ValueChanged<TransactionFilters> onChanged;
  final VoidCallback onManageTags;
  const TransactionSearchControls({
    super.key,
    required this.filters,
    required this.wallets,
    required this.categories,
    required this.tags,
    required this.onChanged,
    required this.onManageTags,
  });

  @override
  State<TransactionSearchControls> createState() =>
      _TransactionSearchControlsState();
}

class _TransactionSearchControlsState extends State<TransactionSearchControls> {
  late final _search = TextEditingController(text: widget.filters.search);

  String _amount(double value) {
    if (AmountPrivacy.hidden.value) return AmountPrivacy.mask;
    final currency = widget.filters.currency;
    return currency == null
        ? NumberFormat.decimalPattern(context.formatLocale).format(value)
        : context.money(value, currency: currency);
  }

  @override
  void didUpdateWidget(covariant TransactionSearchControls oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_search.text != widget.filters.search) {
      _search.value = TextEditingValue(
        text: widget.filters.search,
        selection: TextSelection.collapsed(
          offset: widget.filters.search.length,
        ),
      );
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Widget _dropdown(
    String label,
    String? value,
    Map<String, String> options,
    ValueChanged<String?> changed,
  ) => DropdownButton<String>(
    hint: Text(context.tr(label)),
    value: value,
    items: [
      DropdownMenuItem(value: null, child: Text(context.tr(label))),
      if (value != null && !options.containsKey(value))
        DropdownMenuItem(
          value: value,
          child: Text(context.tr('Không còn tồn tại')),
        ),
      ...options.entries.map(
        (e) => DropdownMenuItem(value: e.key, child: Text(e.value)),
      ),
    ],
    onChanged: changed,
  );

  Future<void> _advanced() async {
    final filters = await showDialog<TransactionFilters>(
      context: context,
      builder: (_) => _AdvancedFiltersDialog(
        filters: widget.filters,
        currencies: {
          ...widget.wallets.map((w) => w.currency),
          if (widget.filters.currency != null) widget.filters.currency!,
        }.toList()..sort(),
        tags: widget.tags,
      ),
    );
    if (filters != null && mounted) widget.onChanged(filters);
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final f = widget.filters;
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          TextField(
            controller: _search,
            maxLength: 500,
            onChanged: (value) => widget.onChanged(f.change({'search': value})),
            decoration: InputDecoration(
              counterText: '',
              hintText: context.tr('Tìm kiếm giao dịch theo ghi chú...'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: context.tr('Xóa từ khóa'),
                      icon: const Icon(Icons.clear),
                      onPressed: () =>
                          widget.onChanged(f.change({'search': ''})),
                    ),
              filled: true,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(16),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                _dropdown('Tất cả loại', f.type, {
                  'EXPENSE': context.tr('Chi tiêu'),
                  'INCOME': context.tr('Thu nhập'),
                  'TRANSFER': context.tr('Chuyển khoản (TRANSFER)'),
                }, (value) => widget.onChanged(f.change({'type': value}))),
                const SizedBox(width: 12),
                _dropdown('Tất cả ví', f.walletId, {
                  for (final w in widget.wallets) w.id: w.name,
                }, (value) => widget.onChanged(f.change({'walletId': value}))),
                const SizedBox(width: 12),
                _dropdown(
                  'Tất cả danh mục',
                  f.categoryId,
                  {
                    for (final parent in widget.categories) ...{
                      parent.id: parent.name,
                      for (final child in parent.subCategories)
                        child.id: '${parent.name} · ${child.name}',
                    },
                  },
                  (value) => widget.onChanged(f.change({'categoryId': value})),
                ),
              ],
            ),
          ),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            child: Row(
              children: [
                OutlinedButton.icon(
                  onPressed: _advanced,
                  icon: const Icon(Icons.tune),
                  label: Text(
                    context.tr('Bộ lọc nâng cao{0}', [
                      f.advancedCount == 0 ? '' : ' (${f.advancedCount})',
                    ]),
                  ),
                ),
                const SizedBox(width: 8),
                DropdownButton<String>(
                  value: '${f.sortBy}:${f.sortOrder}',
                  icon: const Icon(Icons.sort),
                  items: transactionSortLabels.entries
                      .map(
                        (e) => DropdownMenuItem(
                          value: e.key,
                          child: Text(context.tr(e.value)),
                        ),
                      )
                      .toList(),
                  onChanged: (value) {
                    if (value == null) return;
                    final parts = value.split(':');
                    widget.onChanged(
                      f.change({'sortBy': parts[0], 'sortOrder': parts[1]}),
                    );
                  },
                ),
                IconButton(
                  tooltip: context.tr('Lưu tìm kiếm'),
                  icon: const Icon(Icons.bookmark_add_outlined),
                  onPressed: () => showDialog(
                    context: context,
                    builder: (_) => SaveSearchDialog(filters: f),
                  ),
                ),
                IconButton(
                  tooltip: context.tr('Quản lý nhãn'),
                  icon: const Icon(Icons.sell_outlined),
                  onPressed: widget.onManageTags,
                ),
                IconButton(
                  tooltip: context.tr('Tìm kiếm đã lưu'),
                  icon: const Icon(Icons.bookmarks_outlined),
                  onPressed: () async {
                    final selected = await showDialog<TransactionFilters>(
                      context: context,
                      builder: (_) => const SavedSearchesDialog(),
                    );
                    if (selected != null && mounted) widget.onChanged(selected);
                  },
                ),
                if (!f.isDefault)
                  TextButton(
                    onPressed: () =>
                        widget.onChanged(const TransactionFilters()),
                    child: Text(context.tr('Đặt lại')),
                  ),
              ],
            ),
          ),
          if (f.advancedCount > 0)
            Wrap(
              spacing: 6,
              children: [
                if (f.startDate != null || f.endDate != null)
                  InputChip(
                    label: Text(
                      '${f.startDate == null ? '…' : context.date(DateTime.parse(f.startDate!))} – '
                      '${f.endDate == null ? '…' : context.date(DateTime.parse(f.endDate!))}',
                    ),
                    onDeleted: () => widget.onChanged(
                      f.change({'startDate': null, 'endDate': null}),
                    ),
                  ),
                if (f.minAmount != null || f.maxAmount != null)
                  InputChip(
                    label: Text(
                      '${f.minAmount == null ? '…' : _amount(f.minAmount!)} – '
                      '${f.maxAmount == null ? '…' : _amount(f.maxAmount!)}',
                    ),
                    onDeleted: () => widget.onChanged(
                      f.change({'minAmount': null, 'maxAmount': null}),
                    ),
                  ),
                if (f.currency != null)
                  InputChip(
                    label: Text(f.currency!),
                    onDeleted: () =>
                        widget.onChanged(f.change({'currency': null})),
                  ),
                if (f.tagIds.isNotEmpty)
                  InputChip(
                    label: Text(context.tr('Nhãn ({0})', [f.tagIds.length])),
                    onDeleted: () =>
                        widget.onChanged(f.change({'tagIds': <String>[]})),
                  ),
              ],
            ),
        ],
      ),
    );
  }
}

class _AdvancedFiltersDialog extends StatefulWidget {
  final TransactionFilters filters;
  final List<String> currencies;
  final List<TagModel> tags;
  const _AdvancedFiltersDialog({
    required this.filters,
    required this.currencies,
    required this.tags,
  });
  @override
  State<_AdvancedFiltersDialog> createState() => _AdvancedFiltersDialogState();
}

class _AdvancedFiltersDialogState extends State<_AdvancedFiltersDialog> {
  final _form = GlobalKey<FormState>();
  final _min = TextEditingController(), _max = TextEditingController();
  late String? _start = widget.filters.startDate,
      _end = widget.filters.endDate,
      _currency = widget.filters.currency;
  late Set<String> _tagIds = widget.filters.tagIds.toSet();
  bool _initialized = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    if (_initialized) return;
    _initialized = true;
    final format = NumberFormat('0.##', context.formatLocale);
    _min.text = widget.filters.minAmount == null
        ? ''
        : format.format(widget.filters.minAmount);
    _max.text = widget.filters.maxAmount == null
        ? ''
        : format.format(widget.filters.maxAmount);
  }

  @override
  void dispose() {
    _min.dispose();
    _max.dispose();
    super.dispose();
  }

  Future<void> _pick(bool start) async {
    final value = start ? _start : _end;
    final initial = value == null
        ? DateTime.now()
        : DateTime.parse(value).toLocal();
    final date = await showDatePicker(
      context: context,
      initialDate: initial,
      firstDate: DateTime(1900),
      lastDate: DateTime(2200),
    );
    if (date != null && mounted) {
      setState(() {
        final day = DateFormat('yyyy-MM-dd').format(date);
        if (start) {
          _start = day;
        } else {
          _end = day;
        }
      });
    }
  }

  String? _amountError(String? value) {
    if (value == null || value.trim().isEmpty) return null;
    return context.parseAmount(value) == null
        ? context.tr('Số tiền không hợp lệ')
        : null;
  }

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    return AlertDialog(
      title: Text(context.tr('Bộ lọc nâng cao')),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final start in [true, false])
                  Row(
                    children: [
                      Expanded(
                        child: TextButton.icon(
                          onPressed: () => _pick(start),
                          icon: const Icon(Icons.calendar_today),
                          label: Text(
                            '${context.tr(start ? 'Từ ngày' : 'Đến ngày')}: '
                            '${(start ? _start : _end) == null ? context.tr('Không giới hạn') : context.date(DateTime.parse((start ? _start : _end)!))}',
                          ),
                        ),
                      ),
                      if ((start ? _start : _end) != null)
                        IconButton(
                          tooltip: context.tr('Xóa'),
                          onPressed: () => setState(() {
                            if (start) {
                              _start = null;
                            } else {
                              _end = null;
                            }
                          }),
                          icon: const Icon(Icons.clear),
                        ),
                    ],
                  ),
                if (_start != null &&
                    _end != null &&
                    _start!.compareTo(_end!) > 0)
                  Text(
                    context.tr('Ngày bắt đầu phải trước ngày kết thúc'),
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                const SizedBox(height: 8),
                TextFormField(
                  controller: _min,
                  obscureText: AmountPrivacy.hidden.value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: _amountError,
                  decoration: InputDecoration(
                    labelText: context.tr('Số tiền tối thiểu'),
                    helperText: context.amountHint,
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  controller: _max,
                  obscureText: AmountPrivacy.hidden.value,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (value) {
                    final invalid = _amountError(value);
                    if (invalid != null) return invalid;
                    final min = context.parseAmount(_min.text),
                        max = context.parseAmount(_max.text);
                    return min != null && max != null && min > max
                        ? context.tr(
                            'Số tiền tối thiểu phải nhỏ hơn hoặc bằng số tiền tối đa',
                          )
                        : null;
                  },
                  decoration: InputDecoration(
                    labelText: context.tr('Số tiền tối đa'),
                    helperText: context.amountHint,
                  ),
                ),
                const SizedBox(height: 12),
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  initialValue: _currency,
                  decoration: InputDecoration(labelText: context.tr('Tiền tệ')),
                  items: [
                    DropdownMenuItem(
                      value: null,
                      child: Text(context.tr('Tất cả tiền tệ')),
                    ),
                    ...widget.currencies.map(
                      (c) => DropdownMenuItem(value: c, child: Text(c)),
                    ),
                  ],
                  onChanged: (value) => setState(() => _currency = value),
                ),
                const SizedBox(height: 12),
                Align(
                  alignment: Alignment.centerLeft,
                  child: Text(context.tr('Lọc theo nhãn')),
                ),
                const SizedBox(height: 6),
                TagPicker(
                  tags: widget.tags,
                  selectedIds: _tagIds,
                  onChanged: (ids) => setState(() => _tagIds = ids),
                ),
                const SizedBox(height: 12),
                Text(
                  context.tr(
                    'Lọc và sắp xếp theo số tiền gốc trong ví. Chọn tiền tệ để so sánh cùng đơn vị.',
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
          child: Text(context.tr('Hủy')),
        ),
        FilledButton(
          onPressed: () {
            if (!_form.currentState!.validate()) return;
            if (_start != null &&
                _end != null &&
                _start!.compareTo(_end!) > 0) {
              return;
            }
            Navigator.pop(
              context,
              widget.filters.change({
                'startDate': _start,
                'endDate': _end,
                'currency': _currency,
                'tagIds': _tagIds.toList(),
                'minAmount': context.parseAmount(_min.text),
                'maxAmount': context.parseAmount(_max.text),
              }),
            );
          },
          child: Text(context.tr('Áp dụng')),
        ),
      ],
    );
  }
}
