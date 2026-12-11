/// The part of a phone number that says whose it is, however it was typed:
/// "0911 22 33 44", "+251911223344" and "911223344" are one number.
String phoneKey(String? phone) {
  final digits = (phone ?? '').replaceAll(RegExp(r'\D'), '');
  return digits.length > 9 ? digits.substring(digits.length - 9) : digits;
}

/// Local (09…, 07…) or international (+251…), spaces and dashes ignored.
final _etMobile = RegExp(r'^(?:\+251|251|0)?([79]\d{8})$');

/// An Ethio Telecom (09…) or Safaricom (07…) mobile number as "+2519…" or
/// "+2517…", or null for anything else: a landline, a foreign number, a typo.
/// The server checks again; this only spares a wasted trip.
String? ethiopianMobile(String? value) {
  final match =
      _etMobile.firstMatch((value ?? '').replaceAll(RegExp(r'[\s\-().]'), ''));
  return match == null ? null : '+251${match.group(1)}';
}

/// "0911 22 33 44", the way a number is written and read out here.
String localPhone(String value) {
  final mobile = ethiopianMobile(value);
  if (mobile == null) return value;
  final local = '0${mobile.substring(4)}';
  return '${local.substring(0, 4)} ${local.substring(4, 6)} '
      '${local.substring(6, 8)} ${local.substring(8)}';
}

/// The bare Telegram username from "@name", "t.me/name" or the name, or
/// null when Telegram would not accept it.
String? telegramName(String? value) {
  final name = (value ?? '')
      .trim()
      .replaceFirst(
          RegExp(r'^(?:https?://)?(?:www\.)?(?:t\.me/|telegram\.me/)|^@',
              caseSensitive: false),
          '')
      .replaceFirst(RegExp(r'[/\s]+$'), '');
  return RegExp(r'^[A-Za-z][A-Za-z0-9_]{4,31}$').hasMatch(name) ? name : null;
}
