import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/bank_messages.dart';
import 'package:estock_mobile/core/version.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/end_of_day_screen.dart';
import 'package:estock_mobile/screens/money_in_screen.dart';
import 'package:estock_mobile/screens/more_screen.dart';
import 'package:estock_mobile/screens/payment_check_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:estock_mobile/widgets/common.dart' show Facts;
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';
import 'support/payment_check.dart';

const _rules = {'version': '2026-12-21', 'banks': <Object>[]};

/// What the app asks for after anything changes; none of it matters here.
Map<String, Object? Function(http.Request)> _session = {
  'GET /auth/session': (_) => throw http.ClientException('not looked at'),
};

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });

  /// Look down the page from its top until [key] is there.
  Future<void> see(WidgetTester tester, Key key) async {
    final page = find.byType(Scrollable).first;
    tester.state<ScrollableState>(page).position.jumpTo(0);
    await tester.pump();
    await tester.scrollUntilVisible(find.byKey(key), 120, scrollable: page);
    await tester.pumpAndSettle();
  }

  group('the owner sets it up', () {
    testWidgets('it asks nobody before saying what is read', (tester) async {
      var isOn = false;
      final server = FakeServer({
        ..._session,
        'GET /payment-check': (_) => checkSettings(),
        'POST /payment-check/phones': (_) => json({
              'id': 'ph1',
              'key': 'secret-key',
              'rules': _rules,
              'settings': checkSettings(atTill: true, phones: [readingPhone('ph1')]),
            }, 201),
      });
      final reader = FakeBankMessages({
        'state': (_) => isOn ? reading() : notReading(),
        'ask': (_) => 'yes',
        'start': (_) {
          isOn = true;
          return reading();
        },
        'look': (_) => reading(),
        'look_back': (_) => lookBack(),
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      expect(tester.widget<FilledButton>(find.byKey(const Key('paymentCheckOn'))).onPressed, isNull,
          reason: 'no bank is chosen yet');
      expect(find.byKey(const Key('bank-hibret')), findsNothing);
      await see(tester, const Key('moreBanks'));
      await tester.tap(find.byKey(const Key('bank-telebirr')));
      await tester.pump();

      await see(tester, const Key('paymentCheckOn'));
      await tester.tap(find.byKey(const Key('paymentCheckOn')));
      await tester.pumpAndSettle();
      expect(reader.wasAsked('ask'), isFalse, reason: 'first what is read, then the question');
      expect(find.textContaining('Your balance and all your other messages stay on this phone.'),
          findsOneWidget);

      await tester.tap(find.byKey(const Key('paymentCheckAgree')));
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/payment-check/phones'),
          {'name': 'Tecno Spark 10', 'banks': ['telebirr'], 'app_version': appVersion});
      expect(reader.last('start'), {
        'app': appVersion,
        'server': 'http://test/api/v1',
        'shop': 't1',
        'phone': 'ph1',
        'key': 'secret-key',
        'rules': _rules,
      });
      await see(tester, const Key('paymentCheckIsOn'));
      await see(tester, const Key('paymentCheckLookBack'));
      expect(find.text('Messages read: 12. The last:'), findsOneWidget);
      expect(find.textContaining('ABEBE KEBEDE'), findsOneWidget);
      await see(tester, const Key('phone-ph1'));
      expect(find.text('Tecno Spark 10 (this phone)'), findsOneWidget);
    });

    testWidgets('not agreed to, nothing is asked and nothing is sent', (tester) async {
      final server = FakeServer({'GET /payment-check': (_) => checkSettings()});
      final reader = FakeBankMessages({'state': (_) => notReading()});
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await see(tester, const Key('bank-telebirr'));
      await tester.tap(find.byKey(const Key('bank-telebirr')));
      await tester.pump();
      await see(tester, const Key('paymentCheckOn'));
      await tester.tap(find.byKey(const Key('paymentCheckOn')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(reader.wasAsked('ask'), isFalse);
      expect(server.asked('POST', '/payment-check/phones'), isFalse);
    });

    testWidgets('greyed out by Android: the way there, and it goes on by itself after',
        (tester) async {
      var hasPermission = false;
      var isOn = false;
      final server = FakeServer({
        ..._session,
        'GET /payment-check': (_) => checkSettings(),
        'POST /payment-check/phones': (_) => json({
              'id': 'ph1',
              'key': 'secret-key',
              'rules': _rules,
              'settings': checkSettings(atTill: true, phones: [readingPhone('ph1')]),
            }, 201),
      });
      final reader = FakeBankMessages({
        'state': (_) => isOn ? reading() : notReading(hasPermission: hasPermission),
        'ask': (_) => 'settings',
        'open_settings': (_) => <String, Object>{},
        'start': (_) {
          isOn = true;
          return reading();
        },
        'look': (_) => reading(),
        'look_back': (_) => lookBack(),
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await see(tester, const Key('bank-telebirr'));
      await tester.tap(find.byKey(const Key('bank-telebirr')));
      await tester.pump();
      await see(tester, const Key('paymentCheckOn'));
      await tester.tap(find.byKey(const Key('paymentCheckOn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paymentCheckAgree')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Allow restricted settings'), findsOneWidget);
      await tester.tap(find.byKey(const Key('paymentCheckSettings')));
      await tester.pumpAndSettle();
      expect(reader.wasAsked('open_settings'), isTrue);
      expect(server.asked('POST', '/payment-check/phones'), isFalse);

      hasPermission = true;
      for (final step in [
        AppLifecycleState.inactive,
        AppLifecycleState.hidden,
        AppLifecycleState.paused,
        AppLifecycleState.hidden,
        AppLifecycleState.inactive,
        AppLifecycleState.resumed,
      ]) {
        tester.binding.handleAppLifecycleStateChanged(step);
      }
      await tester.pumpAndSettle();
      expect(server.asked('POST', '/payment-check/phones'), isTrue);
      expect(find.byKey(const Key('paymentCheckIsOn')), findsOneWidget);
    });

    testWidgets('a phone that could not start is not waited for by the server', (tester) async {
      final server = FakeServer({
        'GET /payment-check': (_) => checkSettings(),
        'POST /payment-check/phones': (_) => json({
              'id': 'ph1',
              'key': 'secret-key',
              'rules': _rules,
              'settings': checkSettings(phones: [readingPhone('ph1')]),
            }, 201),
        'DELETE /payment-check/phones/ph1': (_) => checkSettings(),
      });
      FakeBankMessages({
        'state': (_) => notReading(hasPermission: true),
        'ask': (_) => 'yes',
        'start': (_) => throw PlatformException(code: 'failed', message: 'The phone is full.'),
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await see(tester, const Key('bank-telebirr'));
      await tester.tap(find.byKey(const Key('bank-telebirr')));
      await tester.pump();
      await see(tester, const Key('paymentCheckOn'));
      await tester.tap(find.byKey(const Key('paymentCheckOn')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paymentCheckAgree')));
      await tester.pumpAndSettle();
      expect(server.asked('DELETE', '/payment-check/phones/ph1'), isTrue);
      expect(find.text('The phone is full.'), findsOneWidget);
      expect(find.byKey(const Key('paymentCheckOn')), findsOneWidget);
    });

    testWidgets('the banks can be changed, and it can be ended', (tester) async {
      var isOn = true;
      final server = FakeServer({
        ..._session,
        'GET /payment-check': (_) => checkSettings(atTill: true, phones: [if (isOn) readingPhone('ph1')]),
        'PATCH /payment-check/phones/ph1': (_) => {
              'rules': _rules,
              'settings': checkSettings(atTill: true, phones: [readingPhone('ph1')]),
            },
      });
      var banks = ['telebirr'];
      final reader = FakeBankMessages({
        'state': (_) => isOn ? reading(banks: banks) : notReading(hasPermission: true),
        'look': (_) => reading(banks: banks),
        'look_back': (_) => lookBack(),
        'change_banks': (_) => reading(banks: banks = ['telebirr', 'cbe']),
        'stop': (_) {
          isOn = false;
          return <String, Object>{};
        },
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await tester.pumpAndSettle();
      await see(tester, const Key('paymentCheckBanks'));
      await tester.tap(find.byKey(const Key('paymentCheckBanks')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('bank-cbe')));
      await tester.pump();
      await see(tester, const Key('paymentCheckSaveBanks'));
      await tester.tap(find.byKey(const Key('paymentCheckSaveBanks')));
      await tester.pumpAndSettle();
      expect(server.bodyOf('PATCH', '/payment-check/phones/ph1'), {'banks': ['telebirr', 'cbe']});
      expect(reader.last('change_banks'), {'rules': _rules});
      await see(tester, const Key('paymentCheckIsOn'));
      expect(find.text('It reads messages from telebirr, CBE'), findsOneWidget);

      await see(tester, const Key('paymentCheckOff'));
      await tester.tap(find.byKey(const Key('paymentCheckOff')));
      await tester.pumpAndSettle();
      expect(reader.wasAsked('stop'), isFalse, reason: 'it asks first');
      await tester.tap(find.byKey(const Key('paymentCheckSure')));
      await tester.pumpAndSettle();
      expect(reader.wasAsked('stop'), isTrue);
      expect(find.byKey(const Key('paymentCheckOn')), findsOneWidget);
    });

    testWidgets('says what is in the way, and what to do', (tester) async {
      Future<void> look(Map<String, Object?> state) async {
        final server = FakeServer({
          ..._session,
          'GET /payment-check': (_) => checkSettings(phones: [readingPhone('ph1')], ownerApp: 'https://shop.test/o.apk'),
        });
        FakeBankMessages({
          'state': (_) => state,
          'look': (_) => state,
          'look_back': (_) => lookBack(),
        });
        await show(tester, await shopPhone(server), PaymentCheckScreen(key: UniqueKey()));
        await tester.pumpAndSettle();
      }

      await look(reading());
      expect(find.byKey(const Key('paymentCheckTrouble')), findsNothing);
      expect(find.byKey(const Key('paymentCheckAsleep')), findsNothing);

      await look(reading(trouble: 'offline', waiting: 2));
      expect(find.textContaining('It passes on what came in when the connection is back'), findsOneWidget);
      await look(reading(trouble: 'server'));
      expect(find.textContaining('It tries again by itself'), findsOneWidget);
      await look(reading(trouble: 'update'));
      expect(find.text('Get the new one'), findsOneWidget);
      await look(reading(hasPermission: false));
      expect(find.byKey(const Key('paymentCheckAllow')), findsOneWidget);
      await look(reading(worksAsleep: false));
      expect(find.byKey(const Key('paymentCheckAsleep')), findsOneWidget);
      await look(notReading(hasPermission: true, trouble: 'stopped'));
      expect(find.byKey(const Key('paymentCheckStopped')), findsOneWidget);
    });

    testWidgets('messages it could not read can be sent to us, with everything hidden',
        (tester) async {
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform,
          (call) async {
        if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
        return null;
      });
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      final server = FakeServer({..._session, 'GET /payment-check': (_) => checkSettings(phones: [readingPhone('ph1')])});
      FakeBankMessages({
        'state': (_) => reading(),
        'look': (_) => reading(),
        'look_back': (_) => lookBack(read: 0, unread: [
              {'bank': 'cbe', 'at': 1, 'text': 'Dear Xxxx your account 0*** was credited with ETB 0,000.00'},
            ]),
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await tester.pumpAndSettle();
      await see(tester, const Key('paymentCheckLookBack'));
      expect(find.text('No message about money coming in was found.'), findsOneWidget);
      await see(tester, const Key('paymentCheckUnread'));
      await tester.tap(find.text('Help us read them'));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('unreadCopy')));
      await tester.pumpAndSettle();
      expect(copied, 'cbe: Dear Xxxx your account 0*** was credited with ETB 0,000.00');
    });

    testWidgets('the shop’s app says which app can, and where to get it', (tester) async {
      final server = FakeServer({'GET /payment-check': (_) => checkSettings(ownerApp: 'https://shop.test/o.apk')});
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      expect(find.byKey(const Key('ownersApp')), findsOneWidget);
      expect(find.byKey(const Key('paymentCheckOn')), findsNothing);
    });

    testWidgets('and whom to ask when the phone will not install it', (tester) async {
      final server = FakeServer({
        'GET /app/about': (_) => {'support': {'phone': '+251911000001'}},
        'GET /payment-check': (_) => checkSettings(ownerApp: 'https://shop.test/o.apk'),
      });
      final state = await shopPhone(server);
      await state.loadAbout();
      await show(tester, state, const PaymentCheckScreen());
      await see(tester, const Key('supportCall'));
      expect(find.text('If the phone will not install it, Suqe support can help:'), findsOneWidget);
    });

    testWidgets('an iPhone is told that it cannot be the one', (tester) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.iOS;
      try {
        final server = FakeServer({'GET /payment-check': (_) => checkSettings(ownerApp: 'https://shop.test/o.apk')});
        await show(tester, await shopPhone(server), const PaymentCheckScreen());
        expect(find.textContaining('An iPhone lets no app read messages'), findsOneWidget);
        expect(find.byKey(const Key('ownersApp')), findsNothing);
        // What an iPhone's owner can have: the number asked for at the till.
        await see(tester, const Key('atTill'));
        expect(find.text('Ask for the payment number'), findsOneWidget);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });

    testWidgets('the till’s switch, and any phone, from any phone', (tester) async {
      final server = FakeServer({
        ..._session,
        'GET /payment-check': (_) => checkSettings(atTill: true, phones: [readingPhone('ph7', isQuiet: true)]),
        'PATCH /payment-check': (_) => checkSettings(phones: [readingPhone('ph7')]),
        'DELETE /payment-check/phones/ph7': (_) => checkSettings(),
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await see(tester, const Key('atTill'));
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('atTill'))).value, isTrue);
      await tester.tap(find.byKey(const Key('atTill')));
      await tester.pumpAndSettle();
      expect(server.bodyOf('PATCH', '/payment-check'), {'at_till': false});
      await see(tester, const Key('stop-ph7'));
      await tester.tap(find.byKey(const Key('stop-ph7')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('paymentCheckSure')));
      await tester.pumpAndSettle();
      expect(server.asked('DELETE', '/payment-check/phones/ph7'), isTrue);
      expect(find.byKey(const Key('phone-ph7')), findsNothing);
      await see(tester, const Key('atTill'));
      expect(find.text('Wait for the money'), findsNothing, reason: 'no phone would see it');
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('atTill'))).value, isFalse);
    });

    testWidgets('with no phone that reads, the till can still ask for the number', (tester) async {
      var isOn = false;
      final server = FakeServer({
        ..._session,
        'GET /payment-check': (_) => checkSettings(atTill: isOn),
        'PATCH /payment-check': (_) => checkSettings(atTill: isOn = true),
      });
      await show(tester, await shopPhone(server), const PaymentCheckScreen());
      await see(tester, const Key('atTill'));
      expect(find.text('Ask for the payment number'), findsOneWidget);
      await tester.tap(find.byKey(const Key('atTill')));
      await tester.pumpAndSettle();
      expect(server.bodyOf('PATCH', '/payment-check'), {'at_till': true});
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('atTill'))).value, isTrue);
    });

    test('what the till checks, as the server says it and as it is kept', () {
      UserSession session(Object? check) => UserSession.fromJson({
            'user': {'id': 'u1', 'full_name': 'Tigist Bekele'},
            'tenant_id': 't1',
            'tenant_name': 'Merkato Wholesale',
            'payment_check': check,
          });
      for (final (check, telebirr, bank, byNumber) in [
        (null, false, false, false),
        ({'at_till': false, 'ways': ['telebirr']}, false, false, false),
        ({'at_till': false, 'ways': <String>[]}, false, false, false),
        ({'at_till': true, 'ways': ['telebirr']}, true, false, false),
        ({'at_till': true, 'ways': <String>[]}, true, true, true),
      ]) {
        final said = session(check);
        for (final one in [said, UserSession.fromJson(said.toJson())]) {
          expect(one.checks('telebirr'), telebirr, reason: '$check');
          expect(one.checks('bank_transfer'), bank, reason: '$check');
          expect(one.checks('cash'), isFalse, reason: '$check');
          expect(one.checks(null), isFalse, reason: '$check');
          expect(one.asksForNumber, byNumber, reason: '$check');
        }
      }
    });
  });

  group('the phone reads for the shop it is signed in to', () {
    Future<AppState> started(FakeBankMessages Function() reader) async {
      reader();
      final server = FakeServer({
        'GET /auth/session': (_) => {
              'user': {'id': 'u1', 'full_name': 'Tigist Bekele'},
              'tenant_id': 't1',
              'tenant_name': 'Merkato Wholesale',
              'role': 'owner',
              'permissions': <String>[],
              'branches': <Object>[],
              'payment_check': {'at_till': true, 'ways': ['telebirr']},
            },
        'POST /auth/logout': (_) => <String, Object>{},
      });
      final state = await shopPhone(server);
      state.api.token = 'token';
      return state;
    }

    test('every request says that this is the owner’s app', () async {
      final server = FakeServer({'GET /x': (_) => <String, Object>{}});
      final api = ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client);
      await api.get('/x');
      expect(server.sent.last.headers['X-App-Edition'], isNull);
      FakeBankMessages({});
      await api.get('/x');
      expect(server.sent.last.headers['X-App-Edition'], 'owner');
    });

    test('found as the app starts, and told where the server is', () async {
      final reader = FakeBankMessages({'state': (_) => notReading()});
      BankMessages.isHere = false;
      await BankMessages.find(server: 'https://shop.test/api/v1');
      expect(BankMessages.isHere, isTrue);
      expect(reader.last('state'), {'app': appVersion, 'server': 'https://shop.test/api/v1'});
    });

    test('in the shop’s app there is nothing to find', () async {
      await BankMessages.find(server: 'https://shop.test/api/v1');
      expect(BankMessages.isHere, isFalse);
    });

    test('it catches up whenever the app does, and stops for another shop', () async {
      late FakeBankMessages reader;
      var shop = 't1';
      final state = await started(() => reader = FakeBankMessages({
            'state': (_) => reading(shop: shop),
            'look': (_) => reading(shop: shop),
            'stop': (_) => <String, Object>{},
          }));
      await state.refresh();
      await pumpEventQueue();
      expect(reader.wasAsked('look'), isTrue);
      expect(reader.wasAsked('stop'), isFalse);
      expect(state.session!.checkedWays, {'telebirr'});

      shop = 't2';
      await state.refresh();
      await pumpEventQueue();
      expect(reader.wasAsked('stop'), isTrue);
    });

    test('signing out ends it; a session that ran out does not', () async {
      late FakeBankMessages reader;
      final state = await started(() => reader = FakeBankMessages({
            'state': (_) => reading(),
            'stop': (_) => <String, Object>{},
          }));
      await state.signOut(expired: true);
      await pumpEventQueue();
      expect(reader.wasAsked('stop'), isFalse);
      await state.signOut();
      await pumpEventQueue();
      expect(reader.wasAsked('stop'), isTrue);
    });
  });

  group('the money of a day', () {
    testWidgets('money without a sale is put with its sale, and can be put back', (tester) async {
      var isTied = false;
      final server = FakeServer({
        'GET /payment-check/day': (_) => isTied
            ? moneyDay(
                withSale: sum(1, '1250.00'),
                arrivals: [cameIn('a1', 'tied', payment: booked('p2'))],
              )
            : moneyDay(
                noSale: sum(1, '1250.00'),
                noMoney: sum(2, '2150.00'),
                arrivals: [cameIn('a1', 'alone')],
                payments: [
                  booked('p1', amount: '900.00', sale: 'S-2026-000011'),
                  booked('p2'),
                ],
              ),
        'PUT /payment-check/arrivals/a1/payment/p2': (_) {
          isTied = true;
          return http.Response('', 204);
        },
        'DELETE /payment-check/arrivals/a1/payment/p2': (_) {
          isTied = false;
          return http.Response('', 204);
        },
      });
      await show(tester, await shopPhone(server), MoneyInScreen(day: DateTime(2026, 12, 28)));
      expect(server.last('GET', '/payment-check/day').url.queryParameters, {'day': '2026-12-28'});
      expect(find.text('Money without a sale'), findsOneWidget);
      expect(find.text('Sales without money'), findsWidgets);
      expect(find.byKey(const Key('moneyInAllRight')), findsNothing);

      await see(tester, const Key('arrival-a1'));
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await tester.pumpAndSettle();
      expect(find.text('Which sale was it for?'), findsOneWidget);
      // The sale of the same amount stands first.
      final offered = tester
          .widgetList<ListTile>(find.descendant(
              of: find.byType(BottomSheet), matching: find.byType(ListTile)))
          .map((tile) => (tile.title! as Text).data)
          .toList();
      expect(offered.first, contains('S-2026-000012'));
      await tester.tap(find.descendant(
          of: find.byType(BottomSheet), matching: find.textContaining('S-2026-000012')));
      await tester.pumpAndSettle();
      expect(server.asked('PUT', '/payment-check/arrivals/a1/payment/p2'), isTrue);
      expect(find.byKey(const Key('moneyInAllRight')), findsOneWidget);
      expect(find.text('Put together: S-2026-000012.'), findsOneWidget);

      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(server.asked('DELETE', '/payment-check/arrivals/a1/payment/p2'), isTrue);
      expect(find.text('Money without a sale'), findsOneWidget);
    });

    testWidgets('money that was put with the wrong sale is taken from it', (tester) async {
      var isTied = true;
      final server = FakeServer({
        'GET /payment-check/day': (_) => moneyDay(
              arrivals: [
                isTied ? cameIn('a1', 'tied', payment: booked('p2')) : cameIn('a1', 'alone'),
              ],
            ),
        'DELETE /payment-check/arrivals/a1/payment/p2': (_) {
          isTied = false;
          return http.Response('', 204);
        },
        'PUT /payment-check/arrivals/a1/payment/p2': (_) {
          isTied = true;
          return http.Response('', 204);
        },
      });
      await show(tester, await shopPhone(server), const MoneyInScreen());
      // Folded away, as nobody has to look at it.
      await see(tester, const Key('moneyInTied'));
      await tester.tap(find.byKey(const Key('moneyInTied')));
      await tester.pumpAndSettle();
      await see(tester, const Key('arrival-a1'));
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('It was not for this sale'));
      await tester.pumpAndSettle();
      expect(isTied, isFalse);
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(isTied, isTrue);
    });

    testWidgets('money can be for a debt: whoever it may be from stands first', (tester) async {
      Map<String, Object?> owes(int i, {List<String> why = const []}) => {
            'customer_id': 'c$i',
            'name': i == 1 ? 'Abebe Kebede' : 'Customer $i',
            'phone': null,
            'owed': '${i}250.00',
            'why': why,
          };
      var isGiven = false;
      final server = FakeServer({
        'GET /payment-check/day': (_) => moneyDay(
              arrivals: [
                isGiven
                    ? cameIn('a1', 'tied', payment: bookedOnDebt('p9', takenBy: 'Hana'))
                    : cameIn('a1', 'alone'),
              ],
            ),
        'GET /payment-check/arrivals/a1/customers': (_) => [
              owes(1, why: ['paid_before', 'amount', 'something new']),
              for (var i = 2; i <= 7; i++) owes(i),
            ],
        'POST /payment-check/arrivals/a1/debt': (_) {
          isGiven = true;
          return http.Response('', 204);
        },
        'DELETE /payment-check/arrivals/a1/payment/p9': (_) {
          isGiven = false;
          return http.Response('', 204);
        },
      });
      await show(tester, await shopPhone(server), const MoneyInScreen());
      await see(tester, const Key('arrival-a1'));
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await tester.pumpAndSettle();
      expect(find.text('Or was it for a debt? Whose?'), findsOneWidget);
      expect(
        tester.widget<Facts>(find.descendant(
          of: find.widgetWithText(ListTile, 'Abebe Kebede'),
          matching: find.byType(Facts),
        )).parts,
        ['owes 1,250.00 ETB', 'paid like this before', 'owes just this'],
      );
      expect(find.text('Customer 5'), findsOneWidget);
      expect(find.text('Customer 6'), findsNothing);
      await tester.ensureVisible(find.byKey(const Key('everybodyWhoOwes')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('everybodyWhoOwes')));
      await tester.pumpAndSettle();
      expect(find.text('Customer 7', skipOffstage: false), findsOneWidget);

      await tester.ensureVisible(find.text('Abebe Kebede'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Abebe Kebede'));
      await tester.pumpAndSettle();
      expect(server.bodyOf('POST', '/payment-check/arrivals/a1/debt'), {'customer_id': 'c1'});
      expect(find.text('Taken off what Abebe Kebede owes.'), findsOneWidget);
      // Put back, the payment it became is found, and goes.
      await tester.tap(find.text('Undo'));
      await tester.pumpAndSettle();
      expect(isGiven, isFalse);
      expect(find.text('Money without a sale'), findsOneWidget);
    });

    testWidgets('whoever may not take payments is not asked whose debt it was', (tester) async {
      final server = FakeServer({
        'GET /payment-check/day': (_) => moneyDay(arrivals: [cameIn('a1', 'alone')]),
        'GET /payment-check/arrivals/a1/customers': (_) => <Object>[],
      });
      await show(tester, await shopPhone(server, permissions: ['report:sales', 'credit:view']),
          const MoneyInScreen());
      await see(tester, const Key('arrival-a1'));
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await tester.pumpAndSettle();
      expect(server.asked('GET', '/payment-check/arrivals/a1/customers'), isFalse);
    });

    testWidgets('money taken off the wrong debt is taken from it, and can be given back',
        (tester) async {
      var isTied = true;
      for (final fromMoney in [true, false]) {
        final server = FakeServer({
          'GET /payment-check/day': (_) => moneyDay(
                arrivals: [
                  isTied
                      ? cameIn('a1', 'tied', payment: bookedOnDebt('p9', fromMoney: fromMoney))
                      : cameIn('a1', 'alone'),
                ],
              ),
          'DELETE /payment-check/arrivals/a1/payment/p9': (_) {
            isTied = false;
            return http.Response('', 204);
          },
          'POST /payment-check/arrivals/a1/debt': (_) {
            isTied = true;
            return http.Response('', 204);
          },
          'PUT /payment-check/arrivals/a1/payment/p9': (_) {
            isTied = true;
            return http.Response('', 204);
          },
        });
        await show(
          tester,
          await shopPhone(server, permissions: ['report:sales', 'credit:payment', 'customer:view']),
          MoneyInScreen(key: UniqueKey()),
        );
        await see(tester, const Key('moneyInTied'));
        await tester.tap(find.byKey(const Key('moneyInTied')));
        await tester.pumpAndSettle();
        // A debt is known by whose it is.
        expect(find.textContaining('Debt paid · Abebe Kebede'), findsOneWidget);
        expect(find.textContaining('by itself, from the bank’s message'), findsOneWidget);
        await see(tester, const Key('arrival-a1'));
        await tester.tap(find.byKey(const Key('arrival-a1')));
        await tester.pumpAndSettle();
        expect(find.text('Customer: Abebe Kebede'), findsOneWidget);
        await tester.tap(find.text('It was not for this debt'));
        await tester.pumpAndSettle();
        expect(isTied, isFalse);
        await tester.tap(find.text('Undo'));
        await tester.pumpAndSettle();
        expect(isTied, isTrue);
        // Written out of this money, the payment is gone: the debt is paid
        // again.  Taken at the counter, it is still there to be tied.
        expect(server.asked('POST', '/payment-check/arrivals/a1/debt'), fromMoney);
        expect(server.asked('PUT', '/payment-check/arrivals/a1/payment/p9'), !fromMoney);
      }
    });

    testWidgets('only the owner says that money is not the shop’s, or that it was seen',
        (tester) async {
      final server = FakeServer({
        'GET /payment-check/day': (_) => moneyDay(
              mayDecide: false,
              noSale: sum(1, '1250.00'),
              noMoney: sum(1, '900.00'),
              arrivals: [cameIn('a1', 'alone')],
              payments: [booked('p1', amount: '900.00')],
            ),
      });
      await show(tester, await shopPhone(server), const MoneyInScreen());
      await see(tester, const Key('arrival-a1'));
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await tester.pumpAndSettle();
      expect(find.text('It is not the shop’s money'), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();
      await see(tester, const Key('unseen-p1'));
      await tester.tap(find.byKey(const Key('unseen-p1')));
      await tester.pumpAndSettle();
      expect(find.text('I saw this money in the account'), findsNothing);
      expect(find.text('Open S-2026-000012'), findsOneWidget);
    });

    testWidgets('the owner sets money aside, and says what they saw', (tester) async {
      final server = FakeServer({
        'GET /payment-check/day': (_) => moneyDay(
              noSale: sum(1, '1250.00'),
              noMoney: sum(1, '900.00'),
              arrivals: [cameIn('a1', 'alone')],
              payments: [booked('p1', amount: '900.00')],
            ),
        'PUT /payment-check/arrivals/a1/aside': (_) => http.Response('', 204),
        'PUT /payment-check/payments/p1/seen': (_) => http.Response('', 204),
      });
      await show(tester, await shopPhone(server), const MoneyInScreen());
      await see(tester, const Key('arrival-a1'));
      await tester.tap(find.byKey(const Key('arrival-a1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('It is not the shop’s money'));
      await tester.pumpAndSettle();
      expect(server.asked('PUT', '/payment-check/arrivals/a1/aside'), isTrue);
      await see(tester, const Key('unseen-p1'));
      await tester.tap(find.byKey(const Key('unseen-p1')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('I saw this money in the account'));
      await tester.pumpAndSettle();
      expect(server.asked('PUT', '/payment-check/payments/p1/seen'), isTrue);
    });

    testWidgets('a quiet phone is said, and what just came is not called wrong', (tester) async {
      final server = FakeServer({
        'GET /payment-check/day': (_) => moneyDay(
              isQuiet: true,
              withSale: sum(1, '300.00'),
              arrivals: [cameIn('a1', 'new')],
              payments: [booked('p1', isNew: true, cameIn: '200.00')],
            ),
      });
      await show(tester, await shopPhone(server), const MoneyInScreen());
      expect(find.byKey(const Key('moneyInQuiet-Tecno')), findsOneWidget);
      await see(tester, const Key('arrival-a1'));
      expect(find.textContaining('just came, still looking'), findsOneWidget);
      await see(tester, const Key('unseen-p1'));
      expect(find.textContaining('just now, may still come'), findsOneWidget);
      expect(find.textContaining('only 200.00 ETB came in'), findsOneWidget);
      expect(find.byKey(const Key('moneyInAllRight')), findsNothing);
    });

    testWidgets('another day never stands under this day’s figures', (tester) async {
      var isDown = false;
      final server = FakeServer({
        'GET /payment-check/day': (_) {
          if (isDown) throw http.ClientException('no signal');
          return moneyDay(noSale: sum(1, '1250.00'), arrivals: [cameIn('a1', 'alone')]);
        },
      });
      await show(tester, await shopPhone(server), MoneyInScreen(day: DateTime(2026, 12, 15)));
      expect(find.byKey(const Key('moneyInTotal')), findsOneWidget);
      isDown = true;
      await tester.tap(find.byKey(const Key('moneyInDay')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('14'));
      await tester.tap(find.text('OK'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('moneyInTotal')), findsNothing);
      expect(find.byKey(const Key('tryAgain')), findsOneWidget);
      expect(find.byKey(const Key('moneyInDay')), findsOneWidget, reason: 'to go back to the other');
      isDown = false;
      await tester.tap(find.byKey(const Key('tryAgain')));
      await tester.pumpAndSettle();
      expect(server.last('GET', '/payment-check/day').url.queryParameters['day'], '2026-12-14');
      expect(find.byKey(const Key('moneyInTotal')), findsOneWidget);
    });
  });

  group('on the end-of-day page', () {
    Future<FakeServer> open(WidgetTester tester, Map<String, Object?> day,
        {String telebirr = '1250.00'}) async {
      final server = FakeServer({
        'GET /reports/cash-day': (_) => cashDay(telebirr: telebirr),
        'GET /payment-check/day': (_) => day,
        'GET /payment-check': (_) => checkSettings(),
      });
      await show(tester, await shopPhone(server), EndOfDayScreen(key: UniqueKey()));
      await tester.pumpAndSettle();
      return server;
    }

    testWidgets('what did not come in is said beside what was sold', (tester) async {
      final server = await open(
        tester,
        moneyDay(noMoney: sum(1, '900.00'), payments: [booked('p1', amount: '900.00')]),
      );
      await see(tester, const Key('cashMoneyIn'));
      expect(server.last('GET', '/payment-check/day').url.queryParameters,
          {'day': '2026-12-28', 'branch_id': 'b1'});
      expect(find.text('900.00 ETB of sales without money'), findsOneWidget);

      // A count half typed is still there after a look at the money.
      await see(tester, const Key('cashCounted'));
      await tester.enterText(find.byKey(const Key('cashCounted')), '760');
      await tester.pump();
      await see(tester, const Key('cashMoneyIn'));
      await tester.tap(find.byKey(const Key('cashMoneyIn')));
      await tester.pumpAndSettle();
      expect(find.byType(MoneyInScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();
      await see(tester, const Key('cashCounted'));
      expect(
        tester.widget<TextField>(find.byKey(const Key('cashCounted'))).controller!.text,
        '760',
      );
    });

    testWidgets('all is well, still looking, or nothing at all: each is said as it is',
        (tester) async {
      await open(tester, moneyDay(withSale: sum(1, '1250.00'), arrivals: [cameIn('a1', 'tied', payment: booked('p1'))]));
      await see(tester, const Key('cashMoneyIn'));
      expect(find.text('Every payment has its money.'), findsOneWidget);

      await open(tester, moneyDay(withSale: sum(1, '1250.00'), payments: [booked('p1', isNew: true)]));
      await see(tester, const Key('cashMoneyIn'));
      expect(find.text('The last payments are still being looked for.'), findsOneWidget);

      await open(tester, moneyDay());
      await see(tester, const Key('cashMoneyIn'));
      expect(find.textContaining('No money came in on this day'), findsOneWidget);

      // Money that is not the shop's is no money of the shop's day.
      await open(tester, moneyDay(arrivals: [cameIn('a1', 'aside')]));
      await see(tester, const Key('cashMoneyIn'));
      expect(find.textContaining('No money came in on this day'), findsOneWidget);
    });

    testWidgets('a shop that does not check is told that it can, when it takes transfers',
        (tester) async {
      await open(tester, moneyDay(isOn: false));
      await see(tester, const Key('cashCheckMoney'));
      await tester.tap(find.byKey(const Key('cashCheckMoney')));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentCheckScreen), findsOneWidget);

      await open(tester, moneyDay(isOn: false), telebirr: '0.00');
      expect(find.byKey(const Key('cashCheckMoney')), findsNothing);
      await open(tester, moneyDay(isOn: false, mayDecide: false));
      expect(find.byKey(const Key('cashCheckMoney')), findsNothing,
          reason: 'somebody who cannot turn it on is not told to');
    });
  });

  group('in More', () {
    testWidgets('the owner sets it up, and the voice is each phone’s own', (tester) async {
      final server = FakeServer({'GET /payment-check': (_) => checkSettings()});
      await show(tester, await shopPhone(server), const Scaffold(body: MoreScreen()));
      await see(tester, const Key('voiceSwitch'));
      await see(tester, const Key('morePaymentCheck'));
      await tester.tap(find.byKey(const Key('morePaymentCheck')));
      await tester.pumpAndSettle();
      expect(find.byType(PaymentCheckScreen), findsOneWidget);
    });

    testWidgets('a salesperson of a shop that does not check sees neither', (tester) async {
      await show(
        tester,
        await shopPhone(FakeServer({}), watched: const {}, permissions: const ['sale:create']),
        const Scaffold(body: MoreScreen()),
      );
      await tester.scrollUntilVisible(find.text('Sign out'), 200,
          scrollable: find.byType(Scrollable).first);
      expect(find.byKey(const Key('voiceSwitch'), skipOffstage: false), findsNothing);
      expect(find.byKey(const Key('morePaymentCheck'), skipOffstage: false), findsNothing);
    });

    testWidgets('signing out of the phone that reads says what else ends', (tester) async {
      FakeBankMessages({'state': (_) => reading()});
      await show(tester, await shopPhone(FakeServer({})), const Scaffold(body: MoreScreen()));
      await tester.scrollUntilVisible(find.text('Sign out'), 200,
          scrollable: find.byType(Scrollable).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Sign out'));
      await tester.pumpAndSettle();
      expect(find.textContaining('also stops reading the bank’s messages'), findsOneWidget);
    });
  });
}
