import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/money.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/prices.dart';
import 'package:estock_mobile/models/product.dart';
import 'package:estock_mobile/screens/evening_message_screen.dart';
import 'package:estock_mobile/screens/home_screen.dart';
import 'package:estock_mobile/screens/more_screen.dart';
import 'package:estock_mobile/screens/prices_screen.dart';
import 'package:estock_mobile/screens/purchases_screen.dart';
import 'package:estock_mobile/screens/stock_receive_screen.dart';
import 'package:estock_mobile/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show phone, settle;
import 'support/evening.dart';
import 'support/fake_server.dart';
import 'support/payment_check.dart' show shopPhone;
import 'support/prices.dart';

Future<void> _open(WidgetTester tester, AppState state, Widget screen) async {
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      home: screen,
      routes: {'/prices': (_) => const PricesScreen()},
    ),
  ));
  await settle(tester);
}

/// The list as Home and More open it, on a phone tall enough to show it all.
Future<AppState> _list(WidgetTester tester, PriceServer server) async {
  phone(tester, height: 2400);
  final state = await pricePhone(server);
  await _open(tester, state, const PricesScreen());
  return state;
}

Finder _in(String price, Finder what) =>
    find.descendant(of: find.byKey(Key('price-$price')), matching: what);

Future<void> _tap(WidgetTester tester, String key) async {
  final button = find.byKey(Key(key));
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await settle(tester);
}

/// A row of facts, as it is read: "2 items · 2 cost you more now".
Finder _facts(String line) => find.byWidgetPredicate((widget) =>
    widget is Facts && widget.parts.where((one) => one.isNotEmpty).join(' · ') == line);

bool _shows(String words) =>
    find.textContaining(words, findRichText: true).evaluate().isNotEmpty;

/// What the phone's own copy sells it for: its own unit, or its pack.
String? _sells(AppState state, String id, {bool byThePack = false}) {
  final variant = state.products.firstWhere((one) => one.id == 'p-$id').defaultVariant!;
  return byThePack ? variant.packs.single.price : variant.sellingPrice;
}

const _cement = 'v-cement';
const _nails = 'v-nails';
const _soap = 'v-soap/pack-soap';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  group('what sells too cheaply', () {
    testWidgets('each says what it sells for, what it cost, and why it is here',
        (tester) async {
      await _list(tester, PriceServer());

      expect(find.text('These prices are too low for what you last paid.'), findsOneWidget);

      // At a loss: it cannot be bought again for what it is sold for.
      expect(_in(_cement, find.text('Cement PPC')), findsOneWidget);
      expect(_in(_cement, find.text('2,150 ETB')), findsOneWidget);
      expect(_in(_cement, find.text('2,180 ETB')), findsOneWidget);
      expect(
        _in(_cement, find.text('When you buy it again, you are 30 ETB short on each quintal.')),
        findsOneWidget,
      );
      // And which purchase says so.
      expect(
        _in(_cement, _facts('29 Dec · PUR-000123 · Derba · with transport')),
        findsOneWidget,
      );
      expect(_in(_cement, find.text('Change to 2,300')), findsOneWidget);

      // It still earns, and much less than it did.
      expect(
        _in(_nails, find.text('You used to make 20 ETB on each kg. Now it is 8 ETB.')),
        findsOneWidget,
      );

      // A carton is one carton, with how many are in it.
      expect(_in(_soap, find.text('Lifebuoy soap · Carton')), findsOneWidget);
      expect(_in(_soap, find.text('24 bar')), findsOneWidget);
      expect(
        _in(_soap, find.text('When you buy it again, you are 480 ETB short on each Carton.')),
        findsOneWidget,
      );
    });

    testWidgets('sold for just what it costs, and sold for a little more', (tester) async {
      await _list(
        tester,
        PriceServer(goods: [
          Ware('tape', 'Tape', price: 50, cost: 50, proposed: 55),
          Ware('wire', 'Wire', unit: 'm', price: 40, cost: 39.5, proposed: 45),
        ]),
      );

      expect(_in('v-tape', find.text('You make nothing on it.')), findsOneWidget);
      expect(
        _in('v-wire', find.text('Now you make only 0.50 ETB on each m.')),
        findsOneWidget,
      );
      expect(_in('v-wire', find.text('39.50 ETB')), findsOneWidget);
    });

    testWidgets('in Amharic, each by the name it has there', (tester) async {
      currentLanguage = AppLanguage.am;
      await _list(tester, PriceServer());

      expect(find.text('ዋጋ ይመልከቱ'), findsOneWidget);
      expect(_in(_cement, find.text('ሲሚንቶ PPC')), findsOneWidget);
      expect(_in(_cement, find.text('መልሰው ሲገዙ በእያንዳንዱ ኩንታል 30 ብር ይጎድልዎታል።')),
          findsOneWidget);
      expect(_in(_cement, find.text('ወደ 2,300 ይቀይሩ')), findsOneWidget);
    });

    testWidgets('the purchase opens, for whoever is asked why the price went up',
        (tester) async {
      await _list(tester, PriceServer());

      await _tap(tester, 'pricePurchase-$_cement');

      expect(find.byType(PurchaseDetailScreen), findsOneWidget);
      expect(find.text('PUR-000123'), findsOneWidget);
    });

    testWidgets('nothing to look at says so, and prices can still be raised', (tester) async {
      await _list(tester, PriceServer(goods: []));

      expect(find.text('Nothing sells too cheaply'), findsOneWidget);
      expect(find.byKey(const Key('pricesAll')), findsNothing);
      expect(find.byKey(const Key('raiseMany')), findsOneWidget);
    });

    testWidgets('who may not change prices has only something to read', (tester) async {
      await _list(tester, PriceServer(mayChange: false));

      expect(_in(_cement, find.text('2,180 ETB')), findsOneWidget);
      for (final key in ['pricesAll', 'raiseMany', 'priceChange-$_cement', 'priceLeave-$_cement']) {
        expect(find.byKey(Key(key)), findsNothing, reason: key);
      }
      expect(find.byKey(const Key('priceCorrect-$_soap')), findsNothing);
    });

    testWidgets('with no connection it says so, and asks again', (tester) async {
      final server = PriceServer();
      final answer = server.routes.remove('GET /prices')!;
      await _open(tester, await pricePhone(server), const PricesScreen());

      expect(find.text('This needs a connection'), findsOneWidget);

      server.routes['GET /prices'] = answer;
      await tester.tap(find.text('Try again'));
      await settle(tester);

      expect(find.byKey(const Key('price-$_cement')), findsOneWidget);
    });
  });

  group('one tap', () {
    testWidgets('changes the price, here and on the phone, and can be put back',
        (tester) async {
      final server = PriceServer();
      final state = await _list(tester, server);

      await _tap(tester, 'priceChange-$_cement');

      final sent = server.bodyOf('POST', '/prices/raise');
      expect(sent['lines'], [
        {'variant_id': 'v-cement', 'price': '2150.00', 'to': '2300.00'},
      ]);
      expect(_in(_cement, find.text('It sells for 2,300 ETB now.')), findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_cement')), findsNothing);
      // The till sells at it at once, and after a restart with no connection.
      expect(_sells(state, 'cement'), '2300.00');
      final kept = await CatalogueCache(preferences: await SharedPreferences.getInstance()).load();
      expect(kept.first.defaultVariant!.sellingPrice, '2300.00');

      await _tap(tester, 'priceUndo-$_cement');

      expect(server.asked('POST', '/prices/raises/r1/put-back'), isTrue);
      expect(find.text('1 price is as it was.'), findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
      expect(_sells(state, 'cement'), '2150.00');
    });

    testWidgets("a pack's own price is its own, not that of its pieces", (tester) async {
      final server = PriceServer();
      final state = await _list(tester, server);

      await _tap(tester, 'priceChange-$_soap');

      expect(server.bodyOf('POST', '/prices/raise')['lines'], [
        {'variant_id': 'v-soap', 'pack_id': 'pack-soap', 'price': '480.00', 'to': '1060.00'},
      ]);
      expect(_sells(state, 'soap', byThePack: true), '1060.00');
      expect(_sells(state, 'soap'), '5.00');
    });

    testWidgets('somebody else was quicker: their price stays, and is said', (tester) async {
      final server = PriceServer();
      final state = await _list(tester, server);
      server['cement'].price = 2250;

      await _tap(tester, 'priceChange-$_cement');

      expect(
        _in(_cement,
            find.text('Somebody else changed this price meanwhile. It is 2,250 ETB now.')),
        findsOneWidget,
      );
      expect(find.byKey(const Key('priceUndo-$_cement')), findsNothing);
      expect(_sells(state, 'cement'), '2250.00');
    });

    testWidgets('goods that were taken out meanwhile are not there to change', (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      server['nails'].isGone = true;

      await _tap(tester, 'priceChange-$_nails');

      expect(_in(_nails, find.text('This is no longer among your goods.')), findsOneWidget);
    });

    testWidgets('sent again after no answer, it is one raise', (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      final raise = server.routes['POST /prices/raise']!;
      // It reached the server, and the answer was lost on the way back.
      server.routes['POST /prices/raise'] = (request) {
        raise(request);
        throw http.ClientException('gone');
      };

      await _tap(tester, 'priceChange-$_cement');
      expect(find.text('No connection. Try again when you are online.'), findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
      final first = server.bodyOf('POST', '/prices/raise')['idempotency_key'];

      server.routes['POST /prices/raise'] = raise;
      await _tap(tester, 'priceChange-$_cement');

      expect(server.bodyOf('POST', '/prices/raise')['idempotency_key'], first);
      expect(server.raises, hasLength(1));
      expect(_in(_cement, find.text('It sells for 2,300 ETB now.')), findsOneWidget);

      // The next one is a wish of its own.
      await _tap(tester, 'priceChange-$_nails');
      expect(server.bodyOf('POST', '/prices/raise')['idempotency_key'], isNot(first));
    });

    testWidgets('a refusal is said in the words of the server', (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      server.routes['POST /prices/raise'] =
          (_) => json({'code': 'permission_denied', 'message': 'You may not do this.'}, 403);

      await _tap(tester, 'priceChange-$_cement');

      expect(find.text('You may not do this.'), findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
    });
  });

  group('another price', () {
    testWidgets('starts from the one proposed, and has to be higher than now', (tester) async {
      final server = PriceServer();
      await _list(tester, server);

      await _tap(tester, 'priceAnother-$_cement');

      final box = find.byKey(const Key('ownPrice'));
      expect(tester.widget<TextField>(box).controller!.text, '2300');
      expect(find.text('You make 120 ETB on each quintal.'), findsOneWidget);
      expect(_shows('was 2,150 ETB'), isTrue);

      bool canSave() =>
          tester.widget<FilledButton>(find.byKey(const Key('ownPriceSave'))).onPressed != null;
      await tester.enterText(box, '2150');
      await tester.pump();
      expect(find.text('Higher than 2,150 ETB'), findsOneWidget);
      expect(canSave(), isFalse);
      // Still less than it costs: their choice, and they are told.
      await tester.enterText(box, '2170');
      await tester.pump();
      expect(
        find.text('That is less than it costs you: you lose 10 ETB on each quintal.'),
        findsOneWidget,
      );
      expect(canSave(), isTrue);
      await tester.enterText(box, '');
      await tester.pump();
      expect(canSave(), isFalse);

      await tester.enterText(box, '2275.50');
      await tester.pump();
      await tester.tap(find.byKey(const Key('ownPriceSave')));
      await settle(tester);

      expect(server.bodyOf('POST', '/prices/raise')['lines'], [
        {'variant_id': 'v-cement', 'price': '2150.00', 'to': '2275.50'},
      ]);
      expect(_in(_cement, find.text('It sells for 2,275.50 ETB now.')), findsOneWidget);
    });

    testWidgets('is the only way where no price could be proposed', (tester) async {
      final server =
          PriceServer(goods: [Ware('tape', 'Tape', price: 50, cost: 60, isTooCheap: true)]);
      await _list(tester, server);

      expect(find.byKey(const Key('priceChange-v-tape')), findsNothing);
      await _tap(tester, 'priceAnother-v-tape');
      expect(
        tester.widget<TextField>(find.byKey(const Key('ownPrice'))).controller!.text,
        isEmpty,
      );
    });
  });

  testWidgets('left as it is, it is not said again, until that is undone', (tester) async {
    final server = PriceServer();
    await _list(tester, server);

    await _tap(tester, 'priceLeave-$_nails');

    expect(server.bodyOf('POST', '/prices/leave'), {'variant_id': 'v-nails', 'cost': '112.00'});
    expect(
      _in(_nails,
          find.text('It stays at 120 ETB. You hear of it again when it costs you more.')),
      findsOneWidget,
    );

    await _tap(tester, 'priceUndo-$_nails');

    // What the server had before, back to it.
    expect(server.bodyOf('POST', '/prices/leave'), {'variant_id': 'v-nails', 'cost': '95.00'});
    expect(find.byKey(const Key('priceChange-$_nails')), findsOneWidget);
  });

  group('a cost that doubled', () {
    testWidgets('is asked about first, and not changed with the others', (tester) async {
      await _list(tester, PriceServer());

      expect(
        _in(_soap, find.text('The cost is at least twice what it was. Is it right?')),
        findsOneWidget,
      );
      expect(
        tester.widget(find.byKey(const Key('priceChange-$_soap'))),
        isA<OutlinedButton>(),
      );
      expect(
        tester.widget(find.byKey(const Key('priceChange-$_cement'))),
        isA<FilledButton>(),
      );

      await _tap(tester, 'pricesAll');
      expect(find.text('Change 2 prices'), findsOneWidget);
      expect(
        find.descendant(of: find.byType(BottomSheet), matching: find.textContaining('soap')),
        findsNothing,
      );
    });

    testWidgets('a slip is typed again as it stands on the card, and the price was fine',
        (tester) async {
      final server = PriceServer(goods: [
        Ware('soap', 'Soap',
            pack: ('Carton', 24), price: 480, cost: 4400, proposed: 4800, isDoubtful: true),
      ]);
      final state = await _list(tester, server);

      await _tap(tester, 'priceCorrect-$_soap');

      // A whole carton's, as on the card: nobody divides it by 24.
      final box = tester.widget<TextField>(find.byKey(const Key('realCost')));
      expect(box.controller!.text, '4400');
      expect(box.decoration!.helperText, 'for one Carton');
      expect(find.text('That is less than it costs you: you lose 3,920 ETB on each Carton.'),
          findsOneWidget);
      expect(find.text('Purchase PUR-000123 itself stays as you wrote it.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('realCost')), '440');
      await tester.pump();
      expect(find.text('You make 40 ETB on each Carton.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('realCostSave')));
      await settle(tester);

      expect(server.bodyOf('POST', '/prices/cost'),
          {'variant_id': 'v-soap', 'pack_id': 'pack-soap', 'cost': '440.00'});
      // Said on its card, which asks for nothing any more.
      expect(_in(_soap, find.text('The cost is 440 ETB now. The price is fine.')),
          findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_soap')), findsNothing);
      expect(find.byKey(const Key('priceUndo-$_soap')), findsNothing);
      // The phone's own copy says what it cost, too.
      String? kept() => state.products.single.defaultVariant!.packs.single.purchasePrice;
      expect(kept(), '440.00');

      // That was wrong as well: once more, from the number it has now.
      await _tap(tester, 'priceCorrect-$_soap');
      expect(
          tester.widget<TextField>(find.byKey(const Key('realCost'))).controller!.text, '440');
      await tester.enterText(find.byKey(const Key('realCost')), '490');
      await tester.pump();
      await tester.tap(find.byKey(const Key('realCostSave')));
      await settle(tester);

      expect(_in(_soap, find.text('490 ETB')), findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_soap')), findsOneWidget);
      expect(find.textContaining('The price is fine.'), findsNothing);
      expect(kept(), '490.00');
      // The answer says it all: nobody asks for the whole list again.
      expect(server.sent.where((one) => one.url.path.endsWith('/prices')), hasLength(1));
    });

    testWidgets('a carton takes its pieces along, and all else stays', (tester) async {
      final server = PriceServer(goods: [
        Ware('cement', 'Cement', price: 2150, cost: 2180, proposed: 2300),
        Ware('nails', 'Nails', price: 120, cost: 125, proposed: 135),
        Ware('soap', 'Soap',
            pack: ('Carton', 24), price: 480, cost: 4800, proposed: 5000, isDoubtful: true),
        Ware('soap', 'Soap', price: 21, cost: 200, proposed: 210, isDoubtful: true),
      ]);
      await _list(tester, server);
      await _tap(tester, 'priceChange-$_cement');

      Future<void> itCost(String key, String cost) async {
        await _tap(tester, 'priceCorrect-$key');
        await tester.enterText(find.byKey(const Key('realCost')), cost);
        await tester.pump();
        await tester.tap(find.byKey(const Key('realCostSave')));
        await settle(tester);
      }

      await itCost(_soap, '456');
      expect(_in(_soap, find.text('The cost is 456 ETB now. The price is fine.')),
          findsOneWidget);
      expect(find.byKey(const Key('price-v-soap')), findsNothing);
      // What was decided before it, and what waits, is still there.
      expect(_in(_cement, find.text('It sells for 2,300 ETB now.')), findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_nails')), findsOneWidget);

      // 21 birr each, after all: neither pays for itself.
      await itCost(_soap, '504');
      expect(_in(_soap, find.text('504 ETB')), findsOneWidget);
      expect(_in('v-soap', find.text('You make nothing on it.')), findsOneWidget);
      expect(_in(_cement, find.text('It sells for 2,300 ETB now.')), findsOneWidget);
    });

    testWidgets('the cost is corrected for goods the phone does not keep', (tester) async {
      final server = PriceServer(goods: [
        Ware('tea', 'Tea',
            price: 100, cost: 800, proposed: 1000, isDoubtful: true, withTransport: true),
      ]);
      final state = await _list(tester, server);
      state.products = const [];

      await _tap(tester, 'priceCorrect-v-tea');
      final box = tester.widget<TextField>(find.byKey(const Key('realCost')));
      expect(box.decoration!.helperText, 'for one piece · with transport');
      // Still too much: it stays on the list, with the new number.
      await tester.enterText(find.byKey(const Key('realCost')), '110');
      await tester.pump();
      await tester.tap(find.byKey(const Key('realCostSave')));
      await settle(tester);

      expect(_in('v-tea', find.text('110 ETB')), findsOneWidget);
      expect(find.byType(AlertDialog), findsNothing);
    });

    testWidgets('a cost that could not be corrected stays, with a word about it', (tester) async {
      final server = PriceServer(goods: [
        Ware('tea', 'Tea', price: 100, cost: 800, proposed: 1000, isDoubtful: true),
      ]);
      final answer = server.routes.remove('POST /prices/cost')!;
      await _list(tester, server);

      await _tap(tester, 'priceCorrect-v-tea');
      // Nothing typed is nothing to save.
      await tester.enterText(find.byKey(const Key('realCost')), '0');
      await tester.pump();
      expect(tester.widget<FilledButton>(find.byKey(const Key('realCostSave'))).onPressed, isNull);
      await tester.enterText(find.byKey(const Key('realCost')), '80');
      await tester.pump();
      await tester.tap(find.byKey(const Key('realCostSave')));
      await settle(tester);

      expect(find.text('No connection. Try again when you are online.'), findsOneWidget);
      expect(_in('v-tea', find.text('800 ETB')), findsOneWidget);
      await tester.pump(const Duration(seconds: 5));
      await settle(tester);

      server.routes['POST /prices/cost'] = answer;
      await _tap(tester, 'priceCorrect-v-tea');
      await tester.enterText(find.byKey(const Key('realCost')), '80');
      await tester.pump();
      // The phone's own copy can wait for the next refresh.
      server.routes.remove('GET /products/p-tea');
      await tester.tap(find.byKey(const Key('realCostSave')));
      await settle(tester);
      expect(find.text('The cost is 80 ETB now. The price is fine.'), findsOneWidget);
      expect(find.byType(SnackBar), findsNothing);
    });
  });

  group('all of them', () {
    testWidgets('are shown once more, change together, and go back together', (tester) async {
      final server = PriceServer();
      final state = await _list(tester, server);

      await _tap(tester, 'pricesAll');

      final sheet = find.byType(BottomSheet);
      Finder inSheet(String words) => find.descendant(
          of: sheet, matching: find.textContaining(words, findRichText: true));
      expect(inSheet('2,150  →  2,300'), findsWidgets);
      expect(inSheet('120  →  135'), findsWidgets);
      expect(server.asked('POST', '/prices/raise'), isFalse);

      await _tap(tester, 'pricesAllYes');

      expect(server.raises, hasLength(1));
      expect(server.raises.single.did, hasLength(2));
      expect(find.text('2 prices changed'), findsOneWidget);
      expect(_in(_cement, find.text('It sells for 2,300 ETB now.')), findsOneWidget);
      // One way back for all of them, not one for each.
      expect(find.byKey(const Key('priceUndo-$_cement')), findsNothing);
      expect(find.byKey(const Key('pricesAll')), findsNothing);
      // The soap alone is still open.
      expect(find.text('This price is too low for what you last paid.'), findsOneWidget);

      // A sale at the new price is not undone by whoever takes the rest back.
      server['nails'].price = 140;
      await _tap(tester, 'pricesTogetherBack');

      expect(find.byKey(const Key('pricesTogether')), findsNothing);
      expect(find.text('1 price is as it was. 1 stayed: changed again since then.'),
          findsOneWidget);
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
      expect(_sells(state, 'cement'), '2150.00');
      expect(_sells(state, 'nails'), '140.00');
    });

    testWidgets('not yet changes nothing', (tester) async {
      final server = PriceServer();
      await _list(tester, server);

      await _tap(tester, 'pricesAll');
      await tester.tap(find.text('Not yet'));
      await settle(tester);

      expect(server.asked('POST', '/prices/raise'), isFalse);
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
    });

    testWidgets('one alone has its own button, and no other', (tester) async {
      await _list(tester, PriceServer(goods: [wares().first]));

      expect(find.text('This price is too low for what you last paid.'), findsOneWidget);
      expect(find.byKey(const Key('pricesAll')), findsNothing);
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
    });
  });

  group('raised lately', () {
    testWidgets('says what was raised, by whom, and puts it back once asked', (tester) async {
      final server = PriceServer();
      final state = await _list(tester, server);
      await _tap(tester, 'priceChange-$_cement');
      // Another day: what was decided is no longer on the page.
      await tester.drag(find.byType(ListView), const Offset(0, 600));
      await settle(tester);
      await settle(tester);

      expect(find.byKey(const Key('price-$_cement')), findsNothing);
      final row = find.byKey(const Key('raise-r1'));
      final when = Money.dateTime(DateTime.parse('2026-12-29T09:30:00Z'));
      expect(find.descendant(of: row, matching: find.text('Cement PPC')), findsOneWidget);
      expect(
        find.descendant(
          of: row,
          matching: _facts('2,150 → 2,300 · Tigist Bekele · $when'),
        ),
        findsOneWidget,
      );

      await _tap(tester, 'raiseBack-r1');
      expect(find.text('Put the old prices back?'), findsOneWidget);
      expect(server.raises, hasLength(1));

      await _tap(tester, 'pricesPutBackYes');

      expect(server.raises, isEmpty);
      expect(row, findsNothing);
      // It sells too cheaply once more.
      expect(find.byKey(const Key('priceChange-$_cement')), findsOneWidget);
      expect(_sells(state, 'cement'), '2150.00');
    });
  });

  group('a whole kind of goods', () {
    testWidgets('of what is on the page is one tap away', (tester) async {
      final server = PriceServer();
      await _list(tester, server);

      await _tap(tester, 'raiseKind-k1');

      expect(find.text('Building'), findsOneWidget);
      final asked = server.last('GET', '/prices/list').url.queryParameters;
      expect(asked, {'scope': 'kind', 'category_id': 'k1'});
      // How much dearer they became is where it starts.
      expect(find.text('2 of 2 cost you more now. Mostly 6.3% more.'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('rate-6'))).selected, isTrue);
      expect(find.text('Leave out goods whose price the government sets.'), findsOneWidget);
      expect(_shows('2,150  →  2,280'), isTrue);
      expect(_shows('120  →  130'), isTrue);
      expect(find.text('2 of 2 chosen'), findsOneWidget);
      expect(find.text('Raise 2 prices'), findsOneWidget);
    });

    testWidgets('one that became dearer is said in one sentence', (tester) async {
      final server = PriceServer();
      server.goods[1] = Ware('nails', 'Nails 8 cm',
          price: 120, cost: 100, isDearer: false, isTooCheap: false, kind: ('k1', 'Building'));
      await _list(tester, server);

      await _tap(tester, 'raiseKind-k1');

      expect(find.text('1 of 2 costs you 6.3% more now.'), findsOneWidget);
    });

    testWidgets('raised from the end of a long page, it is said on top', (tester) async {
      final server = PriceServer(goods: [
        for (var i = 0; i < 30; i++)
          Ware('g$i', 'Goods $i',
              price: 100,
              cost: 110,
              proposed: 120,
              // The others stay, and the page stays as long.
              kind: i < 5 ? ('k1', 'Building') : ('k2', 'Food')),
      ]);
      phone(tester);
      await _open(tester, await pricePhone(server), const PricesScreen());
      final kind = find.byKey(const Key('raiseKind-k1'));
      await tester.scrollUntilVisible(kind, 600, maxScrolls: 100);
      await tester.ensureVisible(kind);
      await tester.pump();
      expect(find.byKey(const Key('pricesAll')), findsNothing, reason: 'the top is far away');

      await tester.tap(kind);
      await settle(tester);
      await _tap(tester, 'raiseGo');

      expect(find.text('5 prices changed').hitTestable(), findsOneWidget);
      expect(find.byKey(const Key('pricesTogetherBack')).hitTestable(), findsOneWidget);
    });

    testWidgets('by another percentage, with one left out and one at its own price',
        (tester) async {
      final server = PriceServer(goods: [
        ...wares(),
        Ware('sand', 'Sand',
            price: 900, cost: 700, isTooCheap: false, isDearer: false, kind: ('k1', 'Building')),
      ]);
      final state = await _list(tester, server);
      await _tap(tester, 'raiseKind-k1');

      await _tap(tester, 'rate-10');
      expect(server.last('GET', '/prices/list').url.queryParameters['rate'], '0.1000');
      expect(_shows('900  →  990'), isTrue);

      await tester.tap(find.byKey(const Key('tick-v-nails')));
      await tester.pump();
      expect(find.text('2 of 3 chosen'), findsOneWidget);

      await _tap(tester, 'own-v-sand');
      await tester.enterText(find.byKey(const Key('ownPrice')), '1000');
      await tester.pump();
      await tester.tap(find.byKey(const Key('ownPriceSave')));
      await settle(tester);
      expect(_shows('900  →  1,000'), isTrue);

      // What was chosen by hand stays when the percentage changes.
      await _tap(tester, 'rate-3');
      expect(_shows('2,150  →  2,215'), isTrue);
      expect(_shows('900  →  1,000'), isTrue);
      expect(find.text('2 of 3 chosen'), findsOneWidget);

      await _tap(tester, 'raiseGo');

      final sent = server.bodyOf('POST', '/prices/raise');
      expect(sent['lines'], [
        {'variant_id': 'v-cement', 'price': '2150.00', 'to': '2215.00'},
        {'variant_id': 'v-sand', 'price': '900.00', 'to': '1000.00'},
      ]);
      expect((sent['scope'], sent['category_id'], sent['rate']), ('kind', 'k1', '0.0300'));

      // Back on the list: the cement is off it, and all can be put back.
      expect(find.text('2 prices changed'), findsOneWidget);
      expect(find.byKey(const Key('price-$_cement')), findsNothing);
      expect(find.byKey(const Key('price-$_nails')), findsOneWidget);
      expect(_sells(state, 'sand'), '1000.00');

      await _tap(tester, 'pricesTogetherBack');
      expect(_sells(state, 'sand'), '900.00');
      expect(find.byKey(const Key('price-$_cement')), findsOneWidget);
    });

    testWidgets('is chosen from all kinds, those that became dearer first', (tester) async {
      final server = PriceServer();
      await _list(tester, server);

      await _tap(tester, 'raiseMany');

      expect(find.text('Raise prices'), findsOneWidget);
      expect(_facts('2 items · 2 cost you more now'), findsOneWidget);
      expect(find.text('Not grouped'), findsOneWidget);
      expect(find.text('All goods'), findsOneWidget);

      await _tap(tester, 'kind-no_kind');
      expect(server.last('GET', '/prices/list').url.queryParameters, {'scope': 'no_kind'});
      await tester.pageBack();
      await settle(tester);

      await _tap(tester, 'kind-all');
      expect(server.last('GET', '/prices/list').url.queryParameters, {'scope': 'all'});
      await _tap(tester, 'raiseGo');

      // All the way back to the list.
      expect(find.text('Prices to look at'), findsOneWidget);
      expect(find.text('3 prices changed'), findsOneWidget);
    });

    testWidgets('a shop without kinds of goods goes straight to all of them', (tester) async {
      final server = PriceServer(kinds: const [
        {'scope': 'all', 'category_id': null, 'name': null, 'goods': 3, 'dearer': 0},
      ]);
      await _list(tester, server);

      await _tap(tester, 'raiseMany');

      expect(find.text('All goods'), findsOneWidget);
      expect(find.byKey(const Key('raiseGo')), findsOneWidget);
      await _tap(tester, 'raiseGo');
      expect(find.text('3 prices changed'), findsOneWidget);
    });

    testWidgets('one changed today, and one too cheap to raise, are left alone',
        (tester) async {
      final server = PriceServer(rise: null, goods: [
        Ware('cement', 'Cement',
            price: 2300, cost: 2180, isTooCheap: false, isDearer: false, justChanged: true),
        Ware('sweet', 'Sweet', price: 2, cost: 1, isTooCheap: false, isDearer: false),
        Ware('sand', 'Sand', price: 900, cost: 990, isTooCheap: false, isDearer: false),
        Ware('nails', 'Nails', price: 120, cost: 95, isTooCheap: false, isDearer: false),
      ]);
      await _list(tester, server);
      await _tap(tester, 'raiseMany');
      await _tap(tester, 'kind-all');

      bool? ticked(String id) =>
          tester.widget<Checkbox>(find.byKey(Key('tick-v-$id'))).value;
      expect(find.text('None of these costs you more now.'), findsOneWidget);
      expect([for (final id in ['cement', 'sweet', 'sand', 'nails']) ticked(id)],
          [false, false, true, true]);
      expect(find.text('Its price was just changed'), findsOneWidget);
      expect(find.text('Stays at 2: too little to change it.'), findsOneWidget);
      // Even so much higher it is still sold at a loss.
      expect(find.text('It costs you 990'), findsOneWidget);
      expect(find.text('Raise 2 prices'), findsOneWidget);

      // All that can be raised, then none.
      await _tap(tester, 'raiseTickAll');
      expect(find.text('Raise 3 prices'), findsOneWidget);
      await _tap(tester, 'raiseTickAll');
      expect(find.text('Choose at least one'), findsOneWidget);
      expect(tester.widget<FilledButton>(find.byKey(const Key('raiseGo'))).onPressed, isNull);

      // The sweet can still be given a price by hand.
      await _tap(tester, 'line-v-sweet');
      await tester.enterText(find.byKey(const Key('ownPrice')), '3');
      await tester.pump();
      await tester.tap(find.byKey(const Key('ownPriceSave')));
      await settle(tester);
      expect(find.text('Raise 1 price'), findsOneWidget);
    });

    testWidgets('by a percentage of their own', (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      await _tap(tester, 'raiseKind-k1');

      await _tap(tester, 'rateOther');
      final show = find.byKey(const Key('ratePercentShow'));
      bool canShow() => tester.widget<FilledButton>(show).onPressed != null;
      expect(canShow(), isFalse);
      await tester.enterText(find.byKey(const Key('ratePercent')), '500');
      await tester.pump();
      expect(find.text('At most 400%'), findsOneWidget);
      expect(canShow(), isFalse);
      await tester.enterText(find.byKey(const Key('ratePercent')), '12.5');
      await tester.pump();
      await tester.tap(show);
      await settle(tester);

      expect(server.last('GET', '/prices/list').url.queryParameters['rate'], '0.1250');
      expect(find.text('+12.5%'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('rate-12.5'))).selected, isTrue);
    });

    testWidgets('a long list has a search, and what it hides stays chosen', (tester) async {
      final server = PriceServer(goods: [
        for (var i = 1; i <= 16; i++)
          Ware('g$i', i == 7 ? 'Sugar' : 'Item $i', price: 100, cost: 90, isTooCheap: false),
      ]);
      await _list(tester, server);
      await _tap(tester, 'raiseMany');
      await _tap(tester, 'kind-all');

      expect(find.text('16 of 16 chosen'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('raiseSearch')), 'sug');
      await tester.pump();
      expect(find.byKey(const Key('line-v-g7')), findsOneWidget);
      expect(find.byKey(const Key('line-v-g1')), findsNothing);
      // What is found is all there is to see.
      expect(find.byKey(const Key('raiseWhy')), findsNothing);
      await tester.tap(find.byKey(const Key('tick-v-g7')));
      await tester.pump();

      expect(find.text('Raise 15 prices'), findsOneWidget);

      await tester.tap(find.byTooltip('Show all goods again'));
      await settle(tester);
      expect(find.byKey(const Key('raiseWhy')), findsOneWidget);
      expect(find.text('15 of 16 chosen'), findsOneWidget);
    });

    testWidgets('prices somebody else changed meanwhile are left alone, and counted',
        (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      await _tap(tester, 'raiseKind-k1');
      server['nails'].price = 150;

      await _tap(tester, 'raiseGo');

      expect(find.text('1 price changed'), findsOneWidget);
      expect(
        find.text('1 left alone: somebody else changed the price meanwhile.'),
        findsOneWidget,
      );
    });

    testWidgets('sent again after no answer, it is one raise', (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      await _tap(tester, 'raiseKind-k1');
      final raise = server.routes['POST /prices/raise']!;
      server.routes['POST /prices/raise'] = (request) {
        raise(request);
        throw http.ClientException('gone');
      };
      await _tap(tester, 'raiseGo');
      expect(find.text('No connection. Try again when you are online.'), findsOneWidget);

      server.routes['POST /prices/raise'] = raise;
      await _tap(tester, 'raiseGo');

      expect(server.raises, hasLength(1));
      expect(find.text('2 prices changed'), findsOneWidget);
    });

    testWidgets('no answer for another percentage keeps the list it has', (tester) async {
      final server = PriceServer();
      await _list(tester, server);
      await _tap(tester, 'raiseKind-k1');
      server.routes.remove('GET /prices/list');

      await _tap(tester, 'rate-10');

      expect(find.text('No connection. Try again when you are online.'), findsOneWidget);
      expect(tester.widget<ChoiceChip>(find.byKey(const Key('rate-6'))).selected, isTrue);
      expect(_shows('2,150  →  2,280'), isTrue);
    });
  });

  group('buying', () {
    /// A shop that buys cement, and what the server says of its price then.
    Future<(AppState, PriceServer)> buying(WidgetTester tester, {bool isTooLow = true}) async {
      phone(tester, height: 1400);
      final server = PriceServer(more: {
        'GET /stock/branches': (_) => [
              {
                'branch_id': 'b1',
                'branch_name': 'Merkato Main',
                'location_id': 'l1',
                'is_mine': true,
              },
            ],
        'GET /suppliers': (_) => {'items': [], 'total': 0},
      });
      server.routes['POST /purchases'] = (_) => json({
            'purchase': {'id': 'pur-cement', 'number': 'PUR-000124'},
            'too_low': [if (isTooLow) server['cement'].toLookAt],
          }, 201);
      final state = await pricePhone(server);
      return (state, server);
    }

    Future<void> buy(WidgetTester tester, String cost) async {
      await tester.enterText(find.widgetWithText(TextField, 'How many'), '10');
      await tester.enterText(find.widgetWithText(TextField, 'Cost each'), cost);
      await tester.pump();
    }

    Future<void> save(WidgetTester tester) async {
      await _tap(tester, 'receiveSave');
      await tester.tap(find.byKey(const Key('receiveConfirm')));
      await settle(tester);
      await settle(tester);
    }

    testWidgets('says while the cost is typed that nothing is earned at it', (tester) async {
      final (state, _) = await buying(tester);
      await _open(tester, state, const StockReceiveScreen(productId: 'p-cement'));

      await buy(tester, '2100');
      expect(find.byKey(const Key('receiveNoGain-p-cement')), findsNothing);
      await buy(tester, '2150');
      expect(find.text('You sell it for 2,150 ETB, so you make nothing on it.'),
          findsOneWidget);
      await buy(tester, '2180');
      expect(find.text('You sell it for 2,150 ETB. That is less than this cost.'),
          findsOneWidget);
    });

    testWidgets('at a new cost opens the prices that no longer fit it', (tester) async {
      final (state, server) = await buying(tester);
      Object? back;
      await _open(
        tester,
        state,
        Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              back = await Navigator.of(context).push<bool>(MaterialPageRoute(
                  builder: (_) => const StockReceiveScreen(productId: 'p-cement')));
            },
            child: const Text('buy'),
          ),
        ),
      );
      await tester.tap(find.text('buy'));
      await settle(tester);
      await buy(tester, '2180');
      await save(tester);

      expect(find.byType(PricesScreen), findsOneWidget);
      expect(find.byType(StockReceiveScreen), findsNothing);
      // Whoever opened the purchase already knows that it was saved.
      expect(back, isTrue);
      expect(find.text('This price is too low for what you just paid.'), findsOneWidget);
      expect(find.byKey(const Key('price-$_cement')), findsOneWidget);
      // Only what was bought: the rest waits on Home.
      expect(find.byKey(const Key('price-$_nails')), findsNothing);
      expect(server.asked('GET', '/prices'), isFalse);
      expect(find.text('Later'), findsOneWidget);

      await _tap(tester, 'priceChange-$_cement');
      expect(find.text('This price is too low for what you just paid.'), findsNothing);
      expect(find.text('Done'), findsOneWidget);
      await _tap(tester, 'pricesDone');

      expect(find.text('buy'), findsOneWidget);
      expect(find.byType(PricesScreen), findsNothing);
    });

    testWidgets('at a cost the price still fits goes back as before', (tester) async {
      final (state, _) = await buying(tester, isTooLow: false);
      await _open(
        tester,
        state,
        Builder(
          builder: (context) => TextButton(
            onPressed: () => Navigator.of(context).push<bool>(MaterialPageRoute(
                builder: (_) => const StockReceiveScreen(productId: 'p-cement'))),
            child: const Text('buy'),
          ),
        ),
      );
      await tester.tap(find.text('buy'));
      await settle(tester);
      await buy(tester, '2000');
      await save(tester);

      expect(find.byType(PricesScreen), findsNothing);
      expect(find.byType(StockReceiveScreen), findsNothing);
      expect(find.text('buy'), findsOneWidget);
    });

    testWidgets('and then a whole kind, without leaving the page', (tester) async {
      final server = PriceServer();
      phone(tester, height: 2400);
      await _open(
        tester,
        await pricePhone(server),
        PricesScreen(bought: TooCheap.listFrom([server['cement'].toLookAt])),
      );

      await _tap(tester, 'raiseKind-k1');
      await _tap(tester, 'raiseGo');

      expect(find.text('2 prices changed'), findsOneWidget);
      expect(find.byKey(const Key('price-$_cement')), findsNothing);
      // The nails were not bought just now, and are not brought in here.
      expect(find.byKey(const Key('price-$_nails')), findsNothing);
      expect(find.text('Done'), findsOneWidget);
    });
  });

  group('elsewhere in the app', () {
    Future<void> home(WidgetTester tester, Map<String, int>? prices) async {
      final server = PriceServer(more: {
        'GET /dashboard': (_) => {
              'today': {'sales_count': 0, 'net_sales': '0.00'},
              if (prices != null) 'prices': prices,
            },
      });
      await _open(tester, await pricePhone(server), const Scaffold(body: HomeScreen()));
    }

    for (final (loss, less, title, words) in [
      (1, 0, '1 price to look at', 'It earns you nothing.'),
      (0, 1, '1 price to look at', 'You earn much less than before.'),
      (1, 2, '3 prices to look at', '1 of them earns you nothing.'),
      (4, 1, '5 prices to look at', '4 of them earn you nothing.'),
    ]) {
      testWidgets('Home says $title: $words', (tester) async {
        await home(tester, {'loss': loss, 'less': less});

        expect(find.text(title), findsOneWidget);
        expect(find.text(words), findsOneWidget);
        await _tap(tester, 'homePrices');
        expect(find.byType(PricesScreen), findsOneWidget);
      });
    }

    testWidgets('Home says nothing where there is nothing, or it is not theirs',
        (tester) async {
      await home(tester, {'loss': 0, 'less': 0});
      expect(find.byKey(const Key('homePrices')), findsNothing);
      await home(tester, null);
      expect(find.byKey(const Key('homePrices')), findsNothing);
    });

    testWidgets('More has it for whoever sees what goods cost', (tester) async {
      phone(tester, height: 3000);
      for (final (permissions, isThere) in [
        (setsPrices, true),
        (['product:view', 'sale:create'], false),
      ]) {
        final state = await pricePhone(PriceServer(), permissions: permissions);
        await _open(tester, state, const Scaffold(body: MoreScreen()));
        expect(find.byKey(const Key('morePrices')), isThere ? findsOneWidget : findsNothing);
        await tester.pumpWidget(const SizedBox());
      }
    });

    testWidgets('a line of the evening leads to it', (tester) async {
      phone(tester, height: 1600);
      final server = PriceServer(more: {
        'GET /evening-message': (_) => eveningState(),
        'GET /evening-message/day': (_) => dayAnswer(lines: const [
              ('answer', 'Look at one thing.', null),
              ('look', 'Cement PPC sells for less than you now pay for it.', 'prices'),
            ]),
      });
      await _open(tester, await shopPhone(server, permissions: setsPrices),
          const EveningMessageScreen());

      await tester.tap(find.textContaining('Cement PPC sells for less'));
      await settle(tester);

      expect(find.byType(PricesScreen), findsOneWidget);
    });
  });

  group("the phone's own prices", () {
    final soap = Product.fromJson({
      'id': 'p1',
      'name': 'Soap',
      'related_ids': ['p9'],
      'variants': [
        {
          'id': 'v1',
          'selling_price': '45.00',
          'packs': [
            {'id': 'c', 'name': 'Carton', 'units': '24', 'price': '1080.00'},
            {
              'id': 'h',
              'name': 'Half',
              'units': '12',
              'selling_price': '520.00',
              'price': '520.00',
            },
          ],
        },
        {'id': 'v2', 'selling_price': '60.00'},
      ],
    });

    test('a pack without a price of its own follows its pieces', () {
      final now = soap.priced({('v1', null): '50.00'});

      final [carton, half] = now.variants.first.packs;
      expect(now.variants.first.sellingPrice, '50.00');
      expect((carton.sellingPrice, carton.price), (null, '1200.00'));
      expect((half.sellingPrice, half.price), ('520.00', '520.00'));
      expect(now.variants.last.sellingPrice, '60.00');
      expect(now.relatedIds, ['p9']);
    });

    test('a pack takes a price of its own, and the pieces keep theirs', () {
      final now = soap.priced({('v1', 'h'): '560.00'});

      final [carton, half] = now.variants.first.packs;
      expect(now.variants.first.sellingPrice, '45.00');
      expect((half.sellingPrice, half.price), ('560.00', '560.00'));
      expect(carton.price, '1080.00');
    });

    test('goods without news are the same as before', () {
      expect(identical(soap.priced({('other', null): '1.00'}), soap), isTrue);
    });
  });

  test('a price is written as on a tag', () {
    expect(Money.price(2300), '2,300');
    expect(Money.price('14.50', currency: 'ETB'), '14.50 ETB');
    expect(Money.price(null), '—');
    currentLanguage = AppLanguage.am;
    expect(Money.price('2300.00', currency: 'ETB'), '2,300 ብር');
  });
}
