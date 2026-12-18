import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/app_state.dart';
import 'package:estock_mobile/core/offline/catalogue_cache.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/models/session.dart';
import 'package:estock_mobile/screens/pending_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The list of what waits on a phone shared at the counter says whose each
/// sale is, and why one from another shop is not sent.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  setUp(() => SharedPreferences.setMockInitialValues({}));

  testWidgets("what waits says whose it is, and another shop's says why",
      (tester) async {
    final prefs = await SharedPreferences.getInstance();
    final outbox = Outbox(preferences: prefs);
    final state = AppState(
      api: ApiClient(
        baseUrl: 'http://test/api/v1',
        httpClient: MockClient((_) async => throw http.ClientException('offline')),
      ),
      outbox: outbox,
      catalogue: CatalogueCache(preferences: prefs),
    );
    state.loading = false;
    state.session = const UserSession(
      userId: 'u-tigist',
      fullName: 'Tigist Bekele',
      email: null,
      tenantId: 't-merkato',
      tenantName: 'Merkato Wholesale',
      currency: 'ETB',
      role: 'salesperson',
      permissions: ['sale:create'],
      branches: [],
    );
    await outbox.add(
      path: '/sales',
      body: {},
      summary: "Abebe's sale",
      maker: const OutboxMaker(
        userId: 'u-abebe',
        name: 'Abebe Kebede',
        tenantId: 't-merkato',
        tenantName: 'Merkato Wholesale',
      ),
    );
    await outbox.add(
      path: '/sales',
      body: {},
      summary: "Selam's sale",
      maker: const OutboxMaker(
        userId: 'u-selam',
        name: 'Selam',
        tenantId: 't-bole',
        tenantName: 'Bole Mini Market',
      ),
    );
    await outbox.add(
      path: '/sales',
      body: {},
      summary: 'My sale',
      maker: const OutboxMaker(
        userId: 'u-tigist',
        name: 'Tigist Bekele',
        tenantId: 't-merkato',
        tenantName: 'Merkato Wholesale',
      ),
    );

    await tester.pumpWidget(AppScope(
      state: state,
      child: const MaterialApp(home: PendingScreen()),
    ));
    await tester.pumpAndSettle();

    expect(find.textContaining('Made by Abebe Kebede'), findsOneWidget);
    expect(
      find.textContaining('Made in Bole Mini Market. '
          'It is sent when someone from that shop signs in.'),
      findsOneWidget,
    );
    // Your own needs no name on it.
    expect(find.textContaining('Made by Tigist'), findsNothing);
  });
}
