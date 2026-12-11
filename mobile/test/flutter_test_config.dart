// Every phone test on a small phone, when asked — with the keyboard up, or
// with the phone's text set bigger — so that a screen running off the
// bottom or the side ("bottom overflowed by 227 pixels") shows up as a
// drawing error.  tool/layout_audit.sh runs it and lists where; without
// LAYOUT_AUDIT, tests run exactly as they always have.
import 'dart:async';
import 'dart:ui';

import 'package:flutter_test/flutter_test.dart';

import 'support/real_fonts.dart';

const _audit = String.fromEnvironment('LAYOUT_AUDIT');

/// How tall the phone is, how tall its keyboard, and how big its text.
const _settings = {
  'keyboard': (640.0, 280.0, 1.0),
  'keyboard-bigtext': (740.0, 300.0, 1.3),
  'bigtext': (640.0, 0.0, 1.3),
};

Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  final setting = _settings[_audit];
  if (setting != null) {
    final (height, keyboard, scale) = setting;
    TestWidgetsFlutterBinding.ensureInitialized();
    // Real letters, as wide as on a phone: the test font's every letter is
    // a full square, and would run rows off the side that fit in real life.
    await loadRealFonts();
    setUp(() {
      final binding = TestWidgetsFlutterBinding.instance;
      final view = binding.platformDispatcher.implicitView!;
      view.physicalSize = Size(360 * 3, height * 3);
      view.devicePixelRatio = 3;
      view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
      binding.platformDispatcher.textScaleFactorTestValue = scale;
    });
  }
  await testMain();
}
