import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

import 'package:flutter/material.dart';

import '../../data/models/group_model.dart';
import '../../data/services/group_api_service.dart';

enum GroupAction {
  create,
  invite,
  wallet,
  contribute,
  budget,
  expense,
  settle,
  editTitle,
}

Future<bool?> showGroupForm(
  BuildContext context, {
  required GroupAction action,
  GroupDetail? group,
  Map<String, dynamic>? resource,
  GroupMember? recipient,
  double? initialAmount,
}) => showDialog<bool>(
  context: context,
  barrierDismissible: false,
  builder: (_) => GroupFormDialog(
    action: action,
    group: group,
    resource: resource,
    recipient: recipient,
    initialAmount: initialAmount,
  ),
);

class GroupFormDialog extends StatefulWidget {
  final GroupAction action;
  final GroupDetail? group;
  final Map<String, dynamic>? resource;
  final GroupMember? recipient;
  final double? initialAmount;
  const GroupFormDialog({
    super.key,
    required this.action,
    this.group,
    this.resource,
    this.recipient,
    this.initialAmount,
  });
  @override
  State<GroupFormDialog> createState() => _GroupFormDialogState();
}

class _GroupFormDialogState extends State<GroupFormDialog> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _amount = TextEditingController();
  final _year = TextEditingController();
  String _currency = 'VND';
  String _source = 'personal';
  String _requestId = GroupApiService.requestId();
  DateTime _date = DateTime.now();
  int _month = DateTime.now().month;
  final Set<String> _participants = {};
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _pending;

  @override
  void initState() {
    super.initState();
    _year.text = '${DateTime.now().year}';
    _name.text = widget.action == GroupAction.editTitle
        ? '${widget.resource?['title'] ?? ''}'
        : '';
    if (widget.initialAmount != null) {
      _amount.text = widget.initialAmount!.toStringAsFixed(2);
    }
    if (widget.action == GroupAction.budget && widget.resource != null) {
      _month = widget.resource!['month'] as int;
      _year.text = '${widget.resource!['year']}';
      _amount.text = '${widget.resource!['limitAmount']}';
    }
    _participants.addAll(
      widget.group?.members.where((m) => m.active).map((m) => m.id) ?? [],
    );
  }

  @override
  void dispose() {
    _name.dispose();
    _amount.dispose();
    _year.dispose();
    super.dispose();
  }

  String get _title => switch (widget.action) {
    GroupAction.create => context.tr('Tạo nhóm'),
    GroupAction.invite => context.tr('Mời thành viên'),
    GroupAction.wallet => context.tr('Tạo ví chung'),
    GroupAction.contribute => context.tr('Ghi nhận nạp quỹ'),
    GroupAction.budget => context.tr('Ngân sách chung'),
    GroupAction.expense => context.tr('Thêm chi phí'),
    GroupAction.settle => context.tr('Ghi nhận hoàn trả'),
    GroupAction.editTitle => context.tr('Sửa nội dung chi phí'),
  };

  bool get _hasAmount => {
    GroupAction.contribute,
    GroupAction.budget,
    GroupAction.expense,
    GroupAction.settle,
  }.contains(widget.action);

  String get _route {
    final id = widget.group?.id;
    return switch (widget.action) {
      GroupAction.create => '',
      GroupAction.invite => '$id/invitations',
      GroupAction.wallet => '$id/wallets',
      GroupAction.contribute =>
        '$id/wallets/${widget.resource!['id']}/contributions',
      GroupAction.budget => '$id/budget',
      GroupAction.expense => '$id/expenses',
      GroupAction.settle => '$id/settlements',
      GroupAction.editTitle => '$id/expenses/${widget.resource!['id']}',
    };
  }

  Map<String, dynamic> _body() {
    final name = _name.text.trim();
    final amount = double.tryParse(_amount.text.trim()) ?? 0;
    return switch (widget.action) {
      GroupAction.create => {'name': name, 'currency': _currency},
      GroupAction.invite => {'email': name.toLowerCase()},
      GroupAction.wallet => {'name': name},
      GroupAction.contribute => {'amount': amount, 'requestId': _requestId},
      GroupAction.budget => {
        'limitAmount': amount,
        'month': _month,
        'year': int.parse(_year.text),
      },
      GroupAction.expense => {
        'title': name,
        'amount': amount,
        'expenseDate': DateTime.utc(
          _date.year,
          _date.month,
          _date.day,
        ).toIso8601String(),
        'requestId': _requestId,
        if (_source != 'personal') 'walletId': _source,
        if (_source == 'personal') 'memberIds': _participants.toList()..sort(),
      },
      GroupAction.settle => {
        'amount': amount,
        'toMemberId': widget.recipient!.id,
        'requestId': _requestId,
      },
      GroupAction.editTitle => {'title': name},
    };
  }

  Future<void> _save() async {
    if (_pending == null && !_form.currentState!.validate()) return;
    if (widget.action == GroupAction.expense &&
        _source == 'personal' &&
        _participants.isEmpty) {
      setState(
        () =>
            _error = context.tr('Chọn ít nhất một thành viên để chia chi phí.'),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
      _pending ??= _body();
    });
    try {
      await GroupApiService.request(
        _route,
        method: widget.action == GroupAction.budget
            ? 'PUT'
            : widget.action == GroupAction.editTitle
            ? 'PATCH'
            : 'POST',
        body: _pending,
      );
      if (mounted) Navigator.pop(context, true);
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = errorMessage(context, error);
        if (error is GroupApiException && error.status < 500) {
          _pending = null;
          _requestId = GroupApiService.requestId();
        } else {
          _error = context.tr(
            'Chưa nhận được xác nhận. Nhấn Thử lại để kiểm tra cùng yêu cầu.\n{0}',
            [errorMessage(context, error)],
          );
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _fieldGap() => const SizedBox(height: 16);

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(_title),
    content: SizedBox(
      width: 440,
      child: SingleChildScrollView(
        child: Form(
          key: _form,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (widget.action == GroupAction.invite)
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    context.tr(
                      'Lời mời có hiệu lực 7 ngày và xuất hiện trong mục Gia đình & Nhóm của tài khoản dùng email này.',
                    ),
                  ),
                ),
              if (widget.action == GroupAction.settle)
                Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    context.tr(
                      'Người nhận: {0}\nChỉ xác nhận sau khi bạn đã hoàn trả tiền.',
                      [widget.recipient!.name],
                    ),
                  ),
                ),
              if (widget.action == GroupAction.contribute)
                Text(
                  context.tr(
                    'Ví: {0}\nGhi nhận số tiền đã góp vào quỹ; giao dịch cá nhân không thay đổi.',
                    [widget.resource!['name']],
                  ),
                ),
              if ({
                GroupAction.create,
                GroupAction.invite,
                GroupAction.wallet,
                GroupAction.expense,
                GroupAction.editTitle,
              }.contains(widget.action))
                TextFormField(
                  controller: _name,
                  enabled: !_busy && _pending == null,
                  decoration: InputDecoration(
                    labelText: widget.action == GroupAction.invite
                        ? context.tr('Email thành viên')
                        : widget.action == GroupAction.expense ||
                              widget.action == GroupAction.editTitle
                        ? context.tr('Nội dung chi phí')
                        : context.tr('Tên'),
                  ),
                  maxLength: widget.action == GroupAction.invite
                      ? 254
                      : widget.action == GroupAction.expense ||
                            widget.action == GroupAction.editTitle
                      ? 200
                      : 100,
                  keyboardType: widget.action == GroupAction.invite
                      ? TextInputType.emailAddress
                      : TextInputType.text,
                  validator: (value) => value == null || value.trim().isEmpty
                      ? context.tr('Vui lòng nhập thông tin')
                      : widget.action == GroupAction.invite &&
                            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(value.trim())
                      ? context.tr('Email không hợp lệ')
                      : null,
                ),
              if (widget.action == GroupAction.create)
                DropdownButtonFormField<String>(
                  initialValue: _currency,
                  decoration: InputDecoration(
                    labelText: context.tr('Đồng tiền của nhóm'),
                  ),
                  items:
                      ['VND', 'USD', 'EUR', 'JPY', 'GBP', 'SGD', 'AUD', 'CAD']
                          .map(
                            (c) => DropdownMenuItem(value: c, child: Text(c)),
                          )
                          .toList(),
                  onChanged: _busy || _pending != null
                      ? null
                      : (value) => setState(() => _currency = value!),
                ),
              if (_hasAmount)
                _fieldGap(),
              if (_hasAmount)
                TextFormField(
                  controller: _amount,
                  enabled: !_busy && _pending == null,
                  decoration: InputDecoration(
                    labelText: context.tr('Số tiền ({0})', [
                      widget.group!.currency,
                    ]),
                    helperText: context.tr('Ví dụ: 150000 hoặc 10.50'),
                  ),
                  keyboardType: TextInputType.numberWithOptions(decimal: true),
                  validator: (value) {
                    final number = double.tryParse(value?.trim() ?? '');
                    if (number == null ||
                        !number.isFinite ||
                        number <= 0 ||
                        number > 999999999999 ||
                        !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value!.trim())) {
                      return context.tr(
                        'Nhập số dương, tối đa 2 chữ số thập phân',
                      );
                    }
                    if (widget.action == GroupAction.settle &&
                        number > widget.initialAmount!) {
                      return context.tr(
                        'Số tiền vượt quá công nợ có thể hoàn trả',
                      );
                    }
                    return null;
                  },
                ),
              if (widget.action == GroupAction.budget) ...[
                _fieldGap(),
                DropdownButtonFormField<int>(
                  initialValue: _month,
                  decoration: InputDecoration(labelText: context.tr('Tháng')),
                  items: List.generate(
                    12,
                    (i) => DropdownMenuItem(
                      value: i + 1,
                      child: Text(context.tr('Tháng {0}', [i + 1])),
                    ),
                  ),
                  onChanged: _busy || _pending != null
                      ? null
                      : (value) => setState(() => _month = value!),
                ),
                _fieldGap(),
                TextFormField(
                  controller: _year,
                  enabled: !_busy && _pending == null,
                  decoration: InputDecoration(labelText: context.tr('Năm')),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final year = int.tryParse(value ?? '');
                    return year == null || year < 2000 || year > 9999
                        ? context.tr('Năm từ 2000 đến 9999')
                        : null;
                  },
                ),
              ],
              if (widget.action == GroupAction.expense) ...[
                _fieldGap(),
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(context.tr('Ngày chi tiêu')),
                  subtitle: Text(context.date(_date)),
                  trailing: Icon(Icons.calendar_month),
                  onTap: _busy || _pending != null
                      ? null
                      : () async {
                          final picked = await showDatePicker(
                            context: context,
                            initialDate: _date,
                            firstDate: DateTime(2000),
                            lastDate: DateTime(9999),
                          );
                          if (picked != null && mounted) {
                            setState(() => _date = picked);
                          }
                        },
                ),
                _fieldGap(),
                DropdownButtonFormField<String>(
                  initialValue: _source,
                  isExpanded: true,
                  decoration: InputDecoration(
                    labelText: context.tr('Nguồn chi'),
                  ),
                  items: [
                    DropdownMenuItem(
                      value: 'personal',
                      child: Text(context.tr('Tôi trả trước — chia chi phí')),
                    ),
                    ...widget.group!.wallets.map(
                      (w) => DropdownMenuItem(
                        value: w['id'] as String,
                        child: Text(
                          context.tr('Quỹ: {0}', [w['name']]),
                          overflow: TextOverflow.ellipsis,
                        ),
                      ),
                    ),
                  ],
                  onChanged: _busy || _pending != null
                      ? null
                      : (value) => setState(() => _source = value!),
                ),
                if (_source == 'personal') ...[
                  Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      context.tr('Chia đều cho các thành viên đã chọn:'),
                    ),
                  ),
                  for (final member in widget.group!.members.where(
                    (m) => m.active,
                  ))
                    CheckboxListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(member.name),
                      value: _participants.contains(member.id),
                      onChanged: _busy || _pending != null
                          ? null
                          : (value) => setState(() {
                              if (value!) {
                                _participants.add(member.id);
                              } else {
                                _participants.remove(member.id);
                              }
                            }),
                    ),
                ] else
                  Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      context.tr(
                        'Chi từ quỹ chung được tính vào ngân sách, không phát sinh công nợ cá nhân.',
                      ),
                    ),
                  ),
              ],
              if (_error != null)
                Padding(
                  padding: EdgeInsets.only(top: 12),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ),
    ),
    actions: [
      TextButton(
        onPressed: _busy ? null : () => Navigator.pop(context, false),
        child: Text(context.tr('Đóng')),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: _busy
            ? SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(
                _pending == null ? context.tr('Lưu') : context.tr('Thử lại'),
              ),
      ),
    ],
  );
}
