import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/sale.dart';
import 'package:estock_mobile/screens/end_of_day_screen.dart';
import 'package:estock_mobile/screens/evening_message_screen.dart';
import 'package:estock_mobile/screens/sales_history_screen.dart';
import 'package:estock_mobile/screens/stock_by_hand_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show drawingError, phone, settle;
import 'support/evening.dart';
import 'support/fake_server.dart';
import 'support/payment_check.dart' show shopPhone;
import 'support/real_fonts.dart';

typedef Routes = Map<String, Object? Function(http.Request)>;

/// A state of the screens that a shop can meet, and how to get to it.
typedef Look = ({
  String name,
  Future<void> Function(WidgetTester tester, AppLanguage language) open,
});

Future<void> _show(
  WidgetTester tester,
  AppLanguage language,
  Widget screen,
  Routes routes,
) async {
  final state = await shopPhone(FakeServer(routes));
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

Routes _evening(Map<String, Object?> state, {Map<String, Object?> Function()? day}) => {
      'GET /evening-message/day': (_) => (day ?? dayAnswer)(),
      'GET /evening-message': (_) => state,
      'POST /evening-message/code': (_) => connectCode,
    };

Future<void> _toTheEnd(WidgetTester tester) async {
  await tester.drag(find.byType(Scrollable).first, const Offset(0, -3000));
  await settle(tester);
}

const _screen = EveningMessageScreen();
const _long = 'Woldegebriel Gebremariam Teklehaymanot';

final looks = <Look>[
  (
    name: 'where to look, and nothing on Telegram yet',
    open: (tester, language) => _show(tester, language, _screen, _evening(eveningState())),
  ),
  (
    name: 'what Telegram would do',
    open: (tester, language) async {
      await _show(tester, language, _screen, _evening(eveningState(isWorking: false)));
      await _toTheEnd(tester);
    },
  ),
  (
    name: 'all is good, and it comes',
    open: (tester, language) => _show(
          tester,
          language,
          _screen,
          _evening(
            eveningState(isConnected: true),
            day: () => dayAnswer(state: 'good', lines: [
              ('answer', language == AppLanguage.am ? 'ሁሉም ልክ ነው።' : 'All is good.', null),
              ('shop', 'Merkato Wholesale · 29', null),
              ('good', language == AppLanguage.am ? 'መሳቢያው ልክ ነው።' : 'The drawer is right.', 'cash'),
              ('figure', language == AppLanguage.am ? '14 ሽያጭ፦ በጥሬ ገንዘብ 13,750' : '14 sales: cash 13,750', 'sales'),
            ]),
          ),
        ),
  ),
  (
    name: 'it comes, and others get it too',
    open: (tester, language) async {
      await _show(
        tester,
        language,
        _screen,
        _evening(eveningState(
          isConnected: true,
          chatName: _long,
          others: [
            otherReader('r1'),
            otherReader('r2', name: _long, chatName: 'Wolde the manager', isOn: false),
          ],
        )),
      );
      await _toTheEnd(tester);
    },
  ),
  (
    name: 'blocked there',
    open: (tester, language) async {
      await _show(tester, language, _screen,
          _evening(eveningState(isConnected: true, wasBlocked: true)));
      await _toTheEnd(tester);
    },
  ),
  (
    name: 'no bot yet, on a quiet day',
    open: (tester, language) => _show(
          tester,
          language,
          _screen,
          _evening(
            eveningState(hasBot: false),
            day: () => dayAnswer(state: 'empty', isOver: false, lines: [
              (
                'answer',
                language == AppLanguage.am ? 'ዛሬ እስካሁን የተሸጠ ነገር የለም።' : 'Nothing is sold yet today.',
                null,
              ),
              ('shop', 'Merkato Wholesale · 29', null),
            ]),
          ),
        ),
  ),
  (
    name: 'when should it come',
    open: (tester, language) async {
      await _show(tester, language, _screen, _evening(eveningState(isConnected: true)));
      await tester.scrollUntilVisible(find.byKey(const Key('eveningTime')), 120,
          scrollable: find.byType(Scrollable).first);
      await settle(tester);
      await tester.tap(find.byKey(const Key('eveningTime')));
      await settle(tester);
    },
  ),
  (
    name: 'how to connect',
    open: (tester, language) async {
      await _show(tester, language, _screen, _evening(eveningState()));
      await _toTheEnd(tester);
      await tester.tap(find.byKey(const Key('connectTelegram')));
      await settle(tester);
    },
  ),
  (
    name: 'how to connect another phone',
    open: (tester, language) async {
      await _show(tester, language, _screen, _evening(eveningState()));
      await _toTheEnd(tester);
      await tester.tap(find.byKey(const Key('connectTelegram')));
      await settle(tester);
      await tester.ensureVisible(find.byKey(const Key('otherPhone')));
      await tester.tap(find.byKey(const Key('otherPhone')));
      await settle(tester);
      await tester.ensureVisible(find.byKey(const Key('copyNumber')));
      await settle(tester);
    },
  ),
  (
    name: 'connected',
    open: (tester, language) async {
      var isConnected = false;
      await _show(tester, language, _screen, {
        ..._evening(eveningState()),
        'GET /evening-message': (_) =>
            eveningState(isConnected: isConnected, chatName: _long),
      });
      await _toTheEnd(tester);
      await tester.tap(find.byKey(const Key('connectTelegram')));
      await settle(tester);
      isConnected = true;
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
    },
  ),
  (
    name: 'stock changed by hand',
    open: (tester, language) => _show(
          tester,
          language,
          StockByHandScreen(day: DateTime(2026, 12, 29)),
          {
            'GET /stock/movements': (_) => {
                  'items': [
                    byHand('Coffee beans 1kg'),
                    byHand('Cement bag 50kg, the grey one from Dire Dawa',
                        quantity: '-1250.500', reason: 'adjustment', by: _long,
                        note: 'The count was wrong last week, we found it out only today'),
                    byHand('Sugar 50kg', quantity: '3.000', reason: 'count_adjustment', note: null),
                  ],
                  'total': 60,
                },
          },
        ),
  ),
  (
    name: 'what was cancelled',
    open: (tester, language) => _show(
          tester,
          language,
          SalesHistoryScreen(day: DateTime(2026, 12, 29), isCancelled: true),
          {
            'GET /sales': (_) => {
                  'items': [
                    cancelledSale('s1', by: _long, why: 'The customer changed their mind and left'),
                    cancelledSale('s2'),
                  ],
                  'total': 2,
                },
          },
        ),
  ),
  (
    name: 'the end of the day leads to it',
    open: (tester, language) async {
      await _show(tester, language, const EndOfDayScreen(), {
        'GET /reports/cash-day': (_) => {
              'day': '2026-12-29',
              'branch_id': 'b1',
              'branch_name': 'Merkato Main',
              'currency': 'ETB',
              'usual_float': '500.00',
              'cash_in': '13750.00',
              'cash_out': '0.00',
              'methods': [
                {
                  'method': 'cash',
                  'money_in': '13750.00',
                  'money_out': '0.00',
                  'net': '13750.00',
                  'sales': '13750.00',
                },
              ],
              'count': null,
            },
      });
      await _toTheEnd(tester);
    },
  ),
];

Map<String, Object?> cancelledSale(String id, {String by = 'Hana Tesfaye', String? why}) => {
      'id': id,
      'number': 'S-2026-0000$id',
      'status': 'voided',
      'total_amount': '1700.00',
      'amount_paid': '1700.00',
      'balance_due': '0.00',
      'currency': 'ETB',
      'customer_name': 'Selam Alemu',
      'sold_at': '2026-12-27T08:10:00Z',
      'voided_at': '2026-12-29T11:05:00Z',
      'voided_by_name': by,
      'void_reason': why,
      'lines': [
        {'description': 'Coffee beans 1kg', 'quantity': '1.000', 'unit_price': '1700.00'},
      ],
    };

void main() {
  setUpAll(loadRealFonts);
  setUp(() => SharedPreferences.setMockInitialValues({}));
  tearDown(() => currentLanguage = AppLanguage.en);

  test('the sale used here is one the app can read', () {
    expect(Sale.fromJson(cancelledSale('s1')).cancelling, hasLength(1));
  });

  for (final language in AppLanguage.values) {
    for (final screen in looks) {
      for (final textScale in [1.0, 1.3]) {
        testWidgets('${screen.name}: ${language.name}, text x$textScale', (tester) async {
          await initializeDateFormatting('am');
          phone(tester, height: 640, textScale: textScale);
          await screen.open(tester, language);
          expect(drawingError(tester), isNull);
        });
      }
    }
  }
}
