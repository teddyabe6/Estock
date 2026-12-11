import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/customer.dart';
import 'package:estock_mobile/models/product.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

/// What an owner may do: everything the guide's steps lead to.
const ownerCan = [
  'product:view', 'product:manage', 'customer:view', 'customer:manage',
  'sale:view', 'sale:create', 'user:view', 'user:manage',
  'business:view', 'business:manage',
];

const walkIn = {'id': 'c-walk', 'name': 'Walk-in customer', 'is_walk_in': true};

/// The server's checklist, with [done] ticked.
List<Map<String, dynamic>> setupWith(Set<String> done) => [
      for (final key in [
        'business_profile', 'first_product', 'first_customer', 'pricing_rule',
        'first_sale', 'invite_staff', 'add_branch', 'publish_online',
      ])
        {'key': key, 'label': key, 'done': done.contains(key), 'action_url': '/'},
    ];

/// A new shop's server: the starter kinds, the walk-in customer, and the
/// checklist with [done] ticked.
FakeServer newShop({Set<String> done = const {}, List<String> can = ownerCan}) {
  final checklist = setupWith(done);
  return FakeServer({
    // A platform that does not ask new shops for an SMS code.
    'POST /auth/phone-code': (_) => {'required': false},
    'POST /auth/register': (_) => {'access_token': 'token-1'},
    'GET /auth/session': (_) => {
          'user': {'id': 'u1', 'full_name': 'Almaz Kebede', 'phone': '+251911223344'},
          'tenant_id': 't1',
          'tenant_name': 'Almaz Suq',
          'currency': 'ETB',
          'role': 'owner',
          'permissions': can,
          'branches': [
            {'id': 'b1', 'name': 'Main Branch', 'is_default': true},
          ],
          'subscription': {'read_only': false, 'message': null},
        },
    'GET /notifications': (_) => {'items': [], 'unread': 0},
    'GET /products': (_) => {'items': [], 'total': 0},
    'GET /customers': (_) => {
          'items': [walkIn],
          'total': 1,
        },
    'GET /categories': (_) => [
          {'id': 'g1', 'name': 'Drinks', 'product_count': 0},
          {'id': 'g2', 'name': 'Electronics', 'product_count': 0},
          {'id': 'g3', 'name': 'Food and grains', 'product_count': 0},
        ],
    'GET /dashboard': (_) => {
          'today': {'net_sales': '0.00', 'sale_count': 0, 'items_sold': '0'},
          'low_stock': [],
          'setup': checklist,
          'setup_complete': false,
        },
    'GET /setup-progress': (_) => checklist,
  });
}

Future<AppState> stateFor(FakeServer server, {bool signedIn = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  if (signedIn) {
    state.api.token = 'token-1';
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
    state.customers = [Customer.fromJson(walkIn)];
  }
  return state;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> openApp(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(EstockApp(state: state));
  await settle(tester);
}

Future<void> press(WidgetTester tester, String key) async {
  final button = find.byKey(Key(key));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await settle(tester);
}

Finder nextStep(String key) => find.byKey(Key('guideNext-$key'));

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  testWidgets('a new shop is welcomed with what it was given, then led to its first step',
      (tester) async {
    final server = newShop();
    final state = await stateFor(server);
    await openApp(tester, state);

    await press(tester, 'newShop');
    await tester.enterText(find.byKey(const Key('registerBusiness')), 'Almaz Suq');
    await tester.enterText(find.byKey(const Key('registerName')), 'Almaz Kebede');
    await tester.enterText(find.byKey(const Key('registerPhone')), '0911223344');
    await tester.enterText(find.byKey(const Key('registerPassword')), 'my-password-1');
    await press(tester, 'registerSubmit');

    expect(find.byKey(const Key('welcomeSheet')), findsOneWidget);
    expect(find.text('Your shop is open!'), findsOneWidget);
    expect(
      find.text('3 kinds of goods, like Drinks, Electronics, Food and grains. '
          'Change them any time.'),
      findsOneWidget,
    );
    expect(find.text('Walk-in customer, for people who buy and go.'), findsOneWidget);

    await press(tester, 'welcomeLater');
    expect(find.byKey(const Key('welcomeSheet')), findsNothing);

    // Home: the first step large, with why it matters.
    expect(nextStep('first_product'), findsOneWidget);
    expect(find.text('Add the goods you sell'), findsOneWidget);
    expect(find.text('Then you can sell them and see how many are left.'), findsOneWidget);
    expect(find.text('0 of 5 done'), findsOneWidget);

    // Welcomed once: coming back to Home does not greet it again.
    expect(state.justOpenedShop, isFalse);
  });

  testWidgets('the welcome waits for the sign-up form to close, not closing with it',
      (tester) async {
    // On a real phone the new shop's Home is built underneath the sign-up
    // form a moment before the form closes.
    final state = await stateFor(newShop());
    await openApp(tester, state);
    await press(tester, 'newShop');
    expect(find.byKey(const Key('registerSubmit')), findsOneWidget);

    state.api.token = 'token-1';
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
    state.justOpenedShop = true;
    state.figuresChanged();
    await settle(tester);
    expect(find.byKey(const Key('welcomeSheet')), findsNothing,
        reason: 'not yet: the form is still on top');
    expect(state.justOpenedShop, isTrue, reason: 'still to be welcomed');

    // The form closes, the way it does once the shop is open.
    tester.state<NavigatorState>(find.byType(Navigator).first)
        .popUntil((route) => route.isFirst);
    await settle(tester);
    expect(find.byKey(const Key('welcomeSheet')), findsOneWidget);
  });

  testWidgets('the welcome leads straight to adding the first product',
      (tester) async {
    final server = newShop();
    final state = await stateFor(server, signedIn: true);
    state.groups = const [];
    state.justOpenedShop = true;
    await openApp(tester, state);

    await press(tester, 'welcomeAddProduct');
    expect(find.byKey(const Key('productCategory')), findsOneWidget,
        reason: 'the product form is open');
  });

  testWidgets('a step is ticked as soon as the phone knows, and the next comes up',
      (tester) async {
    final state = await stateFor(newShop(), signedIn: true);
    await openApp(tester, state);
    expect(nextStep('first_product'), findsOneWidget);

    // The walk-in customer the shop started with is not one it added.
    expect(find.byKey(const Key('guideRow-first_customer')), findsOneWidget);

    state.products = [
      Product.fromJson({
        'id': 'p1',
        'name': 'Ambo water',
        'variants': [
          {'id': 'v1', 'selling_price': '25.00'},
        ],
      }),
    ];
    state.figuresChanged();
    await settle(tester);
    expect(nextStep('first_customer'), findsOneWidget);
    expect(find.text('Save the people who buy on credit, to know who owes you.'),
        findsOneWidget);
    expect(find.text('1 of 5 done'), findsOneWidget);

    await state.putCustomer(const Customer(id: 'c1', name: 'Hana Tesfaye'));
    await settle(tester);
    expect(nextStep('first_sale'), findsOneWidget);
    expect(find.text('2 of 5 done'), findsOneWidget);
  });

  testWidgets('"make your first sale" opens the till', (tester) async {
    final state = await stateFor(
      newShop(done: {'first_product', 'first_customer'}),
      signedIn: true,
    );
    await openApp(tester, state);

    await press(tester, 'guideDo-first_sale');
    expect(find.text('New sale'), findsOneWidget, reason: 'the Sales tab is showing');
  });

  testWidgets('a shop that works alone says so, and the guide can be put away and found again',
      (tester) async {
    final state = await stateFor(
      newShop(done: {'first_product', 'first_customer', 'first_sale'}),
      signedIn: true,
    );
    await openApp(tester, state);
    expect(nextStep('invite_staff'), findsOneWidget);

    await press(tester, 'guideSkip-invite_staff');
    expect(nextStep('business_profile'), findsOneWidget);
    expect(find.text('Skipped'), findsOneWidget);
    expect(find.text('4 of 5 done'), findsOneWidget);

    await press(tester, 'hideGuide');
    expect(find.byKey(const Key('gettingStarted')), findsNothing);
    expect(find.text('Hidden. Find it again in More.'), findsOneWidget);

    await tester.tap(find.text('More').last);
    await settle(tester);
    await press(tester, 'moreGettingStarted');
    expect(nextStep('business_profile'), findsOneWidget);

    await press(tester, 'guideOnHome');
    expect(state.guideHidden, isFalse);
    expect(state.guideSkipped, isEmpty, reason: 'brought back whole');
  });

  testWidgets('a shop where all is done is not told to start', (tester) async {
    final state = await stateFor(
      newShop(done: {
        'first_product', 'first_customer', 'first_sale', 'invite_staff', 'business_profile',
      }),
      signedIn: true,
    );
    await openApp(tester, state);
    expect(find.byKey(const Key('gettingStarted')), findsNothing);
  });

  testWidgets('nothing is guessed without the server', (tester) async {
    final server = newShop();
    server.routes['GET /dashboard'] = (_) => throw http.ClientException('offline');
    final state = await stateFor(server, signedIn: true);
    await openApp(tester, state);
    expect(find.byKey(const Key('gettingStarted')), findsNothing);
  });

  testWidgets('a worker who cannot set the shop up is not shown it', (tester) async {
    final state = await stateFor(newShop(), signedIn: true);
    state.session = const UserSession(
      userId: 'u2',
      fullName: 'Selam',
      tenantId: 't1',
      tenantName: 'Almaz Suq',
      currency: 'ETB',
      role: 'salesperson',
      permissions: ['sale:create', 'sale:view', 'customer:view', 'product:view'],
      branches: [Branch(id: 'b1', name: 'Main Branch', isDefault: true)],
    );
    await openApp(tester, state);
    expect(find.byKey(const Key('gettingStarted')), findsNothing);
  });

  testWidgets('the guide is said in Amharic', (tester) async {
    final state = await stateFor(newShop(), signedIn: true);
    await state.setLanguage(AppLanguage.am);
    await openApp(tester, state);
    expect(find.text('የሚሸጡትን ዕቃ ያስገቡ'), findsOneWidget);
    expect(find.text('ከ5 0 ተጠናቋል'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
