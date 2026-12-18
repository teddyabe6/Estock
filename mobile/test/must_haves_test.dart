import 'dart:convert';

import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/l10n/strings.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/about.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/delete_account_screen.dart';
import 'package:estock_mobile/screens/forgot_password_screen.dart';
import 'package:estock_mobile/screens/sign_in_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

const _about = {
  'operator_name': 'Suqe Technologies PLC',
  'support': {'phone': '+251911000001', 'telegram': 'suqe_support', 'email': null},
  'tax_notice': true,
  'links': {
    'privacy': 'https://suqe.et/privacy',
    'terms': 'https://suqe.et/terms',
    'delete_account': 'https://suqe.et/delete-account',
  },
};

Map<String, dynamic> _session({String role = 'owner', String? dueOn}) => {
      'user': {'id': 'u1', 'full_name': 'Tigist Bekele', 'email': null},
      'tenant_id': 't1',
      'tenant_name': 'Merkato Wholesale',
      'currency': 'ETB',
      'role': role,
      'permissions': <String>[],
      'branches': [
        {'id': 'b1', 'name': 'Merkato Main', 'is_default': true, 'is_active': true}
      ],
      'subscription': {'read_only': false, 'message': null},
      'deletion_due_on': dueOn,
    };

/// The server the phone talks to, answering only what these screens ask.
class FakeServer {
  FakeServer({this.sms = true, this.erasedNow = true, this.role = 'owner'});

  final bool sms;
  final bool erasedNow;
  final String role;
  String? dueOn;
  final posted = <(String, Object?)>[];

  Future<http.Response> handle(http.Request request) async {
    final path = request.url.path.replaceFirst('/api/v1', '');
    final Object? sent = request.body.isEmpty ? null : jsonDecode(request.body);
    if (request.method == 'POST') posted.add((path, sent));
    dynamic body;
    var status = 200;
    switch ((request.method, path)) {
      case ('GET', '/app/about'):
        body = _about;
      case ('GET', '/auth/password-reset'):
        body = {'sms': sms, 'email': false};
      case ('POST', '/auth/password-reset/phone-code'):
        body = {
          'required': true,
          'sent_to': '0911 •• •• 44',
          'operator': 'Ethio Telecom',
          'expires_in_seconds': 600,
          'resend_in_seconds': 60,
        };
      case ('POST', '/auth/password-reset/phone'):
        final code = (sent! as Map)['code'];
        if (code != '123456') {
          status = 422;
          body = {
            'code': 'phone_code_wrong',
            'message': 'That code is not right. Check the SMS and try again.',
            'details': null,
          };
        } else {
          body = {'message': 'Your password has been changed. Sign in with the new one.'};
        }
      case ('POST', '/auth/login'):
        body = {'access_token': 'token-1', 'tenant_id': 't1'};
      case ('GET', '/auth/session'):
        body = _session(role: role, dueOn: dueOn);
      case ('GET', '/auth/account/deletion'):
        body = {
          'grace_days': 30,
          'shops': erasedNow
              ? <dynamic>[]
              : [
                  {'id': 't1', 'name': 'Merkato Wholesale', 'erase_on': null}
                ],
        };
      case ('POST', '/auth/account/delete'):
        if ((sent! as Map)['password'] != 'my-password-1') {
          status = 422;
          body = {'code': 'wrong_password', 'message': 'That password is not right', 'details': null};
        } else if (erasedNow) {
          body = {'erased_now': true, 'shops': <dynamic>[]};
        } else {
          dueOn = '2027-01-17';
          body = {
            'erased_now': false,
            'shops': [
              {'id': 't1', 'name': 'Merkato Wholesale', 'erase_on': dueOn}
            ],
          };
        }
      case ('POST', '/auth/account/deletion/cancel'):
        dueOn = null;
        body = {'message': 'The shop will not be deleted.', 'detail': null};
      default:
        throw http.ClientException('not mocked: ${request.method} $path');
    }
    return http.Response.bytes(utf8.encode(jsonEncode(body)), status,
        headers: {'content-type': 'application/json; charset=utf-8'});
  }
}

Future<AppState> _state(FakeServer server, {bool signedIn = false}) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: MockClient(server.handle)),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  if (signedIn) {
    state.api.token = 'token-0';
    state.session = UserSession.fromJson(_session(role: server.role, dueOn: server.dueOn));
  }
  return state;
}

void _phone(WidgetTester tester) {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
}

Future<void> _settle(WidgetTester tester) async {
  for (var i = 0; i < 6; i++) {
    await tester.pump(const Duration(milliseconds: 200));
  }
}

/// [screen] pushed over a first page, so "back to the start" has somewhere to go.
Future<void> _push(WidgetTester tester, AppState state, Widget screen) async {
  _phone(tester);
  await tester.pumpWidget(AppScope(
    state: state,
    child: MaterialApp(
      home: Builder(
        builder: (context) => Scaffold(
          body: Center(
            child: TextButton(
              key: const Key('start'),
              onPressed: () => Navigator.of(context)
                  .push(MaterialPageRoute<void>(builder: (_) => screen)),
              child: const Text('start'),
            ),
          ),
        ),
      ),
    ),
  ));
  await tester.tap(find.byKey(const Key('start')));
  await _settle(tester);
}

Future<void> _type(WidgetTester tester, Key key, String text) async {
  await tester.scrollUntilVisible(find.byKey(key), 120,
      scrollable: find.byType(Scrollable).first);
  await tester.enterText(find.byKey(key), text);
  await tester.pump();
}

Future<void> _tap(WidgetTester tester, Key key) async {
  await tester.scrollUntilVisible(find.byKey(key), 120,
      scrollable: find.byType(Scrollable).first);
  await tester.tap(find.byKey(key));
  await _settle(tester);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() {
    SharedPreferences.setMockInitialValues({});
    currentLanguage = AppLanguage.en;
  });
  tearDown(() => currentLanguage = AppLanguage.en);

  group('who runs Suqe', () {
    test('is read from the server, with nothing set read as nothing', () {
      final about = About.fromJson(Map<String, dynamic>.from(_about));
      expect(about.operatorName, 'Suqe Technologies PLC');
      expect(about.supportPhone, '+251911000001');
      expect(about.supportEmail, isNull);
      expect(about.hasSupport, isTrue);
      expect(about.privacyUrl, 'https://suqe.et/privacy');
      final empty = About.fromJson({'support': {'phone': '  '}});
      expect(empty.operatorName, 'Suqe');
      expect(empty.hasSupport, isFalse);
      expect(empty.taxNotice, isTrue);
    });

    test('is kept on the phone for when there is no connection', () async {
      final online = await _state(FakeServer());
      await online.loadAbout();
      expect(online.about.supportTelegram, 'suqe_support');

      final prefs = await SharedPreferences.getInstance();
      final offline = AppState(
        api: ApiClient(
          baseUrl: 'http://test/api/v1',
          httpClient: MockClient((_) async => throw http.ClientException('offline')),
        ),
        outbox: Outbox(preferences: prefs),
        catalogue: CatalogueCache(preferences: prefs),
      );
      await offline.loadAbout();
      expect(offline.about.supportPhone, '+251911000001');
    });
  });

  group('a forgotten password', () {
    testWidgets('sign-in opens the reset screen', (tester) async {
      _phone(tester);
      final state = await _state(FakeServer());
      await tester.pumpWidget(AppScope(state: state, child: const MaterialApp(home: SignInScreen())));
      await tester.pump();
      await _tap(tester, const Key('forgotPassword'));
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
    });

    testWidgets('a code by SMS chooses a new password, then signs in', (tester) async {
      final server = FakeServer();
      final state = await _state(server);
      await _push(tester, state, const ForgotPasswordScreen());

      await _type(tester, const Key('resetPhone'), '0911 22 33 44');
      await _tap(tester, const Key('resetSend'));
      expect(find.textContaining('0911 •• •• 44'), findsOneWidget);
      expect(server.posted.last.$1, '/auth/password-reset/phone-code');
      expect(server.posted.last.$2, {'phone': '+251911223344'});

      await _type(tester, const Key('resetCode'), '123456');
      await _type(tester, const Key('resetPassword'), 'a-new-password-2');
      await _tap(tester, const Key('resetSave'));

      final reset = server.posted.firstWhere((p) => p.$1 == '/auth/password-reset/phone');
      expect(reset.$2, {'phone': '+251911223344', 'code': '123456', 'password': 'a-new-password-2'});
      expect(server.posted.any((p) => p.$1 == '/auth/login'), isTrue);
      expect(state.session?.tenantName, 'Merkato Wholesale');
      expect(find.byType(ForgotPasswordScreen), findsNothing);
    });

    testWidgets('a wrong code says so and keeps the screen', (tester) async {
      final server = FakeServer();
      final state = await _state(server);
      await _push(tester, state, const ForgotPasswordScreen());
      await _type(tester, const Key('resetPhone'), '0911223344');
      await _tap(tester, const Key('resetSend'));
      await _type(tester, const Key('resetCode'), '000000');
      await _type(tester, const Key('resetPassword'), 'a-new-password-2');
      await _tap(tester, const Key('resetSave'));
      expect(find.text('That code is not right. Check the SMS and try again.'), findsOneWidget);
      expect(find.byType(ForgotPasswordScreen), findsOneWidget);
      expect(server.posted.any((p) => p.$1 == '/auth/login'), isFalse);
    });

    testWidgets('a number that is not a mobile is caught before any SMS', (tester) async {
      final server = FakeServer();
      await _push(tester, await _state(server), const ForgotPasswordScreen());
      await _type(tester, const Key('resetPhone'), '011 551 2233');
      await _tap(tester, const Key('resetSend'));
      expect(find.byKey(const Key('resetError')), findsOneWidget);
      expect(server.posted, isEmpty);
    });

    testWidgets('without SMS it says to call support, and how', (tester) async {
      final server = FakeServer(sms: false);
      final state = await _state(server);
      state.about = About.fromJson(Map<String, dynamic>.from(_about));
      await _push(tester, state, const ForgotPasswordScreen());
      expect(find.byKey(const Key('resetCallSupport')), findsOneWidget);
      expect(find.byKey(const Key('resetPhone')), findsNothing);
      await tester.scrollUntilVisible(find.byKey(const Key('supportCall')), 120,
          scrollable: find.byType(Scrollable).first);
      expect(find.text('0911 00 00 01'), findsOneWidget);
      expect(find.text('@suqe_support'), findsOneWidget);
    });
  });

  group('deleting an account', () {
    testWidgets('somebody who works in a shop is erased and signed out', (tester) async {
      final server = FakeServer(erasedNow: true, role: 'salesperson');
      final state = await _state(server, signedIn: true);
      await _push(tester, state, const DeleteAccountScreen());

      expect(find.text('Your account is deleted at once.'), findsOneWidget);
      final button = find.byKey(const Key('deleteAccount'));
      expect(tester.widget<FilledButton>(button).onPressed, isNull);

      await _type(tester, const Key('deletePassword'), 'my-password-1');
      expect(tester.widget<FilledButton>(button).onPressed, isNull,
          reason: 'not before the box is ticked');
      await _tap(tester, const Key('deleteUnderstood'));
      await _tap(tester, const Key('deleteAccount'));

      expect(find.text('Your account is deleted'), findsOneWidget);
      await tester.tap(find.byKey(const Key('deletedClose')));
      await _settle(tester);
      expect(state.session, isNull);
      expect(find.byType(DeleteAccountScreen), findsNothing);
    });

    testWidgets('a wrong password deletes nothing and keeps the person in', (tester) async {
      final server = FakeServer(erasedNow: true, role: 'salesperson');
      final state = await _state(server, signedIn: true);
      await _push(tester, state, const DeleteAccountScreen());
      await _type(tester, const Key('deletePassword'), 'not-it');
      await _tap(tester, const Key('deleteUnderstood'));
      await _tap(tester, const Key('deleteAccount'));
      expect(find.text('That password is not right'), findsOneWidget);
      expect(state.session, isNotNull);
    });

    testWidgets('the only owner sees the shop goes too, and on which day', (tester) async {
      final server = FakeServer(erasedNow: false);
      final state = await _state(server, signedIn: true);
      await _push(tester, state, const DeleteAccountScreen());

      expect(find.text('You are the only owner of Merkato Wholesale.'), findsOneWidget);
      await _type(tester, const Key('deletePassword'), 'my-password-1');
      await _tap(tester, const Key('deleteUnderstood'));
      await _tap(tester, const Key('deleteAccount'));

      expect(find.text('Your shop will be deleted'), findsOneWidget);
      expect(state.session?.deletionDueOn, DateTime(2027, 1, 17));
      await tester.tap(find.byKey(const Key('scheduledClose')));
      await _settle(tester);
      expect(state.session, isNotNull, reason: 'the owner can still sign in and keep it');
    });
  });

  group('in Amharic, on a small phone with big text', () {
    Future<void> fits(WidgetTester tester, AppState state, Widget screen) async {
      tester.view.physicalSize = const Size(360 * 3, 740 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      await state.setLanguage(AppLanguage.am);
      await tester.pumpWidget(AppScope(
        state: state,
        child: MaterialApp(
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(1.3)),
            child: child!,
          ),
          home: Builder(
            builder: (context) => Scaffold(
              body: TextButton(
                key: const Key('start'),
                onPressed: () => Navigator.of(context)
                    .push(MaterialPageRoute<void>(builder: (_) => screen)),
                child: const Text('start'),
              ),
            ),
          ),
        ),
      ));
      await tester.tap(find.byKey(const Key('start')));
      await _settle(tester);
    }

    testWidgets('a new password, both steps', (tester) async {
      final state = await _state(FakeServer());
      state.about = About.fromJson(Map<String, dynamic>.from(_about));
      await fits(tester, state, const ForgotPasswordScreen());
      expect(tester.takeException(), isNull, reason: 'the number');
      await _type(tester, const Key('resetPhone'), '0911223344');
      await _tap(tester, const Key('resetSend'));
      expect(find.byKey(const Key('resetCode')), findsOneWidget);
      expect(tester.takeException(), isNull, reason: 'the code');
    });

    testWidgets('deleting the account, as the only owner', (tester) async {
      final state = await _state(FakeServer(erasedNow: false), signedIn: true);
      await fits(tester, state, const DeleteAccountScreen());
      expect(find.byKey(const Key('deleteAccount')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the day the shop goes, on every screen', (tester) async {
      tester.view.physicalSize = const Size(360 * 3, 740 * 3);
      tester.view.devicePixelRatio = 3;
      addTearDown(tester.view.reset);
      final server = FakeServer()..dueOn = '2027-01-17';
      final state = await _state(server, signedIn: true);
      await state.setLanguage(AppLanguage.am);
      await tester.pumpWidget(EstockApp(state: state));
      await _settle(tester);
      expect(find.byKey(const Key('keepShop')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('a shop on its way out', () {
    testWidgets('every screen says the day, and the owner can keep it', (tester) async {
      _phone(tester);
      final server = FakeServer()..dueOn = '2027-01-17';
      final state = await _state(server, signedIn: true);
      await tester.pumpWidget(EstockApp(state: state));
      await _settle(tester);

      expect(find.byKey(const Key('deletionBanner')), findsOneWidget);
      await tester.tap(find.byKey(const Key('keepShop')));
      await _settle(tester);
      expect(server.posted.any((p) => p.$1 == '/auth/account/deletion/cancel'), isTrue);
      expect(state.session?.deletionDueOn, isNull);
      expect(find.byKey(const Key('deletionBanner')), findsNothing);
    });

    testWidgets('staff see the day, without a button that is not theirs', (tester) async {
      _phone(tester);
      final server = FakeServer(role: 'salesperson')..dueOn = '2027-01-17';
      final state = await _state(server, signedIn: true);
      await tester.pumpWidget(EstockApp(state: state));
      await _settle(tester);
      expect(find.byKey(const Key('deletionBanner')), findsOneWidget);
      expect(find.byKey(const Key('keepShop')), findsNothing);
    });
  });
}
