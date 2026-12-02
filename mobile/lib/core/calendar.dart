import '../l10n/strings.dart';

/// Dates and times the way most people in Ethiopia count them (PRD 16).
///
/// The Ethiopian calendar has twelve months of thirty days and a thirteenth,
/// ጳጉሜ, of five days — six in a leap year, one whose number leaves 3 when
/// divided by 4.  Its year starts on 11 September (12 September after a
/// leap year) and is seven or eight years behind the Gregorian one.
///
/// The clock counts twelve hours from dawn and twelve from dusk, so 7 in
/// the morning is ጠዋት 1:00 and 8 in the evening is ማታ 2:00.
enum CalendarChoice { ethiopian, gregorian }

/// What this phone was set to, or null to follow the language: Ethiopian
/// dates in Amharic, Gregorian in English.
CalendarChoice? chosenCalendar;

/// Whether dates are shown in the Ethiopian calendar right now.
bool get usesEthiopianCalendar =>
    (chosenCalendar ??
        (currentLanguage == AppLanguage.am
            ? CalendarChoice.ethiopian
            : CalendarChoice.gregorian)) ==
    CalendarChoice.ethiopian;

/// One day in the Ethiopian calendar, Amete Mihret (ዓ.ም.).
class EthiopianDate {
  const EthiopianDate(this.year, this.month, this.day);

  final int year;

  /// 1 is መስከረም; 13 is ጳጉሜ.
  final int month;
  final int day;

  /// The Julian day number the year count starts from.
  static const _epoch = 1723856;

  factory EthiopianDate.fromGregorian(DateTime date) {
    final days = _julianDay(date.year, date.month, date.day) - _epoch;
    final r = days % 1461;
    final n = r % 365 + 365 * (r ~/ 1460);
    return EthiopianDate(
      4 * (days ~/ 1461) + r ~/ 365 - r ~/ 1460,
      n ~/ 30 + 1,
      n % 30 + 1,
    );
  }

  /// The same day in the Gregorian calendar, at midnight.
  DateTime toGregorian() => _fromJulianDay(
      _epoch + 365 + 365 * (year - 1) + year ~/ 4 + 30 * month + day - 31);

  static bool isLeapYear(int year) => year % 4 == 3;

  static int daysInMonth(int year, int month) =>
      month < 13 ? 30 : (isLeapYear(year) ? 6 : 5);

  /// The first day of this one's month.
  EthiopianDate get firstOfMonth => EthiopianDate(year, month, 1);

  /// መስከረም 1 of this one's year.
  EthiopianDate get firstOfYear => EthiopianDate(year, 1, 1);

  String get monthName => (currentLanguage == AppLanguage.am
      ? _amharicMonths
      : _englishMonths)[month - 1];

  @override
  bool operator ==(Object other) =>
      other is EthiopianDate &&
      other.year == year &&
      other.month == month &&
      other.day == day;

  @override
  int get hashCode => Object.hash(year, month, day);

  @override
  String toString() => '$year-$month-$day';

  static const _amharicMonths = [
    'መስከረም',
    'ጥቅምት',
    'ህዳር',
    'ታህሳስ',
    'ጥር',
    'የካቲት',
    'መጋቢት',
    'ሚያዝያ',
    'ግንቦት',
    'ሰኔ',
    'ሐምሌ',
    'ነሐሴ',
    'ጳጉሜ',
  ];

  static const _englishMonths = [
    'Meskerem',
    'Tikimt',
    'Hidar',
    'Tahsas',
    'Tir',
    'Yekatit',
    'Megabit',
    'Miyazya',
    'Ginbot',
    'Sene',
    'Hamle',
    'Nehase',
    'Pagume',
  ];
}

/// The time on the Ethiopian clock: "ጠዋት 3:56" for 09:56, "ማታ 2:00" for
/// 20:00.
String ethiopianClock(DateTime time) {
  final hour = time.hour;
  final counted = (hour - 6) % 12 == 0 ? 12 : (hour - 6) % 12;
  final minutes = time.minute.toString().padLeft(2, '0');
  final String part;
  if (hour >= 6 && hour < 12) {
    part = tr('morning|clock');
  } else if (hour == 12) {
    part = tr('midday|clock');
  } else if (hour > 12 && hour < 18) {
    part = tr('afternoon|clock');
  } else if (hour >= 18) {
    part = tr('evening|clock');
  } else {
    part = tr('night|clock');
  }
  return currentLanguage == AppLanguage.am
      ? '$part $counted:$minutes'
      : '$counted:$minutes $part';
}

int _julianDay(int year, int month, int day) {
  final a = (14 - month) ~/ 12;
  final y = year + 4800 - a;
  final m = month + 12 * a - 3;
  return day + (153 * m + 2) ~/ 5 + 365 * y + y ~/ 4 - y ~/ 100 + y ~/ 400 - 32045;
}

DateTime _fromJulianDay(int julianDay) {
  final a = julianDay + 32044;
  final b = (4 * a + 3) ~/ 146097;
  final c = a - (146097 * b) ~/ 4;
  final d = (4 * c + 3) ~/ 1461;
  final e = c - (1461 * d) ~/ 4;
  final m = (5 * e + 2) ~/ 153;
  return DateTime(
    100 * b + d - 4800 + m ~/ 10,
    m + 3 - 12 * (m ~/ 10),
    e - (153 * m + 2) ~/ 5 + 1,
  );
}
