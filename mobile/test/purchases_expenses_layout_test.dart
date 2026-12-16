import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/screens/expense_form_screen.dart';
import 'package:estock_mobile/screens/expenses_screen.dart';
import 'package:estock_mobile/screens/purchases_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'purchases_expenses_test.dart' show MoneyServer, signedIn;
import 'support/real_fonts.dart';

/// A common phone, 360 wide, with text [textScale] times its size and the
/// keyboard [keyboard] tall.
void phone(WidgetTester tester,
    {double height = 740, double keyboard = 0, double textScale = 1}) {
  tester.view.physicalSize = Size(360 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// An overflow is reported as an error, so a screen that does not fit
/// fails here rather than on a shop counter.
String? drawingError(WidgetTester tester) {
  final errors = <String>[];
  for (var error = tester.takeException(); error != null; error = tester.takeException()) {
    errors.add('$error'.split('\n').first);
  }
  return errors.isEmpty ? null : errors.join(' | ');
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Widget app(AppState state, Widget screen) => AppScope(
      state: state,
      child: MaterialApp(
        theme: EstockTheme.light(amharic: currentLanguage == AppLanguage.am),
        home: screen,
      ),
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadRealFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  for (final language in AppLanguage.values) {
    testWidgets('the expense form fits with the keyboard up and big text: '
        '${language.name}', (tester) async {
      await initializeDateFormatting('am');
      final state = await signedIn(MoneyServer());
      await state.setLanguage(language);
      phone(tester, height: 640, textScale: 1.3);
      await tester.pumpWidget(app(state, const ExpenseFormScreen()));
      await settle(tester);
      await tester.ensureVisible(find.byKey(const Key('expenseCategory-other')));
      await tester.tap(find.byKey(const Key('expenseCategory-other')));
      await tester.scrollUntilVisible(
        find.byKey(const Key('expenseAmount')),
        120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.enterText(find.byKey(const Key('expenseAmount')), '1250');
      // Then the keyboard comes up over the form.
      phone(tester, height: 640, keyboard: 280, textScale: 1.3);
      await settle(tester);

      expect(drawingError(tester), isNull);
      // The button that saves it stays above the keyboard.
      expect(tester.getRect(find.byKey(const Key('expenseSave'))).bottom,
          lessThanOrEqualTo(640 - 280));
    });

    testWidgets('the expense list fits a small phone in big text: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final state = await signedIn(MoneyServer());
      await state.setLanguage(language);
      phone(tester, textScale: 1.3);
      await tester.pumpWidget(app(state, const ExpensesScreen()));
      await settle(tester);
      expect(drawingError(tester), isNull);

      // And the sheet that opens one.
      await tester.ensureVisible(find.byKey(const Key('expense-e-2')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('expense-e-2')));
      await settle(tester);
      expect(drawingError(tester), isNull);
    });

    testWidgets('purchases fit a small phone in big text: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final state = await signedIn(MoneyServer());
      await state.setLanguage(language);
      phone(tester, textScale: 1.3);
      await tester.pumpWidget(app(state, const PurchasesScreen()));
      await settle(tester);
      expect(drawingError(tester), isNull);

      await tester.tap(find.byKey(const Key('purchase-pu-2')));
      await settle(tester);
      expect(drawingError(tester), isNull);
    });
  }
}
