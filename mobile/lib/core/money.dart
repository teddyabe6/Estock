import 'package:intl/intl.dart';

import '../l10n/strings.dart';
import 'calendar.dart';

/// Formatting for ETB amounts, quantities and dates (PRD 16).
///
/// The API returns decimals as strings so no precision is lost in transit;
/// these helpers parse and present them.
class Money {
  Money._();

  static final NumberFormat _amount = NumberFormat('#,##0.00');
  static final NumberFormat _quantity = NumberFormat('#,##0.###');
  static final NumberFormat _plain = NumberFormat('0.###');
  /// In the language the app speaks: "30 Nov 2026", or "30 ኖቬም 2026".
  static DateFormat _dates(String pattern) {
    if (currentLanguage == AppLanguage.en) return DateFormat(pattern);
    try {
      return DateFormat(pattern, currentLanguage.locale.languageCode);
    } catch (_) {
      // Month names not loaded for that language (a test that never asked
      // for them): the built-in English is better than nothing.
      return DateFormat(pattern);
    }
  }

  static DateFormat get _shortDate => _dates('d MMM yyyy');
  static DateFormat get _dateTime => _dates('d MMM, HH:mm');
  static DateFormat get _dayMonth => _dates('d MMM');

  /// "1,234.00 ETB", or an em dash when there is no value.
  static String format(Object? value, {String currency = 'ETB'}) {
    final parsed = parse(value);
    if (parsed == null) return '—';
    return '${_amount.format(parsed)} ${symbol(currency)}';
  }

  /// "2,300" or "14.50": a price as it is written on a tag, with cents only
  /// where there are any.
  static String price(Object? value, {String? currency}) {
    final parsed = parse(value);
    if (parsed == null) return '—';
    final written = parsed == parsed.roundToDouble()
        ? _quantity.format(parsed)
        : _amount.format(parsed);
    return currency == null ? written : '$written ${symbol(currency)}';
  }

  /// The currency as its reader says it: birr is ብር to somebody reading
  /// Amharic, on a price and in the box a price is typed into.
  static String symbol(String currency) =>
      currentLanguage == AppLanguage.am && currency == 'ETB' ? 'ብር' : currency;

  /// "1,234.00" — for tables where the currency is stated once in the header.
  static String amount(Object? value) {
    final parsed = parse(value);
    return parsed == null ? '—' : _amount.format(parsed);
  }

  static String quantity(Object? value) {
    final parsed = parse(value);
    return parsed == null ? '—' : _quantity.format(parsed);
  }

  /// "1500" or "2.5" — a quantity written back into a field that has to
  /// parse it again, so no grouping separator and no trailing zeros.
  static String plain(Object? value) {
    final parsed = parse(value);
    return parsed == null ? '' : _plain.format(parsed);
  }

  static double? parse(Object? value) {
    if (value == null) return null;
    if (value is num) return value.toDouble();
    final text = value.toString().trim();
    if (text.isEmpty) return null;
    return double.tryParse(text);
  }

  /// "ህዳር 22, 2019" in the Ethiopian calendar, "1 Dec 2026" otherwise.
  static String date(Object? value) {
    final parsed = _parseDate(value)?.toLocal();
    if (parsed == null) return '—';
    if (!usesEthiopianCalendar) return _shortDate.format(parsed);
    final day = EthiopianDate.fromGregorian(parsed);
    return '${day.monthName} ${day.day}, ${day.year}';
  }

  /// "ህዳር 22, ጠዋት 3:56" in the Ethiopian calendar, "1 Dec, 09:56" otherwise.
  static String dateTime(Object? value) {
    final parsed = _parseDate(value)?.toLocal();
    if (parsed == null) return '—';
    if (!usesEthiopianCalendar) return _dateTime.format(parsed);
    final day = EthiopianDate.fromGregorian(parsed);
    return '${day.monthName} ${day.day}, ${ethiopianClock(parsed)}';
  }

  /// "ጠዋት 3:56" on the Ethiopian clock, "09:56" otherwise.
  static String time(Object? value) {
    final parsed = _parseDate(value)?.toLocal();
    if (parsed == null) return '—';
    return usesEthiopianCalendar
        ? ethiopianClock(parsed)
        : DateFormat('HH:mm').format(parsed);
  }

  /// "ታህሳስ 1", or "8 Dec": a day close enough that its year goes unsaid.
  static String dayMonth(Object? value) {
    final parsed = _parseDate(value)?.toLocal();
    if (parsed == null) return '—';
    if (!usesEthiopianCalendar) return _dayMonth.format(parsed);
    final day = EthiopianDate.fromGregorian(parsed);
    return '${day.monthName} ${day.day}';
  }

  static final _isoDate = RegExp(r'\b(\d{4})-(\d{2})-(\d{2})\b');

  /// [text] with every "2026-12-08" in it said as [date] says a day — for
  /// sentences the server writes, which carry dates as the computer keeps them.
  static String datesIn(String text) =>
      text.replaceAllMapped(_isoDate, (found) => date(found[0]));

  static DateTime? _parseDate(Object? value) {
    if (value == null) return null;
    if (value is DateTime) return value;
    return DateTime.tryParse(value.toString());
  }

  /// How many days each due-date choice is from today, as the server counts.
  static const _dueDays = {
    'today': 0,
    'tomorrow': 1,
    '7_days': 7,
    '15_days': 15,
    '30_days': 30,
  };

  /// A due-date choice with the day it lands on: "In 7 days · ታህሳስ 1".
  /// A choice of days is easy to misjudge; the day itself is not.
  static String dueChoice(String? preset, String label, {DateTime? today}) {
    final days = _dueDays[preset];
    if (days == null) return tr(label);
    final now = today ?? DateTime.now();
    return '${tr(label)} · ${dayMonth(DateTime(now.year, now.month, now.day + days))}';
  }

  /// Plain-language due-date text.
  ///
  /// A balance with no due date is outstanding but never overdue (PRD 11.3),
  /// so it must not read as late.
  static String dueLabel(String? dueDate, bool isOverdue, int? daysOverdue) {
    if (dueDate == null || dueDate.isEmpty) return tr('No due date');
    if (isOverdue) {
      final days = daysOverdue ?? 0;
      return days == 1
          ? tr('1 day overdue')
          : tr('{days} days overdue', {'days': days});
    }
    final due = DateTime.tryParse(dueDate);
    if (due == null) return tr('No due date');
    final today = DateTime.now();
    final days = DateTime(due.year, due.month, due.day)
        .difference(DateTime(today.year, today.month, today.day))
        .inDays;
    if (days == 0) return tr('Due today');
    if (days == 1) return tr('Due tomorrow');
    return tr('Due in {days} days', {'days': days});
  }
}
