import 'package:flutter/material.dart';

import '../../data/models/auth_response.dart';
import '../../data/services/auth_api_service.dart';

class TwoFactorScreen extends StatefulWidget {
  const TwoFactorScreen({super.key, required this.challengeToken});
  final String challengeToken;
  @override
  State<TwoFactorScreen> createState() => _TwoFactorScreenState();
}

class _TwoFactorScreenState extends State<TwoFactorScreen> {
  final _code = TextEditingController();
  bool _busy = false;
  String? _error;
  @override
  void dispose() {
    _code.dispose();
    super.dispose();
  }

  Future<void> _verify() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final AuthResponse response = await AuthApiService.verifyTwoFactor(
        widget.challengeToken,
        _code.text.trim(),
      );
      if (mounted) Navigator.pop(context, response);
    } catch (_) {
      if (mounted) {
        setState(
          () => _error = 'Mã không hợp lệ, đã dùng hoặc hết hạn. Sau nhiều lần sai, hãy chờ 15 phút rồi đăng nhập lại.',
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Xác thực hai bước')),
    body: ListView(
      padding: const EdgeInsets.all(24),
      children: [
        const Text(
          'Nhập mã 6 số từ ứng dụng xác thực hoặc một mã khôi phục chưa sử dụng. Phiên xác thực có hiệu lực 5 phút.',
        ),
        const SizedBox(height: 16),
        TextField(
          controller: _code,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          decoration: const InputDecoration(
            labelText: 'Mã xác thực / mã khôi phục',
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) {
            if (!_busy) _verify();
          },
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 12),
            child: Text(
              _error!,
              style: const TextStyle(color: Colors.redAccent),
            ),
          ),
        const SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _verify,
          child: Text(_busy ? 'Đang xác thực…' : 'Xác thực'),
        ),
        const SizedBox(height: 16),
        const Text(
          'Mã khôi phục chỉ dùng được một lần và luôn cần đăng nhập bằng mật khẩu hoặc Apple trước. Khôi phục mật khẩu qua email không tắt xác thực hai bước.',
        ),
      ],
    ),
  );
}
