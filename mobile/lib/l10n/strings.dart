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

/// The names a new shop's walk-in customer is given, one for each language a
/// shop can be opened in.  The server's WALK_IN_CUSTOMER_NAMES.
const _walkInNames = {'Walk-in customer', 'አላፊ ደንበኛ'};

/// A customer's name as the person reading should see it.
///
/// Every new shop starts with a walk-in customer.  It is named once, in the
/// language the shop was opened in, and that name is what is kept.  Somebody
/// reading in the other language saw the first one: an Amharic till that
/// said "Walk-in customer".  That one name is said in the reader's language.
/// A name a shop gave a customer itself, the walk-in one renamed too, is
/// shown as it was typed.
String customerName(String name) =>
    _walkInNames.contains(name.trim()) ? tr('Walk-in customer') : name;
