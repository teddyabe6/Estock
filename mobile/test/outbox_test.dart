import 'dart:convert';

import 'package:estock_mobile/core/offline/outbox.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Outbox outbox;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    outbox = Outbox(preferences: await SharedPreferences.getInstance());
  });

  test('an added entry is pending and carries an idempotency key', () async {
    final entry = await outbox.add(
      path: '/sales',
      body: {'lines': []},
      summary: 'Sale · 100.00 ETB',
    );

    expect(entry.status, OutboxStatus.pending);
    expect(entry.idempotencyKey, isNotEmpty);
    expect(entry.body['idempotency_key'], entry.idempotencyKey);
    expect((await outbox.pending()).length, 1);
  });

  test('a caller-supplied idempotency key is kept', () async {
    final entry = await outbox.add(
      path: '/sales',
      body: {'idempotency_key': 'from-the-cart'},
      summary: 'Sale',
    );
    expect(entry.idempotencyKey, 'from-the-cart');
  });

  test('entries survive a restart', () async {
    await outbox.add(path: '/sales', body: {}, summary: 'Sale');

    // A new Outbox reading the same storage stands in for a restart.
    final reopened = Outbox(preferences: await SharedPreferences.getInstance());
    final entries = await reopened.all();

    expect(entries.length, 1);
    expect(entries.first.summary, 'Sale');
    expect(entries.first.idempotencyKey, isNotEmpty);
  });

  test('corrupt storage does not brick the app', () async {
    SharedPreferences.setMockInitialValues({'estock.outbox.v1': 'not json'});
    final recovered = Outbox(preferences: await SharedPreferences.getInstance());
    expect(await recovered.all(), isEmpty);
  });

  test('storage that cannot be read at all is put aside, not written over', () async {
    SharedPreferences.setMockInitialValues({'estock.outbox.v1': 'not json'});
    final prefs = await SharedPreferences.getInstance();
    final recovered = Outbox(preferences: prefs);

    await recovered.add(path: '/sales', body: {}, summary: 'The next sale');

    expect((await recovered.all()).single.summary, 'The next sale');
    expect(prefs.getString(Outbox.damagedKey), 'not json');
  });

  test('one entry that cannot be read does not cost the shop the others', () async {
    final prefs = await SharedPreferences.getInstance();
    final first = Outbox(preferences: prefs);
    await first.add(path: '/sales', body: {}, summary: 'Sale 1');
    await first.add(path: '/sales', body: {}, summary: 'Sale 2');
    final stored = jsonDecode(prefs.getString('estock.outbox.v1')!) as List<dynamic>;
    // Something this version cannot make sense of: no path, no body.
    stored.insert(1, {'id': 'x', 'what': 'from another version'});
    await prefs.setString('estock.outbox.v1', jsonEncode(stored));

    final reopened = Outbox(preferences: prefs);
    final seen = await reopened.all();
    expect(seen.map((entry) => entry.summary), ['Sale 1', 'Sale 2']);
    expect(reopened.unreadableCount, 1);

    // The next sale is added to the queue; it does not replace it.
    await reopened.add(path: '/sales', body: {}, summary: 'Sale 3');
    final after = jsonDecode(prefs.getString('estock.outbox.v1')!) as List<dynamic>;
    expect(after.length, 4);
    expect(after.where((item) => (item as Map)['what'] == 'from another version').length, 1,
        reason: 'the unreadable entry is kept as it was, for a version that can read it');

    final again = Outbox(preferences: prefs);
    expect((await again.all()).length, 3);
  });

  test('an entry with no time or key of its own can still be sent', () async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString(
      'estock.outbox.v1',
      jsonEncode([
        {
          'id': 'old-entry',
          'path': '/sales',
          'body': {'lines': []},
        },
      ]),
    );

    final entry = (await Outbox(preferences: prefs).pending()).single;

    expect(entry.path, '/sales');
    expect(entry.idempotencyKey, 'old-entry', reason: 'the same on every try');
    expect(entry.createdAt.isBefore(DateTime(2000)), isTrue, reason: 'sent first');
  });

  test('rejected entries are listed separately and never dropped', () async {
    final entry = await outbox.add(path: '/sales', body: {}, summary: 'Sale');
    entry.status = OutboxStatus.rejected;
    entry.lastError = 'Not enough stock';
    await outbox.update(entry);

    expect(await outbox.pending(), isEmpty);
    expect((await outbox.rejected()).length, 1);
    expect((await outbox.all()).length, 1);
  });

  test('pruning removes old synced entries but keeps pending and rejected', () async {
    final synced = await outbox.add(path: '/sales', body: {}, summary: 'Old sale');
    synced.status = OutboxStatus.synced;
    synced.lastTriedAt = DateTime.now().subtract(const Duration(days: 2));
    await outbox.update(synced);

    final rejected = await outbox.add(path: '/sales', body: {}, summary: 'Refused');
    rejected.status = OutboxStatus.rejected;
    rejected.lastTriedAt = DateTime.now().subtract(const Duration(days: 2));
    await outbox.update(rejected);

    await outbox.add(path: '/sales', body: {}, summary: 'Waiting');

    await outbox.pruneSynced();
    final remaining = await outbox.all();

    expect(remaining.map((e) => e.summary), ['Refused', 'Waiting']);
  });

  test('a recently synced entry is kept so the user can see it', () async {
    final entry = await outbox.add(path: '/sales', body: {}, summary: 'Just now');
    entry.status = OutboxStatus.synced;
    entry.lastTriedAt = DateTime.now();
    await outbox.update(entry);

    await outbox.pruneSynced();
    expect((await outbox.all()).length, 1);
  });

  test('ids are unguessable and unique', () {
    final ids = List.generate(500, (_) => Outbox.newId());
    expect(ids.toSet().length, 500);
    expect(ids.first.length, 24);
  });
}
