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
    GroupAction.create => 'Tạo nhóm',
    GroupAction.invite => 'Mời thành viên',
    GroupAction.wallet => 'Tạo ví chung',
    GroupAction.contribute => 'Ghi nhận nạp quỹ',
    GroupAction.budget => 'Ngân sách chung',
    GroupAction.expense => 'Thêm chi phí',
    GroupAction.settle => 'Ghi nhận hoàn trả',
    GroupAction.editTitle => 'Sửa nội dung chi phí',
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
      setState(() => _error = 'Chọn ít nhất một thành viên để chia chi phí.');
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
        _error = '$error';
        if (error is GroupApiException && error.status < 500) {
          _pending = null;
          _requestId = GroupApiService.requestId();
        } else {
          _error =
              'Chưa nhận được xác nhận. Nhấn Thử lại để kiểm tra cùng yêu cầu.\n$error';
        }
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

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
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Lời mời có hiệu lực 7 ngày và xuất hiện trong mục Gia đình & Nhóm của tài khoản dùng email này.',
                  ),
                ),
              if (widget.action == GroupAction.settle)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(
                    'Người nhận: ${widget.recipient!.name}\nChỉ xác nhận sau khi bạn đã hoàn trả tiền.',
                  ),
                ),
              if (widget.action == GroupAction.contribute)
                Text(
                  'Ví: ${widget.resource!['name']}\nGhi nhận số tiền đã góp vào quỹ; giao dịch cá nhân không thay đổi.',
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
                        ? 'Email thành viên'
                        : widget.action == GroupAction.expense ||
                              widget.action == GroupAction.editTitle
                        ? 'Nội dung chi phí'
                        : 'Tên',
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
                      ? 'Vui lòng nhập thông tin'
                      : widget.action == GroupAction.invite &&
                            !RegExp(r'^[^\s@]+@[^\s@]+\.[^\s@]+$')
                                .hasMatch(value.trim())
                      ? 'Email không hợp lệ'
                      : null,
                ),
              if (widget.action == GroupAction.create)
                DropdownButtonFormField<String>(
                  initialValue: _currency,
                  decoration: const InputDecoration(
                    labelText: 'Đồng tiền của nhóm',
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
                TextFormField(
                  controller: _amount,
                  enabled: !_busy && _pending == null,
                  decoration: InputDecoration(
                    labelText: 'Số tiền (${widget.group!.currency})',
                    helperText: 'Ví dụ: 150000 hoặc 10.50',
                  ),
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  validator: (value) {
                    final number = double.tryParse(value?.trim() ?? '');
                    if (number == null ||
                        !number.isFinite ||
                        number <= 0 ||
                        number > 999999999999 ||
                        !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(value!.trim())) {
                      return 'Nhập số dương, tối đa 2 chữ số thập phân';
                    }
                    if (widget.action == GroupAction.settle &&
                        number > widget.initialAmount!) {
                      return 'Số tiền vượt quá công nợ có thể hoàn trả';
                    }
                    return null;
                  },
                ),
              if (widget.action == GroupAction.budget) ...[
                DropdownButtonFormField<int>(
                  initialValue: _month,
                  decoration: const InputDecoration(labelText: 'Tháng'),
                  items: List.generate(
                    12,
                    (i) => DropdownMenuItem(
                      value: i + 1,
                      child: Text('Tháng ${i + 1}'),
                    ),
                  ),
                  onChanged: _busy || _pending != null
                      ? null
                      : (value) => setState(() => _month = value!),
                ),
                TextFormField(
                  controller: _year,
                  enabled: !_busy && _pending == null,
                  decoration: const InputDecoration(labelText: 'Năm'),
                  keyboardType: TextInputType.number,
                  validator: (value) {
                    final year = int.tryParse(value ?? '');
                    return year == null || year < 2000 || year > 9999
                        ? 'Năm từ 2000 đến 9999'
                        : null;
                  },
                ),
              ],
              if (widget.action == GroupAction.expense) ...[
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Ngày chi tiêu'),
                  subtitle: Text('${_date.day}/${_date.month}/${_date.year}'),
                  trailing: const Icon(Icons.calendar_month),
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
                DropdownButtonFormField<String>(
                  initialValue: _source,
                  isExpanded: true,
                  decoration: const InputDecoration(labelText: 'Nguồn chi'),
                  items: [
                    const DropdownMenuItem(
                      value: 'personal',
                      child: Text('Tôi trả trước — chia chi phí'),
                    ),
                    ...widget.group!.wallets.map(
                      (w) => DropdownMenuItem(
                        value: w['id'] as String,
                        child: Text(
                          'Quỹ: ${w['name']}',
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
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text('Chia đều cho các thành viên đã chọn:'),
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
                  const Padding(
                    padding: EdgeInsets.only(top: 12),
                    child: Text(
                      'Chi từ quỹ chung được tính vào ngân sách, không phát sinh công nợ cá nhân.',
                    ),
                  ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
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
        child: const Text('Đóng'),
      ),
      FilledButton(
        onPressed: _busy ? null : _save,
        child: _busy
            ? const SizedBox(
                width: 20,
                height: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(_pending == null ? 'Lưu' : 'Thử lại'),
      ),
    ],
  );
}
