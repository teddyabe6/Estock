import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/end_of_day_screen.dart';
import 'package:estock_mobile/screens/more_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

Map<String, dynamic> _way(String method,
        {String sales = '0.00',
        String debts = '0.00',
        String expenses = '0.00',
        required String moneyIn,
        String moneyOut = '0.00',
        required String net}) =>
    {
      'method': method,
      'sales': sales,
      'debts': debts,
      'refunds': '0.00',
      'suppliers': '0.00',
      'expenses': expenses,
      'money_in': moneyIn,
      'money_out': moneyOut,
      'net': net,
    };

/// The server's answer for a busy day at one branch.
Map<String, dynamic> _day({Map<String, dynamic>? count}) => {
      'day': '2026-12-18',
      'today': '2026-12-18',
      'currency': 'ETB',
      'branch_id': 'b1',
      'branch_name': 'Merkato Main',
      'branches': null,
      'methods': [
        _way('cash',
            sales: '270.00',
            expenses: '25.00',
            moneyIn: '270.00',
            moneyOut: '25.00',
            net: '245.00'),
        _way('telebirr', sales: '60.00', debts: '50.00', moneyIn: '110.00', net: '110.00'),
        _way('card', moneyIn: '0.00', net: '0.00'),
      ],
      'totals': _way('all', moneyIn: '380.00', moneyOut: '25.00', net: '355.00'),
      'cash_in': '270.00',
      'cash_out': '25.00',
      'usual_float': '500.00',
      'count': count,
    };

Future<(AppState, List<(String, Object?)>)> _signedIn(
    {List<String> permissions = const ['report:sales']}) async {
  final prefs = await SharedPreferences.getInstance();
  final asked = <(String, Object?)>[];
  final client = MockClient((request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    if (path == '/reports/cash-day/count' && request.method == 'PUT') {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      asked.add(('PUT', body));
      final counted = double.parse(body['counted'] as String);
      final expected = double.parse(body['opening_float'] as String) + 245;
      return http.Response(
        jsonEncode(_day(count: {
          'opening_float': body['opening_float'],
          'cash_in': '270.00',
          'cash_out': '25.00',
          'expected': expected.toStringAsFixed(2),
          'counted': counted.toStringAsFixed(2),
          'difference': (counted - expected).toStringAsFixed(2),
          'note': body['note'],
          'counted_by_name': 'Tigist Bekele',
          'counted_at': '2026-12-18T15:30:00Z',
        })),
        200,
        headers: {'content-type': 'application/json'},
      );
    }
    if (path == '/reports/cash-day') {
      asked.add(('GET', request.url.queryParameters));
      return http.Response(jsonEncode(_day()), 200,
          headers: {'content-type': 'application/json'});
    }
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
    tenantId: 't1',
    tenantName: 'Merkato Wholesale',
    currency: 'ETB',
    role: 'owner',
    permissions: permissions,
    branches: const [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)],
  );
  return (state, asked);
}

Future<void> _open(WidgetTester tester, AppState state, Widget screen) async {
  await tester.pumpWidget(AppScope(state: state, child: MaterialApp(home: screen)));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets('says what should be in the drawer, and keeps the count',
      (tester) async {
    final (state, asked) = await _signedIn();
    await _open(tester, state, const EndOfDayScreen());

    // The one branch is the drawer, asked for by name.
    final (_, query) = asked.first;
    expect((query as Map)['branch_id'], 'b1');
    // 500 in the drawer this morning, 270 cash in, 25 out.
    expect(find.text('745.00 ETB'), findsOneWidget);
    expect(find.textContaining('Debts paid back: 50.00 ETB'), findsOneWidget);
    expect(find.textContaining('Expenses: − 25.00 ETB'), findsOneWidget);
    // A way with no money that day is left off.
    expect(find.byKey(const Key('cashWay-card')), findsNothing);

    await tester.enterText(find.byKey(const Key('cashCounted')), '740');
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('cashSave')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('cashSave')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    final (method, body) = asked.last;
    expect(method, 'PUT');
    expect(body, {
      'day': '2026-12-18',
      'branch_id': 'b1',
      'opening_float': '500.00',
      'counted': '740.00',
    });
    expect(find.textContaining('5.00 ETB short.'), findsOneWidget);
    expect(find.text('Count again'), findsOneWidget);
  });

  testWidgets('a different float changes what should be there', (tester) async {
    final (state, _) = await _signedIn();
    await _open(tester, state, const EndOfDayScreen());

    await tester.enterText(find.byKey(const Key('cashFloat')), '1000');
    await tester.pump();

    expect(find.text('1,245.00 ETB'), findsOneWidget);
  });

  testWidgets('is in More for whoever sees the day\'s money, and only them',
      (tester) async {
    final (owner, _) = await _signedIn();
    await _open(tester, owner, const Scaffold(body: MoreScreen()));
    expect(find.byKey(const Key('moreEndOfDay')), findsOneWidget);

    final (seller, _) = await _signedIn(permissions: const ['sale:create']);
    await _open(tester, seller, const Scaffold(body: MoreScreen()));
    expect(find.byKey(const Key('moreEndOfDay')), findsNothing);
  });
}
