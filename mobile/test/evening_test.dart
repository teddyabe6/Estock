import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/evening.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/end_of_day_screen.dart';
import 'package:estock_mobile/screens/evening_message_screen.dart';
import 'package:estock_mobile/screens/money_in_screen.dart';
import 'package:estock_mobile/screens/more_screen.dart';
import 'package:estock_mobile/screens/notifications_screen.dart';
import 'package:estock_mobile/screens/sale_detail_screen.dart';
import 'package:estock_mobile/screens/sales_history_screen.dart';
import 'package:estock_mobile/screens/stock_by_hand_screen.dart';
import 'package:estock_mobile/widgets/scan_code.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'evening_layout_test.dart' show cancelledSale;
import 'keyboard_layout_test.dart' show phone, settle;
import 'support/evening.dart';
import 'support/fake_server.dart';
import 'support/payment_check.dart' show shopPhone, show;

void main() {
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  /// The shop's server, with [state] to change while a test runs.
  FakeServer serverWith({
    required Map<String, Object?> Function() state,
    Map<String, Object?> Function(http.Request)? day,
    Map<String, Object? Function(http.Request)> more = const {},
  }) =>
      FakeServer({
        'GET /evening-message': (_) => state(),
        'GET /evening-message/day': day ?? (_) => dayAnswer(),
        ...more,
      });

  Future<AppState> open(
    WidgetTester tester,
    FakeServer server, {
    Widget screen = const EveningMessageScreen(),
    List<String> permissions = const [
      'report:sales',
      'sale:view',
      'stock:view',
      'credit:view',
      'settings:manage',
    ],
  }) async {
    // Tall enough for the whole of it: what is off the screen is not built.
    phone(tester, height: 2600);
    final state = await shopPhone(server, permissions: permissions);
    await show(tester, state, screen);
    await settle(tester);
    return state;
  }

  /// What the phone was asked to open; [cannot] says which it has no app for.
  List<String> watchLinks({bool Function(String url)? cannot}) {
    final opened = <String>[];
    final messenger = TestWidgetsFlutterBinding.instance.defaultBinaryMessenger;
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method != 'launch') return true;
      final url = (call.arguments as Map)['url'] as String;
      opened.add(url);
      return !(cannot?.call(url) ?? false);
    });
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    return opened;
  }

  Future<void> tap(WidgetTester tester, String key) async {
    await tester.ensureVisible(find.byKey(Key(key)));
    await tester.pump();
    await tester.tap(find.byKey(Key(key)));
    await settle(tester);
  }

  group('the answer', () {
    testWidgets('comes first, then where to look, then what the day came to', (tester) async {
      final server = serverWith(state: eveningState);
      await open(tester, server);

      expect(server.last('GET', '/evening-message/day').url.queryParameters, isEmpty,
          reason: 'which day it is where the shop is, the server knows');
      expect(find.text('Today'), findsOneWidget);
      double top(String words) => tester.getTopLeft(find.textContaining(words)).dy;
      expect(top('Look at 4 things.'), lessThan(top('1,250 birr came in without a sale.')));
      expect(top('came in without a sale'), lessThan(top('the drawer is right')));
      expect(top('the drawer is right'), lessThan(top('14 sales')));
      expect(top('14 sales'), lessThan(top('2 online orders need you.')));
    });

    testWidgets('another day is a step away, and tomorrow is not', (tester) async {
      final server = serverWith(
        state: eveningState,
        day: (request) => dayAnswer(day: request.url.queryParameters['on'] ?? '2026-12-29'),
      );
      await open(tester, server);
      IconButton next() => tester.widget(find.byKey(const Key('dayAfter')));
      expect(next().onPressed, isNull);

      await tap(tester, 'dayBefore');
      expect(server.last('GET', '/evening-message/day').url.queryParameters,
          {'on': '2026-12-28'});
      expect(find.text('Yesterday'), findsOneWidget);
      await tap(tester, 'dayBefore');
      expect(find.text('27 Dec 2026'), findsOneWidget);

      await tap(tester, 'dayAfter');
      await tap(tester, 'dayAfter');
      expect(find.text('Today'), findsOneWidget);
      expect(next().onPressed, isNull);
    });

    testWidgets('a slow answer about another day is not shown as this one’s', (tester) async {
      final server = serverWith(
        state: eveningState,
        day: (request) => dayAnswer(
          day: request.url.queryParameters['on'] ?? '2026-12-29',
          lines: [('answer', 'About ${request.url.queryParameters['on'] ?? 'today'}', null)],
        ),
      );
      await open(tester, server);
      // Two steps before the first has been answered.
      await tester.tap(find.byKey(const Key('dayBefore')));
      await tester.pump();
      await tester.tap(find.byKey(const Key('dayBefore')));
      await settle(tester);
      expect(find.text('About 2026-12-27'), findsOneWidget);
    });

    testWidgets('what is to be looked at leads there, on that day', (tester) async {
      final server = serverWith(
        state: eveningState,
        day: (_) => dayAnswer(day: '2026-12-28'),
        more: {
          'GET /reports/cash-day': (_) => json({'message': 'no'}, 500),
          'GET /payment-check/evening': (_) => json({'message': 'no'}, 500),
          'GET /sales': (_) => {'items': <Object>[], 'total': 0},
          'GET /stock/movements': (_) => {'items': <Object>[], 'total': 0},
        },
      );
      await open(tester, server);
      for (final (place, page, day) in [
        ('drawer', EndOfDayScreen, (Widget page) => (page as EndOfDayScreen).day),
        ('moneyIn', MoneyInScreen, (Widget page) => (page as MoneyInScreen).day),
        ('cancelled', SalesHistoryScreen, (Widget page) => (page as SalesHistoryScreen).day),
        ('stock', StockByHandScreen, (Widget page) => (page as StockByHandScreen).day),
      ]) {
        final asked = server.sent.length;
        await tester.tap(find.byKey(Key('lookInto-$place')).first);
        await settle(tester);
        expect(find.byType(page), findsOneWidget, reason: place);
        expect(day(tester.widget(find.byType(page))), DateTime(2026, 12, 28), reason: place);
        tester.state<NavigatorState>(find.byType(Navigator)).pop();
        await settle(tester);
        expect(server.sent.skip(asked).last.url.path, contains('/evening-message'),
            reason: 'back from $place, something may have been put right');
      }
    });

    testWidgets('what is right leads nowhere', (tester) async {
      await open(
        tester,
        serverWith(
          state: eveningState,
          day: (_) => dayAnswer(state: 'good', lines: const [
            ('answer', 'All is good.', null),
            ('good', 'The drawer is right.', 'cash'),
            ('figure', '14 sales: cash 13,750', 'sales'),
          ]),
        ),
      );
      expect(find.text('All is good.'), findsOneWidget);
      expect(find.byKey(const Key('lookInto-drawer')), findsNothing);
      expect(find.byKey(const Key('lookInto-sales')), findsNothing);
    });

    testWidgets('a line this version does not know is still read', (tester) async {
      await open(
        tester,
        serverWith(
          state: eveningState,
          day: (_) => dayAnswer(state: 'new', lines: const [
            ('answer', 'Something new.', null),
            ('newer', 'Five items were counted.', 'counting'),
          ]),
        ),
      );
      expect(find.text('Something new.'), findsOneWidget);
      expect(find.text('Five items were counted.'), findsOneWidget);
    });

    testWidgets('with no connection, no answer from before looks like today’s', (tester) async {
      var online = true;
      final server = serverWith(
        state: eveningState,
        day: (_) => online ? dayAnswer() : throw http.ClientException('no signal'),
      );
      await open(tester, server);
      expect(find.text('Look at 4 things.'), findsOneWidget);

      online = false;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.text('Look at 4 things.'), findsNothing);
      expect(find.text('This needs a connection'), findsOneWidget);

      online = true;
      await tester.tap(find.byKey(const Key('tryAgain')));
      await settle(tester);
      expect(find.text('Look at 4 things.'), findsOneWidget);
    });
  });

  group('on Telegram', () {
    testWidgets('without a bot it says so, and offers nothing', (tester) async {
      await open(tester, serverWith(state: () => eveningState(hasBot: false)));
      expect(find.byKey(const Key('eveningNotReady')), findsOneWidget);
      // Not "cannot yet": that read as if nobody had built it.
      expect(find.textContaining('Suqe support turns it on, once.'), findsOneWidget);
      expect(find.byKey(const Key('connectTelegram')), findsNothing);
    });

    testWidgets('START is pressed there, and the app notices', (tester) async {
      final links = watchLinks();
      var connected = false;
      final server = serverWith(
        state: () => eveningState(isConnected: connected),
        more: {'POST /evening-message/code': (_) => connectCode},
      );
      await open(tester, server);
      await tap(tester, 'connectTelegram');
      await tap(tester, 'openTelegram');
      expect(links, ['tg://resolve?domain=suqe_test_bot&start=48203715']);
      expect(find.byKey(const Key('isConnected')), findsNothing);

      connected = true;
      // Coming back to the app asks at once, not at the next turn.
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.inactive);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await settle(tester);
      expect(find.byKey(const Key('isConnected')), findsOneWidget);
      expect(find.textContaining('It goes to Tigist B.'), findsOneWidget);

      await tap(tester, 'connectDone');
      expect(find.byKey(const Key('eveningGoesTo')), findsOneWidget);
      expect(find.text('Next: Today, 20:00'), findsOneWidget);
    });

    testWidgets('a phone without the Telegram app goes by the web', (tester) async {
      final links = watchLinks(cannot: (url) => url.startsWith('tg:'));
      await open(
        tester,
        serverWith(state: eveningState, more: {'POST /evening-message/code': (_) => connectCode}),
      );
      await tap(tester, 'connectTelegram');
      await tap(tester, 'openTelegram');
      expect(links.last, 'https://t.me/suqe_test_bot?start=48203715');
      expect(find.byKey(const Key('connectError')), findsNothing);
    });

    testWidgets('and one with neither is told, where it can be seen', (tester) async {
      watchLinks(cannot: (_) => true);
      await open(
        tester,
        serverWith(state: eveningState, more: {'POST /evening-message/code': (_) => connectCode}),
      );
      await tap(tester, 'connectTelegram');
      await tap(tester, 'openTelegram');
      expect(find.byKey(const Key('connectError')), findsOneWidget);
    });

    testWidgets('on another phone: a scan code, or a number to send', (tester) async {
      final copied = <String>[];
      final messenger = tester.binding.defaultBinaryMessenger;
      messenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
        if (call.method == 'Clipboard.setData') {
          copied.add((call.arguments as Map)['text'] as String);
        }
        return null;
      });
      addTearDown(() => messenger.setMockMethodCallHandler(SystemChannels.platform, null));
      await open(
        tester,
        serverWith(state: eveningState, more: {'POST /evening-message/code': (_) => connectCode}),
      );
      await tap(tester, 'connectTelegram');
      expect(find.byType(ScanCode), findsNothing, reason: 'most have it on this phone');
      await tap(tester, 'otherPhone');
      expect(tester.widget<ScanCode>(find.byType(ScanCode)).rows, connectCode['scan']);
      expect(find.text('4820 3715'), findsOneWidget);
      expect(find.textContaining('@suqe_test_bot'), findsOneWidget);
      await tap(tester, 'copyNumber');
      expect(copied, ['48203715']);
      expect(find.text('Copied'), findsOneWidget);
    });

    testWidgets('connected before, only another START counts', (tester) async {
      var linkedAt = '2026-12-20T09:00:00Z';
      final server = serverWith(
        state: () => eveningState(
          isConnected: true,
          wasBlocked: linkedAt.startsWith('2026-12-20'),
          linkedAt: linkedAt,
        ),
        more: {'POST /evening-message/code': (_) => connectCode},
      );
      await open(tester, server);
      expect(find.byKey(const Key('eveningBlocked')), findsOneWidget);
      expect(find.byKey(const Key('eveningOn')), findsNothing,
          reason: 'turning it on here does not undo a block there');
      await tap(tester, 'connectAgain');
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.byKey(const Key('isConnected')), findsNothing);

      linkedAt = '2026-12-29T13:00:00Z';
      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      expect(find.byKey(const Key('isConnected')), findsOneWidget);
      await tap(tester, 'connectDone');
      expect(find.byKey(const Key('eveningBlocked')), findsNothing);
      expect(find.byKey(const Key('eveningOn')), findsOneWidget);
    });

    testWidgets('a number left lying is replaced', (tester) async {
      var given = 0;
      final server = serverWith(
        state: eveningState,
        more: {
          'POST /evening-message/code': (_) {
            given++;
            return connectCode;
          },
        },
      );
      await open(tester, server);
      await tap(tester, 'connectTelegram');
      await tester.pump(const Duration(minutes: 15));
      await settle(tester);
      expect(find.byKey(const Key('openTelegram')), findsNothing);
      final asked = server.sent.length;
      await tester.pump(const Duration(minutes: 1));
      expect(server.sent.length, asked, reason: 'nothing is asked for in vain');

      await tap(tester, 'newNumber');
      expect(given, 2);
      expect(find.byKey(const Key('openTelegram')), findsOneWidget);
    });

    testWidgets('closed again, it stops asking', (tester) async {
      final server = serverWith(
          state: eveningState, more: {'POST /evening-message/code': (_) => connectCode});
      await open(tester, server);
      await tap(tester, 'connectTelegram');
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await settle(tester);
      final asked = server.sent.length;
      await tester.pump(const Duration(minutes: 1));
      expect(server.sent.length, asked);
    });

    testWidgets('what the server refuses is said, and no connection can be tried again',
        (tester) async {
      Object? Function() answer = () => json(
          {'code': 'x', 'message': 'Your shop’s plan has ended.'}, 402);
      final server = serverWith(
          state: eveningState, more: {'POST /evening-message/code': (_) => answer()});
      await open(tester, server);
      await tap(tester, 'connectTelegram');
      expect(find.text('Your shop’s plan has ended.'), findsOneWidget);
      expect(find.text('Try again'), findsNothing);
      tester.state<NavigatorState>(find.byType(Navigator)).pop();
      await settle(tester);

      answer = () => throw http.ClientException('no signal');
      await tap(tester, 'connectTelegram');
      expect(find.text('This needs a connection'), findsOneWidget);
      answer = () => connectCode;
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.byKey(const Key('openTelegram')), findsOneWidget);
      expect(find.byKey(const Key('connectError')), findsNothing);
    });

    testWidgets('its hour, its language and stopping it are one tap each', (tester) async {
      var state = eveningState(isConnected: true);
      final server = serverWith(
        state: () => state,
        more: {'PATCH /evening-message': (_) => state},
      );
      await open(tester, server);

      state = eveningState(isConnected: true, sendAt: 21 * 60 + 30);
      await tap(tester, 'eveningTime');
      await tap(tester, 'comesAt-${21 * 60 + 30}');
      expect(server.bodyOf('PATCH', '/evening-message'), {'send_at': 1290});
      expect(find.text('21:30'), findsOneWidget);
      expect(find.text('Next: Today, 21:30'), findsOneWidget);

      state = eveningState(isConnected: true, language: 'en');
      await tap(tester, 'eveningIn-en');
      expect(server.bodyOf('PATCH', '/evening-message'), {'language': 'en'});
      final asked = server.sent.length;
      await tap(tester, 'eveningIn-en');
      expect(server.sent.length, asked, reason: 'it is that already');

      state = eveningState(isConnected: true, isOn: false);
      await tap(tester, 'eveningOn');
      expect(server.bodyOf('PATCH', '/evening-message'), {'is_on': false});
      expect(find.text('Stopped. It does not come now.'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('eveningOn'))).value, isFalse);
    });

    testWidgets('a change that did not go through is not shown as made', (tester) async {
      final server = serverWith(state: () => eveningState(isConnected: true));
      await open(tester, server);
      await tap(tester, 'eveningOn');
      expect(find.text('This needs a connection'), findsOneWidget);
      expect(tester.widget<SwitchListTile>(find.byKey(const Key('eveningOn'))).value, isTrue);
    });

    testWidgets('disconnecting asks first', (tester) async {
      var connected = true;
      final server = serverWith(
        state: () => eveningState(isConnected: connected),
        more: {
          'DELETE /evening-message': (_) {
            connected = false;
            return null;
          },
        },
      );
      await open(tester, server);
      await tap(tester, 'eveningDisconnect');
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(server.asked('DELETE', '/evening-message'), isFalse);

      await tap(tester, 'eveningDisconnect');
      await tap(tester, 'eveningSure');
      expect(server.asked('DELETE', '/evening-message'), isTrue);
      expect(find.byKey(const Key('connectTelegram')), findsOneWidget);
    });

    testWidgets('an owner sees who else gets it, and can stop that', (tester) async {
      var others = [otherReader('r1'), otherReader('r2', name: 'Dawit Alemu', isOn: false)];
      final server = serverWith(
        state: () => eveningState(others: others),
        more: {
          'DELETE /evening-message/others/r1': (_) {
            others = [others.last];
            return null;
          },
        },
      );
      await open(tester, server);
      expect(find.text('Who else gets it'), findsOneWidget);
      await tap(tester, 'stop-r1');
      expect(find.text('Stop it for Hana Tesfaye?'), findsOneWidget);
      await tap(tester, 'eveningSure');
      expect(find.byKey(const Key('reader-r1')), findsNothing);
      expect(find.byKey(const Key('reader-r2')), findsOneWidget);
    });
  });

  group('the way to it', () {
    testWidgets('is in More for whoever sees the day’s sales', (tester) async {
      await open(tester, serverWith(state: eveningState), screen: const Scaffold(body: MoreScreen()));
      await tap(tester, 'moreEveningMessage');
      expect(find.byType(EveningMessageScreen), findsOneWidget);
    });

    testWidgets('and not for a salesperson', (tester) async {
      await open(tester, serverWith(state: eveningState),
          screen: const Scaffold(body: MoreScreen()), permissions: const ['sale:create']);
      expect(find.byKey(const Key('moreEveningMessage')), findsNothing);
    });

    testWidgets('a notice opens it on the day it is about', (tester) async {
      await open(
        tester,
        serverWith(state: eveningState),
        screen: Scaffold(
          body: Builder(
            builder: (context) => TextButton(
              onPressed: () => openNotice(context, '/evening?day=2026-12-27'),
              child: const Text('notice'),
            ),
          ),
        ),
      );
      await tester.tap(find.text('notice'));
      await settle(tester);
      expect(tester.widget<EveningMessageScreen>(find.byType(EveningMessageScreen)).day,
          DateTime(2026, 12, 27));
    });

    Map<String, Object?> cashDay(http.Request request) => {
          'day': request.url.queryParameters['day'],
          'branch_id': 'b1',
          'branch_name': 'Merkato Main',
          'currency': 'ETB',
          'usual_float': '0.00',
          'cash_in': '0.00',
          'cash_out': '0.00',
          'methods': <Object>[],
          'count': null,
        };

    testWidgets('the end of the day leads to its answer, and offers Telegram', (tester) async {
      final server = serverWith(state: eveningState, more: {'GET /reports/cash-day': cashDay});
      final state = await open(tester, server, screen: const EndOfDayScreen());
      expect(find.textContaining('It can come on Telegram'), findsNothing,
          reason: 'there is no bot, as far as the session knows');

      state.session = UserSession.fromJson({
        ...state.session!.toJson(),
        'evening_message': {'is_ready': true, 'is_on': false},
      });
      state.notifyListeners();
      await settle(tester);
      expect(find.textContaining('It can come on Telegram'), findsOneWidget);
      await tap(tester, 'cashDayAnswer');
      expect(find.byType(EveningMessageScreen), findsOneWidget);
    });

    testWidgets('opened from the answer, it is a step back instead', (tester) async {
      await open(
        tester,
        serverWith(state: eveningState, more: {'GET /reports/cash-day': cashDay}),
        screen: EndOfDayScreen(day: DateTime(2026, 12, 28)),
      );
      expect(find.text('28 Dec 2026'), findsOneWidget);
      expect(find.byKey(const Key('cashDayAnswer')), findsNothing);
    });

    testWidgets('the session remembers it with no connection', (tester) async {
      final said = (await shopPhone(FakeServer({}))).session!.toJson();
      final kept = UserSession.fromJson({
        ...said,
        'evening_message': {'is_ready': true, 'is_on': true},
      });
      expect((kept.eveningIsReady, kept.eveningIsOn), (true, true));
      final again = UserSession.fromJson(kept.toJson());
      expect((again.eveningIsReady, again.eveningIsOn), (true, true));
      // A server from before there was one.
      final old = UserSession.fromJson({...said}..remove('evening_message'));
      expect((old.eveningIsReady, old.eveningIsOn), (false, false));
    });
  });

  group('where a line leads', () {
    testWidgets('the sales cancelled that day, whenever they were made', (tester) async {
      final server = FakeServer({
        'GET /sales': (_) => {
              'items': [cancelledSale('s1', why: 'Wrong price')],
              'total': 1,
            },
      });
      await open(tester, server,
          screen: SalesHistoryScreen(day: DateTime(2026, 12, 29), isCancelled: true));
      final asked = server.last('GET', '/sales').url.queryParameters;
      expect(asked['cancelled_on'], '2026-12-29');
      expect(asked.keys, isNot(contains('date_from')));
      expect(find.textContaining('Cancelled by Hana Tesfaye, 29 Dec'), findsOneWidget);
      expect(find.textContaining('“Wrong price”'), findsOneWidget);

      // Put away, it is the list it always was.
      await tester.tap(find.descendant(
          of: find.byKey(const Key('salesOneDay')), matching: find.byIcon(Icons.clear)));
      await settle(tester);
      expect(find.byKey(const Key('salesOneDay')), findsNothing);
      expect(server.last('GET', '/sales').url.queryParameters.keys,
          isNot(contains('cancelled_on')));
      expect(server.last('GET', '/sales').url.queryParameters.keys, contains('date_from'));
    });

    testWidgets('the sales of one day', (tester) async {
      final server = FakeServer({'GET /sales': (_) => {'items': <Object>[], 'total': 0}});
      await open(tester, server, screen: SalesHistoryScreen(day: DateTime(2026, 12, 28)));
      final asked = server.last('GET', '/sales').url.queryParameters;
      expect((asked['date_from'], asked['date_to']), ('2026-12-28', '2026-12-28'));
      expect(find.text('Nothing was sold on this day'), findsOneWidget);
      await tester.tap(find.text('7 days'));
      await settle(tester);
      expect(find.byKey(const Key('salesOneDay')), findsNothing);
      expect(server.last('GET', '/sales').url.queryParameters.keys, isNot(contains('date_to')));
    });

    testWidgets('a cancelled sale says who, when and why', (tester) async {
      await open(
        tester,
        FakeServer({
          'GET /sales/s1': (_) => cancelledSale('s1', why: 'Wrong price'),
          'GET /sales/s1/receipt': (_) => {
                'business': {'name': 'Merkato Wholesale'},
                'sale': cancelledSale('s1'),
              },
        }),
        screen: const SaleDetailScreen(saleId: 's1'),
      );
      expect(find.textContaining('Cancelled by Hana Tesfaye, 29 Dec'), findsOneWidget);
      expect(find.text('“Wrong price”'), findsOneWidget);
    });

    testWidgets('the stock changed by hand, with who and why', (tester) async {
      final server = FakeServer({
        'GET /stock/movements': (request) => {
              'items': [byHand('Coffee beans 1kg'), byHand('Sugar 50kg', reason: 'loss', note: null)],
              'total': 2,
            },
      });
      await open(tester, server, screen: StockByHandScreen(day: DateTime(2026, 12, 29)));
      final asked = server.last('GET', '/stock/movements').url.queryParameters;
      expect((asked['by_hand'], asked['since'], asked['until']),
          ('true', '2026-12-29', '2026-12-29'));
      expect(find.text('Coffee beans 1kg'), findsOneWidget);
      expect(find.textContaining('Hana Tesfaye'), findsNWidgets(2));
      expect(find.textContaining('“Dropped by the door”'), findsOneWidget);
      expect(find.textContaining('Lost or stolen'), findsOneWidget);
      expect(find.text('−2'), findsNWidgets(2));
    });
  });

  group('the words', () {
    test('a number is easier read in two parts', () {
      expect(ConnectCode.fromJson(connectCode).spaced, '4820 3715');
    });

    test('a day is named by the shop’s own today', () {
      final today = DateTime(2026, 12, 29);
      expect(sayDay(today, today), 'Today');
      expect(sayDay(DateTime(2026, 12, 28), today), 'Yesterday');
      expect(sayDay(DateTime(2026, 12, 30), today), 'Tomorrow');
      expect(sayDay(DateTime(2026, 12, 20), today), '20 Dec 2026');
    });

    test('its hour is said the way the reader counts hours', () {
      expect(sayTime(20 * 60), '20:00');
      currentLanguage = AppLanguage.am;
      expect(sayTime(20 * 60), 'ማታ 2:00');
    });
  });
}
