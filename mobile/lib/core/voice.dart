import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../l10n/strings.dart';

/// Says that money came in, at the till: "አንድ ሺህ ሁለት መቶ ሃምሳ ብር ገብቷል".
///
/// Whoever is serving looks at the goods, not at the phone, and the customer
/// should hear it too.  Few phones have an Amharic voice of their own, so it
/// is put together here from a clip of each word (assets/voice, made by
/// scripts/voice/make.py) and played as one sound.
abstract final class Voice {
  static const _channel = MethodChannel('suqe/voice');
  static const _onKey = 'suqe.voice.v1';

  /// Whether this phone speaks.  It does until somebody here turns it off.
  static final isOn = ValueNotifier(true);

  static Future<void> load() async {
    final prefs = await SharedPreferences.getInstance();
    isOn.value = prefs.getBool(_onKey) ?? true;
  }

  static Future<void> turn(bool on) async {
    isOn.value = on;
    final prefs = await SharedPreferences.getInstance();
    await prefs.setBool(_onKey, on);
  }

  /// Say that [amount] came in.  The screen says so too, so a phone that
  /// cannot make a sound loses nothing.
  static Future<void> moneyIn(double amount, {bool evenIfOff = false}) async {
    if (!isOn.value && !evenIfOff) return;
    try {
      await _channel.invokeMethod<void>('say', await sound(amount, currentLanguage));
    } on MissingPluginException {
      // Not an Android phone.
      await SystemSound.play(SystemSoundType.alert);
    } on PlatformException {
      return;
    }
  }

  /// The words for [amount] having come in, each by the name of its clip.
  @visibleForTesting
  static List<String> words(double amount, AppLanguage language) {
    final cents = (amount * 100).round();
    final birr = cents ~/ 100;
    final number = language == AppLanguage.am ? _inAmharic : _inEnglish;
    final said = [
      if (birr > 0) ...[...number(birr), 'birr'],
      if (cents % 100 > 0) ...[...number(cents % 100), 'cents'],
    ];
    // Amharic ends with what happened; English begins with it.
    return language == AppLanguage.am ? [...said, 'received'] : ['received', ...said];
  }

  static List<String> _inAmharic(int number, {bool goesOn = false}) {
    for (final size in const [1000000, 1000]) {
      if (number >= size) {
        return [
          ..._inAmharic(number ~/ size),
          '$size',
          ..._inAmharic(number % size, goesOn: true),
        ];
      }
    }
    final hundreds = number ~/ 100;
    final rest = number % 100;
    return [
      // መቶ on its own is a hundred; after thousands it is አንድ መቶ.
      if (hundreds > 1 || (hundreds == 1 && goesOn)) '$hundreds',
      if (hundreds > 0) '100',
      if (rest > 10 && rest < 20) ...['teen', '${rest - 10}'],
      if (rest == 10) '10',
      if (rest >= 20) '${rest ~/ 10 * 10}',
      if (rest % 10 > 0 && (rest < 10 || rest >= 20)) '${rest % 10}',
    ];
  }

  static List<String> _inEnglish(int number) {
    for (final size in const [1000000, 1000, 100]) {
      if (number >= size) {
        return [
          ..._inEnglish(number ~/ size),
          '$size',
          ..._inEnglish(number % size),
        ];
      }
    }
    return [
      if (number > 0 && number < 20) '$number',
      if (number >= 20) '${number ~/ 10 * 10}',
      if (number >= 20 && number % 10 > 0) '${number % 10}',
    ];
  }

  static const _rate = 16000;

  /// A chime and then the words, as one WAV file.
  @visibleForTesting
  static Future<Uint8List> sound(double amount, AppLanguage language) async {
    final folder = language.locale.languageCode;
    final clips = [
      await _clip('chime'),
      for (final word in words(amount, language)) await _clip('$folder/$word'),
    ];
    final breath = _rate ~/ 40;
    final length = clips.fold(0, (sum, clip) => sum + clip.length + breath);
    final file = ByteData(44 + length * 2);
    void text(int at, String word) {
      for (var index = 0; index < 4; index++) {
        file.setUint8(at + index, word.codeUnitAt(index));
      }
    }

    text(0, 'RIFF');
    file.setUint32(4, 36 + length * 2, Endian.little);
    text(8, 'WAVE');
    text(12, 'fmt ');
    file
      ..setUint32(16, 16, Endian.little)
      ..setUint16(20, 1, Endian.little)
      ..setUint16(22, 1, Endian.little)
      ..setUint32(24, _rate, Endian.little)
      ..setUint32(28, _rate * 2, Endian.little)
      ..setUint16(32, 2, Endian.little)
      ..setUint16(34, 16, Endian.little);
    text(36, 'data');
    file.setUint32(40, length * 2, Endian.little);
    var at = 44;
    for (final clip in clips) {
      for (final byte in clip) {
        file.setInt16(at, _sample(byte), Endian.little);
        at += 2;
      }
      at += breath * 2;
    }
    return file.buffer.asUint8List();
  }

  /// The sound itself in a clip, a byte for each sample.
  static Future<Uint8List> _clip(String name) async {
    final file = await rootBundle.load('assets/voice/$name.wav');
    // Past the head to where the sound begins: a name, a length, and so on.
    var at = 12;
    while (file.getUint32(at) != 0x64617461 /* data */) {
      at += 8 + file.getUint32(at + 4, Endian.little);
    }
    return file.buffer.asUint8List(
      file.offsetInBytes + at + 8,
      file.getUint32(at + 4, Endian.little),
    );
  }

  /// A sample out of the one byte a telephone would send it in (μ-law).
  static int _sample(int byte) {
    final bits = ~byte & 0xff;
    final size = (((bits & 0x0f) << 3) + 0x84) << ((bits & 0x70) >> 4);
    return bits & 0x80 != 0 ? 0x84 - size : size - 0x84;
  }
}
