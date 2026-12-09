import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../../core/notifications/notification_coordinator.dart';
import '../../core/services/amount_privacy.dart';
import '../../data/services/notification_api_service.dart';
import 'debts_loans_screen.dart';
import 'recurring_transactions_screen.dart';

Map<String, String> notificationCategoryLabels(BuildContext context) => {
  'ENTRY': context.tr('Ghi chép thu chi'),
  'BILL': context.tr('Hóa đơn / đăng ký'),
  'DEBT': context.tr('Nợ / cho vay đến hạn'),
  'RECURRING': context.tr('Giao dịch định kỳ'),
  'BUDGET': context.tr('Ngân sách'),
};

class NotificationsScreen extends StatefulWidget {
  const NotificationsScreen({super.key, required this.userId});
  final String userId;
  @override
  State<NotificationsScreen> createState() => _NotificationsScreenState();
}

class _NotificationsScreenState extends State<NotificationsScreen> {
  Map<String, dynamic>? _settings;
  List<dynamic> _items = [], _reminders = [];
  final _zone = TextEditingController();
  bool _busy = false;
  String? _error, _cursor;
  final _coordinator = NotificationCoordinator.shared;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _zone.dispose();
    super.dispose();
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    final settings = await NotificationApiService.request('settings') as Map;
    final inbox = await NotificationApiService.request('inbox') as Map;
    final reminders = await NotificationApiService.request('reminders') as List;
    if (!mounted) return;
    setState(() {
      _settings = Map<String, dynamic>.from(settings);
      _zone.text = settings['timeZone'] as String;
      _items = inbox['items'] as List;
      _cursor = inbox['nextCursor'] as String?;
      _reminders = reminders;
      _coordinator.unread.value = inbox['unreadCount'] as int? ?? 0;
    });
  });
  String _time(int minute) =>
      '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
  Widget _toggle(String key, String title) => SwitchListTile(
    title: Text(title),
    value: _settings![key] == true,
    onChanged: _busy
        ? null
        : (value) => setState(() => _settings![key] = value),
  );
  Widget _timePicker(String key, String title) => ListTile(
    title: Text(title),
    subtitle: Text(_time(_settings![key] as int)),
    trailing: Icon(Icons.schedule),
    onTap: _busy
        ? null
        : () async {
            final minute = _settings![key] as int;
            final value = await showTimePicker(
              context: context,
              initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60),
            );
            if (value != null && mounted) {
              setState(() => _settings![key] = value.hour * 60 + value.minute);
            }
          },
  );

  Future<void> _edit([Map<String, dynamic>? reminder]) async {
    await Navigator.push(
      context,
      MaterialPageRoute(
        builder: (_) => ReminderEditorScreen(initial: reminder),
      ),
    );
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return DefaultTabController(
      length: 3,
      child: Scaffold(
        appBar: AppBar(
          title: Text(context.tr('Thông báo và lịch nhắc')),
          bottom: TabBar(
            tabs: [
              Tab(text: context.tr('Hộp tin')),
              Tab(text: context.tr('Hóa đơn')),
              Tab(text: context.tr('Cài đặt')),
            ],
          ),
        ),
        body: Column(
          children: [
            if (_busy) LinearProgressIndicator(),
            if (_error != null)
              Padding(
                padding: EdgeInsets.all(12),
                child: Text(_error!, style: TextStyle(color: Colors.redAccent)),
              ),
            Expanded(
              child: TabBarView(
                children: [
                  RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: EdgeInsets.all(16),
                      children: [
                        Align(
                          alignment: Alignment.centerRight,
                          child: TextButton(
                            onPressed: _busy
                                ? null
                                : () => _run(() async {
                                    await NotificationApiService.request(
                                      'read-all',
                                      method: 'POST',
                                    );
                                    await _coordinator.sync();
                                    final inbox =
                                        await NotificationApiService.request(
                                          'inbox',
                                        ) as Map;
                                    if (mounted) {
                                      setState(() {
                                        _items = inbox['items'] as List;
                                        _coordinator.unread.value =
                                            inbox['unreadCount'] as int? ?? 0;
                                      });
                                    }
                                  }),
                            child: Text(context.tr('Đánh dấu tất cả đã đọc')),
                          ),
                        ),
                        if (_items.isEmpty && !_busy)
                          Padding(
                            padding: EdgeInsets.all(24),
                            child: Text(
                              context.tr(
                                'Chưa có thông báo. Bạn có thể tạo lịch hóa đơn hoặc bật lời nhắc ghi chép.',
                              ),
                            ),
                          ),
                        for (final raw in _items)
                          Card(
                            child: ListTile(
                              leading: Icon(
                                raw['readAt'] == null
                                    ? Icons.notifications_active
                                    : Icons.notifications_none,
                              ),
                              title: Text(
                                raw['title'] as String? ?? 'Finance Manager',
                              ),
                              subtitle: Text(
                                '${notificationCategoryLabels(context)[raw['category']] ?? ''}\n${DateFormat.yMd(context.formatLocale).add_Hm().format(DateTime.parse(raw['scheduledFor'] as String).toLocal())}',
                              ),
                              trailing: Icon(Icons.chevron_right),
                              onTap: () => _coordinator.receiveTap({
                                'eventKey': raw['eventKey'],
                                'userId': widget.userId,
                              }),
                            ),
                          ),
                        if (_cursor != null)
                          TextButton(
                            onPressed: _busy
                                ? null
                                : () => _run(() async {
                                    final next =
                                        await NotificationApiService.request(
                                          'inbox?cursor=$_cursor',
                                        ) as Map;
                                    if (mounted) {
                                      setState(() {
                                        _items = [
                                          ..._items,
                                          ...next['items'] as List,
                                        ];
                                        _cursor = next['nextCursor'] as String?;
                                      });
                                    }
                                  }),
                            child: Text(context.tr('Tải thêm')),
                          ),
                      ],
                    ),
                  ),
                  ListView(
                    padding: EdgeInsets.all(16),
                    children: [
                      FilledButton.icon(
                        onPressed: _busy ? null : () => _edit(),
                        icon: Icon(Icons.add),
                        label: Text(context.tr('Thêm lịch hóa đơn / đăng ký')),
                      ),
                      Padding(
                        padding: EdgeInsets.symmetric(vertical: 12),
                        child: Text(
                          context.tr(
                            'Lịch nhắc không tự thanh toán và không tạo giao dịch. Đổi lịch, tạm dừng hoặc xóa lời nhắc tại đây.',
                          ),
                        ),
                      ),
                      for (final raw in _reminders)
                        Card(
                          child: ListTile(
                            leading: Icon(
                              raw['enabled'] == true
                                  ? Icons.event_available
                                  : Icons.pause_circle_outline,
                            ),
                            title: Text(
                              hidden
                                  ? context.tr('Hóa đơn / đăng ký')
                                  : raw['title'] as String,
                            ),
                            subtitle: Text(
                              '${raw['startDate']} ${_time(raw['minute'] as int)} · ${reminderFrequencyLabels(context)[raw['frequency']]}${raw['amount'] == null ? '' : '\n${AmountPrivacy.format(NumberFormat('#,##0.##', context.formatLocale), raw['amount'] as num)} ${raw['currency']}'}',
                            ),
                            onTap: () =>
                                _edit(Map<String, dynamic>.from(raw as Map)),
                          ),
                        ),
                    ],
                  ),
                  _settings == null
                      ? Center(
                          child: TextButton(
                            onPressed: _load,
                            child: Text(context.tr('Tải cài đặt')),
                          ),
                        )
                      : ListView(
                          padding: EdgeInsets.all(16),
                          children: [
                            Text(
                              context.tr('Quyền thông báo: {0}', [
                                permissionLabels(
                                      context,
                                    )[_coordinator.permissionState] ??
                                    _coordinator.permissionState,
                              ]),
                            ),
                            if (_coordinator.statusMessage != null)
                              Text(_coordinator.statusMessage!),
                            TextButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () => _run(() async {
                                      await _coordinator.requestPermission();
                                      if (mounted) setState(() {});
                                    }),
                              icon: Icon(Icons.notifications),
                              label: Text(
                                context.tr('Cho phép thông báo trên thiết bị'),
                              ),
                            ),
                            Text(
                              context.tr(
                                'Nếu đã từ chối, bạn có thể bật lại trong cài đặt của hệ điều hành/trình duyệt. Hộp tin vẫn dùng được khi không cấp quyền.',
                              ),
                            ),
                            _toggle('enabled', context.tr('Bật thông báo')),
                            _toggle(
                              'entryEnabled',
                              context.tr(
                                'Nhắc ghi chép nếu ngày đó chưa có giao dịch',
                              ),
                            ),
                            _timePicker(
                              'entryMinute',
                              context.tr('Giờ nhắc ghi chép'),
                            ),
                            _toggle(
                              'billsEnabled',
                              context.tr('Nhắc hóa đơn / đăng ký'),
                            ),
                            _toggle(
                              'debtsEnabled',
                              context.tr(
                                'Nhắc nợ / cho vay lúc 09:00 ngày đến hạn',
                              ),
                            ),
                            _toggle(
                              'recurringEnabled',
                              context.tr(
                                'Nhắc trước giao dịch định kỳ một giờ',
                              ),
                            ),
                            _toggle(
                              'budgetEnabled',
                              context.tr('Cảnh báo ngân sách 80% / 100%'),
                            ),
                            _toggle('quietEnabled', context.tr('Giờ yên lặng')),
                            _timePicker(
                              'quietStart',
                              context.tr('Bắt đầu yên lặng'),
                            ),
                            _timePicker(
                              'quietEnd',
                              context.tr('Kết thúc yên lặng'),
                            ),
                            Text(
                              context.tr(
                                'Lời nhắc rơi vào giờ yên lặng được dời tới giờ kết thúc. Nội dung ngoài ứng dụng luôn ẩn số tiền và tên riêng.',
                              ),
                            ),
                            _toggle(
                              'followDeviceTimeZone',
                              context.tr('Theo múi giờ thiết bị'),
                            ),
                            TextField(
                              controller: _zone,
                              enabled:
                                  !_busy &&
                                  _settings!['followDeviceTimeZone'] != true,
                              decoration: InputDecoration(
                                labelText: context.tr('Múi giờ IANA'),
                                hintText: 'Asia/Ho_Chi_Minh',
                              ),
                            ),
                            SizedBox(height: 12),
                            FilledButton(
                              onPressed: _busy
                                  ? null
                                  : () => _run(() async {
                                      const keys = [
                                        'revision',
                                        'enabled',
                                        'timeZone',
                                        'followDeviceTimeZone',
                                        'quietEnabled',
                                        'quietStart',
                                        'quietEnd',
                                        'entryEnabled',
                                        'entryMinute',
                                        'billsEnabled',
                                        'debtsEnabled',
                                        'recurringEnabled',
                                        'budgetEnabled',
                                      ];
                                      final body = {
                                        for (final key in keys)
                                          key: _settings![key],
                                      };
                                      if (_settings!['followDeviceTimeZone'] !=
                                          true) {
                                        body['timeZone'] = _zone.text.trim();
                                      }
                                      await _coordinator.beforeMutation();
                                      final saved =
                                          await NotificationApiService.request(
                                            'settings',
                                            method: 'PUT',
                                            body: body,
                                          ) as Map;
                                      await _coordinator.forceSync();
                                      if (mounted) {
                                        setState(() {
                                          _settings = Map<String, dynamic>.from(
                                            saved,
                                          );
                                          _zone.text =
                                              saved['timeZone'] as String;
                                        });
                                      }
                                    }),
                              child: Text(
                                context.tr('Lưu cài đặt và cập nhật lịch nhắc'),
                              ),
                            ),
                            SizedBox(height: 20),
                            Text(
                              context.tr(
                                'Lịch local được chuẩn bị tối đa 48 lần nhắc trong 30 ngày. Mở ứng dụng định kỳ để đồng bộ thay đổi và lịch mới. Push và lời nhắc khi ứng dụng đóng còn phụ thuộc khả năng thiết bị và quyền đã cấp.',
                              ),
                            ),
                          ],
                        ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

Map<String, String> permissionLabels(BuildContext context) => {
  'granted': context.tr('Đã cho phép'),
  'provisional': context.tr('Cho phép tạm thời'),
  'denied': context.tr('Đã từ chối'),
  'notDetermined': context.tr('Chưa cấp quyền'),
  'unsupported': context.tr('Không hỗ trợ'),
};
Map<String, String> reminderFrequencyLabels(BuildContext context) => {
  'ONCE': context.tr('Một lần'),
  'DAILY': context.tr('Hằng ngày'),
  'WEEKLY': context.tr('Hằng tuần'),
  'MONTHLY': context.tr('Hằng tháng'),
  'YEARLY': context.tr('Hằng năm'),
};

class ReminderEditorScreen extends StatefulWidget {
  const ReminderEditorScreen({super.key, this.initial});
  final Map<String, dynamic>? initial;
  @override
  State<ReminderEditorScreen> createState() => _ReminderEditorScreenState();
}

class _ReminderEditorScreenState extends State<ReminderEditorScreen> {
  final _title = TextEditingController(), _amount = TextEditingController();
  late final String _id =
      widget.initial?['id'] as String? ?? notificationUuid();
  late DateTime _date = widget.initial == null
      ? DateTime.now().add(Duration(days: 1))
      : DateTime.parse(widget.initial!['startDate'] as String);
  late int _minute = widget.initial?['minute'] as int? ?? 9 * 60;
  late String _frequency = widget.initial?['frequency'] as String? ?? 'MONTHLY';
  late String _currency = widget.initial?['currency'] as String? ?? 'VND';
  late bool _enabled = widget.initial?['enabled'] as bool? ?? true;
  bool _busy = false;
  String? _error;
  @override
  void initState() {
    super.initState();
    _title.text = widget.initial?['title'] as String? ?? '';
    _amount.text = widget.initial?['amount']?.toString() ?? '';
  }

  @override
  void dispose() {
    _title.dispose();
    _amount.dispose();
    super.dispose();
  }

  Future<void> _save({bool remove = false}) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final coordinator = NotificationCoordinator.shared;
      if (!remove && _title.text.trim().isEmpty) {
        throw Exception(context.tr('Vui lòng nhập tên lời nhắc'));
      }
      final amount = _amount.text.trim().isEmpty
          ? null
          : num.tryParse(_amount.text.trim());
      if (!remove &&
          _amount.text.trim().isNotEmpty &&
          (amount == null || amount < 0)) {
        throw Exception(context.tr('Số tiền không hợp lệ'));
      }
      await coordinator.beforeMutation();
      if (remove) {
        await NotificationApiService.request(
          'reminders/$_id',
          method: 'DELETE',
        );
      } else {
        final body = <String, dynamic>{
          'title': _title.text.trim(),
          'startDate': DateFormat('yyyy-MM-dd').format(_date),
          'minute': _minute,
          'frequency': _frequency,
          'currency': _currency,
        };
        if (widget.initial == null) {
          body['id'] = _id;
          if (amount != null) body['amount'] = amount;
        } else {
          body['revision'] = widget.initial!['revision'];
          body['enabled'] = _enabled;
          body['amount'] = amount;
        }
        await NotificationApiService.request(
          widget.initial == null ? 'reminders' : 'reminders/$_id',
          method: widget.initial == null ? 'POST' : 'PATCH',
          body: body,
        );
      }
      await coordinator.forceSync();
      if (mounted) Navigator.pop(context, true);
    } catch (e) {
      if (mounted) setState(() => _error = errorMessage(context, e));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return Scaffold(
      appBar: AppBar(
        title: Text(
          widget.initial == null
              ? context.tr('Thêm lịch nhắc')
              : context.tr('Sửa lịch nhắc'),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.all(24),
        children: [
          if (_busy) LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: TextStyle(color: Colors.redAccent)),
          TextField(
            controller: _title,
            enabled: !_busy,
            obscureText: hidden,
            maxLength: 100,
            decoration: InputDecoration(
              labelText: context.tr('Tên hóa đơn / đăng ký'),
            ),
          ),
          ListTile(
            title: Text(context.tr('Ngày bắt đầu')),
            subtitle: Text(DateFormat.yMd(context.formatLocale).format(_date)),
            onTap: _busy
                ? null
                : () async {
                    final date = await showDatePicker(
                      context: context,
                      initialDate: _date,
                      firstDate: DateTime(2020),
                      lastDate: DateTime(2100),
                    );
                    if (date != null && mounted) setState(() => _date = date);
                  },
          ),
          ListTile(
            title: Text(context.tr('Giờ nhắc (theo múi giờ đã chọn)')),
            subtitle: Text(
              '${(_minute ~/ 60).toString().padLeft(2, '0')}:${(_minute % 60).toString().padLeft(2, '0')}',
            ),
            onTap: _busy
                ? null
                : () async {
                    final time = await showTimePicker(
                      context: context,
                      initialTime: TimeOfDay(
                        hour: _minute ~/ 60,
                        minute: _minute % 60,
                      ),
                    );
                    if (time != null && mounted) {
                      setState(() => _minute = time.hour * 60 + time.minute);
                    }
                  },
          ),
          DropdownButtonFormField<String>(
            initialValue: _frequency,
            items: reminderFrequencyLabels(context).entries
                .map(
                  (entry) => DropdownMenuItem(
                    value: entry.key,
                    child: Text(entry.value),
                  ),
                )
                .toList(),
            onChanged: _busy
                ? null
                : (value) => setState(() => _frequency = value!),
            decoration: InputDecoration(labelText: context.tr('Lặp lại')),
          ),
          TextField(
            controller: _amount,
            enabled: !_busy,
            obscureText: hidden,
            keyboardType: TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: context.tr('Số tiền tham khảo (không bắt buộc)'),
              helperText: context.tr(
                'Chỉ dùng để xem; không tự ghi nhận thu/chi.',
              ),
            ),
          ),
          DropdownButtonFormField<String>(
            initialValue: _currency,
            items: [
              DropdownMenuItem(value: 'VND', child: Text('VND')),
              DropdownMenuItem(value: 'USD', child: Text('USD')),
            ],
            onChanged: _busy
                ? null
                : (value) => setState(() => _currency = value!),
          ),
          if (widget.initial != null)
            SwitchListTile(
              title: Text(context.tr('Tiếp tục nhắc')),
              value: _enabled,
              onChanged: _busy
                  ? null
                  : (value) => setState(() => _enabled = value),
            ),
          SizedBox(height: 16),
          FilledButton(
            onPressed: _busy ? null : () => _save(),
            child: Text(context.tr('Lưu lịch nhắc')),
          ),
          if (widget.initial != null)
            TextButton(
              onPressed: _busy ? null : () => _save(remove: true),
              child: Text(
                context.tr('Xóa lịch nhắc'),
                style: TextStyle(color: Colors.redAccent),
              ),
            ),
        ],
      ),
    );
  }
}

class NotificationSourceScreen extends StatelessWidget {
  const NotificationSourceScreen({super.key, required this.target});
  final Map<String, dynamic> target;
  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    final data = Map<String, dynamic>.from(target['details'] as Map);
    final debt = target['category'] == 'DEBT';
    if (debt && data['id'] is String) {
      return DebtLoanDetailScreen(debtId: data['id'] as String);
    }
    final bill = target['category'] == 'BILL';
    if (target['category'] == 'RECURRING' && data['id'] is String) {
      return RecurringDetailScreen(scheduleId:data['id'] as String);
    }
    String money(dynamic amount) => AmountPrivacy.format(
      NumberFormat('#,##0.##', context.formatLocale),
      amount as num? ?? 0,
    );
    return Scaffold(
      appBar: AppBar(
        title: Text(
          debt
              ? context.tr('Khoản nợ / cho vay đến hạn')
              : bill
              ? context.tr('Hóa đơn / đăng ký')
              : context.tr('Giao dịch định kỳ'),
        ),
      ),
      body: ListView(
        padding: EdgeInsets.all(24),
        children: [
          Text(
            debt
                ? (hidden
                      ? context.tr('Thông tin khoản nợ / cho vay')
                      : '${data['personName']}')
                : bill
                ? (hidden
                      ? context.tr('Hóa đơn / đăng ký')
                      : '${data['title']}')
                : '${(data['category'] as Map?)?['name'] ?? context.tr('Giao dịch định kỳ')}',
            style: Theme.of(context).textTheme.titleLarge,
          ),
          SizedBox(height: 16),
          if (debt) ...[
            Text(
              context.tr('Loại: {0}', [
                data['type'] == 'BORROWED' ? context.tr('Đi vay') : 'Cho vay',
              ]),
            ),
            Text(context.tr('Tổng gốc: {0}', [money(data['totalAmount'])])),
            Text(context.tr('Còn lại: {0}', [money(data['remainingAmount'])])),
            Text(
              context.tr('Hạn: {0}', [
                data['dueDate'] ?? context.tr('Chưa đặt'),
              ]),
            ),
            Text(context.tr('Trạng thái: {0}', [data['status']])),
            Divider(),
            Text(context.tr('Lịch sử trả / nhận tiền')),
            for (final payment in data['payments'] as List? ?? [])
              ListTile(
                title: Text(money(payment['amount'])),
                subtitle: Text('${payment['paymentDate']}'),
              ),
          ] else if (bill) ...[
            Text(context.tr('Ngày nhắc tiếp theo: {0}', [data['startDate']])),
            Text(
              context.tr('Giờ: {0}:{1}', [
                ((data['minute'] as int) ~/ 60).toString().padLeft(2, '0'),
                ((data['minute'] as int) % 60).toString().padLeft(2, '0'),
              ]),
            ),
            Text(
              context.tr('Lặp lại: {0}', [
                reminderFrequencyLabels(context)[data['frequency']] ??
                    data['frequency'],
              ]),
            ),
            if (data['amount'] != null)
              Text(
                context.tr('Số tiền tham khảo: {0} {1}', [
                  money(data['amount']),
                  data['currency'] ?? '',
                ]),
              ),
            Text(
              data['enabled'] == true
                  ? context.tr('Lịch đang hoạt động')
                  : context.tr('Lịch đã dừng'),
            ),
            SizedBox(height: 12),
            Text(
              context.tr(
                'Để sửa hoặc xóa lịch, mở tab Hóa đơn trong màn hình thông báo.',
              ),
            ),
          ] else ...[
            Text(
              context.tr('Số tiền: {0} {1}', [
                money(data['amount']),
                (data['wallet'] as Map?)?['currency'] ?? '',
              ]),
            ),
            Text(context.tr('Kỳ tiếp theo: {0}', [data['nextExecutionDate']])),
            Text(context.tr('Lặp lại: {0}', [data['frequency']])),
            Text(
              data['isActive'] == true
                  ? context.tr('Lịch đang hoạt động')
                  : context.tr('Lịch đã dừng'),
            ),
          ],
          SizedBox(height: 20),
          Text(
            context.tr(
              'Đây là màn hình xem thông tin liên quan đến lời nhắc. Mở thông báo không ghi giao dịch, trừ tiền hoặc xác nhận đã thanh toán.',
            ),
          ),
        ],
      ),
    );
  }
}
