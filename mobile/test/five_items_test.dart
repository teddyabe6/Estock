import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/five_items.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/end_of_day_screen.dart';
import 'package:estock_mobile/screens/evening_message_screen.dart';
import 'package:estock_mobile/screens/five_items_screen.dart';
import 'package:estock_mobile/screens/home_screen.dart';
import 'package:estock_mobile/screens/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show phone, settle;
import 'support/evening.dart';
import 'support/fake_server.dart';
import 'support/five_items.dart';

Future<void> _open(WidgetTester tester, AppState state, Widget screen) async {
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      home: screen,
      routes: {'/stock/five': (_) => const FiveItemsScreen()},
    ),
  ));
  await settle(tester);
}

Finder _in(String item, Finder what) =>
    find.descendant(of: find.byKey(Key('fiveItem-$item')), matching: what);

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.ensureVisible(find.byKey(key));
  await tester.pump();
  await tester.tap(find.byKey(key));
  await settle(tester);
}

/// Type a number into the open card, and save it.
Future<void> _type(WidgetTester tester, String loose, {String? packs}) async {
  if (packs != null) await tester.enterText(find.byKey(const Key('fivePacks')), packs);
  await tester.enterText(find.byKey(const Key('fiveLoose')), loose);
  await tester.pump();
  await _tap(tester, const Key('fiveSave'));
}

bool _shows(WidgetTester tester, String words) =>
    find.textContaining(words, findRichText: true).evaluate().isNotEmpty;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  testWidgets('five are picked only when somebody begins, and counted one by one',
      (tester) async {
    final server = FiveServer();
    await _open(tester, await phoneOf(server), const FiveItemsScreen());

    expect(find.text('The app picks five items of this shop.'), findsOneWidget);
    expect(find.text('Socket'), findsNothing);
    // One branch, and no day to choose: whoever sells counts today's.
    expect(find.byKey(const Key('fiveDay')), findsNothing);
    expect(find.byKey(const Key('fiveBranch')), findsNothing);

    await _tap(tester, const Key('fiveBegin-b1'));

    expect(server.bodyOf('POST', '/stock/spot-check'), {'branch_id': 'b1'});
    expect(find.text('Counted: 0 of 5'), findsOneWidget);
    // The first is open, and nothing says how many there should be.
    expect(_in('socket', find.byKey(const Key('fiveLoose'))), findsOneWidget);
    expect(_shows(tester, '18'), isFalse);

    await _type(tester, '18');

    expect(server.bodyOf('PUT', '/items/socket'), {'counted': '18', 'tries': 0});
    expect(_in('socket', find.byIcon(Icons.check_circle)), findsOneWidget);
    expect(find.text('Counted: 1 of 5'), findsOneWidget);
    // And on to the next, which stands there in cartons.
    expect(_in('soap', find.byKey(const Key('fivePacks'))), findsOneWidget);
  });

  testWidgets('goods in cartons are counted in cartons and loose ones', (tester) async {
    final server = FiveServer(isStarted: true);
    server.count(server['socket'], 18);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());

    expect(find.text('Carton'), findsOneWidget);
    expect(find.text('24 bar'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('fivePacks')), '2');
    await tester.pump();
    expect(find.text('Together 48 bar'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('fiveLoose')), '3');
    await tester.pump();
    expect(find.text('Together 51 bar'), findsOneWidget);

    await _tap(tester, const Key('fiveSave'));

    expect(server.bodyOf('PUT', '/items/soap')['counted'], '51');
    expect(_in('soap', find.byIcon(Icons.check_circle)), findsOneWidget);
  });

  testWidgets('a number that does not fit is asked for once more, without a hint',
      (tester) async {
    final server = FiveServer(isStarted: true);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());

    await _type(tester, '16');

    expect(find.byKey(const Key('fiveAgainNote')), findsOneWidget);
    expect(_shows(tester, 'missing'), isFalse);
    expect(_shows(tester, '18'), isFalse);
    // Still at that shelf, with an empty box.
    expect(_in('socket', find.byKey(const Key('fiveLoose'))), findsOneWidget);
    final box = tester.widget<TextField>(find.byKey(const Key('fiveLoose')));
    expect(box.controller!.text, isEmpty);
    expect(box.focusNode!.hasFocus, isTrue);

    await _type(tester, '16');

    expect(server.bodyOf('PUT', '/items/socket'), {'counted': '16', 'tries': 1});
    expect(_shows(tester, '2 missing'), isTrue);
    expect(_shows(tester, 'worth 360.00 ETB'), isTrue);
    expect(find.text('Counted 16 against 18.'), findsOneWidget);
    expect(find.textContaining('Was it sold, and the sale not written down?'), findsOneWidget);
    // It is read first; then on to the next.
    await _tap(tester, const Key('fiveNext'));
    expect(_in('soap', find.byKey(const Key('fivePacks'))), findsOneWidget);
  });

  testWidgets('a sale is written down, and it is counted again', (tester) async {
    final server = FiveServer(isStarted: true);
    server
      ..count(server['socket'], 16)
      ..count(server['socket'], 16);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    // What is still to be counted is open; what was missing can be opened.
    await tester.tap(find.text('Socket'));
    await settle(tester);

    server['socket'].inBooks = 16;
    await _tap(tester, const Key('fiveCountAgain'));
    await _type(tester, '16');

    expect(server.bodyOf('PUT', '/items/socket'), {'counted': '16', 'tries': 2});
    expect(_in('socket', find.byIcon(Icons.check_circle)), findsOneWidget);
  });

  testWidgets('all of them right, and done for today', (tester) async {
    final server = FiveServer(isStarted: true);
    for (final good in server.goods.skip(1)) {
      server.count(good, good.inBooks);
    }
    await _open(tester, await phoneOf(server), const FiveItemsScreen());

    await _type(tester, '18');

    expect(find.text('All 5 are right'), findsOneWidget);
    expect(find.text('Done for today. Tomorrow the app picks others.'), findsOneWidget);
    expect(find.byKey(const Key('fiveSave')), findsNothing);
  });

  testWidgets('more than the books say is a delivery not written down', (tester) async {
    final server = FiveServer(isStarted: true);
    server
      ..count(server['socket'], 20)
      ..count(server['socket'], 20);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());

    expect(_shows(tester, '2 more than the books say'), isTrue);
    await tester.tap(find.text('Socket'));
    await settle(tester);
    expect(find.textContaining('Did goods come in that are not written down?'), findsOneWidget);
  });

  testWidgets('whoever counts may say why, and change it', (tester) async {
    final server = FiveServer(isStarted: true);
    server
      ..count(server['socket'], 16)
      ..count(server['socket'], 16);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    await tester.tap(find.text('Socket'));
    await settle(tester);

    await _tap(tester, const Key('fiveWhy'));
    await tester.enterText(find.byType(TextField).last, 'Two broke');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await settle(tester);

    expect(server.bodyOf('PUT', '/items/socket/note'), {'note': 'Two broke'});
    expect(_in('socket', find.text('Two broke')), findsOneWidget);

    await _tap(tester, const Key('fiveWhy'));
    // What was said is there to be changed, and can be taken away.
    expect(find.widgetWithText(TextField, 'Two broke'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, '');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Save').last);
    await settle(tester);
    expect(find.byKey(const Key('fiveNote')), findsNothing);
  });

  testWidgets('whoever sells is not offered to change the stock', (tester) async {
    final server = FiveServer(isStarted: true);
    server
      ..count(server['socket'], 16)
      ..count(server['socket'], 16);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    await tester.tap(find.text('Socket'));
    await settle(tester);
    expect(find.byKey(const Key('fivePutRight')), findsNothing);
  });

  testWidgets('the owner reads who counted, and puts the stock right', (tester) async {
    final server = FiveServer(
      isStarted: true,
      mayLookBack: true,
      mayPutRight: true,
      rightBefore: {'day': '2026-12-12', 'by': 'Hana Tesfaye'},
    );
    server
      ..count(server['socket'], 15)
      ..count(server['socket'], 16);
    await _open(tester, await phoneOf(server, permissions: answersFor), const FiveItemsScreen());
    await tester.tap(find.text('Socket'));
    await settle(tester);

    expect(find.text('At first it was 15.'), findsOneWidget);
    expect(find.textContaining('By Almaz Worku, '), findsWidgets);
    expect(find.text('Last right on 12 Dec 2026, counted by Hana Tesfaye.'), findsOneWidget);

    await _tap(tester, const Key('fivePutRight'));
    // It says what will happen, and what will not.
    expect(find.textContaining('2 are taken off the stock.'), findsOneWidget);
    expect(find.textContaining('still says that they were missing'), findsOneWidget);
    await tester.tap(find.byKey(const Key('fivePutRightYes')));
    await settle(tester);

    expect(server.asked('POST', '/items/socket/put-right'), isTrue);
    expect(find.text('The stock was put right by Tigist Bekele.'), findsOneWidget);
    // It is counted for today.
    expect(find.byKey(const Key('fiveCountAgain')), findsNothing);
    expect(find.byKey(const Key('fivePutRight')), findsNothing);
  });

  testWidgets('changing one’s mind changes no stock', (tester) async {
    final server = FiveServer(isStarted: true, mayLookBack: true, mayPutRight: true);
    server
      ..count(server['socket'], 16)
      ..count(server['socket'], 16);
    await _open(tester, await phoneOf(server, permissions: answersFor), const FiveItemsScreen());
    await tester.tap(find.text('Socket'));
    await settle(tester);
    await _tap(tester, const Key('fivePutRight'));
    await tester.tap(find.widgetWithText(OutlinedButton, 'Back'));
    await settle(tester);
    expect(server.asked('POST', '/items/socket/put-right'), isFalse);
  });

  testWidgets('it fits since the app said the number, and the owner sees that',
      (tester) async {
    final server = FiveServer(isStarted: true, mayLookBack: true);
    server
      ..count(server['socket'], 16)
      ..count(server['socket'], 16)
      ..count(server['socket'], 18);
    await _open(tester, await phoneOf(server, permissions: answersFor), const FiveItemsScreen());
    await tester.tap(find.text('Socket'));
    await settle(tester);

    expect(find.text('At first it was 16.'), findsOneWidget);
    expect(find.textContaining('It fits only since the app said'), findsOneWidget);
  });

  testWidgets('somebody else counted it a moment ago: it shows what is so now',
      (tester) async {
    final server = FiveServer(isStarted: true);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    server.count(server['socket'], 18);

    await _type(tester, '17');

    expect(find.textContaining('Somebody else has just counted this'), findsOneWidget);
    expect(_in('socket', find.byIcon(Icons.check_circle)), findsOneWidget);
  });

  testWidgets('without a connection the number stays where it was typed', (tester) async {
    final server = FiveServer(isStarted: true);
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    server.routes.remove('PUT /stock/spot-check/items/socket');

    await _type(tester, '18');

    expect(find.text('No connection. Your number is still here.'), findsOneWidget);
    final box = tester.widget<TextField>(find.byKey(const Key('fiveLoose')));
    expect(box.controller!.text, '18');
    expect(tester.widget<FilledButton>(find.byKey(const Key('fiveSave'))).onPressed, isNotNull);
  });

  testWidgets('it cannot begin without a connection, and there is no number yet',
      (tester) async {
    final server = FiveServer();
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    server.routes.remove('POST /stock/spot-check');

    await _tap(tester, const Key('fiveBegin-b1'));

    expect(find.text('No connection. Try again when you are online.'), findsOneWidget);
    expect(find.textContaining('Your number'), findsNothing);
    expect(find.byKey(const Key('fiveBegin-b1')), findsOneWidget);
  });

  testWidgets('opened without a connection it can be tried again', (tester) async {
    final server = FiveServer();
    final answer = server.routes.remove('GET /stock/spot-check')!;
    await _open(tester, await phoneOf(server), const FiveItemsScreen());
    expect(find.text('This needs a connection'), findsOneWidget);
    server.routes['GET /stock/spot-check'] = answer;
    await tester.tap(find.byKey(const Key('tryAgain')));
    await settle(tester);
    expect(find.byKey(const Key('fiveBegin-b1')), findsOneWidget);
  });

  testWidgets('a shop with no stock written down is told what to do first', (tester) async {
    final server = FiveServer()
      ..refuses = 'No stock is written down here yet. Count your stock first.';
    await _open(tester, await phoneOf(server, permissions: answersFor), const FiveItemsScreen());

    await _tap(tester, const Key('fiveBegin-b1'));

    expect(find.byKey(const Key('fiveRefused')), findsOneWidget);
    expect(find.widgetWithText(TextButton, 'Count stock'), findsOneWidget);
    // Said by the page, and not in passing.
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('sales that wait on this phone go first', (tester) async {
    final server = FiveServer(isStarted: true);
    final state = await phoneOf(server);
    await state.outbox.add(
      path: '/sales',
      body: {'lines': <Object>[]},
      summary: 'Sale · 360.00',
      maker: const OutboxMaker(
        userId: 'u1',
        name: 'Tigist Bekele',
        tenantId: 't1',
        tenantName: 'Merkato Wholesale',
      ),
    );
    await state.sync.refreshCounts();
    await _open(tester, state, const FiveItemsScreen());
    // They cannot go yet: whoever counts knows what may seem to be missing.
    expect(find.byKey(const Key('fiveUnsent')), findsOneWidget);

    server.routes['POST /sales'] = (_) => json({'id': 's1', 'reference': 'S-1'}, 201);
    await _type(tester, '18');

    final asked = [for (final request in server.sent) '${request.method} ${request.url.path}'];
    expect(asked.indexWhere((one) => one.endsWith('/sales')), greaterThan(-1));
    expect(
      asked.lastIndexWhere((one) => one.endsWith('/sales')),
      lessThan(asked.indexWhere((one) => one.startsWith('PUT'))),
    );
  });

  group('several branches', () {
    const two = [
      Branch(id: 'b1', name: 'Merkato Main', isDefault: true),
      Branch(id: 'b2', name: 'Bole'),
    ];

    testWidgets('it opens at the branch this phone sells from', (tester) async {
      final server = FiveServer(others: [branchCount('b2', 'Bole')]);
      final state = await phoneOf(server, branches: two);
      await state.chooseTillBranch(two.last);
      await _open(tester, state, const FiveItemsScreen());

      expect(server.last('GET', '/stock/spot-check').url.queryParameters, {'branch_id': 'b2'});
      expect(find.byKey(const Key('fiveBegin-b2')), findsOneWidget);
      expect(find.byKey(const Key('fiveBegin-b1')), findsNothing);
      expect(find.byKey(const Key('fiveBranch')), findsOneWidget);
    });

    testWidgets('the evening’s answer opens that day, at every branch', (tester) async {
      final done = fiveGoods('bole-');
      final server = FiveServer(
        isStarted: true,
        mayLookBack: true,
        others: [branchCount('b2', 'Bole', goods: done, isBlind: false)],
        more: {
          'GET /evening-message': (_) => eveningState(),
          'GET /evening-message/day': (_) => dayAnswer(lines: [
                ('answer', 'Look at 1 thing.', null),
                ('look', 'Bole · Socket: 2 missing, worth 360 birr.', 'shelf'),
              ]),
        },
      );
      for (final good in server.goods) {
        server.count(good, good.inBooks);
      }
      server
        ..count(done.first, 16)
        ..count(done.first, 16);
      server.others.first
        ..clear()
        ..addAll(branchCount('b2', 'Bole', goods: done, isBlind: false));
      final state = await phoneOf(server, permissions: answersFor, branches: two);
      await _open(tester, state, const EveningMessageScreen());

      await tester.tap(find.byKey(const Key('lookInto-shelf')));
      await settle(tester);

      expect(server.last('GET', '/stock/spot-check').url.queryParameters, {'day': '2026-12-29'});
      expect(find.text('Bole'), findsWidgets);
      expect(find.text('All 5 are right'), findsOneWidget);
      expect(_shows(tester, '2 missing'), isTrue);
    });
  });

  testWidgets('a day gone by is only read', (tester) async {
    final server = FiveServer(isStarted: true, mayLookBack: true, mayPutRight: true);
    server
      ..count(server['socket'], 16)
      ..count(server['socket'], 16);
    await _open(
      tester,
      await phoneOf(server, permissions: answersFor),
      FiveItemsScreen(day: DateTime(2026, 12, 20)),
    );

    expect(server.last('GET', '/stock/spot-check').url.queryParameters['day'], '2026-12-20');
    await tester.tap(find.text('Socket'));
    await settle(tester);
    expect(find.text('Counted 16 against 18.'), findsOneWidget);
    expect(find.byKey(const Key('fiveCountAgain')), findsNothing);
    expect(find.byKey(const Key('fiveWhy')), findsNothing);
    // The books can still be put right.
    expect(find.byKey(const Key('fivePutRight')), findsOneWidget);
    // What was left out cannot be counted any more.
    await tester.tap(find.text('Cable'));
    await settle(tester);
    expect(find.byKey(const Key('fiveSave')), findsNothing);
  });

  testWidgets('a day on which nobody counted says so', (tester) async {
    final server = FiveServer(mayLookBack: true);
    await _open(tester, await phoneOf(server, permissions: answersFor),
        FiveItemsScreen(day: DateTime(2026, 12, 20)));
    expect(find.text('Nobody counted on this day'), findsOneWidget);
    expect(find.byKey(const Key('fiveBegin-b1')), findsNothing);
  });

  group('where it is reached from', () {
    test('whoever sells or counts, while the shop can write', () async {
      SharedPreferences.setMockInitialValues({});
      Future<bool> may(List<String> permissions, {bool isReadOnly = false}) async =>
          mayCountFive((await phoneOf(FakeServer({}),
                  permissions: permissions, isReadOnly: isReadOnly))
              .session);
      expect(await may(sells), isTrue);
      expect(await may(const ['stock:view', 'stock:count']), isTrue);
      expect(await may(const ['stock:view', 'report:sales']), isFalse);
      expect(await may(const ['sale:create']), isFalse, reason: 'they see no stock');
      expect(await may(sells, isReadOnly: true), isFalse);
    });

    testWidgets('More, for whoever serves', (tester) async {
      await _open(tester, await phoneOf(FiveServer()), const Material(child: MoreScreen()));
      await _tap(tester, const Key('moreFiveItems'));
      expect(find.byKey(const Key('fiveBegin-b1')), findsOneWidget);
    });

    testWidgets('not More, for whoever sees no stock', (tester) async {
      await _open(tester, await phoneOf(FiveServer(), permissions: const ['sale:create']),
          const Material(child: MoreScreen()));
      expect(find.byKey(const Key('moreFiveItems')), findsNothing);
    });

    Map<String, Object?> cashDay(http.Request request) => {
          'day': request.url.queryParameters['day'],
          'today': '2026-12-29',
          'currency': 'ETB',
          'branch_id': 'b1',
          'branch_name': 'Merkato Main',
          'methods': <Object>[],
          'cash_in': '0.00',
          'cash_out': '0.00',
          'usual_float': '0.00',
          'count': null,
        };

    testWidgets('the end of the day says how they stand', (tester) async {
      phone(tester, height: 2000);
      final server = FiveServer(
        day: DateTime.now().toIso8601String().substring(0, 10),
        mayLookBack: true,
        countsThemself: true,
        more: {'GET /reports/cash-day': (request) => cashDay(request as http.Request)},
      );
      await _open(tester, await phoneOf(server, permissions: answersFor), const EndOfDayScreen());
      final card = find.byKey(const Key('cashFiveItems'));
      expect(find.descendant(of: card, matching: find.textContaining('Two minutes a day')),
          findsOneWidget);

      await tester.tap(card);
      await settle(tester);
      await _tap(tester, const Key('fiveBegin-b1'));
      await _type(tester, '16');
      await _type(tester, '16');
      await tester.pageBack();
      await settle(tester);

      // What was done there shows, and the page was not asked for again.
      expect(find.descendant(of: card, matching: find.textContaining('One item does not fit')),
          findsOneWidget);
      expect(find.descendant(of: card, matching: find.textContaining('4 items left to count')),
          findsOneWidget);
      expect(
        server.sent.where((request) => request.url.path.endsWith('/reports/cash-day')),
        hasLength(1),
      );
    });

    testWidgets('a day gone by without any is not mentioned there', (tester) async {
      final server = FiveServer(
        mayLookBack: true,
        more: {'GET /reports/cash-day': (request) => cashDay(request as http.Request)},
      );
      await _open(tester, await phoneOf(server, permissions: answersFor),
          EndOfDayScreen(day: DateTime(2026, 12, 20)));
      expect(find.byKey(const Key('cashFiveItems')), findsNothing);
    });

    for (final (what, row, isThere) in [
      (
        'begun and not finished: at any hour',
        {'branch_id': 'b1', 'branch_name': 'Merkato Main', 'is_started': true, 'left': 3},
        true,
      ),
      ('nothing to count', null, false),
    ]) {
      testWidgets('the first page: $what', (tester) async {
        final server = FiveServer(more: {
          'GET /dashboard': (_) => {
                'to_count': [if (row != null) row],
              },
        });
        await _open(tester, await phoneOf(server), const Material(child: HomeScreen()));
        expect(find.byKey(const Key('homeFiveItems')), isThere ? findsOneWidget : findsNothing);
        if (isThere) expect(find.text('3 items left to count'), findsOneWidget);
      });
    }

    testWidgets('the first page: another branch’s are not this phone’s', (tester) async {
      final server = FiveServer(more: {
        'GET /dashboard': (_) => {
              'to_count': [
                {'branch_id': 'b2', 'branch_name': 'Bole', 'is_started': true, 'left': 3},
              ],
            },
      });
      final state = await phoneOf(server, branches: const [
        Branch(id: 'b1', name: 'Merkato Main', isDefault: true),
        Branch(id: 'b2', name: 'Bole'),
      ]);
      await _open(tester, state, const Material(child: HomeScreen()));
      expect(find.byKey(const Key('homeFiveItems')), findsNothing);
    });
  });

  test('what stands on the shelf in cartons is said so', () {
    const soap = CountedItem(
        id: 'a', productId: 'p', name: 'Soap', unit: 'bar', pack: (name: 'Carton', units: 24));
    expect(soap.inPacks(-51), '2 Carton + 3 bar');
    expect(soap.inPacks(48), '2 Carton');
    expect(soap.inPacks(-2), isNull);
    expect(const CountedItem(id: 'a', productId: 'p', name: 'Plug').inPacks(100), isNull);
  });

  test('the Amharic app calls goods by their Amharic name', () {
    Map<String, dynamic> socket() => {
          ...Good('socket', 'Socket', 18, localName: 'ሶኬት')
              .says(isBlind: true, mayPutRight: false),
        };
    expect(CountedItem.fromJson(socket()).name, 'Socket');
    currentLanguage = AppLanguage.am;
    expect(CountedItem.fromJson(socket()).name, 'ሶኬት');
    expect(CountedItem.fromJson(socket()..['variant_name'] = '16 A').name, 'ሶኬት — 16 A');
  });
}
