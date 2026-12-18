import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';

import '../../l10n/strings.dart';
import '../api_client.dart';
import 'outbox.dart';

/// What became of something handed to the server while somebody watched.
enum Submitted {
  /// The server took it.
  done,

  /// There was no connection, so it is waiting on this phone.
  queued,

  /// The server refused it, and said why.
  refused,
}

/// The outcome of one submission, and what to tell the person who made it.
///
/// Kept apart from "queued" deliberately.  A refusal and a lost connection
/// both leave the caller without a document number, and telling somebody
/// standing at a counter that their sale is "saved on this phone" when the
/// server has in fact thrown it out is the worst of both: they walk away,
/// the goods go with the customer, and the sale never existed.
class SubmitResult {
  const SubmitResult(this.outcome, {this.body, this.reason, this.entryId});

  final Submitted outcome;

  /// What the server sent back, when it took it.
  final Map<String, dynamic>? body;

  /// Why it was refused, in the server's own words.
  final String? reason;

  /// The outbox entry, so a caller that still has the work on screen can
  /// throw the rejected copy away rather than leave a scary banner behind.
  final String? entryId;

  bool get isDone => outcome == Submitted.done;
  bool get isQueued => outcome == Submitted.queued;
  bool get isRefused => outcome == Submitted.refused;
}

/// Result of one drain of the outbox.
class SyncResult {
  const SyncResult({this.synced = 0, this.rejected = 0, this.stillPending = 0});

  final int synced;
  final int rejected;
  final int stillPending;

  bool get didAnything => synced > 0 || rejected > 0;
}

/// Replays queued operations once the device is back online.
///
/// ## The conflict policy
///
/// The server stays the authority. An operation captured offline is
/// **provisional** until the server accepts it, and the app says so in the
/// interface rather than implying the sale is final.
///
/// On replay there are three outcomes:
///
/// * **Accepted** — the server posts it and returns the document number. The
///   entry is marked synced. Because the idempotency key was generated when the
///   operation was captured, replaying an operation the server already accepted
///   returns the same record instead of creating a second one.
/// * **Refused on its merits** (4xx) — for example two phones both sold the last
///   unit while offline, and the second one now fails with `insufficient_stock`.
///   The entry is marked *rejected* and surfaced to a person. It is never
///   silently dropped, and the app never invents a correction on its own: what
///   to do about a sale that cannot be posted is a business decision.
/// * **Could not reach the server**, or the server was busy, restarting or
///   broke (5xx, 429) — the entry stays pending and is retried.  Only a
///   server that breaks on the same entry several times running hands it to
///   a person.
///
/// Sales replay strictly in the order they were captured, so the stock the
/// server sees is drawn down in the same order the shop actually sold.
class SyncService extends ChangeNotifier {
  SyncService({
    required ApiClient api,
    required Outbox outbox,
    Connectivity? connectivity,
    OutboxMaker? Function()? signedIn,
  })  : _api = api,
        _outbox = outbox,
        _connectivity = connectivity ?? Connectivity(),
        _signedIn = signedIn ?? (() => null);

  final ApiClient _api;
  final Outbox _outbox;
  final Connectivity _connectivity;

  /// Who is signed in now, and in which shop: whoever makes work queued
  /// now, and whose session sends what is waiting.
  final OutboxMaker? Function() _signedIn;

  StreamSubscription<List<ConnectivityResult>>? _subscription;
  Timer? _retryTimer;

  /// A server that breaks on the same entry this many times running is not
  /// having a bad moment; the entry goes to a person, and the queue moves on.
  static const _serverErrorsBeforeAPersonLooks = 5;

  bool _online = true;
  bool _syncing = false;

  /// The entries on their way to the server right now.
  final Set<String> _sending = {};
  int _pendingCount = 0;
  int _rejectedCount = 0;

  bool get isOnline => _online;
  bool get isSyncing => _syncing;
  int get pendingCount => _pendingCount;
  int get rejectedCount => _rejectedCount;
  bool get hasUnsyncedWork => _pendingCount > 0 || _rejectedCount > 0;

  /// Start watching connectivity and drain whatever is already queued.
  Future<void> start() async {
    await refreshCounts();
    try {
      final current = await _connectivity.checkConnectivity();
      _online = _isConnected(current);
    } catch (_) {
      // Connectivity reporting is unavailable on some platforms; assume online
      // and let a failed request tell us otherwise.
      _online = true;
    }
    _subscription = _connectivity.onConnectivityChanged.listen((results) {
      final wasOffline = !_online;
      _online = _isConnected(results);
      notifyListeners();
      if (_online && wasOffline) unawaited(sync());
    });
    // A periodic sweep covers the case where connectivity never reports a
    // change but the network came back anyway.
    _retryTimer = Timer.periodic(const Duration(minutes: 2), (_) => unawaited(sync()));
    if (_online) unawaited(sync());
  }

  bool _isConnected(List<ConnectivityResult> results) =>
      results.isNotEmpty && !results.every((r) => r == ConnectivityResult.none);

  Future<void> refreshCounts() async {
    _pendingCount = (await _outbox.pending()).length;
    _rejectedCount = (await _outbox.rejected()).length;
    notifyListeners();
  }

  /// Queue an operation for later, or send it now if there is a connection.
  ///
  /// Returns the server's response when it went straight through, and `null`
  /// when it was queued.
  Future<SubmitResult> submit({
    required String path,
    required Map<String, dynamic> body,
    required String summary,
  }) async {
    final entry = await _outbox.add(
      path: path,
      body: body,
      summary: summary,
      maker: _signedIn(),
    );
    await refreshCounts();

    if (!_online) {
      return SubmitResult(Submitted.queued, entryId: entry.id);
    }

    final response = await _attempt(entry);
    await refreshCounts();
    if (entry.status == OutboxStatus.rejected) {
      return SubmitResult(
        Submitted.refused,
        reason: entry.lastError,
        entryId: entry.id,
      );
    }
    if (response == null) {
      return SubmitResult(Submitted.queued, entryId: entry.id);
    }
    return SubmitResult(Submitted.done, body: response, entryId: entry.id);
  }

  /// Drain the outbox, oldest first.
  ///
  /// There is one drain at a time.  The timer, a connection coming back and
  /// the "try now" button can all ask in the same instant; whoever asks
  /// while one is running is handed that one, and gets its result, rather
  /// than starting a second that would send every sale again.
  Future<SyncResult> sync() =>
      _drain ??= _drainOnce().whenComplete(() => _drain = null);

  Future<SyncResult>? _drain;

  Future<SyncResult> _drainOnce() async {
    _syncing = true;

    var synced = 0;
    var rejected = 0;
    try {
      final queued = await _outbox.pending();
      if (queued.isEmpty) {
        await _outbox.pruneSynced();
        return const SyncResult();
      }
      notifyListeners();

      // Oldest first: replay in the order the shop actually did the work.
      queued.sort((a, b) => a.createdAt.compareTo(b.createdAt));
      final who = _signedIn();
      for (final entry in queued) {
        // Another shop's work never goes to this one, and work this person
        // may not send waits for somebody who may.  Neither holds up the
        // rest of the queue.
        if (!entry.sendableBy(who?.userId, who?.tenantId)) continue;
        final before = entry.status;
        await _attempt(entry);
        if (entry.status == OutboxStatus.synced && before != OutboxStatus.synced) {
          synced++;
        } else if (entry.status == OutboxStatus.rejected) {
          rejected++;
        } else if (who != null && entry.heldFor == who.userId) {
          continue;
        } else {
          // Still offline — stop rather than hammering every queued entry.
          break;
        }
      }
      await _outbox.pruneSynced();
    } finally {
      _syncing = false;
      await refreshCounts();
    }

    return SyncResult(
      synced: synced,
      rejected: rejected,
      stillPending: _pendingCount,
    );
  }

  /// Send one entry and record what the server said.
  ///
  /// One entry is never on its way twice.  The till sends a sale as soon as
  /// it is made, and a drain that starts before the answer is back finds
  /// that sale still "pending".  Sending it again got the second request an
  /// error from the server, which then marked a sale that had been saved as
  /// one that could not be.  The drain leaves it alone instead, and stops
  /// there, so nothing behind it jumps the queue.
  Future<Map<String, dynamic>?> _attempt(OutboxEntry entry) async {
    if (!_sending.add(entry.id)) return null;
    try {
      return await _send(entry);
    } finally {
      _sending.remove(entry.id);
    }
  }

  Future<Map<String, dynamic>?> _send(OutboxEntry entry) async {
    entry.attempts++;
    entry.lastTriedAt = DateTime.now();
    // The phone's clock as it sends: set against the server's, it corrects
    // the times the sale was made by, whatever this clock is off by.
    if (entry.path == '/sales') {
      entry.body['sent_at'] = DateTime.now().toUtc().toIso8601String();
    }
    try {
      final dynamic response = await _api.post(entry.path, body: entry.body);
      if (!_isTheServersYes(entry, response)) {
        // An answer, but not one the server gives when it has saved this.
        // Keep the work and try again later, as with no connection at all:
        // marking it sent would delete it from this phone unsaved.
        entry.lastError = null;
        await _outbox.update(entry);
        return null;
      }
      entry.status = OutboxStatus.synced;
      entry.lastError = null;
      entry.heldFor = null;
      entry.serverReference = _referenceFrom(response);
      _online = true;
      await _outbox.update(entry);
      return response is Map<String, dynamic> ? response : null;
    } on ApiException catch (error) {
      if (error.isNetworkError) {
        _online = false;
        entry.lastError = null; // not a failure of the operation itself
        await _outbox.update(entry);
        notifyListeners();
        return null;
      }
      if (error.isAuthError) {
        // The session expired. Keep the work; it replays after signing in.
        entry.lastError = tr('Sign in again to finish sending this.');
        await _outbox.update(entry);
        return null;
      }
      if (error.isUpdateRequired) {
        // This version of the app may no longer send anything.  Nothing is
        // wrong with the work itself, so it keeps its place in the queue:
        // the new version, installed over this one, sends it.
        entry.lastError = tr('Get the new Suqe to finish sending this.');
        await _outbox.update(entry);
        return null;
      }
      if (error.isTemporary ||
          (error.isServerError && ++entry.serverErrors < _serverErrorsBeforeAPersonLooks)) {
        // The server is busy, restarting, or broke this once.  That says
        // nothing about the work, and the same key makes sending it again
        // safe, so it keeps its place in the queue.  Calling this a refusal
        // would turn one bad minute into every waiting sale marked "could
        // not be saved", each needing somebody to send it again by hand.
        entry.lastError = tr('Suqe could not take this just now. It will be sent again.');
        await _outbox.update(entry);
        return null;
      }
      final who = _signedIn();
      if (error.statusCode == 403 &&
          who != null &&
          entry.madeBy != null &&
          entry.madeBy != who.userId) {
        // Not this person's to send — a stock keeper signed in after the
        // salesperson, say — though it may well be its maker's.  It waits
        // for somebody else rather than being thrown out.
        entry.heldFor = who.userId;
        entry.lastError = tr('Waiting for {name} to sign in on this phone.', {
          'name': entry.madeByName ?? '',
        });
        await _outbox.update(entry);
        return null;
      }
      // The server refused it on its merits, or broke on it every time.
      // A person decides what happens next.
      entry.status = OutboxStatus.rejected;
      entry.lastError = error.isServerError
          ? tr('Suqe could not save this, even after several tries.')
          : error.message;
      await _outbox.update(entry);
      return null;
    }
  }

  /// Whether [response] is what the server sends back when it has saved
  /// [entry]: the saved record, and for a sale the sale itself.
  bool _isTheServersYes(OutboxEntry entry, dynamic response) {
    if (response is! Map<String, dynamic>) return false;
    if (entry.path == '/sales') return response['sale'] is Map;
    return true;
  }

  String? _referenceFrom(dynamic response) {
    if (response is! Map<String, dynamic>) return null;
    final sale = response['sale'];
    if (sale is Map<String, dynamic>) return sale['number'] as String?;
    return response['number'] as String? ?? response['reference'] as String?;
  }

  /// Discard a rejected entry once someone has dealt with it.
  Future<void> dismissRejected(String id) async {
    await _outbox.remove(id);
    await refreshCounts();
  }

  /// Put a rejected entry back in the queue, for when the cause was fixed
  /// (stock received, for instance).
  Future<void> retryRejected(String id) async {
    final entries = await _outbox.all();
    final entry = entries.where((item) => item.id == id).firstOrNull;
    if (entry == null) return;
    entry.status = OutboxStatus.pending;
    entry.lastError = null;
    await _outbox.update(entry);
    await refreshCounts();
    unawaited(sync());
  }

  @override
  void dispose() {
    _subscription?.cancel();
    _retryTimer?.cancel();
    super.dispose();
  }
}
