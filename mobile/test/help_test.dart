import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/customer_form_screen.dart';
import 'package:estock_mobile/screens/stock_adjust_screen.dart';
import 'package:estock_mobile/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

Future<AppState> signedIn(List<String> permissions) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: FakeServer({}).client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = UserSession(
    userId: 'u1',
    fullName: 'Almaz Kebede',
    tenantId: 't1',
    tenantName: 'Almaz Suq',
    currency: 'ETB',
    role: 'owner',
    permissions: permissions,
    branches: const [Branch(id: 'b1', name: 'Main', isDefault: true)],
  );
  return state;
}

Future<void> open(WidgetTester tester, AppState state, Widget screen) async {
  tester.view.physicalSize = const Size(390 * 3, 1600 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(state: state, child: MaterialApp(home: screen)));
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  test('every idea is explained in two or three short sentences, in both languages', () {
    for (final language in AppLanguage.values) {
      currentLanguage = language;
      for (final topic in HelpTopic.values) {
        final (title, sentences) = helpFor(topic);
        expect(title, isNotEmpty);
        expect(sentences.length, inInclusiveRange(2, 3), reason: '$topic');
        for (final sentence in sentences) {
          expect(sentence.split(RegExp(r'\s+')).length, lessThanOrEqualTo(12),
              reason: sentence);
        }
      }
    }
  });

  testWidgets('a help sheet opens, and closes with one tap', (tester) async {
    await tester.pumpWidget(MaterialApp(
      home: Scaffold(body: Center(child: HelpLink(HelpTopic.paymentSlip))),
    ));
    await tester.tap(find.text('What is this?'));
    await tester.pumpAndSettle();
    expect(find.text('Proof of payment'), findsOneWidget);
    expect(find.textContaining('Telebirr receipt'), findsOneWidget);

    await tester.tap(find.text('Got it'));
    await tester.pumpAndSettle();
    expect(find.text('Proof of payment'), findsNothing);
  });

  testWidgets('writing goods off explains what a write-off is', (tester) async {
    await open(tester, await signedIn(['stock:adjust', 'stock:view']),
        const StockAdjustScreen());
    await tester.tap(find.byKey(const Key('helpButton-writeOff')));
    await tester.pumpAndSettle();
    expect(find.text('Taking goods off as a loss'), findsOneWidget);
  });

  testWidgets('the credit limit is explained where it is set', (tester) async {
    await open(tester, await signedIn(['customer:manage', 'credit:limit_override']),
        const CustomerFormScreen(name: 'Hana Tesfaye'));
    await tester.tap(find.text('More details'));
    await tester.pump();
    final link = find.byKey(const Key('helpLink-creditLimit'));
    await tester.ensureVisible(link);
    await tester.tap(link);
    await tester.pumpAndSettle();
    expect(find.text('This is the most a customer may owe you.'), findsOneWidget);
  });
}
