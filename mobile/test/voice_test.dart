import 'dart:io';
import 'dart:typed_data';

import 'package:estock_mobile/core/voice.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  const channel = MethodChannel('suqe/voice');

  String said(double amount, [AppLanguage language = AppLanguage.am]) =>
      Voice.words(amount, language).join(' ');

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
    Voice.isOn.value = true;
  });
  tearDown(() {
    currentLanguage = AppLanguage.en;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
  });

  test('says a sum in Amharic as a person counts it', () {
    expect(said(5), '5 birr received');
    expect(said(10), '10 birr received');
    expect(said(11), 'teen 1 birr received', reason: 'አስራ አንድ');
    expect(said(20), '20 birr received');
    expect(said(47), '40 7 birr received');
    expect(said(100), '100 birr received', reason: 'መቶ, not አንድ መቶ');
    expect(said(150), '100 50 birr received');
    expect(said(300), '3 100 birr received');
    expect(said(1000), '1 1000 birr received', reason: 'አንድ ሺህ');
    expect(said(1100), '1 1000 1 100 birr received', reason: 'አንድ ሺህ አንድ መቶ');
    expect(said(1250), '1 1000 2 100 50 birr received');
    expect(said(12500), 'teen 2 1000 5 100 birr received');
    expect(said(100000), '100 1000 birr received', reason: 'መቶ ሺህ');
    expect(said(2345678), '2 1000000 3 100 40 5 1000 6 100 70 8 birr received');
    expect(said(75.5), '70 5 birr 50 cents received');
    expect(said(0.25), '20 5 cents received');
  });

  test('says a sum in English, what happened first', () {
    expect(said(15, AppLanguage.en), 'received 15 birr');
    expect(said(100, AppLanguage.en), 'received 1 100 birr');
    expect(said(1250, AppLanguage.en), 'received 1 1000 2 100 50 birr');
    expect(said(20.05, AppLanguage.en), 'received 20 birr 5 cents');
  });

  test('has a clip of every word it can say', () async {
    for (final language in AppLanguage.values) {
      final words = {
        for (var amount = 0; amount < 1200; amount++) ...Voice.words(amount.toDouble(), language),
        for (var cents = 1; cents < 100; cents++) ...Voice.words(cents / 100, language),
        ...Voice.words(3000000, language),
      };
      for (final word in words) {
        final clip = File('assets/voice/${language.locale.languageCode}/$word.wav');
        expect(clip.existsSync(), isTrue, reason: '${clip.path} is not there');
        expect(clip.lengthSync(), greaterThan(3000), reason: '${clip.path} is too short to hear');
      }
    }
  });

  test('is one sound a phone can play: a chime and then every word', () async {
    final sound = await Voice.sound(1250, AppLanguage.am);
    final file = ByteData.sublistView(sound);
    expect(String.fromCharCodes(sound.sublist(0, 4)), 'RIFF');
    expect(file.getUint32(4, Endian.little), sound.length - 8);
    expect(String.fromCharCodes(sound.sublist(8, 16)), 'WAVEfmt ');
    expect(file.getUint16(20, Endian.little), 1, reason: 'plain samples, which every phone plays');
    expect(file.getUint32(24, Endian.little), 16000);
    expect(file.getUint32(40, Endian.little), sound.length - 44);

    int length(String clip) => File('assets/voice/$clip.wav').lengthSync() - 58;
    final clips = [
      'chime',
      for (final word in Voice.words(1250, AppLanguage.am)) 'am/$word',
    ];
    expect(
      (sound.length - 44) ~/ 2,
      clips.fold<int>(0, (sum, clip) => sum + length(clip) + 400),
    );
    // Loud enough for a counter, and nowhere past what a sample holds.
    var loudest = 0;
    for (var at = 44; at < sound.length; at += 2) {
      final sample = file.getInt16(at, Endian.little).abs();
      if (sample > loudest) loudest = sample;
    }
    expect(loudest, inInclusiveRange(20000, 32767));
  });

  test('asks the phone to play it, unless it was turned off here', () async {
    final played = <int>[];
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'say');
      played.add((call.arguments as Uint8List).length);
      return null;
    });
    await Voice.moneyIn(1250);
    expect(played, hasLength(1));

    await Voice.turn(false);
    await Voice.moneyIn(1250);
    expect(played, hasLength(1));
    await Voice.moneyIn(1250, evenIfOff: true);
    expect(played, hasLength(2), reason: 'somebody asked to hear it');

    Voice.isOn.value = true;
    await Voice.load();
    expect(Voice.isOn.value, isFalse, reason: 'this phone remembers');
  });

  test('a phone that cannot make a sound loses nothing', () async {
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
        channel, (call) async => throw PlatformException(code: 'no_sound'));
    await Voice.moneyIn(1250);
    binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null);
    await Voice.moneyIn(1250);
  });
}
