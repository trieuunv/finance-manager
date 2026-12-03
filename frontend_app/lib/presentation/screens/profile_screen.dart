import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../widgets/appearance_settings.dart';
import '../../core/services/app_preferences.dart';

import 'package:flutter/material.dart';
import 'package:flutter/foundation.dart';

import 'login_screen.dart';

import '../../core/services/storage_service.dart';
import '../../data/models/user_model.dart';
import '../../data/services/auth_api_service.dart';
import '../widgets/data_tools_section.dart';
import '../widgets/google_sign_in_button.dart';

class ProfileScreen extends StatefulWidget {
  const ProfileScreen({super.key});
  @override
  State<ProfileScreen> createState() => _ProfileScreenState();
}

class _ProfileScreenState extends State<ProfileScreen> {
  final _name = TextEditingController();
  final _avatar = TextEditingController();
  final _email = TextEditingController();
  final _code = TextEditingController();
  final _currentPassword = TextEditingController();
  final _newPassword = TextEditingController();
  bool _appleLinked = false;
  bool _googleLinked = false;
  bool _hasPassword = true;
  UserModel? _user;
  String _currency = 'VND';
  String _language = 'vi';
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    await _run(() async {
      final user = await AuthApiService.getMe(
        (await StorageService.getToken())!,
      );
      final methods = await AuthApiService.signInMethods();
      if (!mounted) return;
      _appleLinked = methods['apple'] == true;
      _googleLinked = methods['google'] == true;
      _hasPassword = methods['password'] == true;
      _user = user;
      _name.text = user.fullName;
      _avatar.text = user.avatarUrl ?? '';
      _email.text = user.email;
      _currency = user.baseCurrency;
      _language = user.language;
    });
  }

  Future<void> _run(Future<void> Function() action, [String? message]) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await action();
      if (mounted && message != null) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(message)));
      }
    } catch (e) {
      if (mounted) _error = errorMessage(context, e);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _request(
    String route,
    Map<String, dynamic> data, {
    bool profile = false,
    bool patch = false,
  }) async {
    final result = await AuthApiService.accountRequest(
      route,
      data,
      patch: patch,
    );
    if (profile) {
      final user = UserModel.fromJson(result);
      await StorageService.saveUser(user);
      await AppPreferences.shared.setLanguage(user.language);
      AppPreferences.shared.setCurrency(user.baseCurrency);
      if (mounted) setState(() => _user = user);
    }
  }

  Future<void> _signInAgain() async {
    await StorageService.clearAuthData();
    if (!mounted) return;
    Navigator.pushAndRemoveUntil(
      context,
      MaterialPageRoute(builder: (_) => LoginScreen()),
      (_) => false,
    );
  }

  @override
  void dispose() {
    for (final c in [
      _name,
      _avatar,
      _email,
      _code,
      _currentPassword,
      _newPassword,
    ]) {
      c.dispose();
    }
    super.dispose();
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool secret = false,
  }) => Padding(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: TextField(
      controller: controller,
      enabled: !_busy,
      obscureText: secret,
      decoration: InputDecoration(
        labelText: label,
        border: OutlineInputBorder(),
      ),
    ),
  );

  Widget _button(String label, Future<void> Function() action) => Padding(
    padding: EdgeInsets.symmetric(vertical: 8),
    child: FilledButton(
      onPressed: _busy
          ? null
          : () => _run(action, context.tr('Thao tác thành công')),
      child: Text(label),
    ),
  );

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('Hồ sơ cá nhân'))),
    body: ListView(
      padding: EdgeInsets.all(24),
      children: [
        AppearanceSettings(),
        SizedBox(height: 24),
        if (_busy) LinearProgressIndicator(),
        if (_error != null) Text(_error!, style: TextStyle(color: Colors.red)),
        if (_user == null && !_busy)
          TextButton(onPressed: _load, child: Text(context.tr('Tải lại'))),
        if (_user != null) ...[
          if (_user!.avatarUrl != null)
            Center(
              child: ClipOval(
                child: Image.network(
                  _user!.avatarUrl!,
                  width: 80,
                  height: 80,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) =>
                      Icon(Icons.account_circle, size: 80),
                ),
              ),
            ),
          Text(_user!.email),
          Text(
            _user!.emailVerified
                ? context.tr('Email đã xác minh')
                : context.tr('Email chưa xác minh'),
          ),
          _field(_name, context.tr('Họ và tên')),
          _field(_avatar, context.tr('URL ảnh đại diện (HTTPS)')),
          DropdownButtonFormField<String>(
            initialValue:
                [
                  'VND',
                  'USD',
                  'EUR',
                  'JPY',
                  'GBP',
                  'SGD',
                  'AUD',
                  'CAD',
                ].contains(_currency)
                ? _currency
                : 'VND',
            decoration: InputDecoration(
              labelText: context.tr('Tiền tệ mặc định'),
            ),
            items: [
              'VND',
              'USD',
              'EUR',
              'JPY',
              'GBP',
              'SGD',
              'AUD',
              'CAD',
            ].map((v) => DropdownMenuItem(value: v, child: Text(v))).toList(),
            onChanged: _busy ? null : (v) => setState(() => _currency = v!),
          ),
          DropdownButtonFormField<String>(
            initialValue: _language,
            decoration: InputDecoration(
              labelText: context.tr('Ngôn ngữ ưu tiên'),
            ),
            items: [
              DropdownMenuItem(value: 'vi', child: Text('Tiếng Việt')),
              DropdownMenuItem(value: 'en', child: Text('English')),
            ],
            onChanged: _busy ? null : (v) => setState(() => _language = v!),
          ),
          _button(
            context.tr('Lưu hồ sơ'),
            () => _request(
              'me',
              {
                'fullName': _name.text.trim(),
                'avatarUrl': _avatar.text.trim().isEmpty
                    ? null
                    : _avatar.text.trim(),
                'baseCurrency': _currency,
                'language': _language,
              },
              profile: true,
              patch: true,
            ),
          ),
          Divider(),
          if (!_user!.emailVerified)
            _button(
              context.tr('Gửi mã xác minh email hiện tại'),
              () => _request('email-verification', {}),
            ),
          _field(_email, context.tr('Email mới')),
          _button(
            context.tr('Gửi mã tới email mới'),
            () => _request('change-email', {'email': _email.text.trim()}),
          ),
          Text(
            context.tr(
              'Nhập mã trong email. Mã có hiệu lực 15 phút; chờ 60 giây trước khi gửi lại.',
            ),
          ),
          _field(_code, context.tr('Mã xác minh')),
          _button(context.tr('Xác minh email'), () async {
            final oldEmail = _user!.email;
            await _request('verify-email', {
              'token': _code.text.trim(),
            }, profile: true);
            _code.clear();
            _email.text = _user!.email;
            if (oldEmail != _user!.email) await _signInAgain();
          }),
          Divider(),
          Text(
            _appleLinked
                ? context.tr('Apple đã liên kết')
                : context.tr('Apple chưa liên kết'),
          ),
          if (!_hasPassword)
            Text(
              context.tr(
                'Để tạo mật khẩu và gỡ Google hoặc Apple, hãy dùng Quên mật khẩu với email của bạn.',
              ),
            ),
          _field(
            _currentPassword,
            context.tr('Mật khẩu hiện tại'),
            secret: true,
          ),
          if (_hasPassword &&
              !kIsWeb &&
              defaultTargetPlatform == TargetPlatform.iOS &&
              !_appleLinked)
            _button(context.tr('Liên kết Apple'), () async {
              await AuthApiService.appleLogin(
                linkPassword: _currentPassword.text,
              );
              await _signInAgain();
            }),
          if (_appleLinked && _hasPassword)
            _button(context.tr('Gỡ liên kết Apple'), () async {
              await _request('apple/unlink', {
                'currentPassword': _currentPassword.text,
              });
              await _signInAgain();
            }),
          Text(
            _googleLinked
                ? context.tr('Google đã liên kết')
                : context.tr('Google chưa liên kết'),
          ),
          if (_hasPassword &&
              !_googleLinked &&
              GoogleSignInButton.isPlatformSupported)
            Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(context.tr('Liên kết Google')),
                GoogleSignInButton(
                  busy: _busy,
                  onIdToken: (idToken) async {
                    await _run(() async {
                      await AuthApiService.linkGoogle(
                        idToken,
                        _currentPassword.text,
                      );
                      await _signInAgain();
                    });
                  },
                  onError: (error) {
                    if (mounted) {
                      setState(() => _error = errorMessage(context, error));
                    }
                  },
                ),
              ],
            ),
          if (_googleLinked && _hasPassword)
            _button(context.tr('Gỡ liên kết Google'), () async {
              await AuthApiService.unlinkGoogle(_currentPassword.text);
              await _signInAgain();
            }),
          if (_hasPassword)
            _field(
              _newPassword,
              context.tr('Mật khẩu mới (ít nhất 8 ký tự)'),
              secret: true,
            ),
          if (_hasPassword)
            _button(context.tr('Đổi mật khẩu'), () async {
              await _request('change-password', {
                'currentPassword': _currentPassword.text,
                'newPassword': _newPassword.text,
              });
              _currentPassword.clear();
              _newPassword.clear();
              await _signInAgain();
            }),
          DataToolsSection(
            email: _user!.email,
            appleLinked: _appleLinked,
            googleLinked: _googleLinked,
            onDeleted: _signInAgain,
          ),
        ],
      ],
    ),
  );
}
