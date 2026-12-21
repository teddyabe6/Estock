import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/models/product.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/business_screen.dart';
import 'package:estock_mobile/screens/product_form_screen.dart';
import 'package:estock_mobile/screens/sale_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

Map<String, dynamic> _product(
  String id,
  String name, {
  String unit = 'pcs',
  String onHand = '20.000',
  String price = '50.00',
  String? barcode,
  List<String>? related,
}) =>
    {
      'id': id,
      'name': name,
      'unit_of_measure': unit,
      'track_stock': true,
      'quantity_on_hand': onHand,
      'stock_status': 'ok',
      'variants': [
        {
          'id': 'v-$id',
          'name': null,
          'selling_price': price,
          if (barcode != null) 'barcode': barcode,
        }
      ],
      if (related != null) 'related_ids': related,
    };

/// A catalogue as the phone keeps it when the till shows what goes with
/// what: each product with its companions, best first.
final _catalogue = [
  _product('p-coffee', 'Coffee beans 1kg',
      unit: 'pack',
      price: '720.00',
      barcode: 'COFFEE-1',
      // The filter has run out, and p-gone is not among the 200 the phone
      // keeps: neither is offered.
      related: ['p-cup', 'p-filter', 'p-gone', 'p-sugar']),
  _product('p-cup', 'Macchiato cup', price: '45.00', related: ['p-coffee']),
  _product('p-sugar', 'Sugar', unit: 'kg', price: '45.00', related: []),
  _product('p-filter', 'Coffee filter', onHand: '0.000', related: []),
  _product('p-tea', 'Tea', related: []),
];

Future<AppState> _signedIn(
  FakeServer server, {
  bool relatedAtTill = true,
  List<String> permissions = const ['sale:view', 'sale:create', 'product:view'],
}) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = UserSession(
    userId: 'u1',
    fullName: 'Tigist Bekele',
    tenantId: 't1',
    tenantName: 'Merkato Wholesale',
    currency: 'ETB',
    role: 'owner',
    permissions: permissions,
    branches: const [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)],
    relatedAtTill: relatedAtTill,
  );
  state.products = [for (final product in _catalogue) Product.fromJson(product)];
  return state;
}

Future<void> _openTill(WidgetTester tester, AppState state) async {
  await tester.pumpWidget(AppScope(
    state: state,
    child: const MaterialApp(home: Scaffold(body: SaleScreen())),
  ));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

/// Type [typed] at the till and tap what is called [name].
Future<void> _find(WidgetTester tester, String typed, String name) async {
  await tester.enterText(find.byKey(const Key('productSearch')), typed);
  await tester.pump();
  await tester.tap(find.text(name).last);
  await tester.pump();
}

/// The suggestions shown, in their order, by product.
List<String> _offered(WidgetTester tester) => tester
    .widgetList<ActionChip>(find.descendant(
      of: find.byKey(const Key('relatedRow')),
      matching: find.byType(ActionChip),
    ))
    .map((chip) => (chip.key! as ValueKey<String>).value.replaceFirst('related-', ''))
    .toList();

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _open(WidgetTester tester, AppState state, Widget screen) async {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    AppScope(state: state, child: MaterialApp(home: screen)),
  );
  await _settle(tester);
}

Future<void> _press(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.pumpAndSettle();
  await tester.tap(target);
  await _settle(tester);
}

/// Open the form's further details, unless they are open already: they
/// are, for a product with a barcode.
Future<void> _moreDetails(WidgetTester tester) async {
  if (find.text('More details').evaluate().isEmpty) return;
  await _press(tester, find.byKey(const Key('productMore')));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  group('at the till', () {
    testWidgets('nothing is suggested while the owner has it off',
        (tester) async {
      final state = await _signedIn(FakeServer({}), relatedAtTill: false);
      await _openTill(tester, state);
      await _find(tester, 'coffee', 'Coffee beans 1kg');
      expect(find.byKey(const Key('relatedRow')), findsNothing);
    });

    testWidgets('on, what goes with the item just found is a tap away',
        (tester) async {
      final state = await _signedIn(FakeServer({}));
      await _openTill(tester, state);
      expect(find.byKey(const Key('relatedRow')), findsNothing);

      await _find(tester, 'coffee', 'Coffee beans 1kg');
      expect(find.text('Goes well with Coffee beans 1kg'), findsOneWidget);
      // Best first; not what has run out, nor what the phone does not know.
      expect(_offered(tester), ['p-cup', 'p-sugar']);

      await tester.tap(find.byKey(const Key('related-p-cup')));
      await tester.pump();
      // In the basket, and offered no more; the rest still go with the
      // coffee, so another can be picked straight after.
      expect(find.widgetWithText(ListTile, 'Macchiato cup'), findsOneWidget);
      expect(find.text('Goes well with Coffee beans 1kg'), findsOneWidget);
      expect(_offered(tester), ['p-sugar']);
    });

    testWidgets('a weighed suggestion asks how much, as it does when found',
        (tester) async {
      final state = await _signedIn(FakeServer({}));
      await _openTill(tester, state);
      await _find(tester, 'coffee', 'Coffee beans 1kg');

      await tester.tap(find.byKey(const Key('related-p-sugar')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('measureDone')), findsOneWidget);
      await tester.tap(find.byKey(const Key('measureDone')));
      await tester.pumpAndSettle();

      expect(find.widgetWithText(ListTile, 'Sugar'), findsOneWidget);
      expect(find.text('Goes well with Coffee beans 1kg'), findsOneWidget);
      expect(_offered(tester), ['p-cup']);
    });

    testWidgets('a barcode found is suggested for too', (tester) async {
      final state = await _signedIn(FakeServer({}));
      await _openTill(tester, state);
      await tester.enterText(find.byKey(const Key('productSearch')), 'COFFEE-1');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pump();
      expect(find.text('Goes well with Coffee beans 1kg'), findsOneWidget);
    });

    testWidgets('the next search, or the item taken out, puts it away',
        (tester) async {
      final state = await _signedIn(FakeServer({}));
      await _openTill(tester, state);
      await _find(tester, 'coffee', 'Coffee beans 1kg');
      expect(find.byKey(const Key('relatedRow')), findsOneWidget);

      // Typing the next one: its results have the room.
      await tester.enterText(find.byKey(const Key('productSearch')), 'te');
      await tester.pump();
      expect(find.byKey(const Key('relatedRow')), findsNothing);
      await tester.enterText(find.byKey(const Key('productSearch')), '');
      await tester.pump();
      expect(find.byKey(const Key('relatedRow')), findsOneWidget);

      // The coffee taken back out: nothing to go with any more.
      await tester.tap(find.descendant(
        of: find.widgetWithText(ListTile, 'Coffee beans 1kg'),
        matching: find.byIcon(Icons.remove_circle_outline),
      ));
      await tester.pump();
      expect(find.byKey(const Key('relatedRow')), findsNothing);
    });

    testWidgets('a product with nothing to go with it shows no row',
        (tester) async {
      final state = await _signedIn(FakeServer({}));
      await _openTill(tester, state);
      await _find(tester, 'tea', 'Tea');
      expect(find.byKey(const Key('relatedRow')), findsNothing);
    });
  });

  group('the catalogue on the phone', () {
    Map<String, dynamic> session({required bool relatedAtTill}) => {
          'user': {'id': 'u1', 'full_name': 'Tigist Bekele', 'email': null},
          'tenant_id': 't1',
          'tenant_name': 'Merkato Wholesale',
          'currency': 'ETB',
          'role': 'owner',
          'permissions': ['product:view', 'sale:create'],
          'branches': [
            {'id': 'b1', 'name': 'Merkato Main', 'is_default': true, 'is_active': true},
          ],
          'subscription': {'read_only': false},
          'related_at_till': relatedAtTill,
        };

    for (final on in [true, false]) {
      test('carries what goes with each ${on ? 'when' : 'only when'} the till shows it',
          () async {
        final server = FakeServer({
          'GET /auth/session': (_) => session(relatedAtTill: on),
          'GET /products': (_) => {
                'items': [_catalogue.first],
                'total': 1,
              },
        });
        final state = await _signedIn(server, relatedAtTill: !on);
        await state.refresh();

        expect(state.session!.relatedAtTill, on);
        final asked = server.last('GET', '/products').url.queryParameters;
        expect(asked['related'], on ? 'true' : isNull);
        expect(state.products.single.relatedIds, _catalogue.first['related_ids']);
      });
    }

    test('a product fetched on its own keeps what goes with it', () async {
      final state = await _signedIn(FakeServer({}));
      final fresh = Product.fromJson(
        {..._catalogue.first, 'name': 'Coffee beans, 1 kg'}..remove('related_ids'),
      );
      expect(fresh.relatedIds, isNull);
      await state.putProduct(fresh);

      final kept = state.products.firstWhere((p) => p.id == 'p-coffee');
      expect(kept.name, 'Coffee beans, 1 kg');
      expect(kept.relatedIds, ['p-cup', 'p-filter', 'p-gone', 'p-sugar']);
    });

    test('survives being kept on the phone', () {
      final product = Product.fromJson(_catalogue.first);
      expect(Product.fromJson(product.toJson()).relatedIds, product.relatedIds);
      final unknown = Product.fromJson(
        {..._catalogue.last}..remove('related_ids'),
      );
      expect(Product.fromJson(unknown.toJson()).relatedIds, isNull);

      final session = UserSession.fromJson(<String, dynamic>{
        'user': {'id': 'u1', 'full_name': 'Tigist Bekele'},
        'tenant_id': 't1',
        'tenant_name': 'Merkato Wholesale',
        'related_at_till': true,
      });
      expect(session.relatedAtTill, isTrue);
      expect(UserSession.fromJson(session.toJson()).relatedAtTill, isTrue);
      expect(
        UserSession.fromJson(<String, dynamic>{
          'user': {'id': 'u1', 'full_name': 'Tigist Bekele'},
          'tenant_id': 't1',
          'tenant_name': 'Merkato Wholesale',
        }).relatedAtTill,
        isFalse,
        reason: 'off unless the owner turned it on',
      );
    });
  });

  group('the owner', () {
    Map<String, dynamic> business({required bool related}) => {
          'id': 't1',
          'name': 'Merkato Wholesale',
          'phone': '+251911223344',
          'address': 'Merkato',
          'tin': null,
          'business_type': null,
          'currency': 'ETB',
          'locale': 'am',
          'timezone': 'Africa/Addis_Ababa',
          'allow_negative_stock': false,
          'require_customer_for_credit': true,
          'hide_out_of_stock_online': false,
          'show_related_at_till': related,
          'reminder_lead_days': 1,
          'default_tax_rate': null,
          'status': 'trial',
        };

    testWidgets('turns the till suggestions on in shop details',
        (tester) async {
      final server = FakeServer({
        'GET /business': (_) => business(related: false),
        'PATCH /business': (_) => business(related: true),
      });
      final state = await _signedIn(server,
          permissions: const ['business:view', 'business:manage']);
      await _open(tester, state, const BusinessScreen());

      final tile = find.byKey(const Key('businessRelatedAtTill'));
      expect(tester.widget<SwitchListTile>(tile).value, isFalse);
      await _press(tester, tile);
      expect(tester.widget<SwitchListTile>(tile).value, isTrue);
      await _press(tester, find.byKey(const Key('businessSave')));

      expect(server.bodyOf('PATCH', '/business')['show_related_at_till'], isTrue);
    });

    testWidgets('is the only one who may', (tester) async {
      final server = FakeServer({'GET /business': (_) => business(related: true)});
      final state = await _signedIn(server, permissions: const ['business:view']);
      await _open(tester, state, const BusinessScreen());

      final tile = tester.widget<SwitchListTile>(
          find.byKey(const Key('businessRelatedAtTill')));
      expect(tile.value, isTrue);
      expect(tile.onChanged, isNull);
    });

    testWidgets('chooses what to show with a product, in order', (tester) async {
      final server = FakeServer({
        'GET /products/p-coffee/related-picks': (_) => {
              'items': [
                {'id': 'p-cup', 'name': 'Macchiato cup'},
              ],
            },
        'PUT /products/p-coffee/related-picks': (_) => {'items': []},
        'GET /products/p-coffee': (_) =>
            {..._catalogue.first}..remove('related_ids'),
      });
      final state = await _signedIn(server,
          permissions: const ['product:view', 'product:manage']);
      await _open(
        tester,
        state,
        ProductFormScreen(product: state.products.first),
      );
      await _moreDetails(tester);

      expect(find.text('Show with this product'), findsOneWidget);
      expect(find.byKey(const Key('pick-p-cup')), findsOneWidget);
      String label() => tester
          .widget<Text>(find.descendant(
            of: find.byKey(const Key('productSave')),
            matching: find.byType(Text),
          ))
          .data!;
      expect(label(), 'Nothing has changed');

      // Neither itself nor what is chosen already is offered.
      await _press(tester, find.byKey(const Key('addPick')));
      expect(find.byKey(const Key('pickOption-p-coffee')), findsNothing);
      expect(find.byKey(const Key('pickOption-p-cup')), findsNothing);
      await tester.enterText(find.byKey(const Key('pickSearch')), 'tea');
      await tester.pump();
      await tester.tap(find.byKey(const Key('pickOption-p-tea')));
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('pick-p-tea')), findsOneWidget);

      // The cup taken off: the tea is all there is.
      await tester.tap(find.descendant(
        of: find.byKey(const Key('pick-p-cup')),
        matching: find.byTooltip('Remove'),
      ));
      await tester.pump();
      expect(find.byKey(const Key('pick-p-cup')), findsNothing);
      expect(label(), 'Save the changes');

      await _press(tester, find.byKey(const Key('productSave')));
      expect(server.bodyOf('PUT', '/products/p-coffee/related-picks'), {
        'product_ids': ['p-tea'],
      });
      expect(server.asked('PATCH', '/products/p-coffee'), isFalse,
          reason: 'nothing else changed');
    });

    testWidgets('is not offered the choice without a connection',
        (tester) async {
      final state = await _signedIn(FakeServer({}),
          permissions: const ['product:view', 'product:manage']);
      await _open(
        tester,
        state,
        ProductFormScreen(product: state.products.first),
      );
      await _moreDetails(tester);
      expect(find.text('Show with this product'), findsNothing);
    });
  });
}
