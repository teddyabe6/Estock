import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/business_screen.dart' show PickedPicture;
import 'package:estock_mobile/screens/notifications_screen.dart';
import 'package:estock_mobile/screens/shell_screen.dart';
import 'package:estock_mobile/screens/subscription_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:image_picker/image_picker.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

/// A tiny PNG: what the phone's camera hands back, as far as a test cares.
final _png = base64Decode(
    'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAYAAAAfFcSJAAAADUlEQVR42mNk+M9QDwADhgGAWjR9awAAAABJRU5ErkJggg==');

Map<String, dynamic> _plan(String code, String name, String price,
        {bool featured = false,
        List<String> features = const [],
        int? branches,
        List<Map<String, dynamic>>? longer}) =>
    {
      'id': 'p-$code',
      'code': code,
      'name': name,
      'description': null,
      'features': features,
      'price': price,
      'currency': 'ETB',
      'max_branches': branches,
      'max_users': null,
      'max_products': null,
      'is_featured': featured,
      'is_current': false,
      'lengths': [
        {'months': 1, 'price': price, 'saving': null},
        ...?longer,
      ],
    };

/// What a shop whose trial has ended is told, with [payment] the last slip.
Map<String, dynamic> _ended({Map<String, dynamic>? payment, bool canPay = true}) => {
      'tenant_status': 'restricted',
      'trial_ends_on': '2026-12-13',
      'days_remaining': -1,
      'read_only': true,
      'payment_under_review': payment?['status'] == 'submitted',
      'message': payment?['status'] == 'submitted'
          ? 'We are checking your payment slip. You can record sales again as soon as it is confirmed.'
          : 'Your trial has ended. Your data is safe and still visible; '
              'subscribe to record new sales and stock again.',
      'limits': [
        {'name': 'branches', 'used': 2, 'allowed': null},
      ],
      'billing': {
        'paid_until': null,
        'balance_due': '0.00',
        'unpaid_count': 0,
        'currency': 'ETB',
        'invoices': [],
      },
      'plans': [
        _plan('basic', 'Basic', '500.00', features: ['Sales and stock'], branches: 1),
        _plan('growth', 'Growth', '1500.00', featured: true, features: ['Online shop'], longer: [
          {'months': 3, 'price': '4200.00', 'saving': '300.00'},
          {'months': 12, 'price': '15000.00', 'saving': '3000.00'},
        ]),
        _plan('pro', 'Pro', '3000.00'),
      ],
      'pay_to': {
        'accounts': [
          {
            'bank': 'Commercial Bank of Ethiopia',
            'account_name': 'Suqe PLC',
            'account_number': '1000123456789',
          },
        ],
        'note': "Write your shop's name as the reason.",
      },
      'payment': payment,
      'can_pay': canPay,
    };

Map<String, dynamic> _slip(String status, {String? reason}) => {
      'id': 's1',
      'status': status,
      'plan_id': 'p-growth',
      'plan_name': 'Growth',
      'amount': '1500.00',
      'currency': 'ETB',
      'reference': 'FT24123',
      'paid_on': null,
      'note': null,
      'submitted_at': '2026-12-14T09:00:00Z',
      'reviewed_at': status == 'submitted' ? null : '2026-12-14T11:00:00Z',
      'review_note': reason,
    };

Future<AppState> _signedIn(FakeServer server, {bool readOnly = true}) async {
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
    permissions: const ['business:view', 'business:manage', 'sale:create'],
    branches: const [Branch(id: 'b1', name: 'ዋና ቅርንጫፍ', isDefault: true)],
    readOnly: readOnly,
    subscriptionMessage: readOnly ? 'Your trial has ended.' : null,
  );
  return state;
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> _open(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(390 * 3, 2400 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(AppScope(
    state: state,
    child: const MaterialApp(home: SubscriptionScreen()),
  ));
  await _settle(tester);
}

Future<void> _tap(WidgetTester tester, Finder target) async {
  await tester.ensureVisible(target);
  await tester.tap(target);
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
    SubscriptionScreen.pickSlip = (_) async => PickedPicture(_png, 'slip.png');
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  testWidgets('a shop whose trial ended chooses a plan, pays and sends the slip',
      (tester) async {
    Map<String, dynamic> answer = _ended();
    ImageSource? asked;
    SubscriptionScreen.pickSlip = (source) async {
      asked = source;
      return PickedPicture(_png, 'slip.png');
    };
    final server = FakeServer({
      'GET /subscription': (_) => answer,
      'POST /subscription/slips': (_) {
        answer = _ended(payment: _slip('submitted'));
        return json(_slip('submitted'), 201);
      },
    });
    await _open(tester, await _signedIn(server));

    expect(find.text('Your trial has ended. Your data is safe and still visible; '
        'subscribe to record new sales and stock again.'), findsOneWidget);
    expect(find.text('Most chosen'), findsOneWidget);
    // In the order Suqe set, each saying what it includes.
    final basic = tester.getTopLeft(find.byKey(const Key('plan-basic'))).dy;
    final growth = tester.getTopLeft(find.byKey(const Key('plan-growth'))).dy;
    expect(basic, lessThan(growth));
    expect(find.text('Up to 1 branch'), findsOneWidget);
    expect(find.text('You have more than this plan allows. You keep everything, but cannot add more.'),
        findsOneWidget, reason: 'the shop has 2 branches and Basic allows 1');
    expect(find.byKey(const Key('payCard')), findsNothing);

    await _tap(tester, find.byKey(const Key('choose-growth')));

    expect(find.text('Pay 1,500.00 ETB for Growth'), findsOneWidget);
    expect(find.text('1000123456789'), findsOneWidget);
    expect(find.text("Write your shop's name as the reason."), findsOneWidget);
    final send = find.byKey(const Key('sendSlip'));
    expect(tester.widget<FilledButton>(send).onPressed, isNull, reason: 'nothing to send yet');

    await _tap(tester, find.byKey(const Key('slipCamera')));
    expect(asked, ImageSource.camera);
    expect(find.byKey(const Key('slipPreview')), findsOneWidget);
    await tester.enterText(find.byKey(const Key('slipReference')), 'FT24123');
    await _tap(tester, send);

    final sent = server.last('POST', '/subscription/slips');
    final body = latin1.decode(sent.bodyBytes);
    expect(body, contains('name="plan_id"'));
    expect(body, contains('p-growth'));
    expect(body, contains('name="reference"'));
    expect(body, contains('FT24123'));
    expect(body, contains('filename="slip.png"'));
    // Sent: the plans give way to the one thing the screen now says.
    expect(find.byKey(const Key('paymentUnderReview')), findsOneWidget);
    expect(find.text('Payment under review'), findsOneWidget);
    expect(find.text('We are checking your slip for Growth: 1,500.00 ETB.'), findsOneWidget);
    expect(find.byKey(const Key('plan-growth')), findsNothing);
  });

  testWidgets('a shop chooses to pay for a year, at the price for a year', (tester) async {
    final server = FakeServer({
      'GET /subscription': (_) => _ended(),
      'POST /subscription/slips': (_) => json(_slip('submitted'), 201),
    });
    await _open(tester, await _signedIn(server));

    expect(find.byKey(const Key('length-6')), findsNothing, reason: 'no plan is offered for 6');
    await _tap(tester, find.byKey(const Key('length-12')));

    expect(find.text('15,000.00 ETB / year'), findsOneWidget);
    expect(find.text('You save 3,000.00 ETB'), findsOneWidget);
    expect(find.text('Paid by the month only'), findsNWidgets(2), reason: 'Basic and Pro');
    expect(find.byKey(const Key('choose-basic')), findsNothing);

    await _tap(tester, find.byKey(const Key('choose-growth')));
    expect(find.text('Pay 15,000.00 ETB for Growth, 1 year'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('slipPhotos')));
    await _tap(tester, find.byKey(const Key('sendSlip')));

    final body = latin1.decode(server.last('POST', '/subscription/slips').bodyBytes);
    expect(body, contains('name="months"'));
    expect(RegExp(r'name="months"\r\n\r\n12').hasMatch(body), isTrue);
  });

  testWidgets('a plan from a server that lists no lengths is paid by the month', (tester) async {
    final answer = _ended();
    for (final plan in answer['plans'] as List) {
      (plan as Map).remove('lengths');
    }
    final server = FakeServer({'GET /subscription': (_) => answer});
    await _open(tester, await _signedIn(server));

    expect(find.byKey(const Key('choose-growth')), findsOneWidget);
    expect(find.byKey(const Key('length-12')), findsNothing);
  });

  testWidgets('a rejected slip says why, and the plans are back to send again',
      (tester) async {
    final server = FakeServer({
      'GET /subscription': (_) =>
          _ended(payment: _slip('rejected', reason: 'We found 300 birr, not 1,500.')),
    });
    await _open(tester, await _signedIn(server));

    expect(find.byKey(const Key('paymentRejected')), findsOneWidget);
    expect(find.text('We could not confirm your payment.'), findsOneWidget);
    expect(find.text('We found 300 birr, not 1,500.'), findsOneWidget);
    expect(find.byKey(const Key('choose-growth')), findsOneWidget);
  });

  testWidgets('somebody who is not the owner sees the plans but cannot pay',
      (tester) async {
    final server = FakeServer({'GET /subscription': (_) => _ended(canPay: false)});
    await _open(tester, await _signedIn(server));

    expect(find.byKey(const Key('plan-growth')), findsOneWidget);
    expect(find.byKey(const Key('choose-growth')), findsNothing);
    expect(find.text("Only the shop's owner can pay for the plan."), findsOneWidget);
  });

  testWidgets('a slip the server refuses says why, and nothing is lost', (tester) async {
    final server = FakeServer({
      'GET /subscription': (_) => _ended(),
      'POST /subscription/slips': (_) => json(
            {'code': 'validation_error', 'message': 'That file is not a picture or a PDF.'},
            422,
          ),
    });
    await _open(tester, await _signedIn(server));
    await _tap(tester, find.byKey(const Key('choose-basic')));
    await _tap(tester, find.byKey(const Key('slipPhotos')));
    await _tap(tester, find.byKey(const Key('sendSlip')));

    expect(find.text('That file is not a picture or a PDF.'), findsOneWidget);
    expect(find.byKey(const Key('slipPreview')), findsOneWidget, reason: 'to send again');
  });

  testWidgets('the screen speaks Amharic', (tester) async {
    currentLanguage = AppLanguage.am;
    final server = FakeServer({'GET /subscription': (_) => _ended(payment: _slip('submitted'))});
    await _open(tester, await _signedIn(server));

    expect(find.text('ክፍያዎ እየታየ ነው'), findsOneWidget);
  });

  group('the way to it', () {
    testWidgets('the banner on every screen opens the plan', (tester) async {
      final state = await _signedIn(FakeServer({}));
      await tester.pumpWidget(AppScope(
        state: state,
        child: MaterialApp(
          home: const ShellScreen(),
          routes: {'/subscription': (_) => const Scaffold(body: Text('the plan screen'))},
        ),
      ));
      await _settle(tester);

      expect(find.text('Choose a plan'), findsOneWidget);
      await tester.tap(find.byKey(const Key('planBanner')));
      await _settle(tester);

      expect(find.text('the plan screen'), findsOneWidget);
    });

    testWidgets('a notice about the payment opens the plan', (tester) async {
      // Answered once the plan screen is closed again; opening it is the point.
      await tester.pumpWidget(MaterialApp(
        routes: {'/subscription': (_) => const Scaffold(body: Text('the plan screen'))},
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openNotice(context, '/subscription'),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await _settle(tester);

      expect(find.text('the plan screen'), findsOneWidget);
    });

    testWidgets('an older trial notice, written for the web, opens it too', (tester) async {
      await tester.pumpWidget(MaterialApp(
        routes: {'/subscription': (_) => const Scaffold(body: Text('the plan screen'))},
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () => openNotice(context, '/settings#subscription'),
            child: const Text('open'),
          ),
        ),
      ));
      await tester.tap(find.text('open'));
      await _settle(tester);

      expect(find.text('the plan screen'), findsOneWidget);
    });
  });
}
