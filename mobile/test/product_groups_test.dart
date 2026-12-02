import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/customer.dart';
import 'package:estock_mobile/models/product_group.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/customers_screen.dart';
import 'package:estock_mobile/screens/product_form_screen.dart';
import 'package:estock_mobile/screens/product_groups_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

const ownerCan = [
  'product:view', 'product:manage', 'customer:view', 'customer:manage',
];

/// A server holding the shop's kinds, changed by what the phone sends.
FakeServer kindsServer(List<Map<String, dynamic>> kinds) => FakeServer({
      'GET /categories': (_) => kinds,
      'POST /categories': (request) {
        final name = (jsonDecode(request.body) as Map)['name'] as String;
        kinds.add({'id': 'g-new', 'name': name, 'product_count': 0});
        return json(kinds.last, 201);
      },
      'PATCH /categories/g1': (request) {
        kinds[0] = {...kinds[0], 'name': (jsonDecode(request.body) as Map)['name']};
        return kinds[0];
      },
      'DELETE /categories/g1': (_) {
        kinds.removeAt(0);
        return {'removed': true, 'products_ungrouped': 2};
      },
      'GET /auth/session': (_) => {
            'user': {'id': 'u1', 'full_name': 'Almaz Kebede'},
            'tenant_id': 't1',
            'tenant_name': 'Almaz Suq',
            'currency': 'ETB',
            'role': 'owner',
            'permissions': ownerCan,
            'branches': [
              {'id': 'b1', 'name': 'Main Branch', 'is_default': true},
            ],
            'subscription': {'read_only': false, 'message': null},
          },
      'GET /products': (_) => {'items': [], 'total': 0},
      'GET /customers': (_) => {'items': [], 'total': 0},
      'GET /notifications': (_) => {'items': [], 'unread': 0},
    });

Future<AppState> signedIn(FakeServer server) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = const UserSession(
    userId: 'u1',
    fullName: 'Almaz Kebede',
    tenantId: 't1',
    tenantName: 'Almaz Suq',
    currency: 'ETB',
    role: 'owner',
    permissions: ownerCan,
    branches: [Branch(id: 'b1', name: 'Main Branch', isDefault: true)],
  );
  return state;
}

Future<void> open(WidgetTester tester, AppState state, Widget screen) async {
  tester.view.physicalSize = const Size(390 * 3, 1200 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: state, child: MaterialApp(home: screen)));
  await settle(tester);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  group('kinds of goods', () {
    testWidgets('are listed with how many products each has', (tester) async {
      final server = kindsServer([
        {'id': 'g1', 'name': 'Drinks', 'product_count': 2},
        {'id': 'g2', 'name': 'Electronics', 'product_count': 0},
      ]);
      await open(tester, await signedIn(server), const ProductGroupsScreen());

      expect(find.text('Drinks'), findsOneWidget);
      expect(find.text('2 products'), findsOneWidget);
      expect(find.text('Electronics'), findsOneWidget);
      expect(find.text('No products yet'), findsOneWidget);
    });

    testWidgets('one is renamed by tapping it', (tester) async {
      final server = kindsServer([
        {'id': 'g1', 'name': 'Drinks', 'product_count': 2},
      ]);
      await open(tester, await signedIn(server), const ProductGroupsScreen());

      await tester.tap(find.text('Drinks'));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('groupName')), 'Soft drinks');
      await tester.tap(find.byKey(const Key('saveGroup')));
      await settle(tester);

      expect(server.bodyOf('PATCH', '/categories/g1'), {'name': 'Soft drinks'});
      expect(find.text('Soft drinks'), findsWidgets);
      expect(find.text('Now called Soft drinks.'), findsOneWidget);
    });

    testWidgets('one is removed, after saying its products stay', (tester) async {
      final server = kindsServer([
        {'id': 'g1', 'name': 'Drinks', 'product_count': 2},
        {'id': 'g2', 'name': 'Electronics', 'product_count': 0},
      ]);
      await open(tester, await signedIn(server), const ProductGroupsScreen());

      await tester.tap(find.byKey(const Key('removeGroup-g1')));
      await settle(tester);
      expect(find.text('Remove Drinks?'), findsOneWidget);
      expect(find.text('2 products are in it. They stay, with no kind.'), findsOneWidget);

      await tester.tap(find.byKey(const Key('confirmRemoveGroup')));
      await settle(tester);
      expect(server.asked('DELETE', '/categories/g1'), isTrue);
      expect(find.byKey(const Key('group-g1')), findsNothing);
      expect(find.text('Drinks removed.'), findsOneWidget);
    });

    testWidgets('one is added', (tester) async {
      final server = kindsServer([]);
      await open(tester, await signedIn(server), const ProductGroupsScreen());
      expect(find.text('No kinds yet'), findsOneWidget);

      await tester.tap(find.byKey(const Key('addGroup')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('groupName')), 'Spices');
      await tester.tap(find.byKey(const Key('saveGroup')));
      await settle(tester);

      expect(server.bodyOf('POST', '/categories'), {'name': 'Spices'});
      expect(find.byKey(const Key('group-g-new')), findsOneWidget);
    });

    testWidgets('a change needs a connection, and says so', (tester) async {
      final server = kindsServer([
        {'id': 'g1', 'name': 'Drinks', 'product_count': 0},
      ]);
      final state = await signedIn(server);
      await open(tester, state, const ProductGroupsScreen());
      server.routes['PATCH /categories/g1'] = (_) => throw http.ClientException('offline');

      await tester.tap(find.text('Drinks'));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('groupName')), 'Juice');
      await tester.tap(find.byKey(const Key('saveGroup')));
      await settle(tester);
      expect(find.text('Changing the kinds needs a connection.'), findsOneWidget);
    });

    testWidgets('the product form offers the kinds a new shop starts with',
        (tester) async {
      final state = await signedIn(kindsServer([]));
      state.groups = const [
        ProductGroup(id: 'g1', name: 'Drinks'),
        ProductGroup(id: 'g2', name: 'Electronics'),
      ];
      await open(tester, state, const ProductFormScreen());

      await tester.tap(find.byKey(const Key('productCategory')));
      await settle(tester);
      expect(find.text('Drinks').last, findsOneWidget);
      expect(find.text('Electronics').last, findsOneWidget);
    });
  });

  group('the walk-in customer', () {
    Map<String, dynamic> page(List<Map<String, dynamic>> items) =>
        {'items': items, 'total': items.length};

    testWidgets('says what it is for, and a new shop is told why to add more',
        (tester) async {
      final server = FakeServer({
        'GET /customers': (_) => page([
              {'id': 'c-walk', 'name': 'Walk-in customer', 'is_walk_in': true},
            ]),
      });
      final state = await signedIn(server);
      await open(tester, state, const CustomersScreen());

      expect(find.text('Walk-in customer'), findsOneWidget);
      expect(find.text('For people who buy and go'), findsOneWidget);
      expect(find.byKey(const Key('firstCustomerHint')), findsOneWidget);
      expect(
        find.text('Add the people who buy on credit, or who come back often.'),
        findsOneWidget,
      );
    });

    testWidgets('the hint goes once a real customer is there', (tester) async {
      final server = FakeServer({
        'GET /customers': (_) => page([
              {'id': 'c-walk', 'name': 'Walk-in customer', 'is_walk_in': true},
              {'id': 'c1', 'name': 'Hana Tesfaye', 'phone': '+251911000111'},
            ]),
      });
      await open(tester, await signedIn(server), const CustomersScreen());
      expect(find.byKey(const Key('firstCustomerHint')), findsNothing);
      expect(find.text('Hana Tesfaye'), findsOneWidget);
    });

    testWidgets('its own page says the till uses it, and never for credit',
        (tester) async {
      final server = FakeServer({
        'GET /customers/c-walk/history': (_) => {
              'customer': {'id': 'c-walk', 'name': 'Walk-in customer', 'is_walk_in': true},
              'outstanding_balance': '0',
              'sales': [],
              'credit_transactions': [],
            },
      });
      final state = await signedIn(server);
      state.customers = [
        const Customer(id: 'c-walk', name: 'Walk-in customer', isWalkIn: true),
      ];
      await open(tester, state, const CustomerScreen(customerId: 'c-walk'));

      expect(find.byKey(const Key('walkInNote')), findsOneWidget);
      expect(find.text('The till uses this customer when you choose nobody.'),
          findsOneWidget);
      await tester.tap(find.byKey(const Key('helpButton-walkIn')));
      await settle(tester);
      expect(find.text('It cannot buy on credit: credit needs a name and phone.'),
          findsOneWidget);
    });
  });
}
