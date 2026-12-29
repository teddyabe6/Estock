import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/text_message.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/customer.dart';
import 'package:estock_mobile/models/debt_page.dart';
import 'package:estock_mobile/screens/credit_detail_screen.dart';
import 'package:estock_mobile/screens/credit_screen.dart';
import 'package:estock_mobile/screens/customers_screen.dart';
import 'package:estock_mobile/screens/notifications_screen.dart';
import 'package:estock_mobile/screens/old_debt_screen.dart';
import 'package:estock_mobile/screens/pay_to_screen.dart';
import 'package:estock_mobile/screens/sale_screen.dart';
import 'package:estock_mobile/widgets/write_to_customer.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/debt_page.dart';
import 'support/fake_server.dart';
import 'support/payment_check.dart' show shopPhone;

/// Whoever serves: takes money and chases it, and changes no settings.
const seller = [
  'sale:create',
  'sale:view',
  'customer:view',
  'credit:view',
  'credit:create',
  'credit:payment',
  'credit:followup',
];

const _ok = {'ok': true};
http.Response _nothing(http.Request _) => http.Response('', 204);

/// The screen on a phone tall enough to hold all of it.
Future<void> open(WidgetTester tester, AppState state, Widget screen) async {
  tester.view.physicalSize = const Size(390 * 3, 1900 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    state: state,
    // A new one each time, or what was open before stays open.
    child: MaterialApp(key: UniqueKey(), theme: EstockTheme.light(), home: screen),
  ));
  await tester.pumpAndSettle();
}

/// A page with nothing on it but the way to write to Abebe.
Future<void> write(
  WidgetTester tester,
  AppState state, {
  MessageKind kind = MessageKind.reminder,
  String? creditId,
  String? paymentId,
}) async {
  await open(
    tester,
    state,
    Scaffold(
      body: Builder(
        builder: (context) => TextButton(
          key: const Key('write'),
          onPressed: () => writeToCustomer(
            context,
            customerId: 'c1',
            name: 'Abebe Kebede',
            kind: kind,
            creditId: creditId,
            paymentId: paymentId,
          ),
          child: const Text('…'),
        ),
      ),
    ),
  );
  await tap(tester, 'write');
}

Future<void> tap(WidgetTester tester, String key) async {
  await tester.ensureVisible(find.byKey(Key(key)));
  await tester.tap(find.byKey(Key(key)));
  await tester.pumpAndSettle();
}

Future<void> type(WidgetTester tester, String key, String text) async {
  await tester.enterText(find.byKey(Key(key)), text);
  await tester.pumpAndSettle();
}

/// The message as it stands in its bubble.
String bubble(WidgetTester tester) => tester
    .widgetList<Text>(
        find.descendant(of: find.byKey(const Key('messageBubble')), matching: find.byType(Text)))
    .map((text) => text.data)
    .join('\n');

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
    await initializeDateFormatting('am');
  });

  group('writing to a customer', () {
    Map<String, Object? Function(http.Request)> routes([Map<String, Object?>? said]) => {
          'POST /customers/c1/message': (_) => said ?? message(),
          'POST /customers/c1/message/sent': (_) => {'id': 'a1'},
          'DELETE /customers/c1/message/sent/a1': _nothing,
        };

    testWidgets('a reminder goes from this phone’s own messages, and is written down',
        (tester) async {
      final server = FakeServer(routes());
      final written = writtenMessages(tester);
      await write(tester, await shopPhone(server, permissions: seller));
      expect(server.bodyOf('POST', '/message'), {'kind': 'reminder'});
      // In the language they were last written to in, not the app's.
      const am = 'ሰላም አበበ፣ በአልማዝ ሱቅ 1,200.00 ብር ዕዳ አለብዎት። ሲመችዎ ይክፈሉ። እናመሰግናለን!';
      expect(bubble(tester), '$am\n$customerLink');
      expect(find.text('You send it yourself. Suqe sends nothing to your customers.'),
          findsOneWidget);

      await tap(tester, 'sendSms');
      expect(written, [
        {'phone': '+251911234567', 'text': '$am\n$customerLink'},
      ]);
      expect(server.bodyOf('POST', '/message/sent'), {'language': 'am'});
      expect(find.byKey(const Key('messageNoted')), findsOneWidget);

      // Pressed again, or copied as well, it is still one message.
      final asked = server.sent.length;
      await tap(tester, 'sendSms');
      expect(written, hasLength(2));
      expect(server.sent, hasLength(asked));

      // It was opened there and never sent.
      await tap(tester, 'messageNotSent');
      expect(server.asked('DELETE', '/customers/c1/message/sent/a1'), isTrue);
      expect(find.byKey(const Key('messageNoted')), findsNothing);
    });

    testWidgets('in the other language, with this person’s own words at the end', (tester) async {
      final server = FakeServer(routes());
      final written = writtenMessages(tester);
      await write(tester, await shopPhone(server, permissions: seller));
      await tap(tester, 'messageIn-en');
      expect(bubble(tester), contains('Hello Abebe, you owe Almaz Suq 1,200.00 birr.'));
      await tap(tester, 'changeWords');
      await type(tester, 'words-en', 'See you on Friday.');
      expect(bubble(tester),
          'Hello Abebe, you owe Almaz Suq 1,200.00 birr. See you on Friday.\n$customerLink');
      await tap(tester, 'sendSms');
      expect(written.single['text'], contains('See you on Friday.\n$customerLink'));
      expect(server.bodyOf('POST', '/message/sent'), {'language': 'en'});
    });

    testWidgets('the owner may keep their words for every reminder', (tester) async {
      final server = FakeServer({
        ...routes(),
        'PUT /credit/reminder-words': (_) => {'words': 'እንገናኝ።'},
      });
      writtenMessages(tester);
      await write(tester, await shopPhone(server));
      await tap(tester, 'changeWords');
      await type(tester, 'words-am', ' እንገናኝ። ');
      await tap(tester, 'keepWords');
      expect(server.asked('PUT', '/credit/reminder-words'), isFalse);
      await tap(tester, 'sendSms');
      expect(server.bodyOf('PUT', '/credit/reminder-words'),
          {'language': 'am', 'words': 'እንገናኝ።'});
    });

    testWidgets('and nobody else; a thank-you has no words to change', (tester) async {
      final server = FakeServer(routes(message(mayKeepWords: false)));
      await write(tester, await shopPhone(server, permissions: seller));
      await tap(tester, 'changeWords');
      expect(find.byKey(const Key('keepWords')), findsNothing);

      final thanks = FakeServer(routes(message(canChange: false)));
      await write(tester, await shopPhone(thanks), kind: MessageKind.thanks, paymentId: 'p1');
      expect(thanks.bodyOf('POST', '/message'), {'kind': 'thanks', 'payment_id': 'p1'});
      expect(find.byKey(const Key('changeWords')), findsNothing);
      writtenMessages(tester);
      await tap(tester, 'sendSms');
      expect(thanks.bodyOf('POST', '/message/sent'), {'language': 'am', 'payment_id': 'p1'});
    });

    testWidgets('by Telegram: by their name there, by their number, or to whoever is chosen',
        (tester) async {
      final opened = openedLinks(tester);
      for (final (phone, telegram, address) in [
        ('+251911234567', 'abebe_k', 'https://t.me/abebe_k?text='),
        ('0911234567', null, 'https://t.me/+251911234567?text='),
        (null, null, 'https://t.me/share/url?url='),
      ]) {
        final server =
            FakeServer(routes(message(language: 'en', phone: phone, telegram: telegram)));
        await write(tester, await shopPhone(server, permissions: seller));
        await tap(tester, 'sendTelegram');
        expect(opened.last, startsWith(address));
        // Read as spaces by every app, which "+" is not.
        expect(opened.last, contains('text=Hello%20Abebe'));
        expect(Uri.parse(opened.last).toString(), contains(Uri.encodeComponent(customerLink)));
        expect(server.asked('POST', '/message/sent'), isTrue);
      }
    });

    testWidgets('copied, to paste anywhere', (tester) async {
      final server = FakeServer(routes(message(language: 'en')));
      final copied = copiedTexts(tester);
      await write(tester, await shopPhone(server, permissions: seller));
      await tap(tester, 'copyMessage');
      expect(copied.single, endsWith('Thank you!\n$customerLink'));
      expect(find.text('Copied'), findsOneWidget);
      expect(server.asked('POST', '/message/sent'), isTrue);
    });

    testWidgets('a phone that sends no SMS says so, and nothing is written down', (tester) async {
      final server = FakeServer(routes());
      writtenMessages(tester, canWrite: false);
      await write(tester, await shopPhone(server, permissions: seller));
      await tap(tester, 'sendSms');
      expect(find.text('This phone has nothing to open that with.'), findsOneWidget);
      expect(server.asked('POST', '/message/sent'), isFalse);
    });

    testWidgets('with no connection it says so, and can be tried again', (tester) async {
      var isBack = false;
      final server = FakeServer({
        ...routes(),
        'POST /customers/c1/message': (_) =>
            isBack ? message() : throw http.ClientException('offline'),
      });
      await write(tester, await shopPhone(server, permissions: seller));
      expect(find.text('This needs a connection'), findsOneWidget);
      isBack = true;
      await tester.tap(find.text('Try again'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('messageBubble')), findsOneWidget);
      expect(find.text('This needs a connection'), findsNothing);
    });

    testWidgets('why the server will not is said there', (tester) async {
      final server = FakeServer({
        'POST /customers/c1/message': (_) => json({'code': 'nothing_owed', 'message': 'Abebe Kebede owes nothing.'}, 422),
      });
      await write(tester, await shopPhone(server, permissions: seller));
      expect(find.text('Abebe Kebede owes nothing.'), findsOneWidget);
    });

    testWidgets('says when they were last written to, and when they looked', (tester) async {
      final server = FakeServer(routes(message(
        lastMessageAt: '2026-12-20T09:00:00Z',
        openedAt: '2026-12-21T09:00:00Z',
      )));
      final opened = openedLinks(tester);
      await write(tester, await shopPhone(server, permissions: seller));
      expect(find.textContaining('Last message: 20 Dec'), findsOneWidget);
      expect(find.textContaining('They opened their page: 21 Dec'), findsOneWidget);
      // The shop's own look is not taken for the customer's.
      await tap(tester, 'messageLink');
      expect(opened, ['$customerLink?shop=1']);
    });

    testWidgets('the owner is told that the page can say where to pay', (tester) async {
      var accounts = <Map<String, Object?>>[];
      final server = FakeServer({
        ...routes(),
        'POST /customers/c1/message': (_) => message(hasAccounts: accounts.isNotEmpty),
        'GET /business/pay-to': (_) => payTo(accounts: accounts),
        'PUT /business/pay-to': (_) {
          accounts = [account('telebirr', 'telebirr', '+251911000111')];
          return payTo(accounts: accounts);
        },
      });
      await write(tester, await shopPhone(server));
      await tap(tester, 'changeWords');
      await type(tester, 'words-am', 'እንገናኝ።');
      await tap(tester, 'writeAccounts');
      expect(find.byType(PayToScreen), findsOneWidget);
      await tap(tester, 'payToAdd');
      await type(tester, 'payToNumber', '0911000111');
      await tap(tester, 'payToSave');
      await tester.pageBack();
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('writeAccounts')), findsNothing);
      // What was typed is still there.
      expect(bubble(tester), contains('እንገናኝ።'));
    });

    testWidgets('an iPhone opens its messages with the words after "&"', (tester) async {
      final opened = openedLinks(tester);
      onAnIPhone(tester);
      expect(await TextMessage.open(phone: '0911 23 45 67', text: 'Hello & thanks'), isTrue);
      expect(opened, ['sms:+251911234567?&body=Hello%20%26%20thanks']);
    });
  });

  group('the customer’s screen', () {
    testWidgets('one payment goes to all they owe, and says what is left', (tester) async {
      var owes = '1200.00';
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(owes: owes),
        'POST /customers/c1/payments': (_) {
          owes = '200.00';
          return json({
            'payment_id': 'p9',
            'amount': '1000.00',
            'method': 'cash',
            'debts_paid': 2,
            'left': '200.00',
          }, 201);
        },
        'POST /customers/c1/message': (_) => message(canChange: false),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));
      // An old debt is known by what it was for.
      expect(find.text('Sugar and oil'), findsOneWidget);
      expect(find.text('CR-2026-000001'), findsOneWidget);

      await tap(tester, 'takeFromCustomer');
      expect(
        find.text('They owe 1,200.00 ETB in all. A payment goes to what is due first.'),
        findsOneWidget,
      );
      await type(tester, 'paymentAmount', '1000');
      await tap(tester, 'confirmPayment');
      final sent = server.bodyOf('POST', '/customers/c1/payments');
      expect(sent, {'amount': '1000', 'method': 'cash', 'idempotency_key': isA<String>()});
      expect(find.text('1,000.00 ETB taken. 200.00 ETB is left.'), findsOneWidget);
      expect(find.text('Owes 200.00 ETB'), findsOneWidget);

      await tester.tap(find.text('Thank them'));
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/customers/c1/message'), {'kind': 'thanks', 'payment_id': 'p9'});
    });

    testWidgets('money that wrote itself down already is not taken twice unasked', (tester) async {
      var tries = 0;
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(),
        'POST /customers/c1/payments': (request) {
          tries++;
          return request.body.contains('is_another')
              ? json({
                  'payment_id': 'p9',
                  'amount': '300.00',
                  'method': 'cash',
                  'debts_paid': 1,
                  'left': '900.00',
                }, 201)
              : json({
                  'code': 'already_down',
                  'message': '300 birr from this customer already came in, and was taken '
                      'off what they owe. Is this another payment?',
                }, 409);
        },
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));

      Future<void> pay() async {
        await tap(tester, 'takeFromCustomer');
        await type(tester, 'paymentAmount', '300');
        await tap(tester, 'confirmPayment');
        expect(find.textContaining('Is this another payment?'), findsOneWidget);
      }

      await pay();
      final loaded = server.sent.length;
      await tap(tester, 'samePayment');
      // Nothing more is sent: the screen looks again, and that is all.
      expect(tries, 1);
      expect(server.sent.skip(loaded).map((one) => one.method), ['GET']);

      await pay();
      final key = server.bodyOf('POST', '/customers/c1/payments')['idempotency_key'];
      await tap(tester, 'anotherPayment');
      expect(server.bodyOf('POST', '/customers/c1/payments'), {
        'amount': '300',
        'method': 'cash',
        'idempotency_key': key,
        'is_another': true,
      });
      expect(find.text('300.00 ETB taken. 900.00 ETB is left.'), findsOneWidget);
    });

    testWidgets('a payment that got no answer keeps its key when typed again', (tester) async {
      final server = FakeServer({'GET /customers/c1/history': (_) => history()});
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));
      final keys = <Object?>[];
      for (var i = 0; i < 2; i++) {
        await tap(tester, 'takeFromCustomer');
        await tap(tester, 'confirmPayment');
        expect(find.textContaining('has to wait until you are back online'), findsOneWidget);
        keys.add(server.bodyOf('POST', '/customers/c1/payments')['idempotency_key']);
      }
      expect(keys.first, keys.last);
    });

    testWidgets('they say they paid: whoever takes money says whether it came', (tester) async {
      var claims = [claim('k1'), claim('k2', amount: '500.00', number: 'XY12Z')];
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(page: {'claims': claims}),
        'POST /customers/c1/claims/k1': (_) {
          claims = [claims.last];
          return {...claim('k1'), 'state': 'paid', 'left': '900.00'};
        },
        'POST /customers/c1/claims/k2': (_) {
          claims = [];
          return {...claim('k2'), 'state': 'not_found', 'left': '900.00'};
        },
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));
      expect(find.text('They say they paid'), findsOneWidget);
      expect(find.textContaining('DAB1C2D3E4'), findsOneWidget);
      await tap(tester, 'claimCame-k1');
      expect(server.bodyOf('POST', '/claims/k1'), {'came': true});
      expect(find.text('300.00 taken · 900.00 still owing'), findsOneWidget);
      expect(find.byKey(const Key('claimCame-k1')), findsNothing);
      await tap(tester, 'claimNot-k2');
      expect(server.bodyOf('POST', '/claims/k2'), {'came': false});
      expect(find.text('They see on their page that it was not found.'), findsOneWidget);
      expect(find.byKey(const Key('paymentClaims')), findsNothing);
    });

    testWidgets('their page can be seen, and its link closed', (tester) async {
      String? link;
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(page: {'link': link}),
        'POST /customers/c1/page': (_) => {'link': link = customerLink},
        'DELETE /customers/c1/page': (_) {
          link = null;
          return http.Response('', 204);
        },
      });
      final opened = openedLinks(tester);
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));
      expect(find.byKey(const Key('closeTheirPage')), findsNothing);
      await tap(tester, 'seeTheirPage');
      expect(opened, ['$customerLink?shop=1']);
      // It has one now: the same is opened again, not another made.
      await tap(tester, 'seeTheirPage');
      expect(server.sent.where((one) => one.method == 'POST'), hasLength(1));

      await tap(tester, 'closeTheirPage');
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(server.asked('DELETE', '/customers/c1/page'), isFalse);
      await tap(tester, 'closeTheirPage');
      await tap(tester, 'closeLinkSure');
      expect(server.asked('DELETE', '/customers/c1/page'), isTrue);
      expect(find.byKey(const Key('closeTheirPage')), findsNothing);
    });

    testWidgets('an old debt is copied out of the notebook', (tester) async {
      var debts = <Map<String, Object?>>[];
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(
              owes: debts.isEmpty ? '0.00' : '1500.00',
              debts: debts,
            ),
        'POST /customers/c1/debts': (_) {
          debts = [debt('7', balance: '1500.00', whatFor: 'Two sacks of flour')];
          return json(debts.single, 201);
        },
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));
      expect(find.text('Nothing at the moment.'), findsOneWidget);
      // Never took anything on credit: there is nothing on their page yet.
      expect(find.byKey(const Key('theirPage')), findsNothing);
      expect(find.byKey(const Key('remindCustomer')), findsNothing);

      await tap(tester, 'writeOldDebt');
      expect(tester.widget<FilledButton>(find.byKey(const Key('oldDebtSave'))).enabled, isFalse);
      await type(tester, 'oldDebtAmount', '1,500');
      await type(tester, 'oldDebtWhatFor', ' Two sacks of flour ');
      await tap(tester, 'oldDebtInAWeek');
      await tap(tester, 'oldDebtSave');
      final now = DateTime.now();
      final inAWeek = DateTime(now.year, now.month, now.day + 7);
      expect(server.bodyOf('POST', '/customers/c1/debts'), {
        'amount': '1500',
        'due_date': inAWeek.toIso8601String().substring(0, 10),
        'what_for': 'Two sacks of flour',
        'idempotency_key': isA<String>(),
      });
      expect(find.byType(OldDebtScreen), findsNothing);
      expect(find.text('Two sacks of flour'), findsOneWidget);
      expect(find.byKey(const Key('theirPage')), findsOneWidget);
    });

    testWidgets('the days of an old debt, and what the server would not take', (tester) async {
      final server = FakeServer({
        'POST /customers/c1/debts': (_) => json({'code': 'debt_too_old', 'message': 'That is too long ago.'}, 422),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const OldDebtScreen(customerId: 'c1', name: 'Abebe Kebede'));
      await type(tester, 'oldDebtAmount', '90');
      await tap(tester, 'oldDebtTakenOn');
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      await tap(tester, 'oldDebtSave');
      final now = DateTime.now();
      final sent = server.bodyOf('POST', '/customers/c1/debts');
      expect(sent['issued_on'],
          DateTime(now.year, now.month, now.day).toIso8601String().substring(0, 10));
      expect(sent.containsKey('due_date'), isFalse);
      expect(find.text('That is too long ago.'), findsOneWidget);
      // What was typed is still there, and the next try is the same debt.
      await tap(tester, 'oldDebtSave');
      expect(server.bodyOf('POST', '/customers/c1/debts')['idempotency_key'],
          sent['idempotency_key']);
    });

    testWidgets('whoever may only look is offered none of it', (tester) async {
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(page: {
              'claims': [claim('k1')],
            }),
      });
      final onlyLooks = await shopPhone(server, permissions: ['customer:view', 'credit:view']);
      final notPaidUp = await shopPhone(server, permissions: seller, isReadOnly: true);
      for (final state in [onlyLooks, notPaidUp]) {
        await open(tester, state, const CustomerScreen(customerId: 'c1'));
        expect(find.byKey(const Key('debt-1')), findsOneWidget);
        expect(find.byKey(const Key('paymentClaims')), findsOneWidget);
        for (final key in [
          'takeFromCustomer',
          'remindCustomer',
          'claimCame-k1',
          'writeOldDebt',
          'theirPage',
        ]) {
          expect(find.byKey(Key(key)), findsNothing, reason: key);
        }
      }
    });

    testWidgets('the walk-in customer has no page and no debts', (tester) async {
      final server = FakeServer({
        'GET /customers/c1/history': (_) => history(
              of: customer(name: 'Walk-in customer', phone: null, isWalkIn: true),
              owes: '0.00',
              debts: [],
              page: null,
            ),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CustomerScreen(customerId: 'c1'));
      expect(find.byKey(const Key('walkInNote')), findsOneWidget);
      expect(find.byKey(const Key('writeOldDebt')), findsNothing);
      expect(find.byKey(const Key('theirPage')), findsNothing);
    });
  });

  group('one debt', () {
    Map<String, Object? Function(http.Request)> routes(
      Map<String, Object?> Function() row, {
      List<Map<String, Object?>> Function()? payments,
      List<Map<String, Object?>> others = const [],
    }) =>
        {
          'GET /credit/transactions/1': (_) => row(),
          'GET /credit/transactions/1/payments': (_) => payments?.call() ?? [],
          'GET /credit/transactions/1/activities': (_) => [],
          'GET /credit/transactions': (_) => {
                'items': [row(), ...others],
                'total': 1 + others.length,
              },
          'GET /customers/c1': (_) => customer(),
        };

    Map<String, Object?> payment(String id, {String? handover, bool byItself = false}) => {
          'id': id,
          'amount': '300.00',
          'method': 'telebirr',
          'paid_at': '2026-12-28T09:41:00Z',
          'reference': null,
          'is_reversal': false,
          'is_reversed': false,
          'handover_amount': handover,
          'by_itself': byItself,
        };

    testWidgets('an old one says what it was for, and is taken back with a reason',
        (tester) async {
      final server = FakeServer({
        ...routes(() => debt('1', whatFor: 'Sugar and oil', mayTakeBack: true)),
        'POST /credit/transactions/1/cancel': (_) => debt('1', balance: '0.00'),
      });
      final state = await shopPhone(server, permissions: seller);
      await open(
        tester,
        state,
        Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              key: const Key('open'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(
                builder: (_) => const CreditDetailScreen(transactionId: '1'),
              )),
              child: const Text('…'),
            ),
          ),
        ),
      );
      await tap(tester, 'open');
      expect(find.text('Sugar and oil'), findsOneWidget);
      await tap(tester, 'takeBackDebt');
      await tester.enterText(find.byType(TextField).last, 'Wrong customer');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Take it back'));
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/credit/transactions/1/cancel'), {'reason': 'Wrong customer'});
      expect(find.byType(CreditDetailScreen), findsNothing);
      expect(find.text('Taken back.'), findsOneWidget);
    });

    testWidgets('a payment is followed by a way to say thank you for it', (tester) async {
      var payments = [payment('p1')];
      final server = FakeServer({
        ...routes(() => debt('1'), payments: () => payments),
        'POST /credit/transactions/1/payments': (_) {
          payments = [payment('p2'), ...payments];
          return json(debt('1', balance: '500.00'), 201);
        },
        'POST /customers/c1/message': (_) => message(canChange: false),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CreditDetailScreen(transactionId: '1'));
      await tap(tester, 'takePayment');
      expect(find.text('800.00 ETB owing'), findsOneWidget);
      await type(tester, 'paymentAmount', '300');
      await tap(tester, 'confirmPayment');
      expect(find.text('300.00 taken · 500.00 still owing'), findsOneWidget);
      await tester.tap(find.text('Thank them'));
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/customers/c1/message'), {'kind': 'thanks', 'payment_id': 'p2'});
    });

    testWidgets('a reminder is one press away, for whoever may chase it', (tester) async {
      final server = FakeServer({
        ...routes(() => debt('1')),
        'POST /customers/c1/message': (_) => message(),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CreditDetailScreen(transactionId: '1'));
      await tap(tester, 'sendReminder');
      expect(find.byType(WriteToCustomer), findsOneWidget);

      await open(tester, await shopPhone(server, permissions: ['credit:view', 'credit:payment']),
          const CreditDetailScreen(transactionId: '1'));
      expect(find.byKey(const Key('sendReminder')), findsNothing);
      expect(find.byKey(const Key('takePayment')), findsOneWidget);
    });

    testWidgets('one payment on several debts says so, and is undone whole', (tester) async {
      final server = FakeServer({
        ...routes(
          () => debt('1'),
          payments: () => [payment('p1', handover: '1000.00'), payment('p2', byItself: true)],
        ),
        'POST /credit/payments/p1/reverse': (_) => debt('1'),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CreditDetailScreen(transactionId: '1'));
      expect(find.textContaining('part of 1,000.00 ETB paid at once'), findsOneWidget);
      expect(find.textContaining('by itself, from the bank’s message'), findsOneWidget);
      await tap(tester, 'undoPayment-p1');
      expect(
        find.textContaining('They paid several debts at once. It is undone on all of them.'),
        findsOneWidget,
      );
      expect(find.textContaining('1,000.00 ETB, telebirr'), findsOneWidget);
      await tester.enterText(find.byType(TextField).last, 'Typed twice');
      await tester.pump();
      await tester.tap(find.widgetWithText(FilledButton, 'Undo it'));
      await tester.pumpAndSettle();
      expect(server.asked('POST', '/credit/payments/p1/reverse'), isTrue);
      expect(find.text('Undone. 1,000.00 ETB is owing again.'), findsOneWidget);
    });

    testWidgets('what else they owe leads to them, and an old debt is not called a sale',
        (tester) async {
      final server = FakeServer({
        ...routes(() => debt('1'), others: [debt('2', balance: '400.00')]),
        'GET /customers/c1/history': (_) => history(),
      });
      await open(tester, await shopPhone(server, permissions: seller),
          const CreditDetailScreen(transactionId: '1'));
      expect(find.text('Also owes 400.00 ETB besides this'), findsOneWidget);
      await tap(tester, 'alsoOwes');
      expect(find.byType(CustomerScreen), findsOneWidget);
      expect(find.byKey(const Key('takeFromCustomer')), findsOneWidget);
    });
  });

  group('the credit list', () {
    Map<String, Object? Function(http.Request)> routes() => {
          'GET /credit/summary': (_) => {
                'kind': 'receivable',
                'currency': 'ETB',
                'total_outstanding': '1200.00',
                'overdue': '800.00',
                'transaction_count': 2,
                'party_count': 1,
              },
          'GET /credit/transactions': (_) => {
                'items': [debt('1'), debt('2', whatFor: 'Sugar and oil')],
                'total': 2,
              },
          'GET /customers/c1/history': (_) => history(),
        };

    testWidgets('begins with whoever says they paid', (tester) async {
      final server = FakeServer({
        ...routes(),
        'GET /credit/claims': (_) => [
              claim('k1', customerName: 'Abebe Kebede', receiptUrl: 'https://bank.test/r/DAB'),
            ],
      });
      final opened = openedLinks(tester);
      await open(tester, await shopPhone(server, permissions: seller), const CreditScreen());
      expect(find.text('Customers who say they paid'), findsOneWidget);
      expect(find.textContaining('Sugar and oil · '), findsOneWidget);
      await tap(tester, 'claimReceipt-k1');
      expect(opened, ['https://bank.test/r/DAB']);
      await tap(tester, 'claimOf-k1');
      expect(find.byType(CustomerScreen), findsOneWidget);
    });

    testWidgets('looking for a name takes one letter after the other', (tester) async {
      final server = FakeServer({
        ...routes(),
        'GET /credit/claims': (_) => [claim('k1', customerName: 'Abebe Kebede')],
      });
      await open(tester, await shopPhone(server, permissions: seller), const CreditScreen());
      final box = find.descendant(
          of: find.byKey(const Key('creditSearch')), matching: find.byType(EditableText));
      await tester.tap(box);
      await tester.pump();
      // The claims above the box step aside for what is looked for.  The box
      // must not lose the keyboard over it.
      for (final typed in ['A', 'Ab', 'Abe', '']) {
        tester.testTextInput.enterText(typed);
        await tester.pump();
        expect(find.byKey(const Key('paymentClaims')), typed.isEmpty ? findsOneWidget : findsNothing);
        final now = tester.widget<EditableText>(box);
        expect(now.controller.text, typed);
        expect(now.focusNode.hasFocus, isTrue, reason: 'after "$typed"');
        expect(tester.testTextInput.isVisible, isTrue, reason: 'after "$typed"');
      }
      await tester.pumpAndSettle();
    });

    testWidgets('stands without the claims, and what is owed to suppliers has none',
        (tester) async {
      final server = FakeServer(routes());
      await open(tester, await shopPhone(server, permissions: seller), const CreditScreen());
      expect(find.byKey(const Key('paymentClaims')), findsNothing);
      expect(find.text('Abebe Kebede'), findsNWidgets(2));

      final suppliers = FakeServer(routes());
      await open(tester, await shopPhone(suppliers, permissions: seller),
          const CreditScreen(payables: true));
      expect(suppliers.asked('GET', '/credit/claims'), isFalse);
      expect(find.byKey(const Key('addOldDebt')), findsNothing);
    });

    testWidgets('the notebook is copied one after the other', (tester) async {
      final server = FakeServer({
        ...routes(),
        'POST /customers/c1/debts': (_) => json(debt('9'), 201),
      });
      final state = await shopPhone(server, permissions: seller);
      state.customers = [Customer.fromJson(Map<String, dynamic>.from(customer()))];
      await open(tester, state, const CreditScreen());
      await tap(tester, 'addOldDebt');
      // Nobody can chase a customer without a name.
      expect(find.byKey(const Key('walkInButton')), findsNothing);
      await tester.tap(find.descendant(
          of: find.byType(CustomerPicker), matching: find.text('Abebe Kebede')));
      await tester.pumpAndSettle();
      await type(tester, 'oldDebtAmount', '75.50');
      await tap(tester, 'oldDebtSave');
      expect(server.bodyOf('POST', '/customers/c1/debts')['amount'], '75.5');
      expect(find.text('Written down for Abebe Kebede.'), findsOneWidget);
      await tester.tap(find.text('One more'));
      await tester.pumpAndSettle();
      expect(find.byType(CustomerPicker), findsOneWidget);
    });
  });

  group('where customers pay', () {
    testWidgets('the owner writes, changes and takes off accounts', (tester) async {
      var accounts = <Map<String, Object?>>[];
      final server = FakeServer({
        'GET /business/pay-to': (_) => payTo(accounts: accounts),
        'PUT /business/pay-to': (_) => payTo(accounts: accounts),
      });
      Object? sent() => server.bodyOf('PUT', '/business/pay-to')['accounts'];
      await open(tester, await shopPhone(server), const PayToScreen());
      expect(find.byKey(const Key('payToNone')), findsOneWidget);

      // telebirr first, with a phone number.
      await tap(tester, 'payToAdd');
      expect(find.text('Phone number'), findsOneWidget);
      await type(tester, 'payToNumber', '0911 23 45 67');
      await type(tester, 'payToName', 'Almaz Tadesse');
      accounts = [account('telebirr', 'telebirr', '0911 23 45 67', name: 'Almaz Tadesse')];
      await tap(tester, 'payToSave');
      expect(sent(), [
        {'bank': 'telebirr', 'account_name': 'Almaz Tadesse', 'account_number': '0911 23 45 67'},
      ]);
      expect(find.text('0911 23 45 67'), findsOneWidget);
      expect(find.text('Saved.'), findsOneWidget);

      // Then the next bank, under the same name.
      await tap(tester, 'payToAdd');
      expect(find.text('Account number'), findsOneWidget);
      expect(find.text('Commercial Bank of Ethiopia'), findsWidgets);
      expect(find.text('Almaz Tadesse'), findsWidgets);
      // Or one that is not on the list.
      await tester.tap(find.byKey(const Key('payToBank')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Another bank').last);
      await tester.pumpAndSettle();
      await type(tester, 'payToNumber', '1000123');
      expect(tester.widget<FilledButton>(find.byKey(const Key('payToSave'))).enabled, isFalse);
      await type(tester, 'payToTypedBank', 'Lucy Saving');
      accounts = [...accounts, account('Lucy Saving', 'Lucy Saving', '1000123')];
      await tap(tester, 'payToSave');
      expect(sent(), [
        {'bank': 'telebirr', 'account_name': 'Almaz Tadesse', 'account_number': '0911 23 45 67'},
        {'bank': 'Lucy Saving', 'account_name': 'Almaz Tadesse', 'account_number': '1000123'},
      ]);

      // Changed, with the bank that was typed still typed.
      await tap(tester, 'payTo-1');
      expect(
        tester.widget<TextField>(find.byKey(const Key('payToTypedBank'))).controller!.text,
        'Lucy Saving',
      );
      await tap(tester, 'payToRemove');
      expect((sent()! as List), hasLength(1));
      expect(find.text('Removed.'), findsOneWidget);
    });

    testWidgets('everybody else reads them out, or copies them', (tester) async {
      final server = FakeServer({
        'GET /business/pay-to': (_) => payTo(
              mayChange: false,
              accounts: [
                account('telebirr', 'telebirr', '+251 911 234 567'),
                // Nine digits, and no phone number.
                account('abyssinia', 'Bank of Abyssinia', '912 345 678'),
              ],
            ),
      });
      final copied = copiedTexts(tester);
      await open(tester, await shopPhone(server, permissions: seller), const PayToScreen());
      expect(find.byKey(const Key('payToAdd')), findsNothing);
      await tap(tester, 'payTo-0');
      expect(find.byKey(const Key('payToSave')), findsNothing);
      expect(find.text('0911 23 45 67'), findsOneWidget);
      expect(find.text('912 345 678'), findsOneWidget);
      await tap(tester, 'payToCopy-0');
      await tap(tester, 'payToCopy-1');
      expect(copied, ['+251911234567', '912345678']);
    });

    testWidgets('what the server will not take is said, and nothing changes', (tester) async {
      final server = FakeServer({
        'GET /business/pay-to': (_) => payTo(),
        'PUT /business/pay-to': (_) => json({'code': 'no_account_number', 'message': 'Write a phone number.'}, 422),
      });
      await open(tester, await shopPhone(server), const PayToScreen());
      await tap(tester, 'payToAdd');
      await type(tester, 'payToNumber', '12');
      await tap(tester, 'payToSave');
      expect(find.text('Write a phone number.'), findsOneWidget);
      expect(find.byKey(const Key('payToNone')), findsOneWidget);
    });
  });

  testWidgets('a sale on credit is followed by the message about it', (tester) async {
    final server = FakeServer({
      'POST /sales': (_) => json({
            'sale': {'id': 's1', 'number': 'S-2026-000012'},
            'credit_transaction_id': '9',
            'warnings': <String>[],
          }, 201),
      'POST /customers/c1/message': (_) => message(canChange: false),
    });
    final state = await shopPhone(server, permissions: seller, watched: const {});
    state.customers = [Customer.fromJson(Map<String, dynamic>.from(customer()))];
    await open(tester, state, const Scaffold(body: SaleScreen()));
    await type(tester, 'productSearch', 'coffee');
    await tester.tap(find.text('Coffee beans 1kg').last);
    await tester.pumpAndSettle();
    await type(tester, 'amountPaid', '250');
    await tap(tester, 'completeSale');
    // Credit needs a name: the till asks for it, and goes on.
    await tester.tap(
        find.descendant(of: find.byType(CustomerPicker), matching: find.text('Abebe Kebede')));
    await tester.pumpAndSettle();
    // The message about credit sits over the button until it goes.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tap(tester, 'completeSale');
    await tester.tap(find.text('Write to them'));
    await tester.pumpAndSettle();
    expect(server.bodyOf('POST', '/customers/c1/message'), {'kind': 'taken', 'credit_id': '9'});
  });

  testWidgets('a notice about a customer opens them', (tester) async {
    final server = FakeServer({
      'GET /customers/c1/history': (_) => history(),
      'GET /notifications': (_) => {
            'total': 1,
            'unread': 1,
            'items': [
              {
                'id': 'n1',
                'kind': 'payment_claim',
                'title': 'Abebe Kebede says they paid 300 birr',
                'body': 'Look in your account.',
                'link': '/contacts?customer=c1',
                'read': false,
                'created_at': '2026-12-28T09:41:00Z',
              },
            ],
          },
      'POST /notifications/n1/read': (_) => _ok,
    });
    await open(tester, await shopPhone(server, permissions: seller), const NotificationsScreen());
    await tester.tap(find.text('Abebe Kebede says they paid 300 birr'));
    await tester.pumpAndSettle();
    expect(find.byType(CustomerScreen), findsOneWidget);
  });
}
