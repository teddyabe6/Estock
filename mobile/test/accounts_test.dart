import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/team_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

import 'support/fake_server.dart';

Map<String, dynamic> sessionJson({
  List<String> permissions = const [],
  String userId = 'u-owner',
}) =>
    {
      'user': {
        'id': userId,
        'full_name': 'Almaz Kebede',
        'email': null,
        'phone': '+251911223344',
      },
      'tenant_id': 't1',
      'tenant_name': 'Almaz Suq',
      'currency': 'ETB',
      'role': 'owner',
      'permissions': permissions,
      'branches': [
        {'id': 'b1', 'name': 'ዋና ቅርንጫፍ', 'is_default': true},
      ],
      'subscription': {'read_only': false, 'message': null},
    };

/// Signing in answers with a token, and the session after it.
Map<String, Object? Function(http.Request)> signsIn(String route) => {
      route: (_) => {'access_token': 'token-1'},
      'GET /auth/session': (_) => sessionJson(),
      'GET /notifications': (_) => {'items': [], 'unread': 0},
    };

Future<AppState> stateFor(FakeServer server) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: server.client),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  return state;
}

/// Lets requests answer and screens move, without waiting on a spinner
/// that never stops the way pumpAndSettle would.
Future<void> settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

Future<void> openApp(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(EstockApp(state: state));
  await settle(tester);
}

Future<void> type(WidgetTester tester, String key, String text) async {
  final field = find.byKey(Key(key));
  await tester.ensureVisible(field);
  await tester.enterText(field, text);
}

/// What the server says when it has sent a sign-up code by SMS.
const codeSent = {
  'required': true,
  'sent_to': '0711 •• •• 44',
  'operator': 'Safaricom',
  'expires_in_seconds': 600,
  'resend_in_seconds': 60,
};

/// The new-shop form, filled in the way a shop owner would.
Future<void> fillShopForm(WidgetTester tester,
    {String phone = '0911223344'}) async {
  await type(tester, 'registerBusiness', 'Almaz Suq');
  await type(tester, 'registerName', 'Almaz Kebede');
  await type(tester, 'registerPhone', phone);
  await type(tester, 'registerPassword', 'my-password-1');
}

Future<void> press(WidgetTester tester, String key) async {
  final button = find.byKey(Key(key));
  await tester.ensureVisible(button);
  await tester.tap(button);
  await settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  group('signing in', () {
    testWidgets('with a phone number sends it as a phone number',
        (tester) async {
      final server = FakeServer(signsIn('POST /auth/login'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await type(tester, 'email', '0911 22 33 44');
      await type(tester, 'password', 'my-password-1');
      await press(tester, 'signIn');

      expect(server.bodyOf('POST', '/auth/login'), {
        'phone': '0911 22 33 44',
        'password': 'my-password-1',
      });
      expect(state.isSignedIn, isTrue);
    });

    testWidgets('with an email still sends an email', (tester) async {
      final server = FakeServer(signsIn('POST /auth/login'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await type(tester, 'email', 'owner@shop.et');
      await type(tester, 'password', 'my-password-1');
      await press(tester, 'signIn');

      expect(server.bodyOf('POST', '/auth/login')['email'], 'owner@shop.et');
      expect(server.bodyOf('POST', '/auth/login').containsKey('phone'), isFalse);
    });

    testWidgets('neither a phone number nor an email is caught first',
        (tester) async {
      final server = FakeServer(signsIn('POST /auth/login'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await type(tester, 'email', 'almaz');
      await type(tester, 'password', 'my-password-1');
      await press(tester, 'signIn');

      expect(find.text('Type your phone number or email'), findsOneWidget);
      expect(server.asked('POST', '/auth/login'), isFalse);
    });

    testWidgets('a forgotten password leads to an SMS code, or the owner\'s',
        (tester) async {
      final server = FakeServer({});
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'forgotPassword');
      expect(find.byKey(const Key('resetPhone')), findsOneWidget);
      expect(find.textContaining('The owner can also give you a code'), findsOneWidget);

      await press(tester, 'forgotHaveCode');
      expect(find.byKey(const Key('joinCode')), findsOneWidget);
    });
  });

  group('opening a new shop on the phone', () {
    testWidgets('needs no email, and asks in Amharic for an Amharic shop',
        (tester) async {
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'POST /auth/phone-code': (_) => {'required': false},
      });
      final state = await stateFor(server);
      await state.setLanguage(AppLanguage.am);
      await openApp(tester, state);

      await press(tester, 'newShop');
      expect(find.text('አዲስ ሱቅ ይክፈቱ'), findsWidgets);

      await type(tester, 'registerBusiness', 'አልማዝ ሱቅ');
      await type(tester, 'registerName', 'Almaz Kebede');
      await type(tester, 'registerPhone', '0911223344');
      await type(tester, 'registerPassword', 'my-password-1');
      await press(tester, 'registerSubmit');

      expect(server.bodyOf('POST', '/auth/register'), {
        'business_name': 'አልማዝ ሱቅ',
        'full_name': 'Almaz Kebede',
        'phone': '+251911223344',
        'password': 'my-password-1',
        'locale': 'am',
      });
      expect(server.last('POST', '/auth/register').headers['Accept-Language'], 'am');
      expect(state.isSignedIn, isTrue);
      expect(find.byKey(const Key('registerSubmit')), findsNothing,
          reason: 'the new shop opens straight away');
    });

    testWidgets('says how long the shop is free, as the server says',
        (tester) async {
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'GET /auth/register': (_) =>
            {'open': true, 'verify_phone': false, 'trial_days': 90},
      });
      final state = await stateFor(server);
      await openApp(tester, state);
      await press(tester, 'newShop');

      expect(find.text('It takes a minute. Try it free for 3 months.'),
          findsOneWidget);

      await tester.pageBack();
      await settle(tester);
      await state.setLanguage(AppLanguage.am);
      await settle(tester);
      await press(tester, 'newShop');
      expect(find.text('አንድ ደቂቃ ብቻ ይወስዳል። ለ3 ወር በነጻ ይሞክሩት።'), findsOneWidget);
    });

    testWidgets('a free time that is not whole months is said in days',
        (tester) async {
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'GET /auth/register': (_) =>
            {'open': true, 'verify_phone': false, 'trial_days': 14},
      });
      await openApp(tester, await stateFor(server));
      await press(tester, 'newShop');

      expect(find.text('It takes a minute. Try it free for 14 days.'),
          findsOneWidget);
    });

    testWidgets('offline, it promises no free time it cannot vouch for',
        (tester) async {
      final server = FakeServer(signsIn('POST /auth/register'));
      await openApp(tester, await stateFor(server));
      await press(tester, 'newShop');

      expect(find.text('It takes a minute.'), findsOneWidget);
      expect(find.textContaining('free for'), findsNothing);
    });

    testWidgets('checks what is typed before sending it', (tester) async {
      final server = FakeServer(signsIn('POST /auth/register'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await type(tester, 'registerPhone', '0911');
      await type(tester, 'registerPassword', 'short');
      await press(tester, 'registerSubmit');

      expect(find.text('Type the name of the shop'), findsOneWidget);
      expect(
          find.text(
              'Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44'),
          findsOneWidget);
      expect(find.text('Use at least 8 letters or numbers'), findsOneWidget);
      expect(server.asked('POST', '/auth/phone-code'), isFalse);
      expect(server.asked('POST', '/auth/register'), isFalse);
    });

    testWidgets('a landline or a number from abroad gets no SMS',
        (tester) async {
      final server = FakeServer(signsIn('POST /auth/register'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await fillShopForm(tester, phone: '011 123 4567');
      await press(tester, 'registerSubmit');
      expect(
          find.textContaining('Ethio Telecom (09…) or Safaricom (07…) mobile'),
          findsOneWidget);

      await type(tester, 'registerPhone', '+254 712 345 678');
      await press(tester, 'registerSubmit');
      expect(
          find.textContaining('Ethio Telecom (09…) or Safaricom (07…) mobile'),
          findsOneWidget);
      expect(server.asked('POST', '/auth/phone-code'), isFalse);
    });

    testWidgets('a code goes by SMS, and the shop opens once it is typed',
        (tester) async {
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'POST /auth/phone-code': (_) => codeSent,
        'POST /auth/phone-code/verify': (_) =>
            {'phone': '+251711223344', 'phone_token': 'proof-1'},
      });
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await fillShopForm(tester, phone: '0711 22 33 44');
      await press(tester, 'registerSubmit');

      expect(server.bodyOf('POST', '/auth/phone-code'),
          {'phone': '+251711223344', 'purpose': 'register'});
      expect(find.text('Check your phone'), findsWidgets);
      expect(find.textContaining('0711 •• •• 44'), findsOneWidget);
      expect(find.textContaining('Send the code again in'), findsOneWidget);
      expect(server.asked('POST', '/auth/register'), isFalse);

      // The sixth number sends it: no hunting for a button.
      await type(tester, 'phoneCode', '482913');
      await settle(tester);

      expect(server.bodyOf('POST', '/auth/phone-code/verify'), {
        'phone': '+251711223344',
        'code': '482913',
        'purpose': 'register',
      });
      expect(server.bodyOf('POST', '/auth/register')['phone_token'], 'proof-1');
      expect(server.bodyOf('POST', '/auth/register')['phone'], '+251711223344');
      expect(state.isSignedIn, isTrue);
    });

    testWidgets('a wrong code is said, and nothing opens', (tester) async {
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'POST /auth/phone-code': (_) => codeSent,
        'POST /auth/phone-code/verify': (_) => json({
              'code': 'phone_code_wrong',
              'message': 'That code is not right. Check the SMS and try again.',
            }, 422),
      });
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await fillShopForm(tester);
      await press(tester, 'registerSubmit');
      await type(tester, 'phoneCode', '111111');
      await settle(tester);

      expect(find.text('That code is not right. Check the SMS and try again.'),
          findsOneWidget);
      expect(server.asked('POST', '/auth/register'), isFalse);
      expect(state.isSignedIn, isFalse);
    });

    testWidgets('changing the number goes back to the form', (tester) async {
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'POST /auth/phone-code': (_) => codeSent,
      });
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await fillShopForm(tester);
      await press(tester, 'registerSubmit');
      await press(tester, 'phoneCodeChange');

      expect(find.byKey(const Key('registerPhone')), findsOneWidget);
      expect(server.asked('POST', '/auth/register'), isFalse);
    });

    testWidgets('a confirmed number is not asked for again after a refusal',
        (tester) async {
      var tries = 0;
      final server = FakeServer({
        ...signsIn('POST /auth/register'),
        'POST /auth/phone-code': (_) => codeSent,
        'POST /auth/phone-code/verify': (_) =>
            {'phone': '+251911223344', 'phone_token': 'proof-1'},
        'POST /auth/register': (_) => ++tries == 1
            ? json({
                'code': 'conflict',
                'message': 'An account with this email already exists',
              }, 409)
            : {'access_token': 'token-1'},
      });
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await fillShopForm(tester);
      await type(tester, 'registerEmail', 'almaz@shop.et');
      await press(tester, 'registerSubmit');
      await type(tester, 'phoneCode', '482913');
      await settle(tester);
      expect(find.text('An account with this email already exists'),
          findsOneWidget);

      await type(tester, 'registerEmail', '');
      await press(tester, 'registerSubmit');

      expect(server.sent.where((r) => r.url.path.endsWith('/auth/phone-code')),
          hasLength(1),
          reason: 'one SMS is enough for one number');
      expect(server.bodyOf('POST', '/auth/register')['phone_token'], 'proof-1');
      expect(state.isSignedIn, isTrue);
    });

    testWidgets('a refusal is said in the words the server used',
        (tester) async {
      final server = FakeServer({
        'POST /auth/phone-code': (_) => {'required': false},
        'POST /auth/register': (_) => json({
              'code': 'conflict',
              'message': 'ይህ ስልክ ቁጥር ቀድሞ ተመዝግቧል።',
            }, 409),
      });
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'newShop');
      await type(tester, 'registerBusiness', 'Almaz Suq');
      await type(tester, 'registerName', 'Almaz Kebede');
      await type(tester, 'registerPhone', '0911223344');
      await type(tester, 'registerPassword', 'my-password-1');
      await press(tester, 'registerSubmit');

      expect(find.text('ይህ ስልክ ቁጥር ቀድሞ ተመዝግቧል።'), findsOneWidget);
      expect(state.isSignedIn, isFalse);
    });
  });

  group('coming in with a code', () {
    testWidgets('a new worker joins with their phone number and the code',
        (tester) async {
      final server = FakeServer(signsIn('POST /auth/redeem-code'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'haveCode');
      await type(tester, 'joinPhone', '0922 33 44 55');
      await type(tester, 'joinCode', '482913');
      await type(tester, 'joinName', 'Dawit Haile');
      await type(tester, 'joinPassword', 'dawit-pass-1');
      await press(tester, 'joinSubmit');

      expect(server.bodyOf('POST', '/auth/redeem-code'), {
        'phone': '0922 33 44 55',
        'code': '482913',
        'password': 'dawit-pass-1',
        'full_name': 'Dawit Haile',
      });
      expect(state.isSignedIn, isTrue);
    });

    testWidgets('the code box takes only its six digits', (tester) async {
      final server = FakeServer(signsIn('POST /auth/redeem-code'));
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'haveCode');
      await type(tester, 'joinPhone', '0922334455');
      await type(tester, 'joinCode', '12ab3');
      await type(tester, 'joinPassword', 'dawit-pass-1');
      await press(tester, 'joinSubmit');

      expect(
        tester.widget<TextField>(find.descendant(
          of: find.byKey(const Key('joinCode')),
          matching: find.byType(TextField),
        )).controller!.text,
        '123',
      );
      expect(find.text('The code has 6 digits'), findsOneWidget);
      expect(server.asked('POST', '/auth/redeem-code'), isFalse);
    });

    testWidgets('a wrong code is said back, and nobody is signed in',
        (tester) async {
      final server = FakeServer({
        'POST /auth/redeem-code': (_) => json({
              'code': 'access_code_invalid',
              'message':
                  'That code is not right, or it has run out. Ask the shop owner for a new one.',
            }, 422),
      });
      final state = await stateFor(server);
      await openApp(tester, state);

      await press(tester, 'haveCode');
      await type(tester, 'joinPhone', '0922334455');
      await type(tester, 'joinCode', '000000');
      await type(tester, 'joinPassword', 'dawit-pass-1');
      await press(tester, 'joinSubmit');

      expect(find.textContaining('That code is not right'), findsOneWidget);
      expect(state.isSignedIn, isFalse);
    });
  });

  group('the owner\'s staff screen', () {
    Map<String, dynamic> member(
      String id,
      String name, {
      String role = 'salesperson',
      String status = 'active',
      String? code,
      String purpose = 'join',
      String? userId,
    }) =>
        {
          'id': id,
          'user': {
            'id': userId ?? 'user-$id',
            'full_name': name,
            'email': null,
            'phone': '+2519110000${id.length}',
          },
          'role_name': role,
          'status': status,
          'has_all_branches': true,
          'branch_ids': [],
          'access_code': code,
          'access_code_purpose': code == null ? null : purpose,
        };

    Future<AppState> owner(FakeServer server, List<String> permissions) async {
      final state = await stateFor(server);
      state.session = UserSession.fromJson(sessionJson(permissions: permissions));
      return state;
    }

    Future<void> openTeam(WidgetTester tester, AppState state) async {
      tester.view.physicalSize = const Size(390 * 3, 844 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        AppScope(state: state, child: const MaterialApp(home: TeamScreen())),
      );
      await settle(tester);
    }

    testWidgets('adding a worker by phone hands back a code to give them',
        (tester) async {
      final team = [member('m1', 'Almaz Kebede', role: 'owner', userId: 'u-owner')];
      final server = FakeServer({
        'GET /team': (_) => team,
        'POST /team/invite': (_) {
          final added = member('m2', 'Dawit Haile', status: 'invited', code: '482913');
          team.add(added);
          return added;
        },
      });
      final state = await owner(server, ['user:view', 'user:manage']);
      await openTeam(tester, state);

      expect(find.text('Almaz Kebede'), findsOneWidget);
      await press(tester, 'addWorker');
      await type(tester, 'addWorkerName', 'Dawit Haile');
      await type(tester, 'addWorkerPhone', '0922 33 44 55');
      await press(tester, 'role-stock_user');
      await press(tester, 'addWorkerSubmit');

      expect(server.bodyOf('POST', '/team/invite'), {
        'full_name': 'Dawit Haile',
        'phone': '0922 33 44 55',
        'role_name': 'stock_user',
        'all_branches': false,
        'branch_ids': ['b1'],
      });
      expect(find.text('482 913'), findsOneWidget, reason: 'easy to read out');
      expect(find.bySemanticsLabel('4 8 2 9 1 3'), findsOneWidget,
          reason: 'a screen reader says it a digit at a time');
      expect(find.textContaining('It works for 7 days'), findsOneWidget);

      // The test has no clipboard of its own: keep what the app copies.
      String? copied;
      tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(
        SystemChannels.platform,
        (call) async {
          if (call.method == 'Clipboard.setData') {
            copied = (call.arguments as Map)['text'] as String?;
          }
          return null;
        },
      );
      addTearDown(() => tester.binding.defaultBinaryMessenger
          .setMockMethodCallHandler(SystemChannels.platform, null));
      await tester.tap(find.byKey(const Key('copyCode')));
      await settle(tester);
      expect(copied, contains('482913'));
      expect(copied, contains('Almaz Suq'));
      expect(find.textContaining('Copied.'), findsOneWidget);

      await tester.tap(find.text('Done'));
      await settle(tester);
      expect(find.text('Dawit Haile'), findsOneWidget);
      expect(find.text('not joined yet'), findsOneWidget);
    });

    testWidgets('a worker who forgot their password gets a new code',
        (tester) async {
      final server = FakeServer({
        'GET /team': (_) => [
              member('m1', 'Almaz Kebede', role: 'owner', userId: 'u-owner'),
              member('m2', 'Dawit Haile'),
            ],
        'POST /team/m2/access-code': (_) =>
            member('m2', 'Dawit Haile', code: '105330', purpose: 'reset'),
      });
      final state = await owner(server, ['user:view', 'user:manage']);
      await openTeam(tester, state);

      await tester.tap(find.text('Dawit Haile'));
      await settle(tester);
      await press(tester, 'giveNewCode');

      expect(server.asked('POST', '/team/m2/access-code'), isTrue);
      expect(find.text('105 330'), findsOneWidget);
      expect(find.textContaining('choose a new password'), findsOneWidget);
    });

    testWidgets('an owner is not offered a code for themselves or another owner',
        (tester) async {
      final server = FakeServer({
        'GET /team': (_) => [
              member('m1', 'Almaz Kebede', role: 'owner', userId: 'u-owner'),
              member('m3', 'Selam Tesfaye', role: 'owner'),
            ],
      });
      final state = await owner(server, ['user:view', 'user:manage']);
      await openTeam(tester, state);

      await tester.tap(find.text('Almaz Kebede'));
      await settle(tester);
      expect(find.byKey(const Key('giveNewCode')), findsNothing);
      await tester.tap(find.text('Selam Tesfaye'));
      await settle(tester);
      expect(find.byKey(const Key('giveNewCode')), findsNothing);
    });

    testWidgets('somebody who may only look sees the team and nothing to change',
        (tester) async {
      final server = FakeServer({
        'GET /team': (_) => [
              member('m1', 'Almaz Kebede', role: 'owner', userId: 'u-owner'),
              member('m2', 'Dawit Haile'),
            ],
      });
      final state = await owner(server, ['user:view']);
      await openTeam(tester, state);

      expect(find.text('Dawit Haile'), findsOneWidget);
      expect(find.byKey(const Key('addWorker')), findsNothing);
      await tester.tap(find.text('Dawit Haile'));
      await settle(tester);
      expect(find.byKey(const Key('giveNewCode')), findsNothing);
    });

    testWidgets('roles are named in Amharic in an Amharic app', (tester) async {
      currentLanguage = AppLanguage.am;
      final server = FakeServer({
        'GET /team': (_) => [
              member('m1', 'Almaz Kebede', role: 'owner', userId: 'u-owner'),
              member('m2', 'Dawit Haile', role: 'stock_user', status: 'invited'),
            ],
      });
      final state = await owner(server, ['user:view', 'user:manage']);
      await openTeam(tester, state);

      expect(find.textContaining('ባለቤት'), findsOneWidget);
      expect(find.textContaining('ዕቃ ጠባቂ'), findsOneWidget);
      expect(find.text('ገና አልገቡም'), findsOneWidget);
      expect(server.last('GET', '/team').headers['Accept-Language'], 'am');
    });
  });

  testWidgets('every request says which language to answer in', (tester) async {
    final server = FakeServer({'GET /team': (_) => []});
    final state = await stateFor(server);

    await state.api.get('/team');
    expect(server.last('GET', '/team').headers['Accept-Language'], 'en');

    currentLanguage = AppLanguage.am;
    await state.api.get('/team');
    expect(server.last('GET', '/team').headers['Accept-Language'], 'am');
  });
}
