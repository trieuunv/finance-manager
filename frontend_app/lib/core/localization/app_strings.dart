import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../services/amount_privacy.dart';
import '../services/app_preferences.dart';
import 'translations.dart';

extension AppStrings on BuildContext {
  String get formatLocale =>
      Localizations.localeOf(this).languageCode == 'en' ? 'en_US' : 'vi_VN';

  /// Keys are Vietnamese source messages. Arguments never become translation keys.
  String tr(String message, [List<Object?> args = const []]) {
    var result = Localizations.localeOf(this).languageCode == 'en'
        ? englishTranslations[message] ?? message
        : message;
    // One pass prevents a user-supplied name such as "{1}" changing other args.
    result = result.replaceAllMapped(RegExp(r'\{(\d+)\}'), (match) {
      final index = int.parse(match[1]!);
      return index < args.length ? '${args[index]}' : match[0]!;
    });
    return result;
  }

  String money(num amount, {String? currency}) => AmountPrivacy.hidden.value
      ? AmountPrivacy.mask
      : NumberFormat.simpleCurrency(
          locale: formatLocale,
          name: currency ?? AppPreferences.shared.baseCurrency,
        ).format(amount);

  String date(DateTime date, {bool time = false}) => time
      ? DateFormat.yMd(formatLocale).add_Hm().format(date)
      : DateFormat.yMd(formatLocale).format(date);

  String get amountHint => tr('Định dạng số: {0}', [
    formatLocale == 'en_US' ? '1,234.56' : '1.234,56',
  ]);

  int currencyFractionDigits(String? currency) =>
      ['VND', 'JPY'].contains(currency?.toUpperCase()) ? 0 : 2;

  String amountHintForCurrency(String? currency) {
    if (currencyFractionDigits(currency) == 0) {
      return tr('Nhập số nguyên theo tiền tệ {0}', [currency ?? '']);
    }
    return amountHint;
  }

  /// Strict localized input: never turn a decimal amount into a thousandfold debit.
  double? parseAmount(String text, {String? currency}) {
    final value = text.trim();
    final english = formatLocale == 'en_US';
    final fractionDigits = currencyFractionDigits(currency);
    final decimalPart = fractionDigits == 0 ? '' : r'(\.\d{1,2})?';
    final decimalPartLocalized = fractionDigits == 0 ? '' : r'(,\d{1,2})?';
    final pattern = english
        ? RegExp(r'^(\d+|\d{1,3}(,\d{3})+)' + decimalPart + r'$')
        : RegExp(r'^(\d+|\d{1,3}(\.\d{3})+)' + decimalPartLocalized + r'$');
    if (!pattern.hasMatch(value)) return null;
    final result = double.tryParse(
      english
          ? value.replaceAll(',', '')
          : value.replaceAll('.', '').replaceAll(',', '.'),
    );
    return result != null && result.isFinite && result <= 999999999999
        ? result
        : null;
  }
}
