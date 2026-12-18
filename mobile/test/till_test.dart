import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/customer.dart';
import 'package:estock_mobile/models/product.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/sale_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _catalogue = [
  {
    'id': 'p-coffee',
    'name': 'Coffee beans 1kg',
    // A 1 kg packet is counted, not weighed: one tap is one packet.
    'unit_of_measure': 'pack',
    'track_stock': true,
    'quantity_on_hand': '50.000',
    'stock_status': 'ok',
    'variants': [
      {'id': 'v-coffee', 'name': null, 'selling_price': '720.00'}
    ],
  },
  {
    'id': 'p-soap',
    'name': 'Soap',
    'unit_of_measure': 'pcs',
    'track_stock': true,
    'quantity_on_hand': '30.000',
    'stock_status': 'ok',
    'variants': [
      {
        'id': 'v-soap',
        'name': null,
        'barcode': 'BAR-1',
        'selling_price': '25.00',
        'packs': [
          {
            'id': 'pk-carton',
            'name': 'Carton',
            'units': '24.000',
            'barcode': 'CARTON-24',
            'selling_price': '550.00',
            'price': '550.00',
          },
        ],
      }
    ],
  },
  {
    'id': 'p-sugar',
    'name': 'Sugar',
    'unit_of_measure': 'kg',
    'track_stock': true,
    'quantity_on_hand': '200.000',
    'stock_status': 'ok',
    'variants': [
      {'id': 'v-sugar', 'name': null, 'selling_price': '45.00'}
    ],
  },
];

/// A till on a signed-in phone, recording what it posts.
///
/// [refuse] makes the server answer the way it really does when the books
/// would not balance; [offline] makes a sale never reach it.
Future<(AppState, List<Map<String, dynamic>>)> signedIn({
  String? refuse,
  double? tax,
  List<Branch> branches = const [
    Branch(id: 'b1', name: 'Merkato Main', isDefault: true),
  ],
  bool offline = false,
}) async {
  final prefs = await SharedPreferences.getInstance();
  final posted = <Map<String, dynamic>>[];
  final client = MockClient((request) async {
    final path = request.url.path;
    if (request.method == 'POST' && path.endsWith('/sales')) {
      if (offline) throw http.ClientException('no connection');
      final body = Map<String, dynamic>.from(
        jsonDecode(request.body) as Map,
      );
      posted.add(body);
      if (refuse != null) {
        return http.Response(
          jsonEncode({'code': 'overpayment', 'message': refuse}),
          422,
          headers: {'content-type': 'application/json'},
        );
      }
      return http.Response(
        jsonEncode({
          'sale': {'id': 's1', 'number': 'S-2026-000012'},
          'warnings': <String>[],
        }),
        201,
        headers: {'content-type': 'application/json'},
      );
    }
    // Everything else is off the air, so the refresh after a sale falls
    // back to the cache rather than inventing a session.
    throw http.ClientException('not mocked: $path');
  });

  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = UserSession(
    userId: 'u1',
    fullName: 'Tigist Bekele',
    email: 'tigist@merkato-demo.et',
    tenantId: 't1',
    tenantName: 'Merkato Wholesale',
    currency: 'ETB',
    role: 'owner',
    permissions: const ['sale:view', 'sale:create'],
    branches: branches,
    defaultTaxRate: tax,
  );
  state.products = _catalogue
      .map((p) => Product.fromJson(Map<String, dynamic>.from(p)))
      .toList();
  return (state, posted);
}

/// Eight things with "tea" in their name, as a real catalogue has.
List<Product> _teas() => [
      for (var i = 1; i <= 8; i++)
        Product.fromJson({
          'id': 'p-tea-$i',
          'name': 'Tea $i',
          'unit_of_measure': 'pcs',
          'track_stock': true,
          'quantity_on_hand': '10.000',
          'stock_status': 'ok',
          'variants': [
            {'id': 'v-tea-$i', 'name': null, 'selling_price': '30.00'}
          ],
        }),
    ];

Future<void> openTill(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(AppScope(
    state: state,
    child: const MaterialApp(home: Scaffold(body: SaleScreen())),
  ));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Put one coffee in the basket.
Future<void> addCoffee(WidgetTester tester) async {
  await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
  await tester.pump();
  await tester.tap(find.text('Coffee beans 1kg').last);
  await tester.pump();
}

Future<void> received(WidgetTester tester, String amount) async {
  await tester.enterText(find.byKey(const Key('amountPaid')), amount);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('finding something to sell', () {
    testWidgets('a word nothing matches is said, not left blank',
        (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await tester.enterText(find.byKey(const Key('productSearch')), 'teff');
      await tester.pump();
      expect(find.text('No product called “teff”.'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('productSearch')), 'coffee');
      await tester.pump();
      expect(find.textContaining('No product called'), findsNothing);
    });

    testWidgets('with nothing in the basket, what was found has the screen',
        (tester) async {
      final (state, _) = await signedIn();
      state.products = [..._teas(), ...state.products];
      await openTill(tester, state);
      expect(find.text('Nothing added yet'), findsOneWidget);

      await tester.enterText(find.byKey(const Key('productSearch')), 'tea');
      await tester.pump();

      // Two and a half of the eight showed, in 160 of a screen's height,
      // above a picture of an empty basket.  Now the list has the room.
      for (var i = 1; i <= 6; i++) {
        expect(
          find.byKey(Key('match-p-tea-$i')).hitTestable(),
          findsOneWidget,
          reason: 'tea $i should be on the screen',
        );
      }
      expect(find.text('Nothing added yet'), findsNothing);
    });

    testWidgets('beside a basket, what was found keeps to its share',
        (tester) async {
      final (state, _) = await signedIn();
      state.products = [..._teas(), ...state.products];
      await openTill(tester, state);
      await addCoffee(tester);

      await tester.enterText(find.byKey(const Key('productSearch')), 'tea');
      await tester.pump();

      // Two fifths of the till, so the button that completes the sale and
      // the basket are not pushed off by a long list.
      final till = tester.getSize(find.byType(SaleScreen)).height;
      final first = tester.getRect(find.byKey(const Key('match-p-tea-1')));
      final list = tester.getRect(
        find
            .ancestor(
              of: find.byKey(const Key('match-p-tea-1')),
              matching: find.byType(ListView),
            )
            .first,
      );
      expect(list.top, first.top);
      expect(list.height, lessThanOrEqualTo(till * 0.4 + 0.5));
      expect(list.height, greaterThan(160));
      expect(find.byKey(const Key('completeSale')).hitTestable(), findsOneWidget);
    });

    testWidgets('a shop with nothing to sell is told where things come from',
        (tester) async {
      final (state, _) = await signedIn();
      state.products = [];
      await openTill(tester, state);
      expect(
        find.text('There is nothing to sell yet. '
            'Add what you sell under Stock first.'),
        findsOneWidget,
      );
    });
  });

  group('taking the money', () {
    testWidgets('a note bigger than the sale is change, not a failed sale',
        (tester) async {
      // The one transaction every shop does all day: 720 to pay, a
      // thousand-birr note handed over.  Typing it used to post 1,000
      // against a 720 sale, which the server refuses outright — the
      // basket vanished and the counter was told it had been "saved".
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await received(tester, '1000');

      expect(find.text('Change'), findsOneWidget);
      expect(find.text('280.00 ETB'), findsOneWidget);
      expect(find.textContaining('280.00 ETB change'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      // The books take the sale's worth; the customer takes the change.
      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '720.00'},
      ]);
    });

    testWidgets('the exact money is still the exact money', (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);

      expect(find.text('Change'), findsNothing);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '720.00'},
      ]);
    });

    testWidgets('a shop that charges tax takes it at the till',
        (tester) async {
      // The server adds the tax on top of the price.  A till that left it
      // out took too little: the sale was refused, or the tax became a debt.
      final (state, posted) = await signedIn(tax: 0.15);
      await openTill(tester, state);
      await addCoffee(tester);

      expect(find.text('Tax'), findsOneWidget);
      expect(find.text('108.00 ETB'), findsOneWidget);
      expect(find.text('828.00 ETB'), findsWidgets);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '828.00'},
      ]);
    });

    testWidgets('a product with its own tax is taxed at its own',
        (tester) async {
      final (state, posted) = await signedIn(tax: 0.15);
      state.products = [
        Product.fromJson({
          ..._catalogue.first,
          'variants': [
            {
              'id': 'v-coffee',
              'name': null,
              'selling_price': '720.00',
              'tax_rate': '0.0200',
            }
          ],
        }),
      ];
      await openTill(tester, state);
      await addCoffee(tester);

      expect(find.text('14.40 ETB'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '734.40'},
      ]);
    });

    testWidgets('a shop with no tax shows no tax line', (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);

      expect(find.byKey(const Key('saleTax')), findsNothing);
    });

    testWidgets('less than the total is still credit', (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await received(tester, '500');

      expect(find.text('On credit'), findsOneWidget);
      expect(find.text('Change'), findsNothing);
    });

    testWidgets('the notes somebody might hand over are one tap',
        (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);

      // 720 to pay: the next round amounts up are 750, 800 and 1,000.
      expect(find.text('750.00'), findsOneWidget);
      expect(find.text('800.00'), findsOneWidget);
      expect(find.text('1,000.00'), findsOneWidget);

      await tester.tap(find.text('1,000.00'));
      await tester.pump();

      expect(find.text('280.00 ETB'), findsOneWidget);
    });
  });

  group('a sale that may reach the server late', () {
    testWidgets('says who made it, when, and from which price list',
        (tester) async {
      // Sent at once, or hours later under whoever is signed in by then,
      // after a price may have changed: these let the server tell.
      final (state, posted) = await signedIn();
      final fetched = DateTime(2026, 12, 18, 6, 30);
      state.catalogueFetchedAt = fetched;
      await openTill(tester, state);
      await addCoffee(tester);

      final before = DateTime.now().toUtc();
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      final body = posted.single;
      expect(body['salesperson_id'], 'u1');
      expect(body['prices_from'], fetched.toUtc().toIso8601String());
      final made = DateTime.parse(body['sold_at'] as String);
      expect(made.isUtc, isTrue);
      expect(made.difference(before).inSeconds.abs(), lessThan(60));
      expect((body['lines'] as List).single['unit_price'], '720.00');
    });
  });

  group('paying two ways', () {
    Future<void> split(WidgetTester tester) async {
      await tester.ensureVisible(find.byKey(const Key('splitPayment')));
      await tester.tap(find.byKey(const Key('splitPayment')));
      await tester.pump();
    }

    testWidgets('part cash, part Telebirr is two payments', (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await split(tester);

      // Lowering the cash leaves the rest to the second way.
      await received(tester, '400');
      final second = tester.widget<TextField>(
        find.byKey(const Key('amountPaid2')),
      );
      expect(second.controller!.text, '320.00');
      expect(find.text('Change'), findsNothing);
      expect(find.text('On credit'), findsNothing);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '400.00'},
        {'method': 'telebirr', 'amount': '320.00'},
      ]);
    });

    testWidgets('the change comes out of the cash', (tester) async {
      // A 500 note and 320 by Telebirr for a 720 sale: 100 back, in cash.
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await split(tester);
      await received(tester, '500');
      await tester.enterText(find.byKey(const Key('amountPaid2')), '320');
      await tester.pump();

      expect(find.text('100.00 ETB'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '400.00'},
        {'method': 'telebirr', 'amount': '320.00'},
      ]);
    });

    testWidgets('change bigger than the cash is refused before it is sent',
        (tester) async {
      // 50 back cannot come out of a 20 note when the rest came by Telebirr.
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await split(tester);
      await received(tester, '20');
      await tester.enterText(find.byKey(const Key('amountPaid2')), '750');
      await tester.pump();

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pump();

      expect(
        find.text('Change can only be given from cash. Lower the other amounts.'),
        findsOneWidget,
      );
      expect(posted, isEmpty);
      expect(await state.outbox.all(), isEmpty);
    });

    testWidgets('a bigger basket leaves the second way the rest',
        (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await split(tester);
      await received(tester, '400');
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();

      final second = tester.widget<TextField>(
        find.byKey(const Key('amountPaid2')),
      );
      expect(second.controller!.text, '1040.00');

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '400.00'},
        {'method': 'telebirr', 'amount': '1040.00'},
      ]);
    });

    testWidgets('taking the second way off pays it one way again',
        (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await split(tester);
      expect(find.byKey(const Key('splitPayment')), findsNothing);
      await received(tester, '400');

      await tester.tap(find.byKey(const Key('unsplitPayment')));
      await tester.pump();

      expect(find.byKey(const Key('amountPaid2')), findsNothing);
      expect(find.byKey(const Key('splitPayment')), findsOneWidget);
      // Paid in full again, not 400 and the rest on credit.
      expect(find.text('On credit'), findsNothing);
      // The note chips are back for the one way.
      expect(find.text('1,000.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '720.00'},
      ]);
    });

    testWidgets('after a sale the next one starts paid one way',
        (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);
      await split(tester);
      await received(tester, '400');
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      await addCoffee(tester);
      expect(find.byKey(const Key('amountPaid2')), findsNothing);
      expect(find.byKey(const Key('splitPayment')), findsOneWidget);
    });
  });

  group('when the server says no', () {
    testWidgets('the basket stays, and the reason is said out loud',
        (tester) async {
      final (state, _) = await signedIn(
        refuse: 'Payments of 1000.00 exceed the sale total of 720.00',
      );
      await openTill(tester, state);
      await addCoffee(tester);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      // Not "saved on this phone": it was not saved anywhere.
      expect(find.textContaining('exceed the sale total'), findsOneWidget);
      expect(find.textContaining('Saved on this phone'), findsNothing);
      // And the work is still here, so nobody rings it up twice.
      expect(find.text('Coffee beans 1kg'), findsWidgets);
      expect(find.byKey(const Key('completeSale')), findsOneWidget);
    });

    testWidgets('and the refused copy does not linger in the outbox',
        (tester) async {
      final (state, _) = await signedIn(refuse: 'No.');
      await openTill(tester, state);
      await addCoffee(tester);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect(await state.outbox.all(), isEmpty);
    });
  });

  group('the basket', () {
    testWidgets('shows its own arithmetic once there is more than one',
        (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);

      // One of something needs no sum; the only other 720.00 on screen
      // is the total.
      expect(find.text('720.00 ETB'), findsNWidgets(2));

      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();

      expect(find.text('3 × 720.00 = 2,160.00 ETB'), findsOneWidget);
    });

    testWidgets('a quantity can be typed instead of tapped up to',
        (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await addCoffee(tester);

      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('howMany')), '12');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();

      expect(find.text('12 × 720.00 = 8,640.00 ETB'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();

      expect((posted.single['lines'] as List).single,
          {'variant_id': 'v-coffee', 'quantity': '12.0', 'unit_price': '720.00'});
    });
  });

  group('packs and what is weighed', () {
    Future<void> search(WidgetTester tester, String text) async {
      await tester.enterText(find.byKey(const Key('productSearch')), text);
      await tester.pump();
    }

    testWidgets('a whole carton is one tap, beside the single bar',
        (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await search(tester, 'soap');
      expect(find.text('Carton (24 pcs) · 550.00'), findsOneWidget);

      await tester.tap(find.byKey(const Key('pack-pk-carton')));
      await tester.pump();
      await search(tester, 'soap');
      // The search result, not the carton already in the basket below it.
      await tester.tap(find.byKey(const Key('match-p-soap')));
      await tester.pump();

      // Two lines at two prices: a carton, and one loose bar.
      expect(find.text('Carton (24 pcs)'), findsOneWidget);
      expect(find.text('1 × 550.00 = 550.00 ETB'), findsOneWidget);
      expect(find.text('575.00 ETB'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted.single['lines'], [
        {
          'variant_id': 'v-soap',
          'pack_id': 'pk-carton',
          'quantity': '1.0',
          'unit_price': '550.00',
        },
        {'variant_id': 'v-soap', 'quantity': '1.0', 'unit_price': '25.00'},
      ]);
      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '575.00'},
      ]);
    });

    testWidgets('scanning the carton\'s own code adds the carton',
        (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await tester.enterText(
          find.byKey(const Key('productSearch')), 'CARTON-24');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();

      expect(find.text('Carton (24 pcs)'), findsOneWidget);
      expect(find.text('1 × 550.00 = 550.00 ETB'), findsOneWidget);
    });

    testWidgets('more cartons than are known is warned about in bars',
        (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await search(tester, 'soap');
      await tester.tap(find.byKey(const Key('pack-pk-carton')));
      await tester.pump();
      await tester.tap(find.byIcon(Icons.add_circle_outline));
      await tester.pump();

      // Two cartons are 48 bars; the phone knows of 30.
      expect(find.text('only 30 pcs known'), findsOneWidget);
    });

    testWidgets('sugar is weighed: the till asks how much', (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await search(tester, 'sugar');
      expect(find.text('45.00 ETB / kg'), findsOneWidget);
      await tester.tap(find.text('Sugar').last);
      await tester.pumpAndSettle();

      await tester.enterText(find.byKey(const Key('measureAmount')), '1.5');
      await tester.pump();
      expect(find.text('1.5 kg = 67.50 ETB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('measureDone')));
      await tester.pumpAndSettle();

      expect(find.text('1.5 kg × 45.00 = 67.50 ETB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect((posted.single['lines'] as List).single,
          {'variant_id': 'v-sugar', 'quantity': '1.5', 'unit_price': '45.00'});
    });

    testWidgets('or for so much money: 50 birr of sugar', (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await search(tester, 'sugar');
      await tester.tap(find.text('Sugar').last);
      await tester.pumpAndSettle();

      await tester.tap(find.text('By money'));
      await tester.pumpAndSettle();
      // The money box has the cursor: the counter types straight away.
      final money =
          tester.widget<TextField>(find.byKey(const Key('measureMoney')));
      expect(money.focusNode!.hasFocus, isTrue);
      await tester.enterText(find.byKey(const Key('measureMoney')), '50');
      await tester.pump();
      // 50 / 45 is 1.111 kg, which comes to 50.00 to the cent, as the
      // server will reckon it.
      expect(find.text('1.111 kg = 50.00 ETB'), findsOneWidget);
      await tester.tap(find.byKey(const Key('measureDone')));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect((posted.single['lines'] as List).single,
          {'variant_id': 'v-sugar', 'quantity': '1.111', 'unit_price': '45.00'});
      expect(posted.single['payments'], [
        {'method': 'cash', 'amount': '50.00'},
      ]);
    });

    testWidgets('a plain kilo is a tap and Add', (tester) async {
      final (state, posted) = await signedIn();
      await openTill(tester, state);
      await search(tester, 'sugar');
      await tester.tap(find.text('Sugar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('measureDone')));
      await tester.pumpAndSettle();

      expect(find.text('1 kg × 45.00 = 45.00 ETB'), findsOneWidget);
    });

    testWidgets('a weighed line is weighed again, not counted',
        (tester) async {
      final (state, _) = await signedIn();
      await openTill(tester, state);
      await search(tester, 'sugar');
      await tester.tap(find.text('Sugar').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('measureDone')));
      await tester.pumpAndSettle();

      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('measureAmount')), findsOneWidget);
      await tester.enterText(find.byKey(const Key('measureAmount')), '2.25');
      await tester.tap(find.text('Set'));
      await tester.pumpAndSettle();

      expect(find.text('2.25 kg × 45.00 = 101.25 ETB'), findsOneWidget);
    });
  });

  group('the walk-in customer', () {
    const walkIn = Customer(id: 'c-walk', name: 'Walk-in customer', isWalkIn: true);
    const hana = Customer(id: 'c-hana', name: 'Hana Tesfaye', phone: '+251911000111');

    testWidgets('is who a sale goes to when nobody is chosen', (tester) async {
      final (state, posted) = await signedIn();
      state.customers = [walkIn, hana];
      await openTill(tester, state);
      await addCoffee(tester);
      expect(find.text('Walk-in customer'), findsOneWidget);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted.single['customer_id'], 'c-walk');
    });

    testWidgets('is named in the language the till is read in', (tester) async {
      // The shop was opened in English, which is the name that is kept, and
      // this till is read in Amharic.
      final (state, _) = await signedIn();
      currentLanguage = AppLanguage.am;
      addTearDown(() => currentLanguage = AppLanguage.en);
      state.customers = [walkIn, hana];
      await openTill(tester, state);
      await addCoffee(tester);
      expect(find.text('አላፊ ደንበኛ'), findsOneWidget);
      expect(find.text('Walk-in customer'), findsNothing);
    });

    testWidgets('keeps a name the shop gave it itself', (tester) async {
      final (state, _) = await signedIn();
      currentLanguage = AppLanguage.am;
      addTearDown(() => currentLanguage = AppLanguage.en);
      state.customers = [
        const Customer(id: 'c-walk', name: 'Cash sales', isWalkIn: true),
        hana,
      ];
      await openTill(tester, state);
      await addCoffee(tester);
      expect(find.text('Cash sales'), findsOneWidget);
    });

    testWidgets('never buys on credit: the till asks who is buying', (tester) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final (state, posted) = await signedIn();
      state.customers = [walkIn, hana];
      await openTill(tester, state);
      await addCoffee(tester);
      await received(tester, '500');

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted, isEmpty);
      expect(find.text('Choose a customer before selling on credit.'), findsOneWidget);
      // The picker: the walk-in customer is the button at the top, not a
      // row in the list as well.
      expect(find.byKey(const Key('walkInButton')), findsOneWidget);
      expect(find.text('Hana Tesfaye'), findsOneWidget);
      expect(find.text('Walk-in customer'), findsOneWidget,
          reason: 'only on the till behind the picker');

      await tester.tap(find.text('Hana Tesfaye'));
      await tester.pumpAndSettle();
      // The message about credit sits over the button until it goes.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted.single['customer_id'], 'c-hana');
    });

    testWidgets('a shop without one sells to nobody, as before', (tester) async {
      final (state, posted) = await signedIn();
      state.customers = [hana];
      await openTill(tester, state);
      await addCoffee(tester);

      await tester.tap(find.byKey(const Key('completeSale')));
      await tester.pumpAndSettle();
      expect(posted.single.containsKey('customer_id'), isFalse);
    });
  });
}
