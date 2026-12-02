import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/calendar.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/core/theme.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/reports_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

const everything = [
  'sale:create', 'sale:view', 'stock:view', 'stock:receive', 'stock:count',
  'stock:adjust', 'stock:transfer', 'shop:view', 'credit:view', 'product:view',
  'product:manage', 'customer:view', 'supplier:view', 'business:view',
  'business:manage', 'branch:view', 'branch:manage', 'user:view', 'user:manage',
  'pricing:manage', 'report:sales', 'report:inventory', 'report:credit',
];

Future<AppState> owner(FakeServer server) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = const UserSession(
    userId: 'u1',
    fullName: 'ትዕግስት በቀለ',
    tenantId: 't1',
    tenantName: 'መርካቶ ጅምላ ንግድ',
    currency: 'ETB',
    role: 'owner',
    permissions: everything,
    branches: [
      Branch(id: 'b1', name: 'መርካቶ ዋና ቅርንጫፍ', isDefault: true),
      Branch(id: 'b2', name: 'ቦሌ ቅርንጫፍ'),
    ],
  );
  return state;
}

/// A small phone, the kind most shop workers have.
void smallPhone(WidgetTester tester, {double height = 740}) {
  tester.view.physicalSize = Size(360 * 3, height * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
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

  test('small text is 15% bigger in Amharic, and only small text', () {
    final english = EstockTheme.light().textTheme;
    final amharic = EstockTheme.light(amharic: true).textTheme;
    expect(amharic.labelSmall!.fontSize, closeTo(english.labelSmall!.fontSize! * 1.15, 0.01));
    expect(amharic.bodySmall!.fontSize, closeTo(english.bodySmall!.fontSize! * 1.15, 0.01));
    expect(amharic.bodyMedium!.fontSize, english.bodyMedium!.fontSize);
    expect(amharic.titleLarge!.fontSize, english.titleLarge!.fontSize);
    for (final style in [
      amharic.labelSmall,
      amharic.labelMedium,
      amharic.bodySmall,
    ]) {
      expect(style!.fontSize, greaterThanOrEqualTo(13));
    }
  });

  testWidgets('every tab fits a small phone in Amharic', (tester) async {
    await initializeDateFormatting('am');
    final state = await owner(FakeServer({}));
    await state.setLanguage(AppLanguage.am);
    smallPhone(tester);

    await tester.pumpWidget(EstockApp(state: state));
    await settle(tester);
    expect(tester.takeException(), isNull, reason: 'home');

    for (final tab in ['ሽያጭ', 'ክምችት', 'ሱቅ', 'ተጨማሪ', 'መነሻ']) {
      await tester.tap(find.text(tab).last);
      await settle(tester);
      expect(tester.takeException(), isNull, reason: tab);
    }
  });

  testWidgets('reports fit a small phone in Amharic, with big numbers',
      (tester) async {
    await initializeDateFormatting('am');
    currentLanguage = AppLanguage.am;
    final server = FakeServer({
      'GET /reports/sales': (_) => {
            'summary': {
              'sale_count': 1250,
              'items_sold': '30500',
              'net_sales': '12345678.90',
              'discounts': '45000.00',
              'gross_profit': '2345678.10',
            },
            'by_payment_method': [
              {'method': 'cash', 'count': 900, 'total': '9400000.00'},
              {'method': 'bank_transfer', 'count': 350, 'total': '2945678.90'},
            ],
            'by_day': [
              {'date': '2026-12-01', 'sale_count': 50, 'total': '700000.00'},
              {'date': '2026-12-02', 'sale_count': 70, 'total': '840000.00'},
            ],
          },
      'GET /reports/products': (_) => {
            'products': [
              {'name': 'የጤፍ ዱቄት 25 ኪሎ ግራም ማሸጊያ ነጭ ማኛ', 'quantity_sold': '800',
               'revenue': '960000.00'},
            ],
          },
      'GET /reports/inventory': (_) => {
            'value_at_cost': '25000000.00',
            'potential_sales_value': '32000000.00',
            'product_count': 400,
            'low_stock_count': 30,
          },
      'GET /reports/credit': (_) => {
            'summary': {
              'total_outstanding': '820000.00',
              'overdue': '120000.00',
              'due_within_7_days': '45000.00',
              'party_count': 42,
            },
          },
    });
    final state = await owner(server);
    smallPhone(tester, height: 2200);
    await tester.pumpWidget(AppScope(
      state: state,
      child: MaterialApp(
        theme: EstockTheme.light(amharic: true),
        home: ReportsScreen(today: DateTime(2026, 12, 2)),
      ),
    ));
    await settle(tester);

    expect(find.text('12,345,678.90 ብር'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
