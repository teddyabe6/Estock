import 'dart:convert';

import 'package:flutter/services.dart';

import '../models/money_in.dart';
import 'version.dart';

/// The part of the owner's app that reads the bank's messages, in
/// android/bank_messages.
///
/// The app that every shop uses is built without it and can read nothing
/// (docs/payment-check.md): there, [isHere] is false and nothing else of this
/// is ever called.
abstract final class BankMessages {
  static const _channel = MethodChannel('suqe/bank_messages');

  /// Whether this is the owner's app.
  static bool isHere = false;

  static Future<Map<String, dynamic>> _ask(
    String what, [
    Map<String, Object?> given = const {},
  ]) async {
    final said = await _channel.invokeMethod<String>(what, jsonEncode(given));
    return Map<String, dynamic>.from(jsonDecode(said!) as Map);
  }

  /// Find out, as the app starts.  The part is told which version this is and
  /// where the server is, which an update may have changed.
  static Future<void> find({required String server}) async {
    try {
      await _ask('state', {'app': appVersion, if (server.isNotEmpty) 'server': server});
      isHere = true;
    } on MissingPluginException {
      isHere = false;
    } on PlatformException {
      // It is there, and in trouble; its screen says so.
      isHere = true;
    }
  }

  static Future<Reading> state() async => Reading.fromJson(await _ask('state'));

  /// Android's own question, whether the app may read messages.
  static Future<MayRead> askPermission() async {
    final said = await _channel.invokeMethod<String>('ask');
    return MayRead.values.asNameMap()[said] ?? MayRead.no;
  }

  /// Read from now on, with the key and the rules the server gave this phone.
  static Future<Reading> start({
    required String server,
    required String shop,
    required String phone,
    required String key,
    required Object? rules,
  }) async =>
      Reading.fromJson(await _ask('start', {
        'app': appVersion,
        'server': server,
        'shop': shop,
        'phone': phone,
        'key': key,
        'rules': rules,
      }));

  static Future<Reading> changeBanks(Object? rules) async =>
      Reading.fromJson(await _ask('change_banks', {'rules': rules}));

  /// Stop, and keep nothing.  The server is told, when it can be reached.
  static Future<void> stop() => _ask('stop');

  /// Look for messages that came while nobody was looking, and tell the
  /// server that this phone is still there.
  static Future<Reading> look() async => Reading.fromJson(await _ask('look'));

  /// How well this phone's own messages of the last month are read.
  static Future<LookBack> lookBack() async =>
      LookBack.fromJson(await _ask('look_back', {'days': 30}));

  /// Android's own question, whether the app may work while the phone sleeps.
  static Future<void> askToWorkAsleep() => _ask('work_asleep');

  /// This app's page in the phone's settings.
  static Future<void> openSettings() => _ask('open_settings');
}

/// What the owner answered to Android: yes, no, or a no after which Android
/// does not ask again, and only its settings are left.
enum MayRead { yes, no, settings }
