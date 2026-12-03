import 'package:flutter/material.dart';

import '../../core/localization/app_strings.dart';
import '../../core/network/app_failure.dart';
import '../../core/services/app_preferences.dart';

class AppearanceSettings extends StatelessWidget {
  const AppearanceSettings({super.key});

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: AppPreferences.shared,
    builder: (context, _) {
      final prefs = AppPreferences.shared;
      Future<void> save(Future<void> Function() action) async {
        try {
          await action();
        } catch (error) {
          if (context.mounted) {
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(content: Text(errorMessage(context, error))),
            );
          }
        }
      }

      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            context.tr('Giao diện & Ngôn ngữ'),
            style: Theme.of(context).textTheme.titleLarge,
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<ThemeMode>(
            key: ValueKey(prefs.themeMode),
            initialValue: prefs.themeMode,
            isExpanded: true,
            decoration: InputDecoration(labelText: context.tr('Giao diện')),
            items: [
              DropdownMenuItem(
                value: ThemeMode.system,
                child: Text(context.tr('Theo hệ thống')),
              ),
              DropdownMenuItem(
                value: ThemeMode.light,
                child: Text(context.tr('Sáng')),
              ),
              DropdownMenuItem(
                value: ThemeMode.dark,
                child: Text(context.tr('Tối')),
              ),
            ],
            onChanged: (value) {
              if (value != null) save(() => prefs.setTheme(value));
            },
          ),
          const SizedBox(height: 16),
          DropdownButtonFormField<String>(
            key: ValueKey(prefs.locale.languageCode),
            initialValue: prefs.locale.languageCode,
            decoration: InputDecoration(
              labelText: context.tr('Ngôn ngữ ứng dụng'),
            ),
            items: const [
              DropdownMenuItem(value: 'vi', child: Text('Tiếng Việt')),
              DropdownMenuItem(value: 'en', child: Text('English')),
            ],
            onChanged: (value) {
              if (value != null) save(() => prefs.setLanguage(value));
            },
          ),
        ],
      );
    },
  );
}
