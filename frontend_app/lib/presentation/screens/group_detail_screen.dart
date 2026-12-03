import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/services/amount_privacy.dart';
import '../../data/models/group_model.dart';
import '../../data/services/group_api_service.dart';
import '../widgets/group_form_dialog.dart';

class GroupDetailScreen extends StatefulWidget {
  final String groupId;
  final String userId;
  const GroupDetailScreen({
    super.key,
    required this.groupId,
    required this.userId,
  });
  @override
  State<GroupDetailScreen> createState() => _GroupDetailScreenState();
}

class _GroupDetailScreenState extends State<GroupDetailScreen>
    with WidgetsBindingObserver {
  GroupDetail? _group;
  List<Map<String, dynamic>> _pending = [];
  bool _loading = true;
  bool _busy = false;
  Object? _error;
  int _generation = 0;
  NumberFormat get _formatter => NumberFormat('#,##0.##', context.formatLocale);

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _load();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _load();
  }

  Future<void> _load() async {
    final generation = ++_generation;
    try {
      final group = GroupDetail.fromJson(
        await GroupApiService.request(widget.groupId) as Map<String, dynamic>,
      );
      final role = group.me(widget.userId).role;
      final pending = role == 'OWNER' || role == 'MANAGER'
          ? groupRows(await GroupApiService.request('${group.id}/invitations'))
          : <Map<String, dynamic>>[];
      if (!mounted || generation != _generation) return;
      setState(() {
        _group = group;
        _pending = pending;
        _error = null;
        _loading = false;
      });
    } catch (error) {
      if (mounted && generation == _generation) {
        setState(() {
          _group = null;
          _pending = [];
          _error = error;
          _loading = false;
        });
      }
    }
  }

  String _money(dynamic value) =>
      '${AmountPrivacy.format(_formatter, groupAmount(value))} ${_group!.currency}';
  String _name(dynamic id) => _group!.member(id as String).name;
  String _date(dynamic value, {bool calendarDate = false}) {
    final date = DateTime.parse('$value');
    return DateFormat.yMd(context.formatLocale)
        .format(calendarDate ? date : date.toLocal());
  }

  Future<void> _form(
    GroupAction action, {
    Map<String, dynamic>? resource,
    GroupMember? recipient,
    double? amount,
  }) async {
    if (await showGroupForm(
          context,
          action: action,
          group: _group,
          resource: resource,
          recipient: recipient,
          initialAmount: amount,
        ) ==
        true) {
      await _load();
    }
  }

  Future<void> _change(
    String route,
    String message, {
    String method = 'POST',
    Map<String, dynamic>? body,
    bool leave = false,
  }) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(context.tr('Xác nhận')),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: Text(context.tr('Hủy')),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: Text(context.tr('Xác nhận')),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() => _busy = true);
    try {
      await GroupApiService.request(
        '${widget.groupId}${route.isEmpty ? '' : '/$route'}',
        method: method,
        body: body,
      );
      if (!mounted) return;
      if (leave) {
        Navigator.pop(context);
      } else {
        await _load();
      }
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text('$error')));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Widget _heading(String text, {String? action, VoidCallback? onPressed}) =>
      Padding(
        padding: EdgeInsets.only(top: 20, bottom: 8),
        child: Row(
          children: [
            Expanded(
              child: Text(
                text,
                style: TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
              ),
            ),
            if (action != null)
              TextButton(
                onPressed: _busy ? null : onPressed,
                child: Text(action),
              ),
          ],
        ),
      );

  @override
  Widget build(BuildContext context) {
    AmountPrivacy.watch(context);
    final group = _group;
    final me = group?.me(widget.userId);
    final owner = me?.role == 'OWNER';
    final manage = owner || me?.role == 'MANAGER';
    return Scaffold(
      appBar: AppBar(
        title: Text(group?.name ?? context.tr('Chi tiết nhóm')),
        actions: [
          IconButton(
            tooltip: context.tr('Làm mới'),
            onPressed: _busy ? null : _load,
            icon: Icon(Icons.refresh),
          ),
          if (group != null)
            PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: (value) {
                if (value == 'invite') _form(GroupAction.invite);
                if (value == 'leave') {
                  _change(
                    'leave',
                    context.tr(
                      'Rời nhóm? Bạn cần quyết toán hết công nợ. Chủ nhóm cần chuyển quyền sở hữu trước.',
                    ),
                    leave: true,
                  );
                }
                if (value == 'delete') {
                  _change(
                    '',
                    context.tr(
                      'Xóa nhóm và toàn bộ lịch sử chung? Chỉ xóa được khi công nợ và số dư các quỹ bằng 0.',
                    ),
                    method: 'DELETE',
                    leave: true,
                  );
                }
              },
              itemBuilder: (_) => [
                if (manage)
                  PopupMenuItem(
                    value: 'invite',
                    child: Text(context.tr('Mời thành viên')),
                  ),
                PopupMenuItem(
                  value: 'leave',
                  child: Text(context.tr('Rời nhóm')),
                ),
                if (owner)
                  PopupMenuItem(
                    value: 'delete',
                    child: Text(context.tr('Xóa nhóm')),
                  ),
              ],
            ),
        ],
      ),
      floatingActionButton: group == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : () => _form(GroupAction.expense),
              icon: Icon(Icons.add),
              label: Text(context.tr('Thêm chi phí')),
            ),
      body: _loading
          ? Center(child: CircularProgressIndicator())
          : group == null
          ? Center(
              child: Padding(
                padding: EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error == null
                          ? context.tr('Không thể tải nhóm')
                          : errorMessage(context, _error!),
                      textAlign: TextAlign.center,
                    ),
                    TextButton(
                      onPressed: _load,
                      child: Text(context.tr('Thử lại')),
                    ),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: EdgeInsets.fromLTRB(16, 8, 16, 100),
                children: [
                  Text('${group.currency} • ${_role(me!.role)}'),
                  Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      context.tr(
                        'Đây là sổ ghi nhận chi tiêu chung. Nạp quỹ và hoàn trả không thực hiện chuyển tiền qua ngân hàng.',
                      ),
                    ),
                  ),
                  _heading(
                    context.tr('Ví chung'),
                    action: manage ? context.tr('Tạo ví') : null,
                    onPressed: () => _form(GroupAction.wallet),
                  ),
                  if (group.wallets.isEmpty)
                    Text(
                      context.tr(
                        'Chưa có ví chung. Chủ nhóm hoặc quản lý có thể tạo quỹ.',
                      ),
                    ),
                  for (final wallet in group.wallets)
                    Card(
                      child: ExpansionTile(
                        leading: Icon(Icons.account_balance_wallet_outlined),
                        title: Text('${wallet['name']}'),
                        subtitle: Text(_money(wallet['balance'])),
                        children: [
                          Align(
                            alignment: Alignment.centerRight,
                            child: TextButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _form(
                                      GroupAction.contribute,
                                      resource: wallet,
                                    ),
                              icon: Icon(Icons.add),
                              label: Text(context.tr('Nạp quỹ')),
                            ),
                          ),
                          for (final contribution in groupRows(
                            wallet['contributions'],
                          ))
                            ListTile(
                              dense: true,
                              title: Text(
                                context.tr('{0} góp {1}', [
                                  _name(contribution['memberId']),
                                  _money(contribution['amount']),
                                ]),
                              ),
                              subtitle: Text(_date(contribution['createdAt'])),
                            ),
                        ],
                      ),
                    ),
                  _heading(
                    context.tr('Ngân sách theo tháng'),
                    action: manage ? context.tr('Đặt ngân sách') : null,
                    onPressed: () => _form(GroupAction.budget),
                  ),
                  if (group.budgets.isEmpty)
                    Text(
                      context.tr(
                        'Chưa có ngân sách. Tổng chi từ quỹ và khoản trả trước đều được tính vào ngân sách tháng.',
                      ),
                    ),
                  for (final budget in group.budgets)
                    Card(
                      child: Padding(
                        padding: EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    context.tr('Tháng {0}/{1}', [
                                      budget['month'],
                                      budget['year'],
                                    ]),
                                    style: TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (manage)
                                  IconButton(
                                    tooltip: context.tr('Sửa ngân sách'),
                                    onPressed: _busy
                                        ? null
                                        : () => _form(
                                            GroupAction.budget,
                                            resource: budget,
                                          ),
                                    icon: Icon(Icons.edit_outlined, size: 18),
                                  ),
                              ],
                            ),
                            Text(
                              '${_money(budget['spentAmount'])} / ${_money(budget['limitAmount'])}',
                            ),
                            SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: (groupAmount(budget['percentage']) / 100)
                                  .clamp(0.0, 1.0),
                              color: budget['status'] == 'EXCEEDED'
                                  ? Colors.redAccent
                                  : budget['status'] == 'WARNING'
                                  ? Colors.orange
                                  : Colors.teal,
                            ),
                            SizedBox(height: 8),
                            Text(
                              budget['status'] == 'EXCEEDED'
                                  ? context.tr('Đã chạm hoặc vượt ngân sách')
                                  : budget['status'] == 'WARNING'
                                  ? context.tr('Đã dùng từ 80% ngân sách')
                                  : context.tr('Còn lại: {0}', [
                                      _money(budget['remaining']),
                                    ]),
                            ),
                          ],
                        ),
                      ),
                    ),
                  _heading(context.tr('Công nợ & Quyết toán')),
                  for (final member in group.members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${member.name}${member.id == me.id ? context.tr(' (Bạn)') : ''}',
                      ),
                      subtitle: Text(
                        member.balance > 0
                            ? context.tr('Cần nhận: {0}', [
                                _money(member.balance),
                              ])
                            : member.balance < 0
                            ? context.tr('Cần trả: {0}', [
                                _money(-member.balance),
                              ])
                            : context.tr('Đã cân bằng'),
                      ),
                    ),
                  if (group.suggestions.isEmpty)
                    Text(context.tr('Không có công nợ cần quyết toán.')),
                  for (final suggestion in group.suggestions)
                    Card(
                      child: ListTile(
                        title: Text(
                          '${_name(suggestion['fromMemberId'])} → ${_name(suggestion['toMemberId'])}',
                        ),
                        subtitle: Text(_money(suggestion['amount'])),
                        trailing: suggestion['fromMemberId'] == me.id
                            ? TextButton(
                                onPressed: _busy
                                    ? null
                                    : () => _form(
                                        GroupAction.settle,
                                        recipient: group.member(
                                          suggestion['toMemberId'],
                                        ),
                                        amount: groupAmount(
                                          suggestion['amount'],
                                        ),
                                      ),
                                child: Text(context.tr('Hoàn trả')),
                              )
                            : null,
                      ),
                    ),
                  if (group.settlements.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: Text(context.tr('Lịch sử hoàn trả')),
                      children: [
                        for (final payment in group.settlements.reversed)
                          ListTile(
                            title: Text(
                              '${_name(payment['fromMemberId'])} → ${_name(payment['toMemberId'])}',
                            ),
                            subtitle: Text(
                              '${_money(payment['amount'])} • ${_date(payment['createdAt'])}',
                            ),
                          ),
                      ],
                    ),
                  _heading(context.tr('Chi phí của nhóm')),
                  if (group.expenses.isEmpty)
                    Text(
                      context.tr(
                        'Chưa có chi phí. Thêm khoản trả trước hoặc chi từ quỹ chung.',
                      ),
                    ),
                  for (final expense in group.expenses)
                    Card(
                      child: ExpansionTile(
                        title: Text('${expense['title']}'),
                        subtitle: Text(
                          '${_money(expense['amount'])} • ${_date(expense['expenseDate'], calendarDate: true)}\n${_name(expense['payerId'])} • ${expense['walletId'] == null ? context.tr('Trả trước') : context.tr('Chi từ quỹ chung')}',
                        ),
                        children: [
                          for (final share in groupRows(expense['shares']))
                            ListTile(
                              dense: true,
                              title: Text(_name(share['memberId'])),
                              trailing: Text(_money(share['amount'])),
                            ),
                          if (manage || expense['payerId'] == me.id)
                            Align(
                              alignment: Alignment.centerRight,
                              child: TextButton.icon(
                                onPressed: _busy
                                    ? null
                                    : () => _form(
                                        GroupAction.editTitle,
                                        resource: expense,
                                      ),
                                icon: Icon(Icons.edit_outlined),
                                label: Text(context.tr('Sửa nội dung')),
                              ),
                            ),
                        ],
                      ),
                    ),
                  _heading(
                    context.tr('Thành viên'),
                    action: manage ? context.tr('Mời') : null,
                    onPressed: () => _form(GroupAction.invite),
                  ),
                  for (final member in group.members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      leading: Icon(
                        member.active
                            ? Icons.person_outline
                            : Icons.person_off_outlined,
                      ),
                      title: Text(member.name),
                      subtitle: Text(
                        member.active
                            ? _role(member.role)
                            : context.tr('Đã rời nhóm / bị thu hồi quyền'),
                      ),
                      trailing: owner && member.active && member.id != me.id
                          ? PopupMenuButton<String>(
                              enabled: !_busy,
                              onSelected: (value) {
                                if (value == 'transfer') {
                                  _change(
                                    'transfer-ownership',
                                    context.tr(
                                      'Chuyển quyền chủ nhóm cho {0}?',
                                      [member.name],
                                    ),
                                    body: {'memberId': member.id},
                                  );
                                }
                                if (value == 'remove') {
                                  _change(
                                    'members/${member.id}',
                                    context.tr(
                                      'Thu hồi quyền truy cập nhóm của {0}? Lịch sử và công nợ vẫn được giữ.',
                                      [member.name],
                                    ),
                                    method: 'DELETE',
                                  );
                                }
                                if (value == 'MANAGER' || value == 'MEMBER') {
                                  _change(
                                    'members/${member.id}',
                                    context.tr('Đổi vai trò {0} thành {1}?', [
                                      member.name,
                                      _role(value),
                                    ]),
                                    method: 'PATCH',
                                    body: {'role': value},
                                  );
                                }
                              },
                              itemBuilder: (_) => [
                                PopupMenuItem(
                                  value: member.role == 'MANAGER'
                                      ? 'MEMBER'
                                      : 'MANAGER',
                                  child: Text(
                                    member.role == 'MANAGER'
                                        ? context.tr('Đổi thành thành viên')
                                        : context.tr('Đặt làm quản lý'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'transfer',
                                  child: Text(
                                    context.tr('Chuyển quyền sở hữu'),
                                  ),
                                ),
                                PopupMenuItem(
                                  value: 'remove',
                                  child: Text(context.tr('Thu hồi quyền')),
                                ),
                              ],
                            )
                          : null,
                    ),
                  if (manage && _pending.isNotEmpty) ...[
                    _heading(context.tr('Lời mời đã gửi')),
                    for (final invite in _pending)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${invite['email']}'),
                        subtitle: Text(
                          context.tr('Hết hạn: {0}', [
                            _date(invite['expiresAt']),
                          ]),
                        ),
                        trailing: IconButton(
                          tooltip: context.tr('Thu hồi lời mời'),
                          onPressed: _busy
                              ? null
                              : () => _change(
                                  'invitations/${invite['id']}',
                                  context.tr('Thu hồi lời mời đến {0}?', [
                                    invite['email'],
                                  ]),
                                  method: 'DELETE',
                                ),
                          icon: Icon(Icons.cancel_outlined),
                        ),
                      ),
                  ],
                  _heading(context.tr('Lịch sử hoạt động')),
                  for (final activity in group.activities)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      dense: true,
                      title: Text(
                        '${activity['actorName']} • ${_activity(activity['action'])}',
                      ),
                      subtitle: Text(_date(activity['createdAt'])),
                    ),
                ],
              ),
            ),
    );
  }

  String _role(String role) => switch (role) {
    'OWNER' => context.tr('Chủ nhóm'),
    'MANAGER' => context.tr('Quản lý'),
    _ => context.tr('Thành viên'),
  };
  String _activity(dynamic action) => switch (action) {
    'INVITE_MEMBER' => context.tr('Mời thành viên'),
    'REVOKE_INVITATION' => context.tr('Thu hồi lời mời'),
    'JOIN_GROUP' => context.tr('Tham gia nhóm'),
    'ROLE_MANAGER' => context.tr('Đặt vai trò quản lý'),
    'ROLE_MEMBER' => context.tr('Đặt vai trò thành viên'),
    'TRANSFER_OWNERSHIP' => context.tr('Chuyển quyền sở hữu'),
    'LEAVE_GROUP' => context.tr('Rời nhóm'),
    'REMOVE_MEMBER' => context.tr('Thu hồi quyền thành viên'),
    'CREATE_WALLET' => context.tr('Tạo ví chung'),
    'CONTRIBUTE' => context.tr('Nạp quỹ'),
    'SET_BUDGET' => context.tr('Đặt ngân sách'),
    'CREATE_EXPENSE' => context.tr('Thêm chi phí'),
    'EDIT_EXPENSE_TITLE' => context.tr('Sửa nội dung chi phí'),
    'SETTLE' => context.tr('Ghi nhận hoàn trả'),
    _ => '$action',
  };
}
