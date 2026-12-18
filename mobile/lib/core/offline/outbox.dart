import 'dart:convert';
import 'dart:math';

import 'package:shared_preferences/shared_preferences.dart';

/// What happened to a queued operation.
enum OutboxStatus {
  /// Waiting for a connection.
  pending,

  /// Accepted by the server. The record is kept briefly so the user can see it.
  synced,

  /// The server refused it on its merits — for example the stock ran out while
  /// the device was offline. Needs a person to decide what to do.
  rejected,
}

/// Who made a queued operation, and in which shop.
///
/// A phone at the counter is often shared: one person sells with no
/// connection, signs out, and the next signs in.  What the first made is
/// still theirs when it is finally sent, and it belongs to their shop.
class OutboxMaker {
  const OutboxMaker({
    required this.userId,
    required this.name,
    required this.tenantId,
    required this.tenantName,
  });

  final String userId;
  final String name;
  final String tenantId;
  final String tenantName;
}

/// One operation captured on the device, to be replayed against the API.
///
/// Every entry carries an [idempotencyKey] generated when the operation was
/// captured, never when it is sent. The server deduplicates on that key, so a
/// retry after an ambiguous failure cannot post the same sale twice.
class OutboxEntry {
  OutboxEntry({
    required this.id,
    required this.path,
    required this.body,
    required this.idempotencyKey,
    required this.createdAt,
    required this.summary,
    this.status = OutboxStatus.pending,
    this.attempts = 0,
    this.serverErrors = 0,
    this.lastError,
    this.lastTriedAt,
    this.serverReference,
    this.madeBy,
    this.madeByName,
    this.madeIn,
    this.madeInName,
    this.heldFor,
  });

  final String id;

  /// API path, e.g. `/sales`.
  final String path;
  final Map<String, dynamic> body;
  final String idempotencyKey;
  final DateTime createdAt;

  /// Short human description shown in the pending list, e.g. "Sale · 450.00 ETB".
  final String summary;

  OutboxStatus status;
  int attempts;

  /// How many times the server itself broke on this entry (a 500), as
  /// against being unreachable or busy.  A few in a row and a person looks.
  int serverErrors;
  String? lastError;
  DateTime? lastTriedAt;

  /// Document number the server assigned once accepted.
  String? serverReference;

  /// Who made it and in which shop; empty for work queued by an app from
  /// before this was kept, which goes out under whoever is signed in.
  final String? madeBy;
  final String? madeByName;
  final String? madeIn;
  final String? madeInName;

  /// The person signed in when the server said they may not send this one,
  /// though its maker may.  It waits for somebody else, at best its maker.
  String? heldFor;

  /// Whether [userId] of [tenantId], signed in now, may send this: work of
  /// another shop never goes to this one, and work held for this person
  /// waits for another.
  bool sendableBy(String? userId, String? tenantId) {
    if (madeIn != null && madeIn != tenantId) return false;
    return heldFor == null || heldFor != userId;
  }

  Map<String, dynamic> toJson() => {
        'id': id,
        'path': path,
        'body': body,
        'idempotency_key': idempotencyKey,
        'created_at': createdAt.toIso8601String(),
        'summary': summary,
        'status': status.name,
        'attempts': attempts,
        'server_errors': serverErrors,
        'last_error': lastError,
        'last_tried_at': lastTriedAt?.toIso8601String(),
        'server_reference': serverReference,
        'made_by': madeBy,
        'made_by_name': madeByName,
        'made_in': madeIn,
        'made_in_name': madeInName,
        'held_for': heldFor,
      };

  /// Reads an entry back.  What must be there is what it takes to send it:
  /// where to, and what.  Anything else missing — as in an entry written by
  /// another version of the app — gets a safe stand-in, because an entry
  /// that cannot be read cannot be sent, and it is somebody's sale.
  static OutboxEntry fromJson(Map<String, dynamic> json) {
    final body = Map<String, dynamic>.from(json['body'] as Map);
    final id = json['id'] as String;
    return OutboxEntry(
        id: id,
        path: json['path'] as String,
        body: body,
        // The key must be the same on every try; the entry's own id is.
        idempotencyKey: json['idempotency_key'] as String? ??
            body['idempotency_key'] as String? ??
            id,
        // With no time of its own it goes first: it is at least as old as
        // anything written since.
        createdAt: DateTime.tryParse(json['created_at'] as String? ?? '') ??
            DateTime.fromMillisecondsSinceEpoch(0),
        summary: json['summary'] as String? ?? 'Pending operation',
        status: OutboxStatus.values.firstWhere(
          (value) => value.name == json['status'],
          orElse: () => OutboxStatus.pending,
        ),
        attempts: json['attempts'] as int? ?? 0,
        serverErrors: json['server_errors'] as int? ?? 0,
        lastError: json['last_error'] as String?,
        lastTriedAt: json['last_tried_at'] == null
            ? null
            : DateTime.tryParse(json['last_tried_at'] as String),
        serverReference: json['server_reference'] as String?,
        madeBy: json['made_by'] as String?,
        madeByName: json['made_by_name'] as String?,
        madeIn: json['made_in'] as String?,
        madeInName: json['made_in_name'] as String?,
        heldFor: json['held_for'] as String?,
      );
  }
}

/// Durable queue of operations captured while offline.
///
/// Entries survive an app restart. Order is preserved: operations replay in the
/// order they were captured, so a sale recorded before a stock adjustment is
/// posted first.
class Outbox {
  Outbox({SharedPreferences? preferences}) : _preferences = preferences;

  static const _storageKey = 'estock.outbox.v1';

  /// Where a stored queue that could not be read at all is put, untouched.
  static const damagedKey = '$_storageKey.damaged';

  SharedPreferences? _preferences;
  List<OutboxEntry>? _cache;

  /// Stored entries that could not be read back.  They stay in the stored
  /// queue exactly as they were, through every save: one of them must never
  /// cost the shop the others, and a later version of the app, or support,
  /// may still be able to read it.
  final List<dynamic> _unreadable = [];

  /// How many stored entries this version of the app cannot read.
  int get unreadableCount => _unreadable.length;

  Future<SharedPreferences> get _prefs async =>
      _preferences ??= await SharedPreferences.getInstance();

  Future<List<OutboxEntry>> all() async {
    if (_cache != null) return List.unmodifiable(_cache!);
    final prefs = await _prefs;
    final raw = prefs.getString(_storageKey);
    _cache = [];
    if (raw != null && raw.isNotEmpty) {
      dynamic decoded;
      try {
        decoded = jsonDecode(raw);
      } catch (_) {
        decoded = null;
      }
      if (decoded is List) {
        // Entry by entry.  Read as one piece, a single entry that would not
        // parse emptied the whole queue, and the next sale then wrote that
        // empty queue over every sale that had been waiting.
        for (final item in decoded) {
          try {
            _cache!.add(OutboxEntry.fromJson(Map<String, dynamic>.from(item as Map)));
          } catch (_) {
            _unreadable.add(item);
          }
        }
      } else {
        // Nothing here reads as a queue.  The app must still start, so it
        // starts with an empty one — but what was stored is put aside
        // first, not written over.
        if (prefs.getString(damagedKey) == null) {
          await prefs.setString(damagedKey, raw);
        }
      }
    }
    return List.unmodifiable(_cache!);
  }

  Future<List<OutboxEntry>> pending() async =>
      (await all()).where((entry) => entry.status == OutboxStatus.pending).toList();

  Future<List<OutboxEntry>> rejected() async =>
      (await all()).where((entry) => entry.status == OutboxStatus.rejected).toList();

  Future<OutboxEntry> add({
    required String path,
    required Map<String, dynamic> body,
    required String summary,
    OutboxMaker? maker,
  }) async {
    await all();
    final entry = OutboxEntry(
      id: newId(),
      path: path,
      body: body,
      // Generated at capture time, so every replay of this operation carries
      // the same key and the server posts it at most once.
      idempotencyKey: body['idempotency_key'] as String? ?? newId(),
      createdAt: DateTime.now(),
      summary: summary,
      madeBy: maker?.userId,
      madeByName: maker?.name,
      madeIn: maker?.tenantId,
      madeInName: maker?.tenantName,
    );
    entry.body['idempotency_key'] = entry.idempotencyKey;
    _cache!.add(entry);
    await _save();
    return entry;
  }

  Future<void> update(OutboxEntry entry) async {
    await all();
    final index = _cache!.indexWhere((item) => item.id == entry.id);
    if (index >= 0) {
      _cache![index] = entry;
      await _save();
    }
  }

  Future<void> remove(String id) async {
    await all();
    _cache!.removeWhere((entry) => entry.id == id);
    await _save();
  }

  /// Drop entries that were accepted more than [keepFor] ago, so the "recently
  /// synced" list does not grow without bound.
  Future<void> pruneSynced({Duration keepFor = const Duration(hours: 12)}) async {
    await all();
    final cutoff = DateTime.now().subtract(keepFor);
    final before = _cache!.length;
    _cache!.removeWhere((entry) =>
        entry.status == OutboxStatus.synced &&
        (entry.lastTriedAt ?? entry.createdAt).isBefore(cutoff));
    if (_cache!.length != before) await _save();
  }

  Future<void> clear() async {
    _cache = [];
    _unreadable.clear();
    await _save();
  }

  Future<void> _save() async {
    final prefs = await _prefs;
    await prefs.setString(
      _storageKey,
      jsonEncode([
        ..._cache!.map((entry) => entry.toJson()),
        ..._unreadable,
      ]),
    );
  }

  static final Random _random = Random.secure();

  /// Unguessable id, also used as the idempotency key.
  static String newId() {
    const chars = 'abcdefghijklmnopqrstuvwxyz0123456789';
    return List.generate(24, (_) => chars[_random.nextInt(chars.length)]).join();
  }
}
