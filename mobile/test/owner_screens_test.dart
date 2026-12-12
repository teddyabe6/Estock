import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/calendar.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/branches_screen.dart';
import 'package:estock_mobile/screens/business_screen.dart';
import 'package:estock_mobile/screens/pricing_screen.dart';
import 'package:estock_mobile/screens/reports_screen.dart';
import 'package:estock_mobile/screens/subscription_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

const owner = [
  'business:view',
  'business:manage',
  'branch:view',
  'branch:manage',
  'user:view',
  'user:manage',
  'pricing:manage',
  'report:sales',
  'report:inventory',
  'report:credit',
  'stock:count',
];

Future<AppState> signedIn(FakeServer server, List<String> permissions) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = UserSession(
    userId: 'u-owner',
    fullName: 'Almaz Kebede',
    tenantId: 't1',
    tenantName: 'Almaz Suq',
    currency: 'ETB',
    role: 'owner',
    permissions: permissions,
    branches: const [Branch(id: 'b1', name: 'ዋና ቅርንጫፍ', isDefault: true)],
  );
  return state;
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> open(WidgetTester tester, AppState state, Widget screen) async {
  tester.view.physicalSize = const Size(390 * 3, 1400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      home: screen,
      routes: {'/stock/count': (_) => const Scaffold(body: Text('counting'))},
    ),
  ));
  await settle(tester);
}

Future<void> press(WidgetTester tester, String key) async {
  final target = find.byKey(Key(key));
  await tester.ensureVisible(target);
  await tester.tap(target);
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
    chosenCalendar = null;
  });
  tearDown(() {
    currentLanguage = AppLanguage.en;
    chosenCalendar = null;
  });

  group('More', () {
    Future<void> openMore(WidgetTester tester, AppState state) async {
      tester.view.physicalSize = const Size(390 * 3, 2000 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(EstockApp(state: state));
      await settle(tester);
      await tester.tap(find.text('More'));
      await settle(tester);
    }

    testWidgets('an owner finds every job of running the shop', (tester) async {
      await openMore(tester, await signedIn(FakeServer({}), owner));
      for (final key in [
        'moreReports',
        'moreTeam',
        'moreBranches',
        'morePricing',
        'moreBusiness',
        'moreSubscription',
      ]) {
        expect(find.byKey(Key(key)), findsOneWidget, reason: key);
      }
    });

    testWidgets('a salesperson is not shown them', (tester) async {
      await openMore(tester, await signedIn(FakeServer({}), ['sale:create', 'sale:view']));
      expect(find.text('Running the shop'), findsNothing);
      expect(find.byKey(const Key('moreBusiness')), findsNothing);
    });
  });

  group('shop details', () {
    Map<String, dynamic> business() => {
          'id': 't1',
          'name': 'Almaz Suq',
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
          'reminder_lead_days': 1,
          'default_tax_rate': null,
          'status': 'trial',
        };

    testWidgets('are saved, with the tax as a share', (tester) async {
      final server = FakeServer({
        'GET /business': (_) => business(),
        'PATCH /business': (_) => business(),
      });
      final state = await signedIn(server, owner);
      await open(tester, state, const BusinessScreen());

      expect(find.text('Almaz Suq'), findsOneWidget);
      await tester.enterText(find.byKey(const Key('businessTin')), '0012345678');
      await tester.enterText(find.byKey(const Key('businessTax')), '15');
      await tester.enterText(find.byKey(const Key('businessDiscount')), '10');
      await tester.enterText(find.byKey(const Key('businessRemind')), '3');
      await press(tester, 'businessSave');

      final sent = server.bodyOf('PATCH', '/business');
      expect(sent['tin'], '0012345678');
      expect(sent['default_tax_rate'], '0.1500');
      expect(sent['max_discount_percent'], '0.1000');
      expect(sent['reminder_lead_days'], 3);
      expect(sent['address'], 'Merkato');
      expect(sent.containsKey('allow_negative_stock'), isFalse,
          reason: 'that one stays a deliberate step on the web');
    });

    testWidgets('a logo is picked, sent straight away, and can be taken off',
        (tester) async {
      const png = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3];
      BusinessScreen.pickPicture = () async => const PickedPicture(png, 'logo.png');
      addTearDown(() => BusinessScreen.pickPicture = () async => null);
      final server = FakeServer({
        'GET /business': (_) => business(),
        'POST /business/logo': (_) =>
            {...business(), 'logo_url': 'http://test/api/v1/public/files/l1'},
        'DELETE /business/logo': (_) => business(),
      });
      await open(tester, await signedIn(server, owner), const BusinessScreen());

      expect(find.text('Add logo'), findsOneWidget);
      await press(tester, 'businessLogoPick');

      final sent = server.last('POST', '/business/logo');
      expect(sent.headers['content-type'], startsWith('multipart/form-data'));
      expect(latin1.decode(sent.bodyBytes), contains('filename="logo.png"'));
      expect(sent.headers['X-App-Version'], isNotNull);
      expect(find.text('Change logo'), findsOneWidget,
          reason: 'the picture went up without pressing Save');
      expect(server.asked('PATCH', '/business'), isFalse);

      await press(tester, 'businessLogoRemove');
      expect(server.asked('DELETE', '/business/logo'), isTrue);
      expect(find.text('Add logo'), findsOneWidget);
    });

    testWidgets('somebody who may not change the shop cannot change its logo',
        (tester) async {
      final server = FakeServer({
        'GET /business': (_) =>
            {...business(), 'logo_url': 'http://test/api/v1/public/files/l1'},
      });
      await open(tester, await signedIn(server, ['business:view']), const BusinessScreen());

      expect(find.byKey(const Key('businessLogo')), findsOneWidget);
      expect(find.byKey(const Key('businessLogoPick')), findsNothing);
      expect(find.byKey(const Key('businessLogoRemove')), findsNothing);
    });

    testWidgets('a wrong tax is caught before anything is sent', (tester) async {
      final server = FakeServer({'GET /business': (_) => business()});
      await open(tester, await signedIn(server, owner), const BusinessScreen());

      await tester.enterText(find.byKey(const Key('businessTax')), '150');
      await press(tester, 'businessSave');

      expect(find.text('Type a number from 0 to 100'), findsOneWidget);
      expect(server.asked('PATCH', '/business'), isFalse);
    });

    testWidgets('only look, for somebody who may not change them', (tester) async {
      final server = FakeServer({'GET /business': (_) => business()});
      await open(tester, await signedIn(server, ['business:view']), const BusinessScreen());

      expect(find.text('Only the owner can change these.'), findsOneWidget);
      expect(find.byKey(const Key('businessSave')), findsNothing);
    });

    testWidgets('offline, there is a button to try again', (tester) async {
      final server = FakeServer({});
      await open(tester, await signedIn(server, owner), const BusinessScreen());

      expect(find.byKey(const Key('tryAgain')), findsOneWidget);
      await press(tester, 'tryAgain');
      expect(server.sent.where((r) => r.url.path.endsWith('/business')).length, 2);
    });
  });

  group('branches', () {
    final branches = [
      {'id': 'b1', 'name': 'ዋና ቅርንጫፍ', 'is_default': true, 'is_active': true},
      {'id': 'b2', 'name': 'Bole', 'address': 'Bole road', 'is_default': false, 'is_active': true},
    ];

    testWidgets('a new one is opened, then its shelves counted', (tester) async {
      final server = FakeServer({
        'GET /branches': (_) => branches,
        'POST /branches': (_) => {'id': 'b3', 'name': 'Piassa', 'is_default': false},
      });
      final state = await signedIn(server, owner);
      await open(tester, state, const BranchesScreen());

      expect(find.text('main'), findsOneWidget);
      await press(tester, 'addBranch');
      await tester.enterText(find.byKey(const Key('branchName')), 'Piassa');
      await tester.enterText(find.byKey(const Key('branchAddress')), 'Near the church');
      await press(tester, 'branchSave');

      expect(server.bodyOf('POST', '/branches'), {
        'name': 'Piassa',
        'phone': null,
        'address': 'Near the church',
      });
      expect(find.text('Piassa is open'), findsOneWidget);
      await press(tester, 'countNewBranch');
      expect(find.text('counting'), findsOneWidget);
    });

    testWidgets('one is closed after asking, and the main one cannot be',
        (tester) async {
      final server = FakeServer({
        'GET /branches': (_) => branches,
        'PATCH /branches/b2': (_) => {...branches[1], 'is_active': false},
      });
      await open(tester, await signedIn(server, owner), const BranchesScreen());

      await tester.tap(find.text('ዋና ቅርንጫፍ'));
      await settle(tester);
      expect(find.byKey(const Key('closeBranch')), findsNothing);
      await tester.tapAt(const Offset(10, 10));
      await settle(tester);

      await tester.tap(find.text('Bole'));
      await settle(tester);
      await press(tester, 'closeBranch');
      expect(find.text('Close Bole?'), findsOneWidget);
      await press(tester, 'closeBranchConfirm');

      expect(server.bodyOf('PATCH', '/branches/b2')['is_active'], isFalse);
    });
  });

  group('the price rule', () {
    test('is worked out the way the server works it out', () {
      expect(priceFor(100, basis: 'markup', percent: 25), 125);
      expect(priceFor(100, basis: 'margin', percent: 25)!.toStringAsFixed(2), '133.33');
      expect(priceFor(100, basis: 'markup', percent: 25, roundTo: 10), 130);
      expect(priceFor(100, basis: 'margin', percent: 100), isNull);
    });

    testWidgets('shows what the numbers mean, and is saved', (tester) async {
      final server = FakeServer({
        'GET /pricing-rules': (_) => [
              {'id': 'r1', 'scope': 'business', 'basis': 'margin', 'rate': '0.2000',
               'rounding_increment': '5.00', 'is_active': true},
              {'id': 'r2', 'scope': 'product', 'basis': 'markup', 'rate': '0.5',
               'is_active': true},
            ],
        'PUT /pricing-rules': (_) => {'id': 'r1', 'scope': 'business', 'basis': 'markup',
              'rate': '0.25', 'is_active': true},
      });
      await open(tester, await signedIn(server, owner), const PricingScreen());

      expect(find.text('Bought for 100.00 ETB: sells for 125.00 ETB'), findsOneWidget,
          reason: '100 / 0.8 = 125, already a multiple of 5');
      expect(find.textContaining('1 products or kinds'), findsOneWidget);

      await press(tester, 'basis-markup');
      await tester.enterText(find.byKey(const Key('pricingPercent')), '30');
      await press(tester, 'round-10');
      expect(find.text('Bought for 100.00 ETB: sells for 130.00 ETB'), findsOneWidget);

      await press(tester, 'pricingSave');
      expect(server.bodyOf('PUT', '/pricing-rules'), {
        'scope': 'business',
        'basis': 'markup',
        'rate': '0.3000',
        'rounding_increment': '10',
      });
    });
  });

  group('reports', () {
    test('this month and this year follow the Ethiopian calendar in Amharic', () {
      final today = DateTime(2026, 12, 2);
      expect(reportQuery('month', today), {'period': 'month'});
      currentLanguage = AppLanguage.am;
      expect(reportQuery('month', today),
          {'period': 'custom', 'date_from': '2026-11-10', 'date_to': '2026-12-02'},
          reason: 'ህዳር 1, 2019 is 10 November');
      expect(reportQuery('year', today),
          {'period': 'custom', 'date_from': '2026-09-11', 'date_to': '2026-12-02'},
          reason: 'መስከረም 1, 2019 is 11 September');
      expect(reportQuery('7d', today), {'period': '7d'});
    });

    testWidgets('show sales, profit, what sold most, stock and what is owed',
        (tester) async {
      await initializeDateFormatting('am');
      final server = FakeServer({
        'GET /reports/sales': (_) => {
              'summary': {
                'sale_count': 12,
                'items_sold': '30',
                'net_sales': '15400.00',
                'returns_value': '650.00',
                'discounts': '100.00',
                'gross_profit': '3200.00',
              },
              'by_payment_method': [
                {'method': 'cash', 'count': 9, 'total': '9400.00'},
                {'method': 'telebirr', 'count': 3, 'total': '6000.00'},
              ],
              'by_day': [
                {'date': '2026-12-01', 'sale_count': 5, 'total': '7000.00'},
                {'date': '2026-12-02', 'sale_count': 7, 'total': '8400.00'},
              ],
            },
        'GET /reports/products': (_) => {
              'products': [
                {'name': 'Teff flour 25kg', 'quantity_sold': '8', 'revenue': '9600.00'},
              ],
            },
        'GET /reports/inventory': (_) => {
              'value_at_cost': '250000.00',
              'potential_sales_value': '320000.00',
              'product_count': 40,
              'low_stock_count': 3,
            },
        'GET /reports/credit': (_) => {
              'summary': {
                'total_outstanding': '8200.00',
                'overdue': '8200.00',
                'due_within_7_days': '0.00',
                'party_count': 2,
              },
            },
      });
      final state = await signedIn(server, owner);
      await open(tester, state, ReportsScreen(today: DateTime(2026, 12, 2)));

      expect(find.text('15,400.00 ETB'), findsOneWidget);
      expect(find.text('3,200.00 ETB'), findsOneWidget);
      expect(find.text('Came back: 650.00 ETB'), findsOneWidget,
          reason: 'profit is after returns, so the returns are shown');
      expect(find.text('Teff flour 25kg'), findsOneWidget);
      expect(find.text('250,000.00 ETB'), findsOneWidget);
      expect(find.text('8,200.00 ETB'), findsNWidgets(2));
      expect(server.last('GET', '/reports/sales').url.queryParameters['period'], 'today');

      await press(tester, 'period-month');
      expect(server.last('GET', '/reports/sales').url.queryParameters['period'], 'month');
    });

    testWidgets('only the parts somebody may see are asked for', (tester) async {
      final server = FakeServer({
        'GET /reports/inventory': (_) => {
              'value_at_cost': null,
              'potential_sales_value': '320000.00',
              'product_count': 40,
              'low_stock_count': 0,
            },
      });
      await open(tester, await signedIn(server, ['report:inventory']), const ReportsScreen());

      expect(server.asked('GET', '/reports/sales'), isFalse);
      expect(server.asked('GET', '/reports/credit'), isFalse);
      expect(find.text('WORTH, AT SELLING PRICE'), findsOneWidget,
          reason: 'no cost to somebody who may not see costs');
    });
  });

  group('subscription', () {
    testWidgets('says the trial, what is owed, the bills and the limits',
        (tester) async {
      final server = FakeServer({
        'GET /subscription': (_) => {
              'tenant_status': 'trial',
              'trial_ends_on': '2026-12-08',
              'days_remaining': 6,
              'read_only': false,
              'message': 'Your trial ends in 6 days.',
              'limits': [
                {'name': 'branches', 'used': 1, 'allowed': 1},
                {'name': 'products', 'used': 40, 'allowed': null},
              ],
              'billing': {
                'paid_until': null,
                'balance_due': '500.00',
                'unpaid_count': 1,
                'currency': 'ETB',
                'invoices': [
                  {'number': 'INV-1', 'status': 'open', 'amount': '500.00',
                   'period_start': '2026-12-01', 'period_end': '2026-12-31',
                   'issued_at': '2026-12-01T08:00:00Z'},
                  {'number': 'INV-2', 'status': 'draft', 'amount': '500.00',
                   'period_start': '2027-01-01', 'period_end': '2027-01-31',
                   'issued_at': null},
                ],
              },
            },
      });
      await open(tester, await signedIn(server, owner), const SubscriptionScreen());

      expect(find.text('On trial'), findsOneWidget);
      expect(find.text('Your trial ends in 6 days.'), findsOneWidget);
      expect(find.text('To pay: 500.00 ETB'), findsOneWidget);
      expect(find.text('1 of 1'), findsOneWidget);
      expect(find.text('40 · no limit'), findsOneWidget);
      expect(find.byKey(const Key('bill-INV-1')), findsOneWidget);
      expect(find.byKey(const Key('bill-INV-2')), findsNothing,
          reason: 'a bill not yet sent is not shown');
    });
  });
}
