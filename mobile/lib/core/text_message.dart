import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import 'phone.dart';

/// The phone's own messages, opened with the words already written.
///
/// The app never sends one and asks for no right to: whoever holds the phone
/// reads it there and presses send, from their own number (PRD 11.4).
abstract final class TextMessage {
  static const _channel = MethodChannel('suqe/text_message');

  /// Open a message with [text] in it, to [phone] or, with none, to whoever
  /// is chosen there.  False when nothing on this phone sends one.
  static Future<bool> open({String? phone, required String text}) async {
    final to = ethiopianMobile(phone) ?? (phone ?? '').replaceAll(RegExp(r'[^\d+]'), '');
    try {
      return await _channel.invokeMethod<bool>('open', {'phone': to, 'text': text}) ?? false;
    } on MissingPluginException {
      // Not an Android phone.  An iPhone takes the words after "&".
      return _follow(Uri.parse('sms:$to?&body=${Uri.encodeComponent(text)}'));
    } on PlatformException {
      return false;
    }
  }

  static Future<bool> _follow(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }
}
