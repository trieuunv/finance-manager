import 'package:flutter/material.dart';

import '../../core/services/amount_privacy.dart';
import '../../core/services/storage_service.dart';
import '../../data/services/auth_api_service.dart';
import 'login_screen.dart';

class SecurityScreen extends StatefulWidget {
  const SecurityScreen({super.key});
  @override
  State<SecurityScreen> createState() => _SecurityScreenState();
}

class _SecurityScreenState extends State<SecurityScreen> {
  final _password = TextEditingController();
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  Map<String, dynamic>? _status;
  List<dynamic> _sessions = [];
  String? _secret;
  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _password.dispose();
    _code.dispose();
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
      if (mounted) {
        setState(() => _error = e.toString().replaceFirst('Exception: ', ''));
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _load() => _run(() async {
    final status = await AuthApiService.securityRequest('2fa');
    final sessions = await AuthApiService.securityRequest('sessions');
    if (mounted) {
      setState(() {
        _status = status as Map<String, dynamic>;
        _sessions = sessions as List<dynamic>;
      });
    }
  });

  Map<String, dynamic> get _identity => {
    if (_password.text.isNotEmpty) 'currentPassword': _password.text,
    if (_code.text.trim().isNotEmpty) 'code': _code.text.trim(),
  };
  Future<void> _signOut() async {
    await StorageService.clearAuthData();
    if (mounted) {
      Navigator.pushAndRemoveUntil(
        context,
        MaterialPageRoute(builder: (_) => const LoginScreen()),
        (_) => false,
      );
    }
  }

  Future<void> _showRecoveryCodes(dynamic codes) async {
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      barrierDismissible: false,
      builder: (context) => AlertDialog(
        title: const Text('Lưu mã khôi phục'),
        content: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Các mã này chỉ hiển thị một lần. Lưu ở nơi riêng tư, an toàn. Khi đăng nhập lại, hãy chờ mã mới từ ứng dụng xác thực hoặc dùng một mã khôi phục chưa sử dụng.',
              ),
              const SizedBox(height: 16),
              SelectableText((codes as List).join('\n')),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context),
            child: const Text('Đã lưu — Đăng nhập lại'),
          ),
        ],
      ),
    );
    await _signOut();
  }

  Widget _button(String title, Future<void> Function() action) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: FilledButton(
      onPressed: _busy ? null : () => _run(action),
      child: Text(title),
    ),
  );

  @override
  Widget build(BuildContext context) {
    final hidden = AmountPrivacy.watch(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Bảo mật và thiết bị')),
      body: ListView(
        padding: const EdgeInsets.all(24),
        children: [
          if (_busy) const LinearProgressIndicator(),
          if (_error != null)
            Text(_error!, style: const TextStyle(color: Colors.redAccent)),
          SwitchListTile(
            title: const Text('Ẩn số tiền trên toàn ứng dụng'),
            value: hidden,
            onChanged: (value) => AmountPrivacy.setHidden(value),
          ),
          const Divider(),
          Text(
            _status?['enabled'] == true
                ? 'Xác thực hai bước đang bật'
                : 'Xác thực hai bước chưa bật',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          if (_status?['enabled'] == true)
            Text('Mã khôi phục còn lại: ${_status!['recoveryCodesRemaining']}'),
          const Text(
            'Nhập mật khẩu hiện tại để thay đổi bảo mật. Với tài khoản chỉ dùng Apple, hãy đăng nhập lại bằng Apple trong vòng 5 phút trước khi thay đổi.',
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _password,
            obscureText: true,
            enabled: !_busy,
            decoration: const InputDecoration(labelText: 'Mật khẩu hiện tại'),
          ),
          if (_status != null && _status!['enabled'] != true)
            _button('Thiết lập ứng dụng xác thực', () async {
              final result = await AuthApiService.securityRequest(
                '2fa/enroll',
                method: 'POST',
                body: _identity,
              ) as Map<String, dynamic>;
              if (mounted) setState(() => _secret = result['secret'] as String);
            }),
          if (_secret != null) ...[
            const Text(
              'Trong ứng dụng xác thực, thêm khóa thiết lập bên dưới (TOTP, 6 số, mỗi 30 giây), rồi nhập mã để hoàn tất. Khóa hết hạn sau 10 phút.',
            ),
            SelectableText(
              _secret!,
              style: const TextStyle(fontFamily: 'monospace'),
            ),
          ],
          TextField(
            controller: _code,
            enabled: !_busy,
            autocorrect: false,
            enableSuggestions: false,
            decoration: const InputDecoration(
              labelText: 'Mã xác thực hoặc mã khôi phục',
            ),
          ),
          if (_secret != null)
            _button('Xác nhận bật xác thực hai bước', () async {
              final result = await AuthApiService.securityRequest(
                '2fa/confirm',
                method: 'POST',
                body: {'code': _code.text.trim()},
              ) as Map<String, dynamic>;
              await _showRecoveryCodes(result['recoveryCodes']);
            }),
          if (_status?['enabled'] == true) ...[
            const Text(
              'Khi đã đăng nhập hai bước trong 5 phút gần đây, có thể để trống mã. Nếu mất ứng dụng, dùng mã khôi phục sau khi đăng nhập bằng phương thức ban đầu. Email khôi phục mật khẩu không thể bỏ qua hai bước.',
            ),
            _button('Tạo lại mã khôi phục (hủy toàn bộ mã cũ)', () async {
              final result = await AuthApiService.securityRequest(
                '2fa/recovery-codes',
                method: 'POST',
                body: _identity,
              ) as Map<String, dynamic>;
              await _showRecoveryCodes(result['recoveryCodes']);
            }),
            _button('Tắt xác thực hai bước và đăng xuất', () async {
              await AuthApiService.securityRequest(
                '2fa/disable',
                method: 'POST',
                body: _identity,
              );
              await _signOut();
            }),
          ],
          const Divider(),
          Text(
            'Phiên đăng nhập đang hoạt động',
            style: Theme.of(context).textTheme.titleMedium,
          ),
          const Text(
            'Dùng nhãn và thời gian hoạt động để nhận biết thiết bị. Thu hồi phiên sẽ đăng xuất thiết bị đó khỏi tài khoản.',
          ),
          TextButton(
            onPressed: _busy ? null : _load,
            child: const Text('Làm mới danh sách'),
          ),
          for (final session in _sessions)
            ListTile(
              title: Text(
                '${session['deviceLabel']}${session['current'] == true ? ' (thiết bị này)' : ''}',
              ),
              subtitle: Text(
                'Hoạt động: ${session['lastSeenAt']}\nHết hạn: ${session['expiresAt']}',
              ),
              trailing: IconButton(
                tooltip: 'Thu hồi phiên',
                icon: const Icon(Icons.logout),
                onPressed: _busy
                    ? null
                    : () => _run(() async {
                        await AuthApiService.securityRequest(
                          'sessions/${session['id']}',
                          method: 'DELETE',
                        );
                        if (session['current'] == true) {
                          await _signOut();
                        } else {
                          final updated = await AuthApiService.securityRequest(
                            'sessions',
                          ) as List<dynamic>;
                          if (mounted) setState(() => _sessions = updated);
                        }
                      }),
              ),
            ),
          _button('Đăng xuất tất cả thiết bị', () async {
            await AuthApiService.securityRequest(
              'sessions/revoke-all',
              method: 'POST',
            );
            await _signOut();
          }),
        ],
      ),
    );
  }
}
