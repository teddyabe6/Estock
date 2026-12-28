import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/about.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/more_screen.dart';
import 'package:estock_mobile/screens/sign_in_screen.dart';
import 'package:estock_mobile/screens/stock_adjust_screen.dart';
import 'package:estock_mobile/widgets/common.dart';
import 'package:estock_mobile/widgets/getting_started.dart';
import 'package:estock_mobile/widgets/guide_link.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

const _links = {
  'guide': 'https://suqe.et/guide',
  'privacy': 'https://suqe.et/privacy',
  'terms': 'https://suqe.et/terms',
};

/// Somebody signed in to a shop, on a phone that knows where the guide is —
/// or, with [guide] false, on one whose server has not said.
Future<AppState> _state({bool guide = true}) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: FakeServer({}).client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.about = About.fromJson({'links': guide ? _links : const {}});
  state.session = const UserSession(
    userId: 'u1',
    fullName: 'Almaz Kebede',
    tenantId: 't1',
    tenantName: 'Almaz Suq',
    currency: 'ETB',
    role: 'owner',
    permissions: ['business:manage', 'product:manage', 'stock:adjust', 'sale:create'],
    branches: [Branch(id: 'b1', name: 'Main', isDefault: true)],
  );
  return state;
}

/// Every address the app hands to the phone to open, from now on.
List<String> _opened(WidgetTester tester) {
  final opened = <String>[];
  const channel = MethodChannel('plugins.flutter.io/url_launcher');
  tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
    if (call.method == 'launch') opened.add((call.arguments as Map)['url'] as String);
    return true;
  });
  addTearDown(() =>
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
  return opened;
}

Future<void> _show(WidgetTester tester, AppState state, Widget screen) async {
  tester.view.physicalSize = const Size(390 * 3, 2600 * 3);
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

  test('the guide is asked for in the language of the app', () {
    expect(guidePage('https://suqe.et/guide').toString(), 'https://suqe.et/guide?lang=en');
    currentLanguage = AppLanguage.am;
    expect(guidePage('https://suqe.et/guide', 'sell').toString(),
        'https://suqe.et/guide/sell?lang=am');
    // An address with a slash on the end still gives one slash, not two.
    expect(guidePage('https://suqe.et/guide/', 'sell').path, '/guide/sell');
  });

  test('where the guide is is kept with the rest, for a start with no connection', () {
    final about = About.fromJson({'links': _links});
    expect(About.fromJson(about.toJson()).guideUrl, 'https://suqe.et/guide');
    // A server from before there was a guide says nothing about one.
    expect(About.fromJson({'links': const {}}).guideUrl, isNull);
  });

  testWidgets('More opens it, first under Help', (tester) async {
    final opened = _opened(tester);
    await _show(tester, await _state(), const Scaffold(body: MoreScreen()));
    final guide = find.byKey(const Key('moreGuide'));
    expect(tester.getTopLeft(guide).dy,
        lessThan(tester.getTopLeft(find.byKey(const Key('morePrivacy'))).dy));
    await tester.tap(guide);
    await tester.pump();
    expect(opened, ['https://suqe.et/guide?lang=en']);

    // The other pages of the web app open in the app's language too.
    currentLanguage = AppLanguage.am;
    await tester.tap(find.byKey(const Key('morePrivacy')));
    await tester.pump();
    expect(opened.last, 'https://suqe.et/privacy?lang=am');
  });

  testWidgets('it is on the sign-in page, for somebody with no shop yet', (tester) async {
    final opened = _opened(tester);
    currentLanguage = AppLanguage.am;
    await _show(tester, await _state(), const SignInScreen());
    await tester.tap(find.descendant(
      of: find.byKey(const Key('signInGuide')),
      matching: find.text('የአጠቃቀም መመሪያ'),
    ));
    await tester.pump();
    expect(opened, ['https://suqe.et/guide?lang=am']);
  });

  testWidgets('a screen that needs more words opens its own topic', (tester) async {
    final opened = _opened(tester);
    await _show(tester, await _state(), const Scaffold(body: GuideLink(topic: 'payment-check')));
    await tester.tap(find.text('Read more in the guide'));
    await tester.pump();
    expect(opened, ['https://suqe.et/guide/payment-check?lang=en']);
  });

  testWidgets('it is under the first steps of a new shop', (tester) async {
    final opened = _opened(tester);
    await _show(
      tester,
      await _state(),
      const Scaffold(
        body: SingleChildScrollView(child: GettingStartedCard(setup: [], onHome: true)),
      ),
    );
    await tester.tap(find.descendant(
      of: find.byKey(const Key('gettingStartedGuide')),
      matching: find.text('How to use Suqe'),
    ));
    await tester.pump();
    expect(opened, ['https://suqe.et/guide?lang=en']);
  });

  testWidgets('a short help sheet leads to the page that says more', (tester) async {
    final opened = _opened(tester);
    await _show(tester, await _state(), const StockAdjustScreen());
    await tester.tap(find.byKey(const Key('helpButton-writeOff')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('helpMore')));
    await tester.pump();
    expect(opened, ['https://suqe.et/guide/count-stock?lang=en']);
  });

  test('every short help has a page of the guide', () {
    expect(guideTopics.keys, unorderedEquals(HelpTopic.values));
  });

  testWidgets('with no address from the server there is no link to nowhere', (tester) async {
    await _show(tester, await _state(guide: false), const Scaffold(body: MoreScreen()));
    expect(find.byKey(const Key('moreGuide')), findsNothing);

    await _show(tester, await _state(guide: false), const SignInScreen());
    expect(find.text('How to use Suqe'), findsNothing);

    await _show(tester, await _state(guide: false), const StockAdjustScreen());
    await tester.tap(find.byKey(const Key('helpButton-writeOff')));
    await tester.pumpAndSettle();
    expect(find.text('Got it'), findsOneWidget);
    expect(find.byKey(const Key('helpMore')), findsNothing);
  });
}
