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
  String? _error;
  int _generation = 0;
  final _formatter = NumberFormat('#,##0.##', 'vi_VN');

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
          _error = '$error';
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
    return DateFormat('dd/MM/yyyy')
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
        title: const Text('Xác nhận'),
        content: Text(message),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Hủy'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Xác nhận'),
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

  Widget _heading(
    String text, {
    String? action,
    VoidCallback? onPressed,
  }) => Padding(
    padding: const EdgeInsets.only(top: 20, bottom: 8),
    child: Row(
      children: [
        Expanded(
          child: Text(
            text,
            style: const TextStyle(fontSize: 19, fontWeight: FontWeight.bold),
          ),
        ),
        if (action != null)
          TextButton(onPressed: _busy ? null : onPressed, child: Text(action)),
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
        title: Text(group?.name ?? 'Chi tiết nhóm'),
        actions: [
          IconButton(
            tooltip: 'Làm mới',
            onPressed: _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
          if (group != null)
            PopupMenuButton<String>(
              enabled: !_busy,
              onSelected: (value) {
                if (value == 'invite') _form(GroupAction.invite);
                if (value == 'leave') {
                  _change(
                    'leave',
                    'Rời nhóm? Bạn cần quyết toán hết công nợ. Chủ nhóm cần chuyển quyền sở hữu trước.',
                    leave: true,
                  );
                }
                if (value == 'delete') {
                  _change(
                    '',
                    'Xóa nhóm và toàn bộ lịch sử chung? Chỉ xóa được khi công nợ và số dư các quỹ bằng 0.',
                    method: 'DELETE',
                    leave: true,
                  );
                }
              },
              itemBuilder: (_) => [
                if (manage)
                  const PopupMenuItem(
                    value: 'invite',
                    child: Text('Mời thành viên'),
                  ),
                const PopupMenuItem(value: 'leave', child: Text('Rời nhóm')),
                if (owner)
                  const PopupMenuItem(value: 'delete', child: Text('Xóa nhóm')),
              ],
            ),
        ],
      ),
      floatingActionButton: group == null
          ? null
          : FloatingActionButton.extended(
              onPressed: _busy ? null : () => _form(GroupAction.expense),
              icon: const Icon(Icons.add),
              label: const Text('Thêm chi phí'),
            ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : group == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      _error ?? 'Không thể tải nhóm',
                      textAlign: TextAlign.center,
                    ),
                    TextButton(onPressed: _load, child: const Text('Thử lại')),
                  ],
                ),
              ),
            )
          : RefreshIndicator(
              onRefresh: _load,
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 100),
                children: [
                  Text('${group.currency} • ${_role(me!.role)}'),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Đây là sổ ghi nhận chi tiêu chung. Nạp quỹ và hoàn trả không thực hiện chuyển tiền qua ngân hàng.',
                    ),
                  ),
                  _heading(
                    'Ví chung',
                    action: manage ? 'Tạo ví' : null,
                    onPressed: () => _form(GroupAction.wallet),
                  ),
                  if (group.wallets.isEmpty)
                    const Text(
                      'Chưa có ví chung. Chủ nhóm hoặc quản lý có thể tạo quỹ.',
                    ),
                  for (final wallet in group.wallets)
                    Card(
                      child: ExpansionTile(
                        leading: const Icon(
                          Icons.account_balance_wallet_outlined,
                        ),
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
                              icon: const Icon(Icons.add),
                              label: const Text('Nạp quỹ'),
                            ),
                          ),
                          for (final contribution in groupRows(
                            wallet['contributions'],
                          ))
                            ListTile(
                              dense: true,
                              title: Text(
                                '${_name(contribution['memberId'])} góp ${_money(contribution['amount'])}',
                              ),
                              subtitle: Text(_date(contribution['createdAt'])),
                            ),
                        ],
                      ),
                    ),
                  _heading(
                    'Ngân sách theo tháng',
                    action: manage ? 'Đặt ngân sách' : null,
                    onPressed: () => _form(GroupAction.budget),
                  ),
                  if (group.budgets.isEmpty)
                    const Text(
                      'Chưa có ngân sách. Tổng chi từ quỹ và khoản trả trước đều được tính vào ngân sách tháng.',
                    ),
                  for (final budget in group.budgets)
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(16),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                Expanded(
                                  child: Text(
                                    'Tháng ${budget['month']}/${budget['year']}',
                                    style: const TextStyle(
                                      fontWeight: FontWeight.bold,
                                    ),
                                  ),
                                ),
                                if (manage)
                                  IconButton(
                                    tooltip: 'Sửa ngân sách',
                                    onPressed: _busy
                                        ? null
                                        : () => _form(
                                            GroupAction.budget,
                                            resource: budget,
                                          ),
                                    icon: const Icon(
                                      Icons.edit_outlined,
                                      size: 18,
                                    ),
                                  ),
                              ],
                            ),
                            Text(
                              '${_money(budget['spentAmount'])} / ${_money(budget['limitAmount'])}',
                            ),
                            const SizedBox(height: 8),
                            LinearProgressIndicator(
                              value: (groupAmount(budget['percentage']) / 100)
                                  .clamp(0.0, 1.0),
                              color: budget['status'] == 'EXCEEDED'
                                  ? Colors.redAccent
                                  : budget['status'] == 'WARNING'
                                  ? Colors.orange
                                  : Colors.teal,
                            ),
                            const SizedBox(height: 8),
                            Text(
                              budget['status'] == 'EXCEEDED'
                                  ? 'Đã chạm hoặc vượt ngân sách'
                                  : budget['status'] == 'WARNING'
                                  ? 'Đã dùng từ 80% ngân sách'
                                  : 'Còn lại: ${_money(budget['remaining'])}',
                            ),
                          ],
                        ),
                      ),
                    ),
                  _heading('Công nợ & Quyết toán'),
                  for (final member in group.members)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        '${member.name}${member.id == me.id ? ' (Bạn)' : ''}',
                      ),
                      subtitle: Text(
                        member.balance > 0
                            ? 'Cần nhận: ${_money(member.balance)}'
                            : member.balance < 0
                            ? 'Cần trả: ${_money(-member.balance)}'
                            : 'Đã cân bằng',
                      ),
                    ),
                  if (group.suggestions.isEmpty)
                    const Text('Không có công nợ cần quyết toán.'),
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
                                child: const Text('Hoàn trả'),
                              )
                            : null,
                      ),
                    ),
                  if (group.settlements.isNotEmpty)
                    ExpansionTile(
                      tilePadding: EdgeInsets.zero,
                      title: const Text('Lịch sử hoàn trả'),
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
                  _heading('Chi phí của nhóm'),
                  if (group.expenses.isEmpty)
                    const Text(
                      'Chưa có chi phí. Thêm khoản trả trước hoặc chi từ quỹ chung.',
                    ),
                  for (final expense in group.expenses)
                    Card(
                      child: ExpansionTile(
                        title: Text('${expense['title']}'),
                        subtitle: Text(
                          '${_money(expense['amount'])} • ${_date(expense['expenseDate'], calendarDate: true)}\n${_name(expense['payerId'])} • ${expense['walletId'] == null ? 'Trả trước' : 'Chi từ quỹ chung'}',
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
                                icon: const Icon(Icons.edit_outlined),
                                label: const Text('Sửa nội dung'),
                              ),
                            ),
                        ],
                      ),
                    ),
                  _heading(
                    'Thành viên',
                    action: manage ? 'Mời' : null,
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
                            : 'Đã rời nhóm / bị thu hồi quyền',
                      ),
                      trailing: owner && member.active && member.id != me.id
                          ? PopupMenuButton<String>(
                              enabled: !_busy,
                              onSelected: (value) {
                                if (value == 'transfer') {
                                  _change(
                                    'transfer-ownership',
                                    'Chuyển quyền chủ nhóm cho ${member.name}?',
                                    body: {'memberId': member.id},
                                  );
                                }
                                if (value == 'remove') {
                                  _change(
                                    'members/${member.id}',
                                    'Thu hồi quyền truy cập nhóm của ${member.name}? Lịch sử và công nợ vẫn được giữ.',
                                    method: 'DELETE',
                                  );
                                }
                                if (value == 'MANAGER' || value == 'MEMBER') {
                                  _change(
                                    'members/${member.id}',
                                    'Đổi vai trò ${member.name} thành ${_role(value)}?',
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
                                        ? 'Đổi thành thành viên'
                                        : 'Đặt làm quản lý',
                                  ),
                                ),
                                const PopupMenuItem(
                                  value: 'transfer',
                                  child: Text('Chuyển quyền sở hữu'),
                                ),
                                const PopupMenuItem(
                                  value: 'remove',
                                  child: Text('Thu hồi quyền'),
                                ),
                              ],
                            )
                          : null,
                    ),
                  if (manage && _pending.isNotEmpty) ...[
                    _heading('Lời mời đã gửi'),
                    for (final invite in _pending)
                      ListTile(
                        contentPadding: EdgeInsets.zero,
                        title: Text('${invite['email']}'),
                        subtitle: Text(
                          'Hết hạn: ${_date(invite['expiresAt'])}',
                        ),
                        trailing: IconButton(
                          tooltip: 'Thu hồi lời mời',
                          onPressed: _busy
                              ? null
                              : () => _change(
                                  'invitations/${invite['id']}',
                                  'Thu hồi lời mời đến ${invite['email']}?',
                                  method: 'DELETE',
                                ),
                          icon: const Icon(Icons.cancel_outlined),
                        ),
                      ),
                  ],
                  _heading('Lịch sử hoạt động'),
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
    'OWNER' => 'Chủ nhóm',
    'MANAGER' => 'Quản lý',
    _ => 'Thành viên',
  };
  String _activity(dynamic action) => switch (action) {
    'INVITE_MEMBER' => 'Mời thành viên',
    'REVOKE_INVITATION' => 'Thu hồi lời mời',
    'JOIN_GROUP' => 'Tham gia nhóm',
    'ROLE_MANAGER' => 'Đặt vai trò quản lý',
    'ROLE_MEMBER' => 'Đặt vai trò thành viên',
    'TRANSFER_OWNERSHIP' => 'Chuyển quyền sở hữu',
    'LEAVE_GROUP' => 'Rời nhóm',
    'REMOVE_MEMBER' => 'Thu hồi quyền thành viên',
    'CREATE_WALLET' => 'Tạo ví chung',
    'CONTRIBUTE' => 'Nạp quỹ',
    'SET_BUDGET' => 'Đặt ngân sách',
    'CREATE_EXPENSE' => 'Thêm chi phí',
    'EDIT_EXPENSE_TITLE' => 'Sửa nội dung chi phí',
    'SETTLE' => 'Ghi nhận hoàn trả',
    _ => '$action',
  };
}
