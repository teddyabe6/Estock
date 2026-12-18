import 'dart:async';
import 'dart:convert';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:estock_mobile/core/api_client.dart';
import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:estock_mobile/core/offline/sync_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Connectivity that never reports a change, so tests drive sync directly.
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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Outbox outbox;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    outbox = Outbox(preferences: await SharedPreferences.getInstance());
  });

  SyncService serviceWith(MockClient client) {
    final api = ApiClient(baseUrl: 'http://test/api/v1', httpClient: client);
    api.token = 'test-token';
    return SyncService(
      api: api,
      outbox: outbox,
      connectivity: _StaticConnectivity(),
    );
  }

  test('an accepted sale is marked synced and records its number', () async {
    final service = serviceWith(MockClient((request) async =>
        http.Response(jsonEncode({'sale': {'number': 'S-2026-000042'}}), 201)));

    await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    final result = await service.sync();

    expect(result.synced, 1);
    expect(result.rejected, 0);
    final entry = (await outbox.all()).single;
    expect(entry.status, OutboxStatus.synced);
    expect(entry.serverReference, 'S-2026-000042');
  });

  test('every replay sends the same idempotency key', () async {
    final keysSeen = <String>[];
    final service = serviceWith(MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      keysSeen.add(body['idempotency_key'] as String);
      // First attempt fails at the network; second succeeds.
      if (keysSeen.length == 1) throw http.ClientException('offline');
      return http.Response(jsonEncode({'sale': {'number': 'S-1'}}), 201);
    }));

    await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    await service.sync();
    await service.sync();

    expect(keysSeen.length, 2);
    expect(keysSeen.first, keysSeen.last,
        reason: 'the server deduplicates on this key, so it must not change');
  });

  test('a sale the server refuses is rejected, not dropped', () async {
    // Two phones both sold the last unit offline; this is the second one.
    final service = serviceWith(MockClient((request) async => http.Response(
          jsonEncode({
            'code': 'insufficient_stock',
            'message': 'Not enough stock for Berbere 1kg: 0 available, 1 required',
          }),
          409,
        )));

    await outbox.add(path: '/sales', body: {}, summary: 'Sale · 450.00 ETB');
    final result = await service.sync();

    expect(result.rejected, 1);
    final entry = (await outbox.all()).single;
    expect(entry.status, OutboxStatus.rejected);
    expect(entry.lastError, contains('Not enough stock'));
    // The record is kept so a person can decide what to do about it.
    expect((await outbox.all()).length, 1);
  });

  test('a network failure leaves the entry pending for a later retry', () async {
    final service = serviceWith(
        MockClient((request) async => throw http.ClientException('no route')));

    await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    final result = await service.sync();

    expect(result.synced, 0);
    expect(result.rejected, 0);
    expect((await outbox.pending()).length, 1);
    expect(service.isOnline, isFalse);
  });

  test('an expired session keeps the work instead of discarding it', () async {
    final service = serviceWith(MockClient((request) async => http.Response(
          jsonEncode({'code': 'not_authenticated', 'message': 'Session expired'}),
          401,
        )));

    await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    await service.sync();

    final entry = (await outbox.all()).single;
    expect(entry.status, OutboxStatus.pending);
    expect(entry.lastError, contains('Sign in again'));
  });

  test('queued sales replay oldest first', () async {
    final order = <String>[];
    final service = serviceWith(MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      order.add(body['label'] as String);
      return http.Response(jsonEncode({'sale': {'number': 'S-1'}}), 201);
    }));

    await outbox.add(path: '/sales', body: {'label': 'first'}, summary: 'First');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await outbox.add(path: '/sales', body: {'label': 'second'}, summary: 'Second');
    await Future<void>.delayed(const Duration(milliseconds: 5));
    await outbox.add(path: '/sales', body: {'label': 'third'}, summary: 'Third');

    await service.sync();

    expect(order, ['first', 'second', 'third'],
        reason: 'stock must be drawn down in the order the shop sold');
  });

  test('sync stops at the first network failure rather than hammering', () async {
    var attempts = 0;
    final service = serviceWith(MockClient((request) async {
      attempts++;
      throw http.ClientException('offline');
    }));

    for (var i = 0; i < 5; i++) {
      await outbox.add(path: '/sales', body: {}, summary: 'Sale $i');
    }
    await service.sync();

    expect(attempts, 1);
    expect((await outbox.pending()).length, 5);
  });

  test('a rejected entry can be retried after the cause is fixed', () async {
    var shouldFail = true;
    final service = serviceWith(MockClient((request) async {
      if (shouldFail) {
        return http.Response(
          jsonEncode({'code': 'insufficient_stock', 'message': 'Not enough stock'}),
          409,
        );
      }
      return http.Response(jsonEncode({'sale': {'number': 'S-9'}}), 201);
    }));

    final entry = await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    await service.sync();
    expect(service.rejectedCount, 1);

    // Stock was received, so the sale can go through now.
    shouldFail = false;
    await service.retryRejected(entry.id);
    await service.sync();

    expect((await outbox.all()).single.status, OutboxStatus.synced);
  });

  test('counts reflect what is waiting and what needs attention', () async {
    final service = serviceWith(MockClient((request) async => http.Response(
          jsonEncode({'code': 'insufficient_stock', 'message': 'No stock'}),
          409,
        )));

    await outbox.add(path: '/sales', body: {}, summary: 'Will fail');
    await service.refreshCounts();
    expect(service.pendingCount, 1);
    expect(service.hasUnsyncedWork, isTrue);

    await service.sync();
    expect(service.pendingCount, 0);
    expect(service.rejectedCount, 1);
    expect(service.hasUnsyncedWork, isTrue);

    await service.dismissRejected((await outbox.all()).single.id);
    expect(service.hasUnsyncedWork, isFalse);
  });

  test('submitting while offline queues without sending', () async {
    var calls = 0;
    final service = serviceWith(MockClient((request) async {
      calls++;
      throw http.ClientException('offline');
    }));

    // First attempt discovers there is no connection.
    await outbox.add(path: '/sales', body: {}, summary: 'Probe');
    await service.sync();
    expect(service.isOnline, isFalse);
    final callsAfterProbe = calls;

    final result = await service.submit(
      path: '/sales',
      body: {'lines': []},
      summary: 'Sale · 100.00 ETB',
    );

    expect(result.isQueued, isTrue, reason: 'queued, not posted');
    expect(calls, callsAfterProbe, reason: 'no request while known to be offline');
    expect(service.pendingCount, 2);
  });

  test('a refusal is told apart from a queue', () async {
    // Both leave the caller without a document number, and they could not
    // mean more different things to somebody standing at a counter.
    final service = serviceWith(MockClient((request) async => http.Response(
          jsonEncode({
            'code': 'overpayment',
            'message': 'Payments of 1000.00 exceed the sale total of 720.00',
          }),
          422,
          headers: {'content-type': 'application/json'},
        )));

    final result = await service.submit(
      path: '/sales',
      body: {'lines': []},
      summary: 'Sale · 720.00 ETB',
    );

    expect(result.isRefused, isTrue);
    expect(result.isQueued, isFalse);
    expect(result.reason, contains('exceed the sale total'));
    expect(result.entryId, isNotNull);

    // And the caller can throw the refused copy away, having the work in
    // front of them still.
    await service.dismissRejected(result.entryId!);
    expect(await outbox.all(), isEmpty);
  });

  group('only the server saying yes counts as a sale saved', () {
    // What the mobile network, a wifi sign-in page or a proxy can answer in
    // the server's place.  Each used to mark the sale as sent, and a sale
    // marked sent is deleted from this phone twelve hours later.
    final notTheServer = <String, http.Response>{
      'a page from the network in between': http.Response(
        '<html><body>Please top up your balance</body></html>',
        200,
        headers: {'content-type': 'text/html'},
      ),
      'a redirect to somewhere else': http.Response(
        '',
        302,
        headers: {'location': 'http://portal.example/login'},
      ),
      'an answer that cannot be read': http.Response.bytes([0xff, 0xfe, 0xfd], 200),
      'an answer that is not a sale': http.Response(
        jsonEncode({'status': 'ok'}),
        200,
        headers: {'content-type': 'application/json'},
      ),
    };

    for (final MapEntry(key: name, value: response) in notTheServer.entries) {
      test('$name keeps a queued sale waiting', () async {
        final service = serviceWith(MockClient((request) async => response));
        await outbox.add(path: '/sales', body: {}, summary: 'Sale');

        final result = await service.sync();

        expect(result.synced, 0);
        expect(result.rejected, 0);
        final entry = (await outbox.all()).single;
        expect(entry.status, OutboxStatus.pending);
        expect(service.pendingCount, 1);
      });

      test('$name tells the cashier the sale is on this phone', () async {
        final service = serviceWith(MockClient((request) async => response));

        final result = await service.submit(path: '/sales', body: {}, summary: 'Sale');

        expect(result.isQueued, isTrue);
        expect((await outbox.all()).single.status, OutboxStatus.pending);
      });
    }

    test('the sale goes through once the real server answers', () async {
      var real = false;
      final service = serviceWith(MockClient((request) async => real
          ? http.Response(jsonEncode({'sale': {'number': 'S-2026-000007'}}), 201)
          : http.Response('<html>Sign in to this wifi</html>', 200)));
      await outbox.add(path: '/sales', body: {}, summary: 'Sale');

      await service.sync();
      expect((await outbox.all()).single.status, OutboxStatus.pending);

      real = true;
      final result = await service.sync();
      expect(result.synced, 1);
      expect((await outbox.all()).single.serverReference, 'S-2026-000007');
    });
  });

  group('a server having a bad moment', () {
    // Busy, restarting, behind a proxy that cannot reach it, or asking the
    // phone to slow down.  None of it is about the sale.
    for (final (status, body) in [
      (502, '<html><body>502 Bad Gateway</body></html>'),
      (503, '<html>Service Unavailable</html>'),
      (504, '<html>Gateway Timeout</html>'),
      (429, '{"code":"rate_limited","message":"Too many attempts."}'),
      (500, 'Internal Server Error'),
    ]) {
      test('HTTP $status leaves every queued sale waiting, in order', () async {
        var posts = 0;
        final service = serviceWith(MockClient((request) async {
          posts++;
          return http.Response(body, status);
        }));
        for (var i = 0; i < 3; i++) {
          await outbox.add(path: '/sales', body: {}, summary: 'Sale $i');
        }

        final result = await service.sync();

        expect(result.rejected, 0);
        expect(result.stillPending, 3);
        expect(posts, 1, reason: 'stop at the first; do not hammer a server that is down');
        expect(service.rejectedCount, 0);
        expect((await outbox.pending()).first.lastError, isNotNull);
      });

      test('HTTP $status with the cashier watching says "saved on this phone"', () async {
        final service = serviceWith(
            MockClient((request) async => http.Response(body, status)));

        final result = await service.submit(path: '/sales', body: {}, summary: 'Sale');

        expect(result.isQueued, isTrue);
        expect(result.isRefused, isFalse);
        expect((await outbox.all()).single.status, OutboxStatus.pending);
      });
    }

    test('the waiting sales go through when the server is back', () async {
      var down = true;
      final service = serviceWith(MockClient((request) async => down
          ? http.Response('<html>Service Unavailable</html>', 503)
          : http.Response(jsonEncode({'sale': {'number': 'S-1'}}), 201)));
      for (var i = 0; i < 3; i++) {
        await outbox.add(path: '/sales', body: {}, summary: 'Sale $i');
      }
      await service.sync();
      await service.sync();
      expect(service.pendingCount, 3);

      down = false;
      final result = await service.sync();

      expect(result.synced, 3);
      expect(service.pendingCount, 0);
    });

    test('a server that breaks on one sale every time hands it to a person', () async {
      // Not a bad moment: this sale will never go through as it is, and the
      // sales behind it must not wait for ever.
      final service = serviceWith(MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        return body['broken'] == true
            ? http.Response('Internal Server Error', 500)
            : http.Response(jsonEncode({'sale': {'number': 'S-2'}}), 201);
      }));
      await outbox.add(path: '/sales', body: {'broken': true}, summary: 'Breaks');
      await outbox.add(path: '/sales', body: {}, summary: 'Fine');

      for (var i = 0; i < 4; i++) {
        await service.sync();
      }
      expect(service.rejectedCount, 0);
      expect(service.pendingCount, 2);

      final result = await service.sync();

      expect(result.rejected, 1);
      expect(result.synced, 1);
      final entries = await outbox.all();
      expect(entries.first.status, OutboxStatus.rejected);
      expect(entries.last.status, OutboxStatus.synced);
    });

    test('a refusal on its merits is still a refusal', () async {
      final service = serviceWith(MockClient((request) async => http.Response(
            jsonEncode({'code': 'insufficient_stock', 'message': 'Not enough stock'}),
            409,
          )));
      await outbox.add(path: '/sales', body: {}, summary: 'Sale');

      final result = await service.sync();

      expect(result.rejected, 1);
    });
  });

  group('one sale is never on its way twice', () {
    Future<void> settle() async {
      for (var i = 0; i < 20; i++) {
        await Future<void>.delayed(Duration.zero);
      }
    }

    test('a drain that starts while the till waits for its answer sends nothing', () async {
      final keys = <String>[];
      final answer = Completer<http.Response>();
      final service = serviceWith(MockClient((request) {
        keys.add((jsonDecode(request.body) as Map)['idempotency_key'] as String);
        return answer.future;
      }));

      // The cashier taps "Complete sale": the request is in the air.
      final watched = service.submit(
        path: '/sales',
        body: {'idempotency_key': 'one-sale'},
        summary: 'Sale',
      );
      await settle();
      // The two-minute sweep, a reconnect or "try now" fires meanwhile.
      final drain = service.sync();
      await settle();
      expect(keys, ['one-sale'], reason: 'the drain must leave it to the till');

      answer.complete(http.Response(
          jsonEncode({'sale': {'id': 's1', 'number': 'S-2026-000077'}}), 201));
      final result = await watched;
      final drained = await drain;

      expect(result.isDone, isTrue);
      expect(drained.rejected, 0);
      final entry = (await outbox.all()).single;
      expect(entry.status, OutboxStatus.synced);
      expect(entry.serverReference, 'S-2026-000077');
      expect(service.rejectedCount, 0);
    });

    test('two drains asked for in the same instant send each sale once', () async {
      var posts = 0;
      final service = serviceWith(MockClient((request) async {
        posts++;
        await Future<void>.delayed(const Duration(milliseconds: 10));
        return http.Response(jsonEncode({'sale': {'number': 'S-1'}}), 201);
      }));
      await outbox.add(path: '/sales', body: {}, summary: 'Sale');

      await Future.wait([service.sync(), service.sync()]);

      expect(posts, 1);
      expect(service.isSyncing, isFalse);
    });

    test('a sale left waiting by a drain is picked up by the next one', () async {
      final service = serviceWith(MockClient((request) async =>
          http.Response(jsonEncode({'sale': {'number': 'S-1'}}), 201)));
      await outbox.add(path: '/sales', body: {}, summary: 'Sale');

      final first = await service.sync();
      expect(first.synced, 1);
      await outbox.add(path: '/sales', body: {}, summary: 'Another');
      final second = await service.sync();
      expect(second.synced, 1);
    });
  });

  group('a phone shared at the counter', () {
    const abebe = OutboxMaker(
      userId: 'u-abebe',
      name: 'Abebe',
      tenantId: 't-merkato',
      tenantName: 'Merkato Wholesale',
    );
    const tigist = OutboxMaker(
      userId: 'u-tigist',
      name: 'Tigist',
      tenantId: 't-merkato',
      tenantName: 'Merkato Wholesale',
    );
    const selam = OutboxMaker(
      userId: 'u-selam',
      name: 'Selam',
      tenantId: 't-bole',
      tenantName: 'Bole Mini Market',
    );

    SyncService signedInAs(OutboxMaker? who, MockClient client) {
      final api = ApiClient(baseUrl: 'http://test/api/v1', httpClient: client);
      api.token = 'test-token';
      return SyncService(
        api: api,
        outbox: outbox,
        connectivity: _StaticConnectivity(),
        signedIn: () => who,
      );
    }

    Future<OutboxEntry> madeBy(OutboxMaker who, {String summary = 'Sale'}) =>
        outbox.add(
          path: '/sales',
          body: {'salesperson_id': who.userId},
          summary: summary,
          maker: who,
        );

    test('what is queued remembers who made it, and in which shop', () async {
      final service = signedInAs(
          abebe, MockClient((request) async => throw http.ClientException('offline')));

      await service.submit(path: '/sales', body: {}, summary: 'Sale');

      final entry = (await outbox.all()).single;
      expect(entry.madeBy, 'u-abebe');
      expect(entry.madeByName, 'Abebe');
      expect(entry.madeIn, 't-merkato');
      expect(entry.madeInName, 'Merkato Wholesale');
      // And it survives the phone being turned off and on.
      final reread = OutboxEntry.fromJson(entry.toJson());
      expect(
        [reread.madeBy, reread.madeByName, reread.madeIn, reread.madeInName],
        ['u-abebe', 'Abebe', 't-merkato', 'Merkato Wholesale'],
      );
    });

    test("a colleague's sale goes out under its maker's name", () async {
      final sent = <Map<String, dynamic>>[];
      final service = signedInAs(tigist, MockClient((request) async {
        sent.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(jsonEncode({'sale': {'number': 'S-7'}}), 201);
      }));

      await madeBy(abebe);
      final result = await service.sync();

      expect(result.synced, 1);
      expect(sent.single['salesperson_id'], 'u-abebe');
      // The phone's clock as it sent, for the server to correct by.
      expect(DateTime.tryParse(sent.single['sent_at'] as String), isNotNull);
    });

    test("another shop's sale never goes to this one", () async {
      final sent = <String>[];
      final service = signedInAs(tigist, MockClient((request) async {
        sent.add((jsonDecode(request.body) as Map)['salesperson_id'] as String);
        return http.Response(jsonEncode({'sale': {'number': 'S-8'}}), 201);
      }));

      await madeBy(selam, summary: 'Bole sale');
      await madeBy(abebe, summary: 'Merkato sale');
      final result = await service.sync();

      // Merkato's went; Bole's waits, and did not hold Merkato's up.
      expect(sent, ['u-abebe']);
      expect(result.synced, 1);
      final waiting = await outbox.pending();
      expect(waiting.single.summary, 'Bole sale');
      expect(waiting.single.status, OutboxStatus.pending);
    });

    test("and goes once somebody from that shop signs in", () async {
      final client = MockClient((request) async =>
          http.Response(jsonEncode({'sale': {'number': 'B-1'}}), 201));
      await madeBy(selam);

      await signedInAs(tigist, client).sync();
      expect((await outbox.pending()).length, 1);

      await signedInAs(selam, client).sync();
      expect(await outbox.pending(), isEmpty);
    });

    test('a sale the signed-in person may not send waits for its maker', () async {
      // A stock keeper signed in after the salesperson: the server says no
      // to them, not to the sale.
      var answer = 403;
      final service = signedInAs(tigist, MockClient((request) async {
        if (answer == 403) {
          return http.Response(
            jsonEncode({
              'code': 'permission_denied',
              'message': 'You do not have permission to perform this action',
            }),
            403,
          );
        }
        return http.Response(jsonEncode({'sale': {'number': 'S-9'}}), 201);
      }));

      await madeBy(abebe, summary: "Abebe's sale");
      await madeBy(tigist, summary: "Tigist's sale");
      final first = await service.sync();

      // Only her own sale counts as refused; Abebe's is not thrown out
      // for who happens to be signed in.
      expect(first.rejected, 1);
      final held = (await outbox.all()).firstWhere((e) => e.summary == "Abebe's sale");
      expect(held.status, OutboxStatus.pending);
      expect(held.heldFor, 'u-tigist');
      expect(held.lastError, contains('Abebe'));

      // Tigist's own sale was still tried after it, not stuck behind it.
      final own = (await outbox.all()).firstWhere((e) => e.summary == "Tigist's sale");
      expect(own.status, OutboxStatus.rejected,
          reason: "her own sale refused is a refusal like any other");

      // While Tigist is signed in, it is not tried again.
      answer = 201;
      final again = await service.sync();
      expect(again.synced, 0);

      // Abebe signs in: it goes.
      final abebes = signedInAs(abebe, MockClient((request) async =>
          http.Response(jsonEncode({'sale': {'number': 'S-10'}}), 201)));
      final last = await abebes.sync();
      expect(last.synced, 1);
      final sent = (await outbox.all()).firstWhere((e) => e.summary == "Abebe's sale");
      expect(sent.status, OutboxStatus.synced);
      expect(sent.heldFor, isNull);
    });

    test('work queued before this was kept goes out as it always did', () async {
      final service = signedInAs(tigist, MockClient((request) async =>
          http.Response(jsonEncode({'sale': {'number': 'S-11'}}), 201)));

      await outbox.add(path: '/sales', body: {}, summary: 'Old sale');
      final result = await service.sync();

      expect(result.synced, 1);
    });
  });
}
