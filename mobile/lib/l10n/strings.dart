import 'package:flutter/widgets.dart';

import 'am.dart';

/// The languages the app speaks, each with its name in itself.
///
/// The code is written in English and English is what anything not yet
/// translated falls back to, so a missing line reads in English rather than
/// as a blank or a key.
enum AppLanguage {
  en('English', Locale('en')),
  am('አማርኛ', Locale('am'));

  const AppLanguage(this.name, this.locale);

  /// "English", "አማርኛ": how each is offered to somebody who reads it.
  final String name;
  final Locale locale;

  static AppLanguage fromCode(String? code) =>
      values.where((language) => language.locale.languageCode == code).firstOrNull ??
      en;
}

/// The language the app speaks now.
///
/// Set only by AppState, which rebuilds the whole app when it changes, so
/// nothing on screen is left in the language it had before.
AppLanguage currentLanguage = AppLanguage.en;

/// [english] in the app's language, with each `{name}` filled from [args].
///
///     tr('Search stock')
///     tr('Added {name}.', {'name': customer.name})
///
/// The English is the key, which keeps the code readable and makes a
/// missing translation fall back to English rather than to nothing.
///
/// Where one English word is two in Amharic, a `|context` after it tells
/// them apart — `tr('Change|money')` is the money handed back, መልስ, where
/// `tr('Change')` is the button, ይቀይሩ. English shows only the word.
String tr(String english, [Map<String, Object?> args = const {}]) {
  final bar = english.indexOf('|');
  final plain = bar == -1 ? english : english.substring(0, bar);
  var text = currentLanguage == AppLanguage.am
      ? (amharic[english] ?? plain)
      : plain;
  args.forEach((name, value) {
    text = text.replaceAll('{$name}', '${value ?? ''}');
  });
  return text;
}

/// A unit of measure in the app's language: kg is ኪ.ግ in Amharic. A unit a
/// shop typed for itself has no translation and is shown as it was typed.
String unitLabel(String unit) =>
    unit.isEmpty || unit.contains('|') ? unit : tr('$unit|unit');
