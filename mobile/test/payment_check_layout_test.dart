import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/screens/end_of_day_screen.dart';
import 'package:estock_mobile/screens/money_in_screen.dart';
import 'package:estock_mobile/screens/payment_check_screen.dart';
import 'package:estock_mobile/widgets/money_wait.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show drawingError, phone, settle;
import 'support/fake_server.dart';
import 'support/payment_check.dart';
import 'support/real_fonts.dart';

/// What a screen is shown on.
typedef Look = ({
  String name,
  bool hasKeyboard,
  Future<void> Function(WidgetTester tester, AppLanguage language) open,
});

Future<void> _show(
  WidgetTester tester,
  AppLanguage language,
  Map<String, Object? Function(http.Request)> routes,
  Widget screen, {
  bool asksForNumber = false,
}) async {
  final state = await shopPhone(FakeServer(routes), asksForNumber: asksForNumber);
  await state.setLanguage(language);
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: EstockTheme.light(amharic: language == AppLanguage.am),
      home: screen,
    ),
  ));
  await settle(tester);
}

/// The till's waiting step over an empty page, in whatever [found] says.
Future<void> _wait(
  WidgetTester tester,
  AppLanguage language,
  Object? Function(http.Request) found, {
  Object? Function(http.Request)? number,
  bool asksForNumber = false,
}) async {
  await _show(
    tester,
    language,
    {
      'GET /payment-check/find': found,
      if (number != null) 'POST /payment-check/number': number,
    },
    Scaffold(
      body: Builder(
        builder: (context) => Center(
          child: FilledButton(
            key: const Key('open'),
            onPressed: () => waitForMoney(context, amount: 1250, method: 'telebirr'),
            child: const Text('…'),
          ),
        ),
      ),
    ),
    asksForNumber: asksForNumber,
  );
  await tester.tap(find.byKey(const Key('open')));
  await settle(tester);
}

Future<void> _type(WidgetTester tester) async {
  if (find.byKey(const Key('moneyNumber')).evaluate().isEmpty) {
    await tester.ensureVisible(find.byKey(const Key('moneyWaitType')));
    await tester.tap(find.byKey(const Key('moneyWaitType')));
    await settle(tester);
  }
  await tester.enterText(find.byKey(const Key('moneyNumber')), 'DAB1C2D3E4');
  await tester.pump();
  await tester.ensureVisible(find.byKey(const Key('moneyNumberCheck')));
  await tester.tap(find.byKey(const Key('moneyNumberCheck')));
  await settle(tester);
}

const _longName = 'WOLDEGEBRIEL GEBREMARIAM TEKLEHAYMANOT';

/// Every state of the payment check's screens that a shop can meet.
final looks = <Look>[
  (
    name: 'waiting',
    hasKeyboard: false,
    open: (tester, language) => _wait(tester, language, (_) => look()),
  ),
  (
    name: 'which one, and a quiet phone',
    hasKeyboard: false,
    open: (tester, language) => _wait(
          tester,
          language,
          (_) => look(isQuiet: true, arrivals: [
            arrival('a1', payer: _longName, minutesAgo: 12),
            arrival('a2', payer: 'SARA TESFAYE', bankName: 'Commercial Bank of Ethiopia'),
          ]),
        ),
  ),
  (
    name: 'it is in',
    hasKeyboard: false,
    open: (tester, language) => _wait(tester, language,
        (_) => look(taken: 'a1', arrivals: [arrival('a1', payer: _longName, amount: '1300.00')])),
  ),
  (
    name: 'no connection',
    hasKeyboard: false,
    open: (tester, language) =>
        _wait(tester, language, (_) => throw http.ClientException('no signal')),
  ),
  (
    name: 'a number that is new',
    hasKeyboard: true,
    open: (tester, language) async {
      await _wait(
        tester,
        language,
        (_) => look(),
        number: (_) => {
          'reference': 'DAB1C2D3E4',
          'arrival': null,
          'receipt_url': 'https://bank.test/receipt/DAB1C2D3E4',
        },
      );
      await _type(tester);
    },
  ),
  (
    name: 'only the number, before it is typed',
    hasKeyboard: true,
    open: (tester, language) =>
        _wait(tester, language, (_) => look(), asksForNumber: true),
  ),
  (
    name: 'only the number, and it is new',
    hasKeyboard: true,
    open: (tester, language) async {
      await _wait(
        tester,
        language,
        (_) => look(),
        number: (_) => {
          'reference': 'DAB1C2D3E4',
          'arrival': null,
          'receipt_url': 'https://bank.test/receipt/DAB1C2D3E4',
        },
        asksForNumber: true,
      );
      await _type(tester);
    },
  ),
  (
    name: 'a number that was used',
    hasKeyboard: true,
    open: (tester, language) async {
      await _wait(
        tester,
        language,
        (_) => look(),
        number: (_) => json({
          'code': 'money_used',
          'message': language == AppLanguage.am
              ? 'ይህ ክፍያ ከዚህ በፊት ለሽያጭ S-2026-000009 ውሏል።'
              : 'This payment was already used for sale S-2026-000009.',
        }, 409),
      );
      await _type(tester);
    },
  ),
  (
    name: 'the shop’s app',
    hasKeyboard: false,
    open: (tester, language) => _show(
          tester,
          language,
          {
            'GET /payment-check': (_) => checkSettings(
                  atTill: true,
                  ownerApp: 'https://shop.test/o.apk',
                  phones: [
                    readingPhone('ph1', name: 'Samsung Galaxy A15 5G SM-A156E', isQuiet: true),
                  ],
                ),
          },
          const PaymentCheckScreen(),
        ),
  ),
  (
    name: 'the shop’s app, with no phone that reads',
    hasKeyboard: false,
    open: (tester, language) async {
      await _show(
        tester,
        language,
        {'GET /payment-check': (_) => checkSettings(atTill: true)},
        const PaymentCheckScreen(),
        asksForNumber: true,
      );
      await tester.scrollUntilVisible(find.byKey(const Key('atTill')), 120,
          scrollable: find.byType(Scrollable).first);
      await settle(tester);
    },
  ),
  (
    name: 'the owner’s app, off',
    hasKeyboard: false,
    open: (tester, language) async {
      FakeBankMessages({'state': (_) => notReading(trouble: 'stopped')});
      await _show(tester, language, {'GET /payment-check': (_) => checkSettings()},
          const PaymentCheckScreen());
      await tester.scrollUntilVisible(find.byKey(const Key('moreBanks')), 120,
          scrollable: find.byType(Scrollable).first);
      await settle(tester);
      await tester.tap(find.byKey(const Key('moreBanks')));
      await settle(tester);
      for (final bank in ['telebirr', 'hibret']) {
        await tester.ensureVisible(find.byKey(Key('bank-$bank')));
        await tester.tap(find.byKey(Key('bank-$bank')));
      }
      await settle(tester);
    },
  ),
  (
    name: 'what it reads',
    hasKeyboard: false,
    open: (tester, language) async {
      FakeBankMessages({'state': (_) => notReading()});
      await _show(tester, language, {'GET /payment-check': (_) => checkSettings()},
          const PaymentCheckScreen());
      await tester.ensureVisible(find.byKey(const Key('bank-telebirr')));
      await tester.tap(find.byKey(const Key('bank-telebirr')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('paymentCheckOn')));
      await tester.tap(find.byKey(const Key('paymentCheckOn')));
      await settle(tester);
    },
  ),
  (
    name: 'how to allow it',
    hasKeyboard: false,
    open: (tester, language) async {
      FakeBankMessages({'state': (_) => notReading(), 'ask': (_) => 'settings'});
      await _show(tester, language, {'GET /payment-check': (_) => checkSettings()},
          const PaymentCheckScreen());
      await tester.ensureVisible(find.byKey(const Key('bank-telebirr')));
      await tester.tap(find.byKey(const Key('bank-telebirr')));
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('paymentCheckOn')));
      await tester.tap(find.byKey(const Key('paymentCheckOn')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('paymentCheckAgree')));
      await settle(tester);
    },
  ),
  (
    name: 'the owner’s app, on',
    hasKeyboard: false,
    open: (tester, language) async {
      final on = reading(trouble: 'offline', waiting: 2, worksAsleep: false, banks: ['telebirr', 'cbe']);
      FakeBankMessages({
        'state': (_) => on,
        'look': (_) => on,
        'look_back': (_) => lookBack(unread: [
              {'bank': 'cbe', 'at': 1, 'text': 'Dear Xxxx your account 0*** was credited'},
            ]),
      });
      await _show(
        tester,
        language,
        {'GET /payment-check': (_) => checkSettings(atTill: true, phones: [readingPhone('ph1')])},
        const PaymentCheckScreen(),
      );
    },
  ),
  (
    name: 'the money of a day',
    hasKeyboard: false,
    open: (tester, language) => _show(
          tester,
          language,
          {
            'GET /payment-check/day': (_) => moneyDay(
                  isQuiet: true,
                  withSale: sum(14, '48250.00'),
                  noSale: sum(1, '1250.00'),
                  noMoney: sum(2, '1234567.89'),
                  arrivals: [
                    cameIn('a1', 'alone', payer: _longName),
                    cameIn('a2', 'new', amount: '300.00'),
                    cameIn('a3', 'tied', payment: booked('p3')),
                    cameIn('a4', 'aside'),
                  ],
                  payments: [
                    booked('p1', amount: '1233667.89', cameIn: '900.00'),
                    booked('p2', isNew: true),
                  ],
                ),
          },
          MoneyInScreen(day: DateTime(2026, 12, 28)),
        ),
  ),
  (
    name: 'which sale',
    hasKeyboard: false,
    open: (tester, language) async {
      await _show(
        tester,
        language,
        {
          'GET /payment-check/day': (_) => moneyDay(
                noSale: sum(1, '1250.00'),
                noMoney: sum(2, '2150.00'),
                arrivals: [cameIn('a1', 'alone', payer: _longName)],
                payments: [booked('p1', amount: '900.00'), booked('p2')],
              ),
        },
        MoneyInScreen(day: DateTime(2026, 12, 28)),
      );
      await tester.scrollUntilVisible(find.byKey(const Key('arrival-a1')), 120,
          scrollable: find.byType(Scrollable).first);
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await settle(tester);
    },
  ),
  (
    name: 'the end of the day',
    hasKeyboard: false,
    open: (tester, language) => _show(
          tester,
          language,
          {
            'GET /reports/cash-day': (_) => cashDay(),
            'GET /payment-check/day': (_) => moneyDay(
                  noSale: sum(1, '1250.00'),
                  noMoney: sum(2, '2150.00'),
                  arrivals: [cameIn('a1', 'alone')],
                  payments: [booked('p1', amount: '900.00'), booked('p2')],
                ),
          },
          const EndOfDayScreen(),
        ),
  ),
];

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUpAll(loadRealFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => currentLanguage = AppLanguage.en);

  for (final language in AppLanguage.values) {
    for (final screen in looks) {
      for (final textScale in [1.0, 1.3]) {
        testWidgets('${screen.name} fits a small phone: ${language.name}, text x$textScale',
            (tester) async {
          await initializeDateFormatting('am');
          phone(
            tester,
            height: 640,
            keyboard: screen.hasKeyboard ? 280 : 0,
            textScale: textScale,
          );
          await screen.open(tester, language);
          expect(drawingError(tester), isNull);
          // And all the way down.
          final page = find.byType(Scrollable).first;
          for (var i = 0; i < 6; i++) {
            await tester.drag(page, const Offset(0, -400), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(drawingError(tester), isNull);
          // The money goes on by itself; let it.
          await tester.pumpWidget(const SizedBox());
          await tester.pump(MoneyWait.shownFor);
        });
      }
    }
  }
}
