import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/core/offline/sync_service.dart';
import 'package:estock_mobile/core/version.dart';
import 'package:estock_mobile/main.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The platform console can say a version of the app may no longer be used.
/// The app then stops and says where to get the new one, and keeps every
/// sale it has not sent yet for the new version to send.

class _StaticConnectivity implements Connectivity {
  @override
  Future<List<ConnectivityResult>> checkConnectivity() async =>
      [ConnectivityResult.wifi];

  @override
  Stream<List<ConnectivityResult>> get onConnectivityChanged =>
      const Stream.empty();

  @override
  noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

http.Response _json(Object body, [int status = 200]) => http.Response(
      jsonEncode(body),
      status,
      headers: {'content-type': 'application/json'},
    );

http.Response _mustUpdate() => _json({
      'code': 'app_update_required',
      'message': 'This version of Suqe can no longer be used. Update it from https://suqe.et/app',
    }, 426);

Map<String, dynamic> _version({required bool required, bool available = true}) => {
      'your_version': appVersion,
      'minimum_version': required ? '9.0.0' : null,
      'latest_version': '9.1.0',
      'download_url': 'https://suqe.et/app',
      'update_required': required,
      'update_available': available,
    };

Future<AppState> _phone(Future<http.Response> Function(http.Request) answer) async {
  final prefs = await SharedPreferences.getInstance();
  final state = AppState(
    api: ApiClient(baseUrl: 'http://test/api/v1', httpClient: MockClient(answer)),
    outbox: Outbox(preferences: prefs),
    catalogue: CatalogueCache(preferences: prefs),
  );
  state.loading = false;
  state.session = const UserSession(
    userId: 'u1',
    fullName: 'Tigist Bekele',
    email: 'tigist@merkato-demo.et',
    tenantId: 't1',
    tenantName: 'Merkato Wholesale',
    currency: 'ETB',
    role: 'owner',
    permissions: ['sale:view'],
    branches: [Branch(id: 'b1', name: 'Merkato Main', isDefault: true)],
  );
  return state;
}

Future<void> _open(WidgetTester tester, AppState state) async {
  tester.view.physicalSize = const Size(390 * 3, 844 * 3);
  tester.view.devicePixelRatio = 3;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(EstockApp(state: state));
  await tester.pump();
  await tester.pump(const Duration(seconds: 1));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  test('the version the app says is the one it is built as', () {
    final pubspec = File('pubspec.yaml').readAsStringSync();
    final built = RegExp(r'^version:\s*(\S+)\s*$', multiLine: true)
        .firstMatch(pubspec)!
        .group(1);
    expect(appVersion, built,
        reason: 'lib/core/version.dart and pubspec.yaml must say the same');
  });

  test('every request says which version sent it', () async {
    final seen = <String?>[];
    final api = ApiClient(
      baseUrl: 'http://test/api/v1',
      httpClient: MockClient((request) async {
        seen.add(request.headers['X-App-Version']);
        return _json({'ok': true});
      }),
    );
    await api.get('/auth/session');
    await api.post('/sales', body: {});
    await api.getBytes('/files/slip');
    expect(seen, [appVersion, appVersion, appVersion]);
  });

  test('a sale waiting to be sent keeps its place when the app must update',
      () async {
    SharedPreferences.setMockInitialValues({});
    final outbox = Outbox(preferences: await SharedPreferences.getInstance());
    final api = ApiClient(
      baseUrl: 'http://test/api/v1',
      httpClient: MockClient((request) async => _mustUpdate()),
    )..token = 'test-token';
    var told = '';
    api.onUpdateRequired = (message) => told = message;
    final sync = SyncService(api: api, outbox: outbox, connectivity: _StaticConnectivity());

    await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    final result = await sync.sync();

    expect(result.rejected, 0, reason: 'nothing was wrong with the sale itself');
    final entry = (await outbox.all()).single;
    expect(entry.status, OutboxStatus.pending);
    expect(entry.lastError, 'Get the new Suqe to finish sending this.');
    expect(told, contains('can no longer be used'));
  });

  testWidgets('a refused version shows where to get the new one, over everything',
      (tester) async {
    var refuse = false;
    final state = await _phone((request) async {
      if (request.url.path.endsWith('/app/version')) {
        return _json(_version(required: refuse));
      }
      if (refuse) return _mustUpdate();
      return _json({'today': {'net_sales': '0', 'sale_count': 0, 'items_sold': '0'}});
    });
    await _open(tester, state);
    expect(find.byKey(const Key('getUpdate')), findsNothing);

    // A screen opened on top of Home, when the platform raises the minimum.
    final navigator = tester.state<NavigatorState>(find.byType(Navigator).first);
    navigator.push(MaterialPageRoute<void>(
      builder: (_) => const Scaffold(body: Text('Counting stock')),
    ));
    await tester.pump(const Duration(seconds: 1));
    refuse = true;
    await expectLater(state.api.get('/stock/counts'), throwsA(isA<ApiException>()));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Counting stock'), findsNothing);
    expect(find.byKey(const Key('getUpdate')), findsOneWidget);
    expect(state.update.downloadUrl, 'https://suqe.et/app');
    expect(find.text('This version: $appVersion'), findsOneWidget);

    // Lowered again in the console: checking again lets the app back in.
    refuse = false;
    await tester.tap(find.byKey(const Key('checkUpdateAgain')));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const Key('getUpdate')), findsNothing);
  });

  testWidgets('a newer version that is not needed yet is only mentioned',
      (tester) async {
    final state = await _phone((request) async {
      if (request.url.path.endsWith('/app/version')) {
        return _json(_version(required: false));
      }
      return _json({'today': {'net_sales': '0', 'sale_count': 0, 'items_sold': '0'}});
    });
    await state.checkForUpdate();
    await _open(tester, state);

    expect(find.byKey(const Key('getUpdate')), findsNothing);
    expect(find.byKey(const Key('updateNudge')), findsOneWidget);
    expect(find.text('A new version of Suqe is ready'), findsOneWidget);

    await tester.tap(find.byKey(const Key('dismissUpdate')));
    await tester.pump();
    expect(find.byKey(const Key('updateNudge')), findsNothing);
  });

  test('a server from before versions were asked about changes nothing',
      () async {
    final state = await _phone((request) async => _json({'detail': 'Not Found'}, 404));
    await state.checkForUpdate();
    expect(state.update.required, isFalse);
    expect(state.update.nudge, isFalse);
  });
}
