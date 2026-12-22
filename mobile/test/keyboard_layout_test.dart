import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/about.dart';
import 'package:estock_mobile/models/customer.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/sale_detail_screen.dart';
import 'package:estock_mobile/screens/sale_screen.dart';
import 'package:estock_mobile/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'sales_test.dart' as sales show signedIn;
import 'support/real_fonts.dart';
import 'till_test.dart' show signedIn;

/// A common phone: 360 wide, [height] tall, with the keyboard up when
/// [keyboard] is more than nothing.  Text is [textScale] times its size, as
/// somebody who set bigger text on their phone sees it.
void phone(
  WidgetTester tester, {
  double height = 740,
  double keyboard = 0,
  double textScale = 1,
}) {
  tester.view.physicalSize = Size(360 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  tester.view.viewInsets = FakeViewPadding(bottom: keyboard * 3);
  tester.platformDispatcher.textScaleFactorTestValue = textScale;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

/// What went wrong while drawing, if anything: an overflow is reported as
/// an error, so a screen that does not fit fails here rather than on a
/// shop counter.
String? drawingError(WidgetTester tester) {
  final errors = <String>[];
  for (var error = tester.takeException(); error != null; error = tester.takeException()) {
    errors.add('$error'.split('\n').first);
  }
  return errors.isEmpty ? null : errors.join(' | ');
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 4; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// The till's suggestions turned on, with the soap and the sugar going
/// with the coffee.
void suggestAtTill(AppState state) {
  final session = state.session!;
  state.session = UserSession(
    userId: session.userId,
    fullName: session.fullName,
    email: session.email,
    tenantId: session.tenantId,
    tenantName: session.tenantName,
    currency: session.currency,
    role: session.role,
    permissions: session.permissions,
    branches: session.branches,
    defaultTaxRate: session.defaultTaxRate,
    relatedAtTill: true,
  );
  state.products = [
    for (final product in state.products)
      product.id == 'p-coffee'
          ? product.withRelated(const ['p-soap', 'p-sugar'])
          : product,
  ];
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(loadRealFonts);
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  for (final language in AppLanguage.values) {
    for (final (height, keyboard, textScale) in [
      (740.0, 0.0, 1.0),
      (740.0, 300.0, 1.0),
      (640.0, 280.0, 1.0),
      (740.0, 300.0, 1.3),
    ]) {
      testWidgets(
          'the till fits with the keyboard up: ${language.name}, '
          '$height tall, keyboard $keyboard, text x$textScale', (tester) async {
        await initializeDateFormatting('am');
        final (state, _) = await signedIn();
        await state.setLanguage(language);
        state.customers = const [
          Customer(id: 'c1', name: 'Abebe Kebede', phone: '+251911000111'),
        ];
        phone(tester, height: height, textScale: textScale);
        await tester.pumpWidget(EstockApp(state: state));
        await settle(tester);
        await tester.tap(find.byIcon(Icons.receipt_long_outlined).first);
        await settle(tester);

        for (final product in ['coffee', 'soap']) {
          await tester.enterText(find.byKey(const Key('productSearch')), product);
          await tester.pump();
          await tester.tap(find.textContaining(product == 'coffee' ? 'Coffee' : 'Soap').last);
          await tester.pump();
        }
        // Less than the total: credit, so the due date shows too.
        await tester.enterText(find.byKey(const Key('amountPaid')), '100');
        phone(tester, height: height, keyboard: keyboard, textScale: textScale);
        await settle(tester);

        expect(drawingError(tester), isNull);
        // What is being typed into, and the button that finishes the sale,
        // are both above the keyboard, and the box still has the keyboard.
        final above = height - keyboard;
        expect(tester.getRect(find.byKey(const Key('amountPaid'))).bottom,
            lessThanOrEqualTo(above));
        expect(tester.getRect(find.byKey(const Key('completeSale'))).bottom,
            lessThanOrEqualTo(above));
        expect(typingInto(tester, const Key('amountPaid')), isTrue);
      });
    }

    testWidgets('a till with branches to choose from fits with the keyboard up: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final (state, _) = await signedIn(branches: const [
        Branch(id: 'b1', name: 'Merkato Main', isDefault: true),
        Branch(id: 'b2', name: 'Bole Medhanialem'),
      ]);
      await state.setLanguage(language);
      phone(tester, height: 640, textScale: 1.3);
      await tester.pumpWidget(EstockApp(state: state));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined).first);
      await settle(tester);
      expect(find.byKey(const Key('tillBranch')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();

      await tester.enterText(find.byKey(const Key('amountPaid')), '1000');
      phone(tester, height: 640, keyboard: 280, textScale: 1.3);
      await settle(tester);

      expect(drawingError(tester), isNull);
      expect(tester.getRect(find.byKey(const Key('completeSale'))).bottom,
          lessThanOrEqualTo(640 - 280));
      expect(typingInto(tester, const Key('amountPaid')), isTrue);
    });

    testWidgets('what goes with an item fits, keyboard up and big text: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final (state, _) = await signedIn();
      await state.setLanguage(language);
      suggestAtTill(state);
      phone(tester, height: 640, textScale: 1.3);
      await tester.pumpWidget(EstockApp(state: state));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined).first);
      await settle(tester);
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();
      phone(tester, height: 640, keyboard: 280, textScale: 1.3);
      await settle(tester);

      expect(drawingError(tester), isNull);
      expect(find.byKey(const Key('relatedRow')), findsOneWidget);
      expect(tester.getRect(find.byKey(const Key('completeSale'))).bottom,
          lessThanOrEqualTo(640 - 280));

      // Typing what was handed over puts it away: the money needs the room.
      await tester.enterText(find.byKey(const Key('amountPaid')), '1000');
      await settle(tester);
      expect(drawingError(tester), isNull);
      expect(find.byKey(const Key('relatedRow')), findsNothing);
      expect(typingInto(tester, const Key('amountPaid')), isTrue);
    });

    testWidgets('searching the till with a full basket fits: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final (state, _) = await signedIn();
      await state.setLanguage(language);
      phone(tester, height: 640);
      await tester.pumpWidget(EstockApp(state: state));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined).first);
      await settle(tester);
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();

      // The soap, with its carton button, found with the keyboard up.
      await tester.enterText(find.byKey(const Key('productSearch')), 'soap');
      phone(tester, height: 640, keyboard: 280);
      await settle(tester);

      expect(drawingError(tester), isNull);
      expect(tester.getRect(find.byKey(const Key('match-p-soap'))).top,
          lessThan(640 - 280));
      expect(typingInto(tester, const Key('productSearch')), isTrue);
    });

    testWidgets('an empty till searched with the keyboard up fits: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final (state, _) = await signedIn();
      await state.setLanguage(language);
      phone(tester, height: 640);
      await tester.pumpWidget(EstockApp(state: state));
      await settle(tester);
      await tester.tap(find.byIcon(Icons.receipt_long_outlined).first);
      await settle(tester);

      await tester.enterText(find.byKey(const Key('productSearch')), 'zzz');
      phone(tester, height: 640, keyboard: 280, textScale: 1.3);
      await settle(tester);

      expect(drawingError(tester), isNull);
    });

    testWidgets('weighing with the keyboard up and big text fits: ${language.name}',
        (tester) async {
      currentLanguage = language;
      phone(tester, height: 640);
      await tester.pumpWidget(opener(
        language,
        (context) => showModalBottomSheet<double>(
          context: context,
          isScrollControlled: true,
          showDragHandle: true,
          builder: (_) => const MeasureSheet(
              name: 'Sugar', unit: 'kg', price: 45, currency: 'ETB'),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
      phone(tester, height: 640, keyboard: 280, textScale: 1.3);
      await settle(tester);

      expect(drawingError(tester), isNull);
    });

    testWidgets('a reason asked for with the keyboard up fits: ${language.name}',
        (tester) async {
      currentLanguage = language;
      phone(tester, height: 640);
      await tester.pumpWidget(opener(
        language,
        (context) => showDialog<String>(
          context: context,
          builder: (_) => ReasonDialog(
            title: tr('Undo this payment?'),
            confirm: tr('Undo it'),
            label: tr('Why'),
            minLength: 3,
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await settle(tester);
      phone(tester, height: 640, keyboard: 280, textScale: 1.3);
      await settle(tester);

      expect(drawingError(tester), isNull);
    });

    testWidgets('every help sheet fits in big text: ${language.name}',
        (tester) async {
      final (state, _) = await sales.signedIn();
      await state.setLanguage(language);
      state.about = About.fromJson(const {
        'links': {'guide': 'https://suqe.et/guide'},
      });
      for (final topic in HelpTopic.values) {
        phone(tester, height: 640, textScale: 1.3);
        // From nothing each time, or the last sheet is still over the button.
        await tester.pumpWidget(const SizedBox());
        await tester.pumpWidget(AppScope(
          state: state,
          child: opener(language, (context) => showHelp(context, topic)),
        ));
        await tester.tap(find.text('open'));
        await settle(tester);
        expect(drawingError(tester), isNull, reason: topic.name);
        // All of it at once: nobody looks for a button below the edge.
        expect(find.byKey(Key('help-${topic.name}')), findsOneWidget);
        final last = tester.getRect(find.byKey(const Key('helpMore')));
        expect(last.bottom, lessThanOrEqualTo(640), reason: topic.name);
      }
    });

    testWidgets('a receipt fits a 360-wide phone in big text: ${language.name}',
        (tester) async {
      await initializeDateFormatting('am');
      final (state, _) = await sales.signedIn();
      await state.setLanguage(language);
      phone(tester, height: 640, textScale: 1.3);
      await tester.pumpWidget(AppScope(
        state: state,
        child: MaterialApp(
          theme: EstockTheme.light(amharic: language == AppLanguage.am),
          home: const SaleDetailScreen(saleId: 's1'),
        ),
      ));
      await settle(tester);

      expect(find.text('Cement bag 50kg'), findsOneWidget);
      expect(drawingError(tester), isNull);
    });
  }
}

/// Whether the box with [key] has the keyboard.
bool typingInto(WidgetTester tester, Key key) => tester
    .state<EditableTextState>(find.descendant(
        of: find.byKey(key), matching: find.byType(EditableText)))
    .widget
    .focusNode
    .hasFocus;

/// A screen with one button that opens what [open] shows, in the app's own
/// look for [language].
Widget opener(AppLanguage language, void Function(BuildContext) open) =>
    MaterialApp(
      theme: EstockTheme.light(amharic: language == AppLanguage.am),
      home: Scaffold(
        body: Builder(
          builder: (context) => Center(
            child: TextButton(
              onPressed: () => open(context),
              child: const Text('open'),
            ),
          ),
        ),
      ),
    );
