import 'dart:convert';

import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/screens/credit_detail_screen.dart';
import 'package:estock_mobile/screens/sale_screen.dart';
import 'package:estock_mobile/widgets/money_wait.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';
import 'support/payment_check.dart';

/// The till waiting for the money before a sale is saved, and before a debt
/// is written down as paid.
void main() {
  final binding = TestWidgetsFlutterBinding.ensureInitialized();
  late int spoken;

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
    spoken = 0;
    binding.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('suqe/voice'),
      (call) async {
        spoken++;
        return null;
      },
    );
  });
  tearDown(() => binding.defaultBinaryMessenger
      .setMockMethodCallHandler(const MethodChannel('suqe/voice'), null));

  FakeServer till(Object? Function(http.Request) find, {Object? Function(http.Request)? number}) =>
      FakeServer({
        'GET /payment-check/find': find,
        if (number != null) 'POST /payment-check/number': number,
        'POST /sales': (_) => json({
              'sale': {'id': 's1', 'number': 'S-2026-000012'},
              'warnings': <String>[],
            }, 201),
      });

  /// One coffee at 1,250, paid by telebirr, and the button that saves.
  Future<void> sellByTelebirr(
    WidgetTester tester,
    FakeServer server, {
    bool asksForNumber = false,
    String method = 'Telebirr',
  }) async {
    final state = await shopPhone(server, asksForNumber: asksForNumber);
    await show(tester, state, const Scaffold(body: SaleScreen()));
    await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
    await tester.pump();
    await tester.tap(find.text('Coffee beans 1kg').last);
    await tester.pump();
    await tester.tap(find.text('Cash').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text(method).last);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('completeSale')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  /// The number put in the box, and the button that asks about it.
  Future<void> type(WidgetTester tester, String number) async {
    if (find.byKey(const Key('moneyNumber')).evaluate().isEmpty) {
      await tester.tap(find.byKey(const Key('moneyWaitType')));
      await tester.pump();
    }
    await tester.enterText(find.byKey(const Key('moneyNumber')), number);
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('moneyNumberCheck')));
    await tester.tap(find.byKey(const Key('moneyNumberCheck')));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 50));
  }

  Map<String, dynamic> paid(FakeServer server) =>
      ((server.bodyOf('POST', '/sales')['payments'] as List).single as Map)
          .cast<String, dynamic>();

  group('at the till', () {
    testWidgets('the sale is saved with the money that came, once it came', (tester) async {
      var asks = 0;
      final server = till((request) {
        expect(request.url.queryParameters, {'amount': '1250.00', 'method': 'telebirr'});
        return ++asks < 3 ? look() : look(taken: 'a1', arrivals: [arrival('a1')]);
      });
      await sellByTelebirr(tester, server);
      expect(find.text('Waiting for the money'), findsOneWidget);
      expect(server.asked('POST', '/sales'), isFalse);

      await tester.pump(const Duration(seconds: 2));
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      expect(find.text('ABEBE KEBEDE · …4567 · telebirr'), findsOneWidget);
      expect(spoken, 1);

      // It goes on by itself: nobody has to touch the phone.
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'telebirr', 'amount': '1250.00', 'arrival_id': 'a1'});
      expect(find.textContaining('S-2026-000012'), findsOneWidget);
      expect(asks, 3, reason: 'and it stopped asking');
    });

    testWidgets('the sale is dated when it was saved, not when the wait began', (tester) async {
      final server = till((_) => look());
      await sellByTelebirr(tester, server);
      final began = DateTime.now().toUtc();
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
      final sold = DateTime.parse(server.bodyOf('POST', '/sales')['sold_at'] as String);
      expect(sold.isAfter(began), isTrue,
          reason: 'a sale dated long before it arrives is taken for one kept without a connection');
    });

    testWidgets('cash is not waited for', (tester) async {
      final server = till((_) => look());
      await show(tester, await shopPhone(server), const Scaffold(body: SaleScreen()));
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(server.asked('GET', '/payment-check/find'), isFalse);
      expect(paid(server), {'method': 'cash', 'amount': '1250.00'});
    });

    testWidgets('of a sale paid two ways, only the transfer is waited for', (tester) async {
      final server = till((request) {
        expect(request.url.queryParameters['amount'], '750.00');
        return look(taken: 'a1', arrivals: [arrival('a1', amount: '750.00')]);
      });
      await show(tester, await shopPhone(server), const Scaffold(body: SaleScreen()));
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();
      await tester.ensureVisible(find.byKey(const Key('splitPayment')));
      await tester.tap(find.byKey(const Key('splitPayment')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('amountPaid')), '500');
      await tester.pump();
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pump();
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/sales')['payments'], [
        {'method': 'cash', 'amount': '500.00'},
        {'method': 'telebirr', 'amount': '750.00', 'arrival_id': 'a1'},
      ]);
    });

    testWidgets('sent more than the price, it looks for what was sent', (tester) async {
      final server = till((request) {
        expect(request.url.queryParameters['amount'], '1300.00');
        return look(taken: 'a1', arrivals: [arrival('a1', amount: '1300.00')]);
      });
      await show(tester, await shopPhone(server), const Scaffold(body: SaleScreen()));
      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      await tester.tap(find.text('Coffee beans 1kg').last);
      await tester.pump();
      await tester.tap(find.text('Cash').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telebirr').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('amountPaid')), '1300');
      await tester.pump();
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pump();
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'telebirr', 'amount': '1250.00', 'arrival_id': 'a1'});
    });

    testWidgets('going back keeps the basket and saves nothing', (tester) async {
      final server = till((_) => look());
      await sellByTelebirr(tester, server);
      await tester.tap(find.byKey(const Key('moneyWaitBack')));
      await tester.pumpAndSettle();
      expect(server.asked('POST', '/sales'), isFalse);
      expect(find.text('Coffee beans 1kg'), findsWidgets);
      expect(find.byKey(const Key('completeSale')), findsOneWidget);
    });

    testWidgets('it can always be saved without', (tester) async {
      final server = till((_) => look());
      await sellByTelebirr(tester, server);
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'telebirr', 'amount': '1250.00'});
    });

    testWidgets('two of the same amount: somebody says which', (tester) async {
      final server = till((_) => look(arrivals: [
            arrival('a1', payer: 'ABEBE KEBEDE', minutesAgo: 2),
            arrival('a2', payer: 'SARA TESFAYE', minutesAgo: 0, reference: 'DAB9Z8Y7X6'),
          ]));
      await sellByTelebirr(tester, server);
      expect(find.text('Is it one of these?'), findsOneWidget);
      expect(find.textContaining('2 min ago'), findsOneWidget);
      await tester.tap(find.byKey(const Key('moneyPick-a2')));
      await tester.pump(const Duration(milliseconds: 100));
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      await tester.tap(find.byKey(const Key('moneyWaitGoOn')));
      await tester.pumpAndSettle();
      expect(paid(server)['arrival_id'], 'a2');
    });

    testWidgets('nobody reads that bank any more: the sale just goes on', (tester) async {
      final server = till((_) => look(isWatched: false));
      await sellByTelebirr(tester, server);
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'telebirr', 'amount': '1250.00'});
    });

    testWidgets('the owner’s phone is off: it says since when, and what to do', (tester) async {
      final server = till((_) => look(isQuiet: true));
      await sellByTelebirr(tester, server);
      expect(find.byKey(const Key('moneyWaitQuiet')), findsOneWidget);
      expect(find.textContaining('Last heard from:'), findsOneWidget);
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
    });

    testWidgets('with no connection it says so, goes on looking, and never blocks a sale',
        (tester) async {
      var isDown = true;
      final server = till((_) {
        if (isDown) throw http.ClientException('no signal');
        return look(taken: 'a1', arrivals: [arrival('a1')]);
      });
      await sellByTelebirr(tester, server);
      expect(find.byKey(const Key('moneyWaitCut')), findsOneWidget);
      expect(find.byKey(const Key('moneyWaitSkip')), findsOneWidget);
      isDown = false;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server)['arrival_id'], 'a1');
    });
  });

  group('the number on the customer’s phone', () {
    testWidgets('one that was used before is refused, in the server’s words', (tester) async {
      final server = till((_) => look(), number: (_) => json({
            'code': 'money_used',
            'message': 'This payment was already used for sale S-2026-000009.',
          }, 409));
      await sellByTelebirr(tester, server);
      await type(tester, 'dab1 c2d3 e4');
      expect(server.bodyOf('POST', '/payment-check/number'),
          {'number': 'dab1 c2d3 e4', 'amount': '1250.00', 'method': 'telebirr'});
      expect(find.byKey(const Key('moneyNumberRefused')), findsOneWidget);
      expect(find.text('This payment was already used for sale S-2026-000009.'), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberSave')), findsNothing);
      expect(server.asked('POST', '/sales'), isFalse);

      // Another number is another question.
      await tester.enterText(find.byKey(const Key('moneyNumber')), 'dab1');
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.textContaining('already used'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('moneyWaitSkip')));
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
    });

    testWidgets('what is no number at all is said beside the box', (tester) async {
      final server = till((_) => look(), number: (_) => json({
            'code': 'not_a_number',
            'message': 'That does not look like a payment number.',
          }, 422));
      await sellByTelebirr(tester, server);
      await type(tester, 'hello');
      expect(find.text('That does not look like a payment number.'), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberRefused')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('moneyWaitSkip')));
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
    });

    testWidgets('the bank’s whole message can be pasted, and its lines stay apart', (tester) async {
      const message = 'Dear customer\nYour transaction number is DAB1C2D3E4\nThank you for using telebirr';
      final server = till((_) => look(), number: (_) => {
            'reference': 'DAB1C2D3E4',
            'arrival': arrival('a1'),
            'receipt_url': null,
          });
      await sellByTelebirr(tester, server);
      await type(tester, message);
      // Joined without a space, the number would be DAB1C2D3E4THANK.
      expect(server.bodyOf('POST', '/payment-check/number')['number'], message);
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server)['reference'], anyOf(isNull, 'DAB1C2D3E4'));
    });

    testWidgets('the keyboard’s search key checks the number, as the button does', (tester) async {
      final server = till((_) => look(), number: (_) => json({
            'code': 'not_a_number',
            'message': 'That does not look like a payment number.',
          }, 422));
      await sellByTelebirr(tester, server);
      await tester.tap(find.byKey(const Key('moneyWaitType')));
      await tester.pump();
      await tester.enterText(find.byKey(const Key('moneyNumber')), 'hello');
      await tester.testTextInput.receiveAction(TextInputAction.search);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 50));
      expect(find.text('That does not look like a payment number.'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('moneyWaitSkip')));
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
    });

    testWidgets('one whose money is in is as good as seeing it', (tester) async {
      final server = till((_) => look(), number: (_) => {
            'reference': 'DAB1C2D3E4',
            'arrival': arrival('a1'),
            'receipt_url': null,
          });
      await sellByTelebirr(tester, server);
      await type(tester, 'DAB1C2D3E4');
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server)['arrival_id'], 'a1');
    });

    testWidgets('a new one: the bank’s page, or save with it, or its message still comes',
        (tester) async {
      var isIn = false;
      final server = till(
        (_) => isIn
            // Ten minutes old, so not taken without asking; the number says it is theirs.
            ? look(arrivals: [arrival('a1', minutesAgo: 10), arrival('a2', reference: 'X')])
            : look(),
        number: (_) => {
          'reference': 'DAB1C2D3E4',
          'arrival': null,
          'receipt_url': 'https://bank.test/receipt/DAB1C2D3E4',
        },
      );
      await sellByTelebirr(tester, server);
      await type(tester, 'DAB1C2D3E4');
      expect(find.byKey(const Key('moneyNumberNew')), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberPage')), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberSave')), findsOneWidget);
      isIn = true;
      await tester.pump(const Duration(seconds: 2));
      await tester.pump();
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server)['arrival_id'], 'a1');
    });

    testWidgets('saved with the number, the server ties the money when it comes', (tester) async {
      final server = till((_) => look(), number: (_) => {
            'reference': 'DAB1C2D3E4',
            'arrival': null,
            'receipt_url': null,
          });
      await sellByTelebirr(tester, server);
      await type(tester, 'DAB1C2D3E4');
      expect(find.byKey(const Key('moneyNumberPage')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('moneyNumberSave')));
      await tester.tap(find.byKey(const Key('moneyNumberSave')));
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'telebirr', 'amount': '1250.00', 'reference': 'DAB1C2D3E4'});
    });

    testWidgets('with no connection the number goes with the sale all the same', (tester) async {
      final server = till(
        (_) => throw http.ClientException('no signal'),
        number: (_) => throw http.ClientException('no signal'),
      );
      await sellByTelebirr(tester, server);
      await type(tester, 'dab1 c2d3 e4');
      expect(find.text('The number could not be checked'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('moneyNumberSave')));
      await tester.tap(find.byKey(const Key('moneyNumberSave')));
      await tester.pumpAndSettle();
      expect(paid(server)['reference'], 'DAB1C2D3E4');
    });

    test('is found in whatever was pasted, as the server finds it', () {
      expect(tidyNumber(' dab1 c2d3 e4 '), 'DAB1C2D3E4');
      expect(tidyNumber('Dear Abebe, you have paid ETB 1,250.00. Your transaction number is DAB1C2D3E4. '
          'To download: https://bank.test/receipt/DAB1C2D3E4'), 'DAB1C2D3E4');
      expect(tidyNumber('https://bank.test/?id=FT26123ABCDE12345678'), 'FT26123ABCDE');
      expect(tidyNumber('https://bank.test/receipt/123456789/'), '123456789');
      expect(tidyNumber('x' * 500), hasLength(40), reason: 'the server takes no more than 120');
      expect(tidyNumber('//'), '');
    });
  });

  group('where no phone reads the messages', () {
    Map<String, Object?> newNumber({String? page}) =>
        {'reference': 'DAB1C2D3E4', 'arrival': null, 'receipt_url': page};

    testWidgets('the number is asked for at once, and goes with the sale', (tester) async {
      final server = till(
        (_) => fail('there is nothing to wait for'),
        number: (_) => newNumber(page: 'https://bank.test/receipt/DAB1C2D3E4'),
      );
      await sellByTelebirr(tester, server, asksForNumber: true);
      expect(find.text('Waiting for the money'), findsNothing);
      expect(find.text('Ask the customer to pay now, then type the payment number.'), findsOneWidget);
      expect(server.asked('POST', '/sales'), isFalse);

      await type(tester, 'dab1 c2d3 e4');
      expect(find.text('This number was not used before'), findsOneWidget);
      expect(find.text('See the amount on the bank’s own page.'), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberPage')), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('moneyNumberSave')));
      await tester.tap(find.byKey(const Key('moneyNumberSave')));
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'telebirr', 'amount': '1250.00', 'reference': 'DAB1C2D3E4'});
      expect(server.asked('GET', '/payment-check/find'), isFalse);
      expect(spoken, 0, reason: 'nobody has seen any money');
    });

    testWidgets('one that was used before is refused', (tester) async {
      final server = till((_) => look(), number: (_) => json({
            'code': 'money_used',
            'message': 'This payment was already used for sale S-2026-000009.',
          }, 409));
      await sellByTelebirr(tester, server, asksForNumber: true);
      await type(tester, 'DAB1C2D3E4');
      expect(find.byKey(const Key('moneyNumberRefused')), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberSave')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('moneyWaitBack')));
      await tester.tap(find.byKey(const Key('moneyWaitBack')));
      await tester.pumpAndSettle();
      expect(server.asked('POST', '/sales'), isFalse);
    });

    testWidgets('a bank with no page of its own: the customer’s phone is what there is',
        (tester) async {
      final server = till((_) => look(), number: (_) => newNumber());
      await sellByTelebirr(tester, server, asksForNumber: true, method: 'Bank transfer');
      await type(tester, 'DAB1C2D3E4');
      expect(server.bodyOf('POST', '/payment-check/number')['method'], 'bank_transfer');
      expect(find.text('Look at the amount and the time on the customer’s phone.'), findsOneWidget);
      expect(find.byKey(const Key('moneyNumberPage')), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('moneyWaitSkip')));
      await tester.tap(find.byKey(const Key('moneyWaitSkip')));
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'bank_transfer', 'amount': '1250.00'},
          reason: 'it can always be saved without');
    });

    testWidgets('with no connection it promises no later look', (tester) async {
      final server =
          till((_) => look(), number: (_) => throw http.ClientException('no signal'));
      await sellByTelebirr(tester, server, asksForNumber: true);
      await type(tester, 'DAB1C2D3E4');
      expect(find.text('The number could not be checked'), findsOneWidget);
      expect(find.text('It is kept with the payment.'), findsOneWidget);
      await tester.ensureVisible(find.byKey(const Key('moneyNumberSave')));
      await tester.tap(find.byKey(const Key('moneyNumberSave')));
      await tester.pumpAndSettle();
      expect(paid(server)['reference'], 'DAB1C2D3E4');
    });

    testWidgets('its message came after all: the money is in', (tester) async {
      final server = till((_) => look(), number: (_) => {
            'reference': 'DAB1C2D3E4',
            'arrival': arrival('a1'),
            'receipt_url': null,
          });
      await sellByTelebirr(tester, server, asksForNumber: true);
      await type(tester, 'DAB1C2D3E4');
      expect(find.byKey(const Key('moneyIsIn')), findsOneWidget);
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      expect(paid(server)['arrival_id'], 'a1');
    });

    testWidgets('cash is not asked about', (tester) async {
      final server = till((_) => look());
      await sellByTelebirr(tester, server, asksForNumber: true, method: 'Cash');
      await tester.pumpAndSettle();
      expect(paid(server), {'method': 'cash', 'amount': '1250.00'});
    });
  });

  group('a debt paid back', () {
    const debt = {
      'id': 'c1',
      'reference': 'CR-2026-000003',
      'kind': 'receivable',
      'status': 'outstanding',
      'branch_id': 'b1',
      'customer_id': 'cust-1',
      'original_amount': '8200.00',
      'amount_paid': '0.00',
      'balance': '8200.00',
      'currency': 'ETB',
      'issued_on': '2026-10-04',
      'counterparty_name': 'Yonas Alemu',
      'is_overdue': false,
    };

    Future<void> take(WidgetTester tester) async {
      await tester.tap(find.byKey(const Key('takePayment')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Telebirr').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('confirmPayment')));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
    }

    testWidgets('waits for the money too, and a lost answer does not lose the money seen',
        (tester) async {
      var isLost = true;
      var asks = 0;
      final server = FakeServer({
        'GET /credit/transactions': (_) => {'items': [debt], 'total': 1},
        'GET /credit/transactions/c1': (_) => debt,
        'GET /credit/transactions/c1/payments': (_) => <Object>[],
        'GET /credit/transactions/c1/activities': (_) => <Object>[],
        'GET /payment-check/find': (request) {
          asks++;
          expect(request.url.queryParameters, {'amount': '8200.00', 'method': 'telebirr'});
          return look(taken: 'a1', arrivals: [arrival('a1', amount: '8200.00')]);
        },
        'POST /credit/transactions/c1/payments': (_) {
          if (isLost) throw http.ClientException('the reply was lost');
          return {...debt, 'balance': '0.00', 'amount_paid': '8200.00', 'status': 'paid'};
        },
      });
      await show(tester, await shopPhone(server), const CreditDetailScreen(transactionId: 'c1'));
      await tester.pumpAndSettle();
      await take(tester);
      await tester.pump(MoneyWait.shownFor);
      await tester.pumpAndSettle();
      final first = server.bodyOf('POST', '/credit/transactions/c1/payments');
      expect(first['arrival_id'], 'a1');

      isLost = false;
      ScaffoldMessenger.of(tester.element(find.byType(CreditDetailScreen))).clearSnackBars();
      await tester.pumpAndSettle();
      await take(tester);
      await tester.pumpAndSettle();
      expect(asks, 1, reason: 'the money may be tied to the first try already');
      final second = server.bodyOf('POST', '/credit/transactions/c1/payments');
      expect(jsonEncode(second), jsonEncode(first), reason: 'one payment, sent twice');
    });

    testWidgets('brings its number where no phone reads the messages', (tester) async {
      final server = FakeServer({
        'GET /credit/transactions': (_) => {'items': [debt], 'total': 1},
        'GET /credit/transactions/c1': (_) => debt,
        'GET /credit/transactions/c1/payments': (_) => <Object>[],
        'GET /credit/transactions/c1/activities': (_) => <Object>[],
        'POST /payment-check/number': (_) =>
            {'reference': 'DAB1C2D3E4', 'arrival': null, 'receipt_url': null},
        'POST /credit/transactions/c1/payments': (_) =>
            {...debt, 'balance': '0.00', 'amount_paid': '8200.00', 'status': 'paid'},
      });
      await show(tester, await shopPhone(server, asksForNumber: true),
          const CreditDetailScreen(transactionId: 'c1'));
      await tester.pumpAndSettle();
      await take(tester);
      await type(tester, 'DAB1C2D3E4');
      await tester.ensureVisible(find.byKey(const Key('moneyNumberSave')));
      await tester.tap(find.byKey(const Key('moneyNumberSave')));
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/credit/transactions/c1/payments')['reference'], 'DAB1C2D3E4');
    });
  });
}
