import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/screens/credit_detail_screen.dart';
import 'package:estock_mobile/screens/credit_screen.dart';
import 'package:estock_mobile/screens/customers_screen.dart';
import 'package:estock_mobile/screens/old_debt_screen.dart';
import 'package:estock_mobile/screens/pay_to_screen.dart';
import 'package:estock_mobile/widgets/write_to_customer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show drawingError, phone, settle;
import 'support/debt_page.dart';
import 'support/fake_server.dart';
import 'support/payment_check.dart' show shopPhone;
import 'support/real_fonts.dart';

const _longName = 'ወልደገብርኤል ገብረማርያም ተክለሃይማኖት';
const _ownerMay = [
  'sale:view',
  'customer:view',
  'customer:manage',
  'credit:view',
  'credit:create',
  'credit:payment',
  'credit:followup',
  'credit:duedate',
  'settings:manage',
];

/// What a screen is shown on, and the keyboard over it or not.
typedef _Look = ({
  String name,
  bool hasKeyboard,
  Future<void> Function(WidgetTester tester, AppLanguage language) open,
});

Map<String, Object? Function(http.Request)> _routes() {
  final person = customer(name: _longName, telegram: 'woldegebriel_teklehaymanot');
  final claims = [
    claim('k1',
        amount: '125000.00',
        number: 'FT26123ABCD9876543210',
        customerName: _longName,
        receiptUrl: 'https://bank.test/r/DAB'),
  ];
  final debts = [
    debt('1', balance: '125000.00', isOverdue: true, name: _longName, mayTakeBack: true, whatFor:
        'ሁለት ኩንታል ዱቄት፣ አምስት ሊትር ዘይትና ሦስት ኪሎ ስኳር'),
    debt('2', balance: '400.00', whatFor: 'ስኳር', name: _longName),
  ];
  return {
    'GET /customers/c1/history': (_) => history(
          of: person,
          owes: '125400.00',
          debts: debts,
          page: {
            'link': customerLink,
            'last_message_at': '2026-12-20T09:00:00Z',
            'opened_at': '2026-12-21T09:00:00Z',
            'claims': [
              for (final one in claims) {...one}..remove('customer_name'),
            ],
          },
        ),
    'GET /customers/c1': (_) => person,
    'POST /customers/c1/message': (_) => {
          ...message(
            telegram: 'woldegebriel_teklehaymanot',
            hasAccounts: false,
            lastMessageAt: '2026-12-20T09:00:00Z',
            openedAt: '2026-12-21T09:00:00Z',
          ),
          'link': 'https://123-123-123-123.sslip.io/d/k3jq9mzt2ck3jq9mzt2c',
        },
    'POST /customers/c1/message/sent': (_) => {'id': 'a1'},
    'POST /customers/c1/payments': (_) => json({
          'payment_id': 'p9',
          'amount': '125000.00',
          'method': 'cash',
          'debts_paid': 2,
          'left': '400.00',
        }, 201),
    'GET /credit/claims': (_) => claims,
    'GET /credit/summary': (_) => {
          'kind': 'receivable',
          'currency': 'ETB',
          'total_outstanding': '125400.00',
          'overdue': '125000.00',
          'transaction_count': 2,
          'party_count': 1,
        },
    'GET /credit/transactions': (_) => {'items': debts, 'total': 2},
    'GET /credit/transactions/1': (_) => debts.first,
    'GET /credit/transactions/1/activities': (_) => <Object>[],
    'GET /credit/transactions/1/payments': (_) => [
          {
            'id': 'p1',
            'amount': '300.00',
            'method': 'telebirr',
            'paid_at': '2026-12-28T09:41:00Z',
            'reference': 'DAB1C2D3E4',
            'is_reversal': false,
            'is_reversed': false,
            'handover_amount': '125000.00',
            'by_itself': true,
          },
        ],
    'GET /business/pay-to': (_) => payTo(accounts: [
          account('telebirr', 'telebirr', '0911 23 45 67', name: _longName),
          account('cbe', 'Commercial Bank of Ethiopia', '1000512345678', name: _longName),
        ]),
  };
}

Future<void> _show(WidgetTester tester, AppLanguage language, Widget screen) async {
  final state = await shopPhone(FakeServer(_routes()), permissions: _ownerMay);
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

Future<void> _tap(WidgetTester tester, String key) async {
  // A list builds what is on the screen, and no more.
  if (find.byKey(Key(key)).evaluate().isEmpty) {
    await tester.scrollUntilVisible(find.byKey(Key(key)), 120,
        scrollable: find.byType(Scrollable).first);
  }
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.pump();
  await tester.tap(find.byKey(Key(key)));
  await settle(tester);
}

Future<void> _write(WidgetTester tester, AppLanguage language) async {
  await _show(tester, language, const CustomerScreen(customerId: 'c1'));
  await _tap(tester, 'remindCustomer');
}

final looks = <_Look>[
  (
    name: 'the customer',
    hasKeyboard: false,
    open: (tester, language) =>
        _show(tester, language, const CustomerScreen(customerId: 'c1')),
  ),
  (
    name: 'a payment on all they owe',
    hasKeyboard: true,
    open: (tester, language) async {
      await _show(tester, language, const CustomerScreen(customerId: 'c1'));
      await _tap(tester, 'takeFromCustomer');
    },
  ),
  (
    name: 'what was taken, with a thank-you',
    hasKeyboard: false,
    open: (tester, language) async {
      await _show(tester, language, const CustomerScreen(customerId: 'c1'));
      await _tap(tester, 'takeFromCustomer');
      await _tap(tester, 'confirmPayment');
      expect(find.byType(SnackBarAction), findsOneWidget);
    },
  ),
  (name: 'a message', hasKeyboard: false, open: _write),
  (
    name: 'a message that went',
    hasKeyboard: false,
    open: (tester, language) async {
      writtenMessages(tester);
      await _write(tester, language);
      await _tap(tester, 'sendSms');
      expect(find.byKey(const Key('messageNoted')), findsOneWidget);
    },
  ),
  (
    name: 'words of their own',
    hasKeyboard: true,
    open: (tester, language) async {
      await _write(tester, language);
      await _tap(tester, 'changeWords');
    },
  ),
  (
    name: 'closing the link',
    hasKeyboard: false,
    open: (tester, language) async {
      await _show(tester, language, const CustomerScreen(customerId: 'c1'));
      await _tap(tester, 'closeTheirPage');
    },
  ),
  (
    name: 'the credit list',
    hasKeyboard: false,
    open: (tester, language) => _show(tester, language, const CreditScreen()),
  ),
  (
    name: 'one debt',
    hasKeyboard: false,
    open: (tester, language) =>
        _show(tester, language, const CreditDetailScreen(transactionId: '1')),
  ),
  (
    name: 'an old debt',
    hasKeyboard: true,
    open: (tester, language) => _show(
        tester, language, const OldDebtScreen(customerId: 'c1', name: _longName)),
  ),
  (
    name: 'where customers pay',
    hasKeyboard: false,
    open: (tester, language) => _show(tester, language, const PayToScreen()),
  ),
  (
    name: 'an account',
    hasKeyboard: true,
    open: (tester, language) async {
      await _show(tester, language, const PayToScreen());
      await _tap(tester, 'payToAdd');
    },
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
          final page = find.byType(Scrollable).last;
          for (var i = 0; i < 6; i++) {
            await tester.drag(page, const Offset(0, -300), warnIfMissed: false);
            await tester.pump(const Duration(milliseconds: 100));
          }
          expect(drawingError(tester), isNull);
        });
      }
    }

    testWidgets('the three ways to send stand in one row: ${language.name}', (tester) async {
      await initializeDateFormatting('am');
      phone(tester, height: 640, textScale: 1.3);
      await _write(tester, language);
      expect(find.byType(WriteToCustomer), findsOneWidget);
      final ways = [
        for (final key in ['sendSms', 'sendTelegram', 'copyMessage'])
          tester.getRect(find.byKey(Key(key))),
      ];
      expect(ways.map((one) => one.top.round()).toSet(), hasLength(1));
      expect(ways.map((one) => one.width.round()).toSet(), hasLength(1));
      expect(ways.map((one) => one.height.round()).toSet(), hasLength(1));
    });
  }
}
