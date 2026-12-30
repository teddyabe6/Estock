import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/prices.dart';
import 'package:estock_mobile/screens/prices_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'keyboard_layout_test.dart' show drawingError, phone, settle;
import 'support/prices.dart';
import 'support/real_fonts.dart';

const _long = 'ኒቪያ የሰውነት ቅባት ለደረቅ ቆዳ 400 ሚሊ ሊትር ትልቁ';
const _building = ('k1', 'የግንባታ ዕቃና የኤሌክትሪክ መስመር');

List<Ware> _wares() => [
      Ware('cement', _long,
          localName: _long,
          variantName: 'ነጭ ትልቁ',
          unit: 'quintal',
          price: 1212150,
          cost: 1212180.5,
          proposed: 1312300,
          earned: 100000,
          supplier: 'ደርባ ሲሚንቶ ኃላፊነቱ የተወሰነ የግል ማህበር',
          withTransport: true,
          kind: _building),
      Ware('nails', 'Nails 8 cm',
          localName: 'ምስማር 8 ሳ.ሜ', unit: 'kg', price: 120, cost: 112, proposed: 135, earned: 20),
      Ware('soap', 'Lifebuoy soap',
          localName: 'ላይፍቦይ ሳሙና',
          unit: 'bar',
          pack: ('ትልቅ ካርቶን', 24),
          price: 480,
          cost: 960,
          proposed: 1060,
          isDoubtful: true),
      Ware('tape', 'Tape', price: 50, cost: 50),
    ];

/// The states a shop can meet, each with what is typed into, if anything,
/// and what has to show below it: a button, or what was searched for.
typedef Look = ({
  String name,
  PriceServer Function() server,
  bool isPurchase,
  Future<void> Function(WidgetTester tester, PriceServer server)? then,
  (String box, String below)? typesInto,
});

Future<void> _tap(WidgetTester tester, String key) async {
  final button = find.byKey(Key(key));
  await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).first);
  await tester.pump();
  await tester.ensureVisible(button);
  await tester.pump();
  await tester.tap(button);
  await settle(tester);
}

const _cement = 'v-cement';

final looks = <Look>[
  (
    name: 'the list',
    server: () => PriceServer(goods: _wares()),
    isPurchase: false,
    then: null,
    typesInto: null,
  ),
  (
    name: 'what was just bought, decided one by one',
    server: () => PriceServer(goods: _wares()),
    isPurchase: true,
    then: (tester, server) async {
      server['nails'].price = 121;
      await _tap(tester, 'priceChange-$_cement');
      await _tap(tester, 'priceChange-v-nails');
      await _tap(tester, 'priceLeave-v-soap/pack-soap');
    },
    typesInto: null,
  ),
  (
    name: 'a price of their own',
    server: () => PriceServer(goods: _wares()),
    isPurchase: false,
    then: (tester, _) => _tap(tester, 'priceAnother-$_cement'),
    typesInto: ('ownPrice', 'ownPriceSave'),
  ),
  (
    name: 'a cost that was a slip',
    server: () => PriceServer(goods: _wares()),
    isPurchase: false,
    then: (tester, _) => _tap(tester, 'priceCorrect-v-soap/pack-soap'),
    typesInto: ('realCost', 'realCostSave'),
  ),
  (
    name: 'a slip put right, and the price was fine',
    server: () => PriceServer(goods: _wares()),
    isPurchase: false,
    then: (tester, _) async {
      await _tap(tester, 'priceCorrect-v-soap/pack-soap');
      await tester.enterText(find.byKey(const Key('realCost')), '440.75');
      await tester.pump();
      await tester.tap(find.byKey(const Key('realCostSave')));
      await settle(tester);
      expect(find.textContaining('440.75'), findsOneWidget);
    },
    typesInto: null,
  ),
  (
    name: 'all of them, before they change',
    server: () => PriceServer(goods: [
      ..._wares(),
      for (var i = 0; i < 20; i++)
        Ware('g$i', _long, localName: _long, price: 100000, cost: 110000, proposed: 125000),
    ]),
    isPurchase: false,
    then: (tester, _) => _tap(tester, 'pricesAll'),
    typesInto: null,
  ),
  (
    name: 'all of them changed',
    server: () => PriceServer(goods: _wares()),
    isPurchase: false,
    then: (tester, _) async {
      await _tap(tester, 'pricesAll');
      await tester.tap(find.byKey(const Key('pricesAllYes')));
      await settle(tester);
      expect(find.byKey(const Key('pricesTogether')), findsOneWidget);
    },
    typesInto: null,
  ),
  (
    name: 'nothing, and what was raised lately',
    server: () {
      final server = PriceServer(goods: _wares());
      for (final one in server.goods) {
        one.isTooCheap = false;
      }
      final (cement, nails) = (server['cement'], server['nails']);
      server.raises.addAll([
        (id: 'r1', asked: const {}, did: [(cement, 1212150, 1312300)]),
        (
          id: 'r2',
          asked: const {'scope': 'kind', 'rate': '0.0500'},
          did: [(cement, 1212150, 1312300), (nails, 120, 130)],
        ),
        (id: 'r3', asked: const {}, did: [(cement, 1, 2), (nails, 120, 130)]),
      ]);
      return server;
    },
    isPurchase: false,
    then: null,
    typesInto: null,
  ),
  (
    name: 'which kind to raise',
    server: () => PriceServer(goods: _wares(), kinds: [
      {
        'scope': 'kind',
        'category_id': 'k1',
        'name': _building.$2,
        'goods': 212,
        'dearer': 112,
      },
      {'scope': 'no_kind', 'category_id': null, 'name': null, 'goods': 1, 'dearer': 0},
      {'scope': 'all', 'category_id': null, 'name': null, 'goods': 213, 'dearer': 112},
    ]),
    isPurchase: false,
    then: (tester, _) => _tap(tester, 'raiseMany'),
    typesInto: null,
  ),
  (
    name: 'a long list to raise, searched',
    server: () => PriceServer(kinds: const [
      {'scope': 'all', 'category_id': null, 'name': null, 'goods': 30, 'dearer': 4},
    ], goods: [
      ..._wares(),
      Ware('sweet', _long, localName: _long, price: 2, cost: 1, isTooCheap: false),
      Ware('new', _long,
          localName: _long, price: 90, cost: 120, isTooCheap: false, justChanged: true),
      for (var i = 0; i < 24; i++) Ware('g$i', 'Item $i', price: 100, cost: 90, isTooCheap: false),
    ]),
    isPurchase: false,
    then: (tester, _) async {
      await _tap(tester, 'raiseMany');
      await tester.enterText(find.byKey(const Key('raiseSearch')), 'item');
    },
    typesInto: ('raiseSearch', 'line-v-g0'),
  ),
  (
    name: 'a kind to raise',
    server: () => PriceServer(goods: [
      ..._wares(),
      Ware('sweet', _long, localName: _long, price: 2, cost: 1, isTooCheap: false),
      Ware('new', _long,
          localName: _long, price: 90, cost: 120, isTooCheap: false, justChanged: true),
    ]),
    isPurchase: false,
    then: (tester, _) async {
      await _tap(tester, 'raiseMany');
      await _tap(tester, 'kind-all');
    },
    typesInto: null,
  ),
  (
    name: 'a percentage of their own',
    server: () => PriceServer(goods: _wares()),
    isPurchase: false,
    then: (tester, _) async {
      await _tap(tester, 'raiseKind-k1');
      await _tap(tester, 'rateOther');
      await tester.enterText(find.byKey(const Key('ratePercent')), '900');
    },
    typesInto: ('ratePercent', 'ratePercentShow'),
  ),
];

/// Show [look], and take the steps that lead to it.
Future<AppState> showLook(WidgetTester tester, Look look, AppLanguage language) async {
  await initializeDateFormatting('am');
  final server = look.server();
  final state = await pricePhone(server);
  await state.setLanguage(language);
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      key: UniqueKey(),
      debugShowCheckedModeBanner: false,
      theme: EstockTheme.light(amharic: language == AppLanguage.am),
      home: PricesScreen(
        bought: look.isPurchase
            ? TooCheap.listFrom([for (final one in server.goods) one.toLookAt])
            : null,
      ),
    ),
  ));
  await settle(tester);
  await look.then?.call(tester, server);
  await settle(tester);
  return state;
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
    for (final look in looks) {
      for (final (height, keyboard, textScale) in [
        (740.0, 0.0, 1.0),
        (640.0, 280.0, 1.0),
        (740.0, 300.0, 1.3),
      ]) {
        testWidgets(
            '${look.name}: ${language.name}, $height tall, keyboard $keyboard, '
            'text x$textScale', (tester) async {
          phone(tester, height: height, textScale: textScale);
          await showLook(tester, look, language);
          final into = look.typesInto;
          if (into != null) {
            await tester.showKeyboard(find.byKey(Key(into.$1)));
            phone(tester, height: height, keyboard: keyboard, textScale: textScale);
            await settle(tester);
            final box = tester.getRect(find.byKey(Key(into.$1)));
            expect(box.top, greaterThanOrEqualTo(0));
            expect(box.bottom, lessThanOrEqualTo(height - keyboard));
            final below = tester.getRect(find.byKey(Key(into.$2)));
            expect(below.bottom, lessThanOrEqualTo(height - keyboard));
          }
          expect(drawingError(tester), isNull);
          // And all the way down.
          await tester.drag(find.byType(Scrollable).last, const Offset(0, -3000),
              warnIfMissed: false);
          await settle(tester);
          expect(drawingError(tester), isNull);
        });
      }
    }
  }
}
