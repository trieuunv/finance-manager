import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';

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
    } catch (error) {
      if (mounted) {
        setState(
          () => _error = error is AppFailure
              ? errorMessage(context, error)
              : context.tr(
                  'Mã không hợp lệ, đã dùng hoặc hết hạn. Sau nhiều lần sai, hãy chờ 15 phút rồi đăng nhập lại.',
                ),
        );
      }
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('Xác thực hai bước'))),
    body: ListView(
      padding: EdgeInsets.all(24),
      children: [
        Text(
          context.tr(
            'Nhập mã 6 số từ ứng dụng xác thực hoặc một mã khôi phục chưa sử dụng. Phiên xác thực có hiệu lực 5 phút.',
          ),
        ),
        SizedBox(height: 16),
        TextField(
          controller: _code,
          enabled: !_busy,
          autocorrect: false,
          enableSuggestions: false,
          decoration: InputDecoration(
            labelText: context.tr('Mã xác thực / mã khôi phục'),
            border: OutlineInputBorder(),
          ),
          onSubmitted: (_) {
            if (!_busy) _verify();
          },
        ),
        if (_error != null)
          Padding(
            padding: EdgeInsets.symmetric(vertical: 12),
            child: Text(_error!, style: TextStyle(color: Colors.redAccent)),
          ),
        SizedBox(height: 16),
        FilledButton(
          onPressed: _busy ? null : _verify,
          child: Text(
            _busy ? context.tr('Đang xác thực…') : context.tr('Xác thực'),
          ),
        ),
        SizedBox(height: 16),
        Text(
          context.tr(
            'Mã khôi phục chỉ dùng được một lần và luôn cần đăng nhập bằng mật khẩu, Google hoặc Apple trước. Khôi phục mật khẩu qua email không tắt xác thực hai bước.',
          ),
        ),
      ],
    ),
  );
}
