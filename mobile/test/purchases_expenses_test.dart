import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/expense_form_screen.dart';
import 'package:estock_mobile/screens/expenses_screen.dart';
import 'package:estock_mobile/screens/purchases_screen.dart';
import 'package:estock_mobile/widgets/nav_bar.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _purchase(String id, String number, String? supplier,
        {String total = '12000.00', String owed = '0.00'}) =>
    {
      'id': id,
      'number': number,
      'supplier_id': supplier == null ? null : 'sup-$id',
      'supplier_name': supplier,
      'branch_id': 'b1',
      'branch_name': 'Merkato Main',
      'received_by_name': 'Tigist Bekele',
      'status': 'received',
      'received_at': '2026-12-10T09:00:00Z',
      'goods_total': total,
      'transport_cost': '0.00',
      'other_costs': '0.00',
      'total_amount': total,
      'amount_paid': total,
      'balance_due': owed,
      'currency': 'ETB',
      'cost_allocation_method': 'by_value',
      'supplier_invoice_ref': 'INV-77',
      'note': null,
      'lines': [
        {
          'id': 'l-$id',
          'product_id': 'p1',
          'variant_id': 'v1',
          'description': 'Sugar 50kg',
          'quantity': '4',
          'pack_name': null,
          'units_per_pack': '1',
          'unit_cost': '3000.00',
          'allocated_cost': '0.00',
          'line_total': '12000.00',
        },
      ],
    };

Map<String, dynamic> _expense(String id, String number, String category,
        String amount,
        {String by = 'u1', String status = 'recorded', String? paidTo}) =>
    {
      'id': id,
      'number': number,
      'branch_id': 'b1',
      'branch_name': 'Merkato Main',
      'category': category,
      'amount': amount,
      'currency': 'ETB',
      'spent_on': '2026-12-15',
      'payment_method': 'cash',
      'paid_to': paidTo,
      'note': null,
      'status': status,
      'recorded_by_id': by,
      'recorded_by_name': by == 'u1' ? 'Tigist Bekele' : 'Selam Haile',
      'recorded_at': '2026-12-15T08:00:00Z',
      'voided_at': null,
      'voided_by_name': null,
      'void_reason': null,
    };

/// The server's purchases and expenses, holding what the phone changes.
class MoneyServer {
  final purchases = <Map<String, dynamic>>[
    _purchase('pu-2', 'P-2026-000002', 'Mesfin Wholesale', owed: '2000.00'),
    _purchase('pu-1', 'P-2026-000001', null),
  ];
  final expenses = <Map<String, dynamic>>[
    _expense('e-2', 'E-2026-000002', 'rent', '5000.00', paidTo: 'Ato Kebede'),
    _expense('e-1', 'E-2026-000001', 'tea_food', '85.00', by: 'u2'),
  ];
  final asked = <Uri>[];
  final done = <(String, String, Object?)>[];

  Future<http.Response> handle(http.Request request) async {
    asked.add(request.url);
    final path = request.url.path.replaceFirst('/api/v1', '');
    final query = request.url.queryParameters;
    final Object? sent = request.body.isEmpty ? null : jsonDecode(request.body);
    if (request.method != 'GET') done.add((request.method, path, sent));

    dynamic body;
    var status = 200;
    if (path == '/purchases' && request.method == 'GET') {
      final q = (query['q'] ?? '').toLowerCase();
      final rows = purchases
          .where((p) =>
              q.isEmpty ||
              '${p['number']}'.toLowerCase().contains(q) ||
              '${p['supplier_name']}'.toLowerCase().contains(q))
          .toList();
      body = {'items': rows, 'total': rows.length, 'limit': 100, 'offset': 0};
    } else if (path == '/expenses' && request.method == 'GET') {
      final live = expenses.where((e) => e['status'] == 'recorded');
      final total = live.fold<double>(
          0, (sum, e) => sum + double.parse('${e['amount']}'));
      body = {
        'items': expenses,
        'total': expenses.length,
        'limit': 200,
        'offset': 0,
        'total_amount': total.toStringAsFixed(2),
      };
    } else if (path == '/expenses' && request.method == 'POST') {
      final data = Map<String, dynamic>.from(sent! as Map);
      final created = _expense('e-new', 'E-2026-000003', '${data['category']}',
          double.parse('${data['amount']}').toStringAsFixed(2),
          paidTo: data['paid_to'] as String?);
      expenses.insert(0, created);
      body = created;
      status = 201;
    } else if (path.startsWith('/expenses/') && path.endsWith('/void')) {
      final id = path.split('/')[2];
      final expense = expenses.firstWhere((e) => e['id'] == id);
      expense['status'] = 'voided';
      expense['void_reason'] = (sent! as Map)['reason'];
      expense['voided_by_name'] = 'Tigist Bekele';
      body = expense;
    } else if (path == '/reports/expenses') {
      body = {
        'period': {'start': '2026-12-01', 'end': '2026-12-16'},
        'currency': 'ETB',
        'count': 2,
        'total': '5085.00',
        'by_category': [
          {'category': 'rent', 'count': 1, 'total': '5000.00'},
          {'category': 'tea_food', 'count': 1, 'total': '85.00'},
        ],
        'by_branch': [
          {'branch_id': 'b1', 'branch_name': 'Merkato Main', 'count': 2, 'total': '5085.00'},
        ],
        'by_person': [
          {'user_id': 'u1', 'name': 'Tigist Bekele', 'count': 1, 'total': '5000.00'},
          {'user_id': 'u2', 'name': 'Selam Haile', 'count': 1, 'total': '85.00'},
        ],
        'by_payment_method': [
          {'method': 'cash', 'count': 2, 'total': '5085.00'},
        ],
        'basis': '',
      };
    } else {
      throw http.ClientException('not mocked: $path');
    }
    return http.Response.bytes(
      utf8.encode(jsonEncode(body)),
      status,
      headers: {'content-type': 'application/json; charset=utf-8'},
    );
  }
}

const _owner = [
  'purchase:view',
  'purchase:create',
  'stock:receive',
  'stock:view',
  'cost:view',
  'supplier:view',
  'expense:view',
  'expense:create',
];

/// What a salesperson has: they write expenses down, and see only theirs.
const _seller = ['sale:view', 'sale:create', 'stock:view', 'expense:create'];

Future<AppState> signedIn(MoneyServer server,
    {List<String> permissions = _owner, String userId = 'u1'}) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(
      baseUrl: 'http://test/api/v1',
      httpClient: MockClient(server.handle),
    ),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = UserSession(
    userId: userId,
    fullName: 'Tigist Bekele',
    tenantId: 't1',
    tenantName: 'Merkato Wholesale',
    currency: 'ETB',
    role: 'owner',
    permissions: permissions,
    branches: const [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)],
  );
  return state;
}

void phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> open(WidgetTester tester, AppState state, Widget screen) async {
  phone(tester);
  await tester.pumpWidget(
    AppScope(state: state, child: MaterialApp(home: screen)),
  );
  await settle(tester);
}

Future<void> openFromMore(WidgetTester tester, AppState state, Key entry) async {
  phone(tester);
  await tester.pumpWidget(EstockApp(state: state));
  await tester.pump();
  await tester.tap(find.descendant(
    of: find.byType(EstockNavBar),
    matching: find.text('More'),
  ));
  await settle(tester);
  await tester.scrollUntilVisible(
    find.byKey(entry),
    200,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.tap(find.byKey(entry));
  await settle(tester);
}

/// Type into the field with [key], scrolling the form to it first.
Future<void> typeInto(WidgetTester tester, Key key, String text) async {
  await tester.scrollUntilVisible(
    find.byKey(key),
    120,
    scrollable: find.byType(Scrollable).first,
  );
  await tester.enterText(find.byKey(key), text);
  await tester.pump();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  group('purchases', () {
    testWidgets('are on the More tab, each with its number and supplier',
        (tester) async {
      final server = MoneyServer();
      await openFromMore(tester, await signedIn(server), const Key('morePurchases'));

      expect(find.byType(PurchasesScreen), findsOneWidget);
      expect(find.text('Mesfin Wholesale'), findsOneWidget);
      expect(find.text('No supplier'), findsOneWidget);
      expect(find.textContaining('P-2026-000002'), findsOneWidget);
      expect(find.textContaining('2,000.00 still owed'), findsOneWidget);
      // Saving a new one is one tap away.
      expect(find.byKey(const Key('purchaseNew')), findsOneWidget);
    });

    testWidgets('are found by number or supplier', (tester) async {
      final server = MoneyServer();
      await open(tester, await signedIn(server), const PurchasesScreen());

      await tester.enterText(find.byKey(const Key('purchaseSearch')), 'mesfin');
      await tester.pump(const Duration(milliseconds: 400));
      await settle(tester);

      expect(server.asked.last.queryParameters['q'], 'mesfin');
      expect(find.text('Mesfin Wholesale'), findsOneWidget);
      expect(find.text('No supplier'), findsNothing);
    });

    testWidgets('open to what was bought and what is still owed', (tester) async {
      final server = MoneyServer();
      await open(tester, await signedIn(server), const PurchasesScreen());

      await tester.tap(find.text('Mesfin Wholesale'));
      await settle(tester);

      expect(find.byType(PurchaseDetailScreen), findsOneWidget);
      expect(find.text('P-2026-000002'), findsOneWidget);
      expect(find.text('Sugar 50kg'), findsOneWidget);
      expect(find.text('Their invoice: INV-77'), findsOneWidget);
      expect(find.text('2,000.00 ETB'), findsOneWidget);
    });

    testWidgets('without cost access, say why the list is not shown',
        (tester) async {
      final server = MoneyServer();
      final state = await signedIn(server,
          permissions: const ['purchase:create', 'stock:receive', 'stock:view']);
      await open(tester, state, const PurchasesScreen());

      expect(find.text('You can record purchases, but not see their costs.'),
          findsOneWidget);
      expect(server.asked.where((uri) => uri.path.endsWith('/purchases')), isEmpty);
      expect(find.byKey(const Key('purchaseNew')), findsOneWidget);
    });
  });

  group('expenses', () {
    testWidgets('the owner sees where the money went, by what and by whom',
        (tester) async {
      final server = MoneyServer();
      await openFromMore(tester, await signedIn(server), const Key('moreExpenses'));

      expect(find.byType(ExpensesScreen), findsOneWidget);
      expect(find.text('5,085.00 ETB'), findsOneWidget);
      expect(find.text('Where the money went'), findsOneWidget);
      expect(find.text('Rent'), findsWidgets);
      expect(find.text('Who spent it'), findsOneWidget);
      expect(find.text('Every expense'), findsOneWidget);
      expect(server.asked.any((uri) => uri.path.endsWith('/reports/expenses')), isTrue);
    });

    testWidgets('a salesperson sees only what they wrote down, with no totals',
        (tester) async {
      final server = MoneyServer();
      final state = await signedIn(server, permissions: _seller, userId: 'u2');
      await openFromMore(tester, state, const Key('moreExpenses'));

      expect(find.text('What you wrote down'), findsOneWidget);
      expect(find.text('Where the money went'), findsNothing);
      expect(server.asked.any((uri) => uri.path.endsWith('/reports/expenses')), isFalse);
      expect(find.byKey(const Key('expenseAdd')), findsOneWidget);
    });

    testWidgets('writing one down sends what it was for, how much and today',
        (tester) async {
      final server = MoneyServer();
      await open(tester, await signedIn(server), const ExpensesScreen());

      await tester.tap(find.byKey(const Key('expenseAdd')));
      await settle(tester);
      expect(find.byType(ExpenseFormScreen), findsOneWidget);

      // Nothing to save until it says what for and how much.
      FilledButton save() =>
          tester.widget<FilledButton>(find.byKey(const Key('expenseSave')));
      expect(save().onPressed, isNull);
      expect(find.text('Choose what the money was for'), findsOneWidget);

      await tester.tap(find.byKey(const Key('expenseCategory-transport')));
      await typeInto(tester, const Key('expenseAmount'), '350');
      await typeInto(tester, const Key('expensePaidTo'), 'Porter');
      expect(save().onPressed, isNotNull);

      await tester.tap(find.byKey(const Key('expenseSave')));
      await settle(tester);

      final (method, path, sent) = server.done.last;
      expect('$method $path', 'POST /expenses');
      final body = sent! as Map;
      expect(body['category'], 'transport');
      expect(body['amount'], '350');
      expect(body['payment_method'], 'cash');
      expect(body['paid_to'], 'Porter');
      // Today is left to the server, whose clock is the shop's.
      expect(body.containsKey('spent_on'), isFalse);
      expect(body['idempotency_key'], isNotEmpty);

      // Back on the list, which says what was saved and shows it.
      expect(find.byType(ExpensesScreen), findsOneWidget);
      expect(find.textContaining('E-2026-000003 saved'), findsOneWidget);
    });

    testWidgets('yesterday is sent as a day; other needs a word on what it was',
        (tester) async {
      final server = MoneyServer();
      await open(tester, await signedIn(server), const ExpensesScreen());
      await tester.tap(find.byKey(const Key('expenseAdd')));
      await settle(tester);

      await tester.tap(find.byKey(const Key('expenseCategory-other')));
      await typeInto(tester, const Key('expenseAmount'), '120');
      expect(find.text('Write what this expense was for'), findsOneWidget);
      expect(
        tester.widget<FilledButton>(find.byKey(const Key('expenseSave'))).onPressed,
        isNull,
      );

      await typeInto(tester, const Key('expenseNote'), 'Night guard');
      await tester.scrollUntilVisible(
        find.text('Yesterday'),
        -120,
        scrollable: find.byType(Scrollable).first,
      );
      await tester.tap(find.text('Yesterday'));
      await tester.pump();
      await tester.tap(find.byKey(const Key('expenseSave')));
      await settle(tester);

      final body = server.done.last.$3! as Map;
      final now = DateTime.now();
      final yesterday = DateTime(now.year, now.month, now.day - 1);
      expect(body['spent_on'], yesterday.toIso8601String().substring(0, 10));
      expect(body['note'], 'Night guard');
    });

    testWidgets('a mistake is cancelled with a reason', (tester) async {
      final server = MoneyServer();
      await open(tester, await signedIn(server), const ExpensesScreen());

      await tester.tap(find.byKey(const Key('expense-e-2')));
      await settle(tester);
      await tester.tap(find.byKey(const Key('expenseCancel')));
      await settle(tester);
      await tester.enterText(find.byType(TextField).last, 'Paid twice');
      await tester.pump();
      await tester.tap(find.text('Cancel it'));
      await settle(tester);

      final (method, path, sent) = server.done.last;
      expect('$method $path', 'POST /expenses/e-2/void');
      expect((sent! as Map)['reason'], 'Paid twice');
      expect(find.text('E-2026-000002 is cancelled.'), findsOneWidget);
      expect(find.text('Cancelled'), findsOneWidget);
    });

    testWidgets('someone else\'s expense cannot be cancelled by a salesperson',
        (tester) async {
      final server = MoneyServer();
      final state = await signedIn(server, permissions: _seller, userId: 'u2');
      await open(tester, state, const ExpensesScreen());

      // e-2 was written down by the owner (u1).
      await tester.tap(find.byKey(const Key('expense-e-2')));
      await settle(tester);
      expect(find.byKey(const Key('expenseCancel')), findsNothing);
    });

    testWidgets('reads in Amharic', (tester) async {
      await initializeDateFormatting('am');
      final server = MoneyServer();
      final state = await signedIn(server);
      await state.setLanguage(AppLanguage.am);
      await open(tester, state, const ExpensesScreen());

      expect(find.text('ወጪዎች'), findsOneWidget);
      expect(find.text('ኪራይ'), findsWidgets);
      await tester.tap(find.byKey(const Key('expenseAdd')));
      await settle(tester);
      expect(find.text('ወጪ ይመዝግቡ'), findsOneWidget);
      expect(find.text('ገንዘቡ ለምን ወጣ?'), findsOneWidget);
    });
  });
}
