import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../../core/notifications/notification_coordinator.dart';
import '../../core/services/amount_privacy.dart';
import '../../data/services/notification_api_service.dart';

const notificationCategoryLabels = {'ENTRY': 'Ghi chép thu chi', 'BILL': 'Hóa đơn / đăng ký', 'DEBT': 'Nợ / cho vay đến hạn', 'RECURRING': 'Giao dịch định kỳ', 'BUDGET': 'Ngân sách'};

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
  void initState() { super.initState(); _load(); }
  @override
  void dispose() { _zone.dispose(); super.dispose(); }
  Future<void> _run(Future<void> Function() action) async {
    setState(() { _busy = true; _error = null; });
    try { await action(); } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  Future<void> _load() => _run(() async {
    final settings = await NotificationApiService.request('settings') as Map;
    final inbox = await NotificationApiService.request('inbox') as Map;
    final reminders = await NotificationApiService.request('reminders') as List;
    if (!mounted) return;
    setState(() {
      _settings = Map<String, dynamic>.from(settings); _zone.text = settings['timeZone'] as String;
      _items = inbox['items'] as List; _cursor = inbox['nextCursor'] as String?; _reminders = reminders;
      _coordinator.unread.value = inbox['unreadCount'] as int? ?? 0;
    });
  });
  String _time(int minute) => '${(minute ~/ 60).toString().padLeft(2, '0')}:${(minute % 60).toString().padLeft(2, '0')}';
  Widget _toggle(String key, String title) => SwitchListTile(title: Text(title), value: _settings![key] == true,
    onChanged: _busy ? null : (value) => setState(() => _settings![key] = value));
  Widget _timePicker(String key, String title) => ListTile(title: Text(title), subtitle: Text(_time(_settings![key] as int)),
    trailing: const Icon(Icons.schedule), onTap: _busy ? null : () async {
      final minute = _settings![key] as int;
      final value = await showTimePicker(context: context, initialTime: TimeOfDay(hour: minute ~/ 60, minute: minute % 60));
      if (value != null && mounted) setState(() => _settings![key] = value.hour * 60 + value.minute);
    });

  Future<void> _edit([Map<String, dynamic>? reminder]) async {
    await Navigator.push(context, MaterialPageRoute(builder: (_) => ReminderEditorScreen(initial: reminder)));
    if (mounted) await _load();
  }
  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return DefaultTabController(length: 3, child: Scaffold(
      appBar: AppBar(title: const Text('Thông báo và lịch nhắc'), bottom: const TabBar(tabs: [Tab(text: 'Hộp tin'), Tab(text: 'Hóa đơn'), Tab(text: 'Cài đặt')])),
      body: Column(children: [
        if (_busy) const LinearProgressIndicator(),
        if (_error != null) Padding(padding: const EdgeInsets.all(12), child: Text(_error!, style: const TextStyle(color: Colors.redAccent))),
        Expanded(child: TabBarView(children: [
          RefreshIndicator(onRefresh: _load, child: ListView(padding: const EdgeInsets.all(16), children: [
            Align(alignment: Alignment.centerRight, child: TextButton(onPressed: _busy ? null : () => _run(() async {
              await NotificationApiService.request('read-all', method: 'POST'); await _coordinator.sync();
              final inbox = await NotificationApiService.request('inbox') as Map;
              if (mounted) setState(() { _items = inbox['items'] as List; _coordinator.unread.value = inbox['unreadCount'] as int? ?? 0; });
            }), child: const Text('Đánh dấu tất cả đã đọc'))),
            if (_items.isEmpty && !_busy) const Padding(padding: EdgeInsets.all(24), child: Text('Chưa có thông báo. Bạn có thể tạo lịch hóa đơn hoặc bật lời nhắc ghi chép.')),
            for (final raw in _items) Card(child: ListTile(
              leading: Icon(raw['readAt'] == null ? Icons.notifications_active : Icons.notifications_none),
              title: Text(raw['title'] as String? ?? 'Finance Manager'),
              subtitle: Text('${notificationCategoryLabels[raw['category']] ?? ''}\n${DateFormat('dd/MM/yyyy HH:mm').format(DateTime.parse(raw['scheduledFor'] as String).toLocal())}'),
              trailing: const Icon(Icons.chevron_right), onTap: () => _coordinator.receiveTap({'eventKey': raw['eventKey'], 'userId': widget.userId}),
            )),
            if (_cursor != null) TextButton(onPressed: _busy ? null : () => _run(() async {
              final next = await NotificationApiService.request('inbox?cursor=$_cursor') as Map;
              if (mounted) setState(() { _items = [..._items, ...next['items'] as List]; _cursor = next['nextCursor'] as String?; });
            }), child: const Text('Tải thêm')),
          ])),
          ListView(padding: const EdgeInsets.all(16), children: [
            FilledButton.icon(onPressed: _busy ? null : () => _edit(), icon: const Icon(Icons.add), label: const Text('Thêm lịch hóa đơn / đăng ký')),
            const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Text('Lịch nhắc không tự thanh toán và không tạo giao dịch. Đổi lịch, tạm dừng hoặc xóa lời nhắc tại đây.')),
            for (final raw in _reminders) Card(child: ListTile(
              leading: Icon(raw['enabled'] == true ? Icons.event_available : Icons.pause_circle_outline),
              title: Text(hidden ? 'Hóa đơn / đăng ký' : raw['title'] as String),
              subtitle: Text('${raw['startDate']} ${_time(raw['minute'] as int)} · ${reminderFrequencyLabels[raw['frequency']]}${raw['amount'] == null ? '' : '\n${AmountPrivacy.format(NumberFormat('#,###.##', 'vi_VN'), raw['amount'] as num)} ${raw['currency']}'}'),
              onTap: () => _edit(Map<String, dynamic>.from(raw as Map)),
            )),
          ]),
          _settings == null ? Center(child: TextButton(onPressed: _load, child: const Text('Tải cài đặt'))) : ListView(padding: const EdgeInsets.all(16), children: [
            Text('Quyền thông báo: ${permissionLabels[_coordinator.permissionState] ?? _coordinator.permissionState}'),
            if (_coordinator.statusMessage != null) Text(_coordinator.statusMessage!),
            TextButton.icon(onPressed: _busy ? null : () => _run(() async { await _coordinator.requestPermission(); if (mounted) setState(() {}); }), icon: const Icon(Icons.notifications), label: const Text('Cho phép thông báo trên thiết bị')),
            const Text('Nếu đã từ chối, bạn có thể bật lại trong cài đặt của hệ điều hành/trình duyệt. Hộp tin vẫn dùng được khi không cấp quyền.'),
            _toggle('enabled', 'Bật thông báo'),
            _toggle('entryEnabled', 'Nhắc ghi chép nếu ngày đó chưa có giao dịch'),
            _timePicker('entryMinute', 'Giờ nhắc ghi chép'),
            _toggle('billsEnabled', 'Nhắc hóa đơn / đăng ký'),
            _toggle('debtsEnabled', 'Nhắc nợ / cho vay lúc 09:00 ngày đến hạn'),
            _toggle('recurringEnabled', 'Nhắc trước giao dịch định kỳ một giờ'),
            _toggle('budgetEnabled', 'Cảnh báo ngân sách 80% / 100%'),
            _toggle('quietEnabled', 'Giờ yên lặng'),
            _timePicker('quietStart', 'Bắt đầu yên lặng'), _timePicker('quietEnd', 'Kết thúc yên lặng'),
            const Text('Lời nhắc rơi vào giờ yên lặng được dời tới giờ kết thúc. Nội dung ngoài ứng dụng luôn ẩn số tiền và tên riêng.'),
            _toggle('followDeviceTimeZone', 'Theo múi giờ thiết bị'),
            TextField(controller: _zone, enabled: !_busy && _settings!['followDeviceTimeZone'] != true,
              decoration: const InputDecoration(labelText: 'Múi giờ IANA', hintText: 'Asia/Ho_Chi_Minh')),
            const SizedBox(height: 12),
            FilledButton(onPressed: _busy ? null : () => _run(() async {
              const keys = ['revision', 'enabled', 'timeZone', 'followDeviceTimeZone', 'quietEnabled', 'quietStart', 'quietEnd', 'entryEnabled', 'entryMinute', 'billsEnabled', 'debtsEnabled', 'recurringEnabled', 'budgetEnabled'];
              final body = {for (final key in keys) key: _settings![key]};
              if (_settings!['followDeviceTimeZone'] != true) body['timeZone'] = _zone.text.trim();
              await _coordinator.beforeMutation();
              final saved = await NotificationApiService.request('settings', method: 'PUT', body: body) as Map;
              await _coordinator.forceSync();
              if (mounted) setState(() { _settings = Map<String, dynamic>.from(saved); _zone.text = saved['timeZone'] as String; });
            }), child: const Text('Lưu cài đặt và cập nhật lịch nhắc')),
            const SizedBox(height: 20),
            const Text('Lịch local được chuẩn bị tối đa 48 lần nhắc trong 30 ngày. Mở ứng dụng định kỳ để đồng bộ thay đổi và lịch mới. Push và lời nhắc khi ứng dụng đóng còn phụ thuộc khả năng thiết bị và quyền đã cấp.'),
          ]),
        ])),
      ]),
    ));
  }
}

const permissionLabels = {'granted': 'Đã cho phép', 'provisional': 'Cho phép tạm thời', 'denied': 'Đã từ chối', 'notDetermined': 'Chưa cấp quyền', 'unsupported': 'Không hỗ trợ'};
const reminderFrequencyLabels = {'ONCE': 'Một lần', 'DAILY': 'Hằng ngày', 'WEEKLY': 'Hằng tuần', 'MONTHLY': 'Hằng tháng', 'YEARLY': 'Hằng năm'};

class ReminderEditorScreen extends StatefulWidget {
  const ReminderEditorScreen({super.key, this.initial});
  final Map<String, dynamic>? initial;
  @override
  State<ReminderEditorScreen> createState() => _ReminderEditorScreenState();
}
class _ReminderEditorScreenState extends State<ReminderEditorScreen> {
  final _title = TextEditingController(), _amount = TextEditingController();
  late final String _id = widget.initial?['id'] as String? ?? notificationUuid();
  late DateTime _date = widget.initial == null ? DateTime.now().add(const Duration(days: 1)) : DateTime.parse(widget.initial!['startDate'] as String);
  late int _minute = widget.initial?['minute'] as int? ?? 9 * 60;
  late String _frequency = widget.initial?['frequency'] as String? ?? 'MONTHLY';
  late String _currency = widget.initial?['currency'] as String? ?? 'VND';
  late bool _enabled = widget.initial?['enabled'] as bool? ?? true;
  bool _busy = false;
  String? _error;
  @override
  void initState() { super.initState(); _title.text = widget.initial?['title'] as String? ?? ''; _amount.text = widget.initial?['amount']?.toString() ?? ''; }
  @override
  void dispose() { _title.dispose(); _amount.dispose(); super.dispose(); }
  Future<void> _save({bool remove = false}) async {
    setState(() { _busy = true; _error = null; });
    try {
      final coordinator = NotificationCoordinator.shared;
      if (!remove && _title.text.trim().isEmpty) throw Exception('Vui lòng nhập tên lời nhắc');
      final amount = _amount.text.trim().isEmpty ? null : num.tryParse(_amount.text.trim());
      if (!remove && _amount.text.trim().isNotEmpty && (amount == null || amount < 0)) throw Exception('Số tiền không hợp lệ');
      await coordinator.beforeMutation();
      if (remove) { await NotificationApiService.request('reminders/$_id', method: 'DELETE'); }
      else {
        final body = <String, dynamic>{'title': _title.text.trim(), 'startDate': DateFormat('yyyy-MM-dd').format(_date), 'minute': _minute, 'frequency': _frequency, 'currency': _currency};
        if (widget.initial == null) { body['id'] = _id; if (amount != null) body['amount'] = amount; }
        else { body['revision'] = widget.initial!['revision']; body['enabled'] = _enabled; body['amount'] = amount; }
        await NotificationApiService.request(widget.initial == null ? 'reminders' : 'reminders/$_id', method: widget.initial == null ? 'POST' : 'PATCH', body: body);
      }
      await coordinator.forceSync();
      if (mounted) Navigator.pop(context, true);
    } catch (e) { if (mounted) setState(() => _error = e.toString().replaceFirst('Exception: ', '')); }
    finally { if (mounted) setState(() => _busy = false); }
  }
  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return Scaffold(appBar: AppBar(title: Text(widget.initial == null ? 'Thêm lịch nhắc' : 'Sửa lịch nhắc')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        if (_busy) const LinearProgressIndicator(), if (_error != null) Text(_error!, style: const TextStyle(color: Colors.redAccent)),
        TextField(controller: _title, enabled: !_busy, obscureText: hidden, maxLength: 100, decoration: const InputDecoration(labelText: 'Tên hóa đơn / đăng ký')),
        ListTile(title: const Text('Ngày bắt đầu'), subtitle: Text(DateFormat('dd/MM/yyyy').format(_date)), onTap: _busy ? null : () async {
          final date = await showDatePicker(context: context, initialDate: _date, firstDate: DateTime(2020), lastDate: DateTime(2100));
          if (date != null && mounted) setState(() => _date = date);
        }),
        ListTile(title: const Text('Giờ nhắc (theo múi giờ đã chọn)'), subtitle: Text('${(_minute ~/ 60).toString().padLeft(2, '0')}:${(_minute % 60).toString().padLeft(2, '0')}'), onTap: _busy ? null : () async {
          final time = await showTimePicker(context: context, initialTime: TimeOfDay(hour: _minute ~/ 60, minute: _minute % 60));
          if (time != null && mounted) setState(() => _minute = time.hour * 60 + time.minute);
        }),
        DropdownButtonFormField<String>(initialValue: _frequency, items: reminderFrequencyLabels.entries.map((entry) => DropdownMenuItem(value: entry.key, child: Text(entry.value))).toList(), onChanged: _busy ? null : (value) => setState(() => _frequency = value!), decoration: const InputDecoration(labelText: 'Lặp lại')),
        TextField(controller: _amount, enabled: !_busy, obscureText: hidden, keyboardType: const TextInputType.numberWithOptions(decimal: true), decoration: const InputDecoration(labelText: 'Số tiền tham khảo (không bắt buộc)', helperText: 'Chỉ dùng để xem; không tự ghi nhận thu/chi.')),
        DropdownButtonFormField<String>(initialValue: _currency, items: const [DropdownMenuItem(value: 'VND', child: Text('VND')), DropdownMenuItem(value: 'USD', child: Text('USD'))], onChanged: _busy ? null : (value) => setState(() => _currency = value!)),
        if (widget.initial != null) SwitchListTile(title: const Text('Tiếp tục nhắc'), value: _enabled, onChanged: _busy ? null : (value) => setState(() => _enabled = value)),
        const SizedBox(height: 16), FilledButton(onPressed: _busy ? null : () => _save(), child: const Text('Lưu lịch nhắc')),
        if (widget.initial != null) TextButton(onPressed: _busy ? null : () => _save(remove: true), child: const Text('Xóa lịch nhắc', style: TextStyle(color: Colors.redAccent))),
      ]),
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
    final bill = target['category'] == 'BILL';
    String money(dynamic amount) => AmountPrivacy.format(NumberFormat('#,###.##', 'vi_VN'), amount as num? ?? 0);
    return Scaffold(appBar: AppBar(title: Text(debt ? 'Khoản nợ / cho vay đến hạn' : bill ? 'Hóa đơn / đăng ký' : 'Giao dịch định kỳ')),
      body: ListView(padding: const EdgeInsets.all(24), children: [
        Text(debt ? (hidden ? 'Thông tin khoản nợ / cho vay' : '${data['personName']}') : bill ? (hidden ? 'Hóa đơn / đăng ký' : '${data['title']}') : '${(data['category'] as Map?)?['name'] ?? 'Giao dịch định kỳ'}', style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 16),
        if (debt) ...[
          Text('Loại: ${data['type'] == 'BORROWED' ? 'Đi vay' : 'Cho vay'}'),
          Text('Tổng gốc: ${money(data['totalAmount'])}'), Text('Còn lại: ${money(data['remainingAmount'])}'),
          Text('Hạn: ${data['dueDate'] ?? 'Chưa đặt'}'), Text('Trạng thái: ${data['status']}'),
          const Divider(), const Text('Lịch sử trả / nhận tiền'),
          for (final payment in data['payments'] as List? ?? []) ListTile(title: Text(money(payment['amount'])), subtitle: Text('${payment['paymentDate']}')),
        ] else if (bill) ...[
          Text('Ngày nhắc tiếp theo: ${data['startDate']}'),
          Text('Giờ: ${((data['minute'] as int) ~/ 60).toString().padLeft(2, '0')}:${((data['minute'] as int) % 60).toString().padLeft(2, '0')}'),
          Text('Lặp lại: ${reminderFrequencyLabels[data['frequency']] ?? data['frequency']}'),
          if (data['amount'] != null) Text('Số tiền tham khảo: ${money(data['amount'])} ${data['currency'] ?? ''}'),
          Text(data['enabled'] == true ? 'Lịch đang hoạt động' : 'Lịch đã dừng'),
          const SizedBox(height: 12),
          const Text('Để sửa hoặc xóa lịch, mở tab Hóa đơn trong màn hình thông báo.'),
        ] else ...[
          Text('Số tiền: ${money(data['amount'])} ${(data['wallet'] as Map?)?['currency'] ?? ''}'),
          Text('Kỳ tiếp theo: ${data['nextExecutionDate']}'), Text('Lặp lại: ${data['frequency']}'),
          Text(data['isActive'] == true ? 'Lịch đang hoạt động' : 'Lịch đã dừng'),
        ],
        const SizedBox(height: 20), const Text('Đây là màn hình xem thông tin liên quan đến lời nhắc. Mở thông báo không ghi giao dịch, trừ tiền hoặc xác nhận đã thanh toán.'),
      ]),
    );
  }
}
