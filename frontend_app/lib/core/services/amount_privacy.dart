import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import 'package:shared_preferences/shared_preferences.dart';

class AmountPrivacy {
  static final hidden = ValueNotifier<bool>(false);
  static const mask = '••••••';
  static Future<void> load() async {
    hidden.value =
        (await SharedPreferences.getInstance()).getBool('hide_amounts') ??
        false;
  }

  static Future<void> setHidden(bool value) async {
    hidden.value = value;
    await (await SharedPreferences.getInstance()).setBool(
      'hide_amounts',
      value,
    );
  }

  static bool watch(BuildContext context) {
    context.dependOnInheritedWidgetOfExactType<AmountPrivacyScope>();
    return hidden.value;
  }

  static String format(NumberFormat formatter, num amount) =>
      hidden.value ? mask : formatter.format(amount);
}

class AmountPrivacyScope extends InheritedNotifier<ValueNotifier<bool>> {
  AmountPrivacyScope({super.key, required super.child})
    : super(notifier: AmountPrivacy.hidden);
}
