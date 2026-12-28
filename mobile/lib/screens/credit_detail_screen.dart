import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/money_wait.dart';
import 'customers_screen.dart';
import 'suppliers_screen.dart';
import '../l10n/strings.dart';

const _methods = <(String, String)>[
  ('cash', 'Cash'),
  ('telebirr', 'Telebirr'),
  ('cbe_birr', 'CBE Birr'),
  ('bank_transfer', 'Bank transfer'),
];

const _duePresets = <(String, String)>[
  ('today', 'Today'),
  ('tomorrow', 'Tomorrow'),
  ('7_days', 'In 7 days'),
  ('15_days', 'In 15 days'),
  ('30_days', 'In 30 days'),
];

const _followUps = <(String, String)>[
  ('called', 'Called them'),
  ('message_sent', 'Sent a message'),
  ('promise_to_pay', 'They promised to pay'),
  ('note', 'Just a note'),
];

/// One debt: what is owed, and the four things a shop does about it.
///
/// The list behind this said who owed what and stopped there, which left
/// the commonest job in the whole of credit — a customer walking in and
/// putting money on the counter — as something only a desk could do.  The
/// person holding the phone is the person being handed the notes.
class CreditDetailScreen extends StatefulWidget {
  const CreditDetailScreen({super.key, required this.transactionId});

  final String transactionId;

  @override
  State<CreditDetailScreen> createState() => _CreditDetailScreenState();
}

class _CreditDetailScreenState extends State<CreditDetailScreen> {
  Map<String, dynamic>? _row;
  List<Map<String, dynamic>> _payments = const [];
  List<Map<String, dynamic>> _activities = const [];

  /// This customer's other open debts.  One sale is not the question
  /// anybody is really asking when they decide how hard to push.
  List<Map<String, dynamic>> _alsoOwes = const [];

  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final state = AppScope.of(context);
    final id = widget.transactionId;
    try {
      final dynamic row = await state.api.get('/credit/transactions/$id');
      final dynamic payments =
          await state.api.get('/credit/transactions/$id/payments');
      final dynamic activities =
          await state.api.get('/credit/transactions/$id/activities');
      if (!mounted) return;
      setState(() {
        _row = Map<String, dynamic>.from(row as Map);
        _payments = (payments as List<dynamic>)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _activities = (activities as List<dynamic>)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _offline = false;
        _error = null;
        _loading = false;
      });
      await _loadOthers();
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
        _loading = false;
      });
    }
  }

  /// What else this customer has open, besides the one on screen.
  ///
  /// Best effort: a shop deciding whether to take 5,000 and let somebody
  /// go wants their whole exposure, but not at the cost of the screen
  /// failing when this one call does.
  Future<void> _loadOthers() async {
    // The same question about a supplier: what else is owed to them.
    final party = _payable ? 'supplier_id' : 'customer_id';
    final partyId = _row?[party] as String?;
    if (partyId == null) return;
    try {
      final dynamic page = await AppScope.of(context).api.get(
        '/credit/transactions',
        query: {
          'kind': _payable ? 'payable' : 'receivable',
          'view': 'outstanding',
          party: partyId,
          'limit': '50',
        },
      );
      if (!mounted) return;
      setState(() {
        _alsoOwes = ((page as Map<String, dynamic>)['items'] as List<dynamic>)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .where((item) => item['id'] != widget.transactionId)
            .toList();
      });
    } on ApiException {
      // Not worth an error on the screen: the debt in hand is still right.
    }
  }

  /// What the rest of them come to.
  double get _elsewhere => _alsoOwes.fold(
        0,
        (sum, row) => sum + (Money.parse(row['balance']) ?? 0),
      );

  double get _balance => Money.parse(_row?['balance']) ?? 0;
  bool get _settled => _balance <= 0;

  /// Whether this is the shop's own debt — a delivery taken on credit —
  /// rather than a customer's.  The money goes the other way, and so do
  /// the words.
  bool get _payable => _row?['kind'] == 'payable';

  /// The customer's number, from the copy already on the device.
  String? get _phone {
    if (_payable) return null;
    final id = _row?['customer_id'] as String?;
    if (id == null) return null;
    final state = AppScope.of(context);
    final found = state.customers.where((c) => c.id == id);
    final phone = found.isEmpty ? null : found.first.phone;
    return (phone == null || phone.isEmpty) ? null : phone;
  }

  // ----------------------------------------------------------------- //
  // Money coming in
  // ----------------------------------------------------------------- //

  Future<void> _takePayment() async {
    final taken = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _PaymentSheet(
        balance: _balance,
        currency: AppScope.of(context).session?.currency ?? 'ETB',
        paying: _payable,
      ),
    );
    if (!mounted || taken == null) return;
    // A payment that got no answer may have been saved all the same: the
    // request can reach the server and the reply be lost on the way back.
    // Typed again, it must carry the same key, so the server records it
    // once.  A new key each time recorded such a payment twice.
    final typed = jsonEncode(taken);
    final last = _unanswered;
    final again = last != null &&
            last.typed == typed &&
            DateTime.now().difference(last.at) < _sameTryFor
        ? last
        : null;
    final key = again?.key ?? Outbox.newId();
    // Where an owner's phone reads the bank's messages, the money is seen
    // first; the same try again brings the money it saw the first time.
    var seen = again?.seen;
    final method = taken['method'] as String;
    if (seen == null && !_payable && _watched.contains(method)) {
      seen = await waitForMoney(
        context,
        amount: double.parse('${taken['amount']}'),
        method: method,
      );
      if (seen == null || !mounted) return;
    }
    final answered = await _post(
      '/credit/transactions/${widget.transactionId}/payments',
      {...taken, ...?seen?.asPayment, 'idempotency_key': key},
      (body) {
        final left = Money.parse(body['balance']) ?? 0;
        if (left <= 0) return tr('Paid in full. Nothing left on this one.');
        final amount = Money.amount(taken['amount']);
        return [
          _payable
              ? tr('{amount} paid', {'amount': amount})
              : tr('{amount} taken', {'amount': amount}),
          tr('{amount} still owing', {'amount': Money.amount(left)}),
        ].join(' · ');
      },
    );
    _unanswered = answered
        ? null
        : (typed: typed, key: key, at: again?.at ?? DateTime.now(), seen: seen);
  }

  Set<String> get _watched => AppScope.of(context).session?.checkedWays ?? const {};

  /// The payment last sent that got no answer: what was typed, the key it
  /// went with, when it was first tried, and the money seen for it.
  ({String typed, String key, DateTime at, MoneySeen? seen})? _unanswered;

  /// How long the same payment typed again counts as the same try.  Long
  /// enough to walk to where there is signal; short enough that the same
  /// amount taken again later in the day is a payment of its own.
  static const _sameTryFor = Duration(minutes: 15);

  /// Put a payment back: taken twice, typed wrong, or a transfer that
  /// never arrived.  Nothing is deleted — the row stays, crossed out, with
  /// the reason beside it — and the amount goes back onto what is owed.
  Future<void> _undoPayment(Map<String, dynamic> payment) async {
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    final amount = Money.format(payment['amount'], currency: currency);
    final who = _row?['counterparty_name'] as String?;
    final method = _methodLabel(payment['method'] as String?).toLowerCase();
    final when = Money.dateTime(DateTime.tryParse('${payment['paid_at']}'));
    final reason = await askForReason(
      context,
      title: tr('Undo this payment?'),
      body: '$amount, $method, $when. ${_payable ? (who == null ? tr('It goes back onto what you owe them.') : tr('It goes back onto what you owe {name}.', {'name': who})) : (who == null ? tr('It goes back onto what they owe.') : tr('It goes back onto what {name} owes.', {'name': who}))}',
      label: tr('Why?'),
      hint: tr('Taken twice by mistake, say'),
      confirm: tr('Undo it'),
      minLength: 3,
    );
    if (reason == null || !mounted) return;
    await _post(
      '/credit/payments/${payment['id']}/reverse',
      {'reason': reason},
      (_) => tr('Undone. {amount} is owing again.', {'amount': amount}),
    );
  }

  Future<void> _changeDueDate() async {
    final preset = await showModalBottomSheet<String>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        // Five choices and a heading do not fit a short screen, so the
        // list scrolls rather than running off the bottom of it.
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                tr('When should it be paid?'),
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final entry in _duePresets)
                    ListTile(
                      title: Text(Money.dueChoice(entry.$1, entry.$2)),
                      onTap: () => Navigator.of(sheet).pop(entry.$1),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
    if (!mounted || preset == null) return;
    await _post(
      '/credit/transactions/${widget.transactionId}/due-date',
      {'due_date_preset': preset},
      (_) => tr('Due date moved.'),
      method: 'PATCH',
    );
  }

  Future<void> _logFollowUp() async {
    final logged = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _FollowUpSheet(),
    );
    if (!mounted || logged == null) return;
    await _post(
      '/credit/transactions/${widget.transactionId}/activities',
      logged,
      (_) => tr('Noted. This does not change the balance.'),
    );
  }

  /// Send one thing, say what came of it, and reload.
  /// Sends a change and says what came of it.  True when the server
  /// answered, yes or no; false when no answer came, so nobody knows
  /// whether it was saved.
  Future<bool> _post(
    String path,
    Map<String, dynamic> body,
    String Function(Map<String, dynamic>) said, {
    String method = 'POST',
  }) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _error = null);
    try {
      final dynamic response = method == 'PATCH'
          ? await state.api.patch(path, body: body)
          : await state.api.post(path, body: body);
      if (!mounted) return true;
      final payload = response is Map
          ? Map<String, dynamic>.from(response)
          : <String, dynamic>{};
      messenger.showSnackBar(SnackBar(content: Text(said(payload))));
      await _load();
      return true;
    } on ApiException catch (exception) {
      final noAnswer = exception.isNetworkError || exception.isTemporary || exception.isServerError;
      if (!mounted) return !noAnswer;
      setState(() => _error = exception.isNetworkError
          ? tr('No connection. Money owed is never kept on the phone, so this has to wait until you are back online.')
          : exception.message);
      return !noAnswer;
    }
  }

  Future<void> _call() async {
    final number = _phone;
    if (number == null) return;
    final messenger = ScaffoldMessenger.of(context);
    final uri = Uri(scheme: 'tel', path: number);
    if (!await launchUrl(uri)) {
      messenger.showSnackBar(
          SnackBar(content: Text(tr('Call {phone}', {'phone': number}))));
    }
  }

  // ----------------------------------------------------------------- //

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final mayTake = state.session?.can('credit:payment') ?? false;

    final customerId = _payable ? null : _row?['customer_id'] as String?;
    final supplierId = _payable ? (_row?['supplier_id'] as String?) : null;

    return Scaffold(
      appBar: AppBar(
        title: Text(_row?['counterparty_name'] as String? ?? tr('Credit')),
        actions: [
          // Who they are, everything they owe and what they have bought —
          // a debt is one sale, and the decision is about the person.
          if (customerId != null &&
              (state.session?.can('customer:view') ?? false))
            IconButton(
              key: const Key('openCustomer'),
              tooltip: tr('Their details'),
              icon: const Icon(Icons.person_outline),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => CustomerScreen(customerId: customerId),
                ),
              ),
            ),
          if (supplierId != null &&
              (state.session?.can('supplier:view') ?? false))
            IconButton(
              key: const Key('openSupplier'),
              tooltip: tr('Their details'),
              icon: const Icon(Icons.local_shipping_outlined),
              onPressed: () => Navigator.of(context).push<void>(
                MaterialPageRoute(
                  builder: (_) => SupplierScreen(supplierId: supplierId),
                ),
              ),
            ),
        ],
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? EmptyState(
                    icon: Icons.cloud_off,
                    title: tr('Credit needs a connection'),
                    message:
                        tr('A balance is never kept on the phone, so it is never shown — or changed — out of date.'),
                  )
                : _row == null
                    ? EmptyState(
                        icon: Icons.search_off,
                        title: tr('Not found'),
                        message: tr('This balance is no longer there.'),
                      )
                    : _body(context, currency, mayTake),
      ),
    );
  }

  Widget _body(BuildContext context, String currency, bool mayTake) {
    final theme = Theme.of(context);
    final session = AppScope.of(context).session;
    final row = _row!;
    final overdue = row['is_overdue'] as bool? ?? false;
    final dueDate = row['due_date'] as String?;
    // The day itself beside "in 5 days": the day is what gets agreed.
    final due = [
      Money.dueLabel(dueDate, overdue, row['days_overdue'] as int?),
      if (dueDate != null && dueDate.isNotEmpty) Money.date(dueDate),
    ].join(' · ');
    final original = Money.parse(row['original_amount']) ?? 0;
    final paid = Money.parse(row['amount_paid']) ?? 0;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 32),
        children: [
          // The balance, said once and large: the whole question somebody
          // opened this to answer.
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  _settled ? tr('Nothing owing') : Money.format(_balance, currency: currency),
                  style: theme.textTheme.displaySmall?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: _settled
                        ? EstockTheme.statusColour('ok', theme.colorScheme)
                        : overdue
                            ? theme.colorScheme.error
                            : null,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  _settled ? tr('Paid in full') : due,
                  style: theme.textTheme.titleSmall?.copyWith(
                    color: overdue && !_settled
                        ? theme.colorScheme.error
                        : theme.colorScheme.onSurfaceVariant,
                    fontWeight: overdue ? FontWeight.w600 : null,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  // Where it came from and how far along it is, so the
                  // balance is not a figure out of nowhere.
                  '${row['reference']} · ${tr('{paid} paid of {total}', {'paid': Money.amount(paid), 'total': Money.amount(original)})}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if ((row['agreement_note'] as String?)?.isNotEmpty ?? false) ...[
                  const SizedBox(height: 6),
                  Text(row['agreement_note'] as String),
                ],
                // One sale is not the whole of what somebody owes, and
                // the whole of it is what decides how hard to push.
                if (_elsewhere > 0) ...[
                  const SizedBox(height: 8),
                  Text(
                    _payable
                        ? _alsoOwes.length == 1
                            ? tr('You owe them {amount} more on one other delivery',
                                {'amount': Money.format(_elsewhere, currency: currency)})
                            : tr('You owe them {amount} more on {count} other deliveries', {
                                'amount': Money.format(_elsewhere, currency: currency),
                                'count': _alsoOwes.length,
                              })
                        : _alsoOwes.length == 1
                            ? tr('Also owes {amount} on one other sale',
                                {'amount': Money.format(_elsewhere, currency: currency)})
                            : tr('Also owes {amount} on {count} other sales', {
                                'amount': Money.format(_elsewhere, currency: currency),
                                'count': _alsoOwes.length,
                              }),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ],
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          // The thing people come here to do.
          if (!_settled && mayTake)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: FilledButton.icon(
                key: const Key('takePayment'),
                onPressed: _takePayment,
                icon: const Icon(Icons.payments_outlined),
                label: Text(_payable ? tr('Pay them') : tr('Take a payment')),
              ),
            ),
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              alignment: WrapAlignment.center,
              children: [
                if (_phone != null)
                  TextButton.icon(
                    onPressed: _call,
                    icon: const Icon(Icons.phone_outlined),
                    label: Text(_phone!),
                  ),
                // Each of these is its own permission on the server, so
                // each is offered on its own: somebody who may log a call
                // is not thereby somebody who may take the money.
                // Chasing is for money coming in; nobody logs calls to
                // remind themselves to pay.
                if (!_payable && (session?.can('credit:followup') ?? false))
                  TextButton.icon(
                    onPressed: _logFollowUp,
                    icon: const Icon(Icons.edit_note_outlined),
                    label: Text(tr('Log a call')),
                  ),
                if (!_settled && (session?.can('credit:duedate') ?? false))
                  TextButton.icon(
                    onPressed: _changeDueDate,
                    icon: const Icon(Icons.event_outlined),
                    label: Text(tr('Change the date')),
                  ),
              ],
            ),
          ),
          const Divider(height: 1),
          _section(context, tr('Paid so far')),
          if (_payments.isEmpty)
            _muted(context, tr('Nothing has been paid yet.'))
          else
            for (final payment in _payments)
              ListTile(
                dense: true,
                leading: Icon(
                  (payment['is_reversed'] as bool? ?? false)
                      ? Icons.undo
                      : Icons.check_circle_outline,
                  color: (payment['is_reversed'] as bool? ?? false)
                      ? theme.colorScheme.onSurfaceVariant
                      : EstockTheme.statusColour('ok', theme.colorScheme),
                ),
                title: Text(
                  Money.format(payment['amount'], currency: currency),
                  style: TextStyle(
                    decoration: (payment['is_reversed'] as bool? ?? false)
                        ? TextDecoration.lineThrough
                        : null,
                  ),
                ),
                subtitle: Facts([
                  _methodLabel(payment['method'] as String?),
                  Money.dateTime(DateTime.tryParse('${payment['paid_at']}')),
                  if (payment['reference'] != null) '${payment['reference']}',
                  if (payment['is_reversed'] as bool? ?? false)
                    tr('undone — {reason}', {
                      'reason': payment['reversal_reason'] ?? tr('no reason given'),
                    }),
                ]),
                // Undoing is the same permission as taking: whoever may
                // write a payment down may correct one.  What a return took
                // off was never paid in, so there is nothing to undo.
                trailing: mayTake &&
                        !(payment['is_reversed'] as bool? ?? false) &&
                        payment['method'] != 'credit_note'
                    ? TextButton(
                        key: Key('undoPayment-${payment['id']}'),
                        onPressed: () => _undoPayment(payment),
                        child: Text(tr('Undo')),
                      )
                    : null,
              ),
          // Calls and promises are how a customer is chased; a debt the
          // shop owes has none, and an empty heading about them is noise.
          if (!_payable || _activities.isNotEmpty) ...[
            const Divider(height: 1),
            _section(context, tr('What has been said')),
          ],
          if (_activities.isEmpty && !_payable)
            _muted(context, tr('Nothing logged yet.'))
          else
            for (final activity in _activities)
              ListTile(
                dense: true,
                title: Text(_followUpLabel(activity['kind'] as String?)),
                subtitle: Text(
                  [
                    Money.dateTime(
                        DateTime.tryParse('${activity['occurred_at']}')),
                    if (activity['promised_amount'] != null)
                      activity['promised_date'] != null
                          ? tr('promised {amount} by {date}', {
                              'amount': Money.amount(activity['promised_amount']),
                              'date': activity['promised_date'],
                            })
                          : tr('promised {amount}', {
                              'amount': Money.amount(activity['promised_amount']),
                            }),
                    if ((activity['note'] as String?)?.isNotEmpty ?? false)
                      '${activity['note']}',
                  ].join(' · '),
                ),
              ),
        ],
      ),
    );
  }

  Widget _section(BuildContext context, String label) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
        child: Text(label, style: Theme.of(context).textTheme.titleSmall),
      );

  Widget _muted(BuildContext context, String text) => Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
        child: Text(
          text,
          style: Theme.of(context).textTheme.bodySmall?.copyWith(
                color: Theme.of(context).colorScheme.onSurfaceVariant,
              ),
        ),
      );

  static String _methodLabel(String? method) => tr(_methods
          .where((entry) => entry.$1 == method)
          .map((entry) => entry.$2)
          .firstOrNull ??
      (method ?? '').replaceAll('_', ' '));

  static String _followUpLabel(String? kind) => tr(_followUps
          .where((entry) => entry.$1 == kind)
          .map((entry) => entry.$2)
          .firstOrNull ??
      (kind ?? '').replaceAll('_', ' '));
}

/// Money across the counter: how much, and how it came.
class _PaymentSheet extends StatefulWidget {
  const _PaymentSheet({
    required this.balance,
    required this.currency,
    this.paying = false,
  });

  final double balance;
  final String currency;

  /// Money going out to a supplier rather than coming in from a customer.
  final bool paying;

  @override
  State<_PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<_PaymentSheet> {
  late final TextEditingController _amount =
      TextEditingController(text: Money.plain(widget.balance));
  final _note = TextEditingController();
  String _method = 'cash';

  @override
  void dispose() {
    _amount.dispose();
    _note.dispose();
    super.dispose();
  }

  double get _typed => double.tryParse(_amount.text.trim()) ?? 0;
  bool get _ready => _typed > 0 && _typed <= widget.balance;

  /// Part payments a customer is likely to make: a half, and round
  /// amounts below what is owed.  Somebody paying off a debt rarely has
  /// the whole of it, and typing is the slow part.
  List<double> get _parts {
    if (widget.balance <= 0) return const [];
    final steps = [500, 1000, 5000];
    final seen = <double>{};
    for (final step in steps) {
      final down = (widget.balance / step).floor() * step.toDouble();
      if (down > 0 && down < widget.balance) seen.add(down);
    }
    final sorted = seen.toList()..sort((a, b) => b.compareTo(a));
    return sorted.take(2).toList();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final over = _typed > widget.balance;

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(widget.paying ? tr('Pay them') : tr('Take a payment'),
                        style: theme.textTheme.titleMedium),
                    Text(
                      tr('{amount} owing', {
                        'amount': Money.format(widget.balance,
                            currency: widget.currency),
                      }),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              TextField(
                key: const Key('paymentAmount'),
                controller: _amount,
                autofocus: true,
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [
                  FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                ],
                decoration: InputDecoration(
                  labelText: tr('How much'),
                  suffixText: Money.symbol(widget.currency),
                  errorText: over
                      ? widget.paying
                          ? tr('More than is owed. Pay the balance, or less.')
                          : tr('More than is owed. Take the balance, or less.')
                      : null,
                ),
                onChanged: (_) => setState(() {}),
              ),
              if (_parts.isNotEmpty) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final part in _parts)
                      ActionChip(
                        label: Text(Money.amount(part)),
                        onPressed: () => setState(
                          () => _amount.text = Money.plain(part),
                        ),
                      ),
                    ActionChip(
                      label: Text(tr('All of it')),
                      onPressed: () => setState(
                        () => _amount.text = Money.plain(widget.balance),
                      ),
                    ),
                  ],
                ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                isExpanded: true,
                value: _method,
                decoration: InputDecoration(
                  labelText: widget.paying ? tr('How you paid') : tr('How it came'),
                ),
                items: [
                  for (final entry in _methods)
                    DropdownMenuItem(value: entry.$1, child: Text(tr(entry.$2))),
                ],
                onChanged: (value) =>
                    setState(() => _method = value ?? 'cash'),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: tr('Note'),
                  hintText: tr('optional — a receipt number, say'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('confirmPayment'),
                onPressed: !_ready
                    ? null
                    : () => Navigator.of(context).pop({
                          'amount': _amount.text.trim(),
                          'method': _method,
                          if (_note.text.trim().isNotEmpty)
                            'note': _note.text.trim(),
                        }),
                child: Text(
                  _typed <= 0
                      ? widget.paying
                          ? tr('Type what you paid')
                          : tr('Type what they handed over')
                      : over
                          ? tr('That is more than is owed')
                          : widget.paying
                              ? tr('Pay {amount}', {
                                  'amount': Money.format(_typed,
                                      currency: widget.currency),
                                })
                              : tr('Take {amount}', {
                                  'amount': Money.format(_typed,
                                      currency: widget.currency),
                                }),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// A call made, a message sent, a promise given.  Changes no money.
class _FollowUpSheet extends StatefulWidget {
  const _FollowUpSheet();

  @override
  State<_FollowUpSheet> createState() => _FollowUpSheetState();
}

class _FollowUpSheetState extends State<_FollowUpSheet> {
  final _note = TextEditingController();
  final _promised = TextEditingController();
  String _kind = 'called';

  @override
  void dispose() {
    _note.dispose();
    _promised.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final promising = _kind == 'promise_to_pay';

    return Padding(
      padding: EdgeInsets.only(
        bottom: MediaQuery.of(context).viewInsets.bottom,
      ),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(4, 0, 4, 12),
                child: Text(
                  tr('What happened?'),
                  style: theme.textTheme.titleMedium,
                ),
              ),
              Wrap(
                spacing: 8,
                children: [
                  for (final entry in _followUps)
                    ChoiceChip(
                      label: Text(tr(entry.$2)),
                      selected: _kind == entry.$1,
                      showCheckmark: false,
                      onSelected: (_) => setState(() => _kind = entry.$1),
                    ),
                ],
              ),
              if (promising) ...[
                const SizedBox(height: 12),
                TextField(
                  controller: _promised,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [
                    FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                  ],
                  decoration: InputDecoration(
                    labelText: tr('How much did they promise'),
                    hintText: tr('optional'),
                  ),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                controller: _note,
                decoration: InputDecoration(
                  labelText: tr('Note'),
                  hintText: tr('optional — what they said'),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('confirmFollowUp'),
                onPressed: () => Navigator.of(context).pop({
                  'kind': _kind,
                  if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
                  if (promising && _promised.text.trim().isNotEmpty)
                    'promised_amount': _promised.text.trim(),
                }),
                child: Text(tr('Log it')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
