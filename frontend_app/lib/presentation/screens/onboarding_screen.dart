import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/amount_privacy.dart';
import '../../core/services/app_preferences.dart';
import '../../core/services/storage_service.dart';
import '../../data/models/user_model.dart';
import '../../data/services/auth_api_service.dart';
import '../widgets/appearance_settings.dart';
import 'home_screen.dart';

class OnboardingScreen extends StatefulWidget {
  const OnboardingScreen({super.key, required this.user});
  final UserModel user;
  @override
  State<OnboardingScreen> createState() => _OnboardingScreenState();
}

class _OnboardingScreenState extends State<OnboardingScreen> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _balance = TextEditingController(text: '0');
  late String _currency = widget.user.baseCurrency;
  bool _busy = false;
  Object? _error;
  Map<String, dynamic>? _pending;

  @override
  void dispose() {
    _name.dispose();
    _balance.dispose();
    super.dispose();
  }

  Future<void> _complete({bool skip = false}) async {
    if (!skip && !_form.currentState!.validate()) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (!skip) {
        _pending ??= {
          'walletName': _name.text.trim(),
          'baseCurrency': _currency,
          'openingBalance': double.parse(
            _balance.text.trim().replaceAll(',', '.'),
          ),
        };
      }
      final result = await AuthApiService.accountRequest(
        skip ? 'onboarding/skip' : 'onboarding',
        skip ? {} : _pending!,
      );
      final user = UserModel.fromJson(result);
      await StorageService.saveUser(user);
      AppPreferences.shared.setCurrency(user.baseCurrency);
      if (!mounted) return;
      Navigator.pushReplacement(
        context,
        MaterialPageRoute(builder: (_) => HomeScreen(user: user)),
      );
    } catch (error) {
      if (error is! AppFailure ||
          ![
            FailureKind.network,
            FailureKind.timeout,
            FailureKind.server,
          ].contains(error.kind)) {
        _pending = null;
      }
      if (mounted) setState(() => _error = error);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(context.tr('Bắt đầu quản lý tài chính'))),
    body: SafeArea(
      child: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              const Icon(Icons.account_balance_wallet_outlined, size: 64),
              const SizedBox(height: 16),
              Text(
                context.tr('Thiết lập ví đầu tiên'),
                style: Theme.of(context).textTheme.headlineSmall,
              ),
              const SizedBox(height: 12),
              Text(
                context.tr(
                  'Đặt tên ví, chọn tiền tệ và nhập số dư hiện tại. Số dư ban đầu không được tính là thu nhập.',
                ),
              ),
              const SizedBox(height: 24),
              const AppearanceSettings(),
              const SizedBox(height: 24),
              Form(
                key: _form,
                child: Column(
                  children: [
                    TextFormField(
                      controller: _name,
                      enabled: !_busy && _pending == null,
                      maxLength: 100,
                      decoration: InputDecoration(
                        labelText: context.tr('Tên ví'),
                      ),
                      validator: (value) =>
                          value == null || value.trim().isEmpty
                          ? context.tr('Vui lòng nhập tên ví')
                          : null,
                    ),
                    const SizedBox(height: 16),
                    DropdownButtonFormField<String>(
                      initialValue: _currency,
                      isExpanded: true,
                      decoration: InputDecoration(
                        labelText: context.tr('Tiền tệ mặc định'),
                      ),
                      items:
                          [
                                'VND',
                                'USD',
                                'EUR',
                                'JPY',
                                'GBP',
                                'SGD',
                                'AUD',
                                'CAD',
                              ]
                              .map(
                                (code) => DropdownMenuItem(
                                  value: code,
                                  child: Text(code),
                                ),
                              )
                              .toList(),
                      onChanged: _busy || _pending != null
                          ? null
                          : (value) => setState(() => _currency = value!),
                    ),
                    const SizedBox(height: 16),
                    TextFormField(
                      controller: _balance,
                      enabled: !_busy && _pending == null,
                      obscureText: AmountPrivacy.hidden.value,
                      keyboardType: const TextInputType.numberWithOptions(
                        decimal: true,
                      ),
                      decoration: InputDecoration(
                        labelText: context.tr('Số dư ban đầu'),
                        suffixText: _currency,
                        helperText: context.tr(
                          'Dùng dấu chấm hoặc dấu phẩy cho phần thập phân, không phân cách hàng nghìn.',
                        ),
                      ),
                      validator: (value) {
                        final text = value?.trim().replaceAll(',', '.') ?? '';
                        final amount = double.tryParse(text);
                        return amount == null ||
                                !amount.isFinite ||
                                amount < 0 ||
                                amount > 999999999999 ||
                                !RegExp(r'^\d+(\.\d{1,2})?$').hasMatch(text)
                            ? context.tr(
                                'Nhập số không âm, tối đa 2 chữ số thập phân',
                              )
                            : null;
                      },
                    ),
                  ],
                ),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 16),
                  child: Semantics(
                    liveRegion: true,
                    child: Text(
                      errorMessage(context, _error!),
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 24),
              FilledButton(
                onPressed: _busy ? null : _complete,
                child: Text(context.tr('Hoàn tất thiết lập')),
              ),
              TextButton(
                onPressed: _busy ? null : () => _complete(skip: true),
                child: Text(context.tr('Để sau')),
              ),
              if (_busy) const LinearProgressIndicator(),
            ],
          ),
        ),
      ),
    ),
  );
}
