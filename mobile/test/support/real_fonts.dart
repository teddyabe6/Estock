import 'package:flutter/services.dart';

/// The app's own fonts in place of the test font, whose every letter is a
/// full square: with these, text in a test is as wide as on a phone, so a
/// row that would not fit there fails here, and one that fits does not.
///
/// Call from `setUpAll`, outside the test's fake clock: the files are read
/// from disk.
Future<void> loadRealFonts() async {
  const families = {
    'NotoSans': [
      'assets/fonts/NotoSans-Regular.ttf',
      'assets/fonts/NotoSans-Medium.ttf',
      'assets/fonts/NotoSans-SemiBold.ttf',
      'assets/fonts/NotoSans-Bold.ttf',
    ],
    'NotoSansEthiopic': [
      'assets/fonts/NotoSansEthiopic-Regular.ttf',
      'assets/fonts/NotoSansEthiopic-Bold.ttf',
    ],
  };
  for (final family in families.entries) {
    final loader = FontLoader(family.key);
    for (final file in family.value) {
      loader.addFont(rootBundle.load(file));
    }
    await loader.load();
  }
}
