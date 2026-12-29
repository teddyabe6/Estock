import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../models/debt_page.dart';
import '../widgets/common.dart';
import '../widgets/take_payment.dart';
import '../widgets/write_to_customer.dart';
import 'customers_screen.dart';
import 'suppliers_screen.dart';
import '../l10n/strings.dart';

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

  /// A payment is on its way to the server.
  bool _sending = false;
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

  final _taking = PaymentTaking();

  Future<void> _takePayment() async {
    final before = {for (final payment in _payments) payment['id']};
    setState(() => _error = null);
    try {
      final taken = await _taking.take(
        context,
        path: '/credit/transactions/${widget.transactionId}/payments',
        balance: _balance,
        paying: _payable,
        onSending: _setSending,
      );
      if (taken == null || !mounted) return;
      final answer = taken.answer;
      if (answer != null) {
        final left = Money.parse(answer['balance']) ?? 0;
        final amount = Money.amount(taken.amount);
        _sayTaken(
          left <= 0
              ? tr('Paid in full. Nothing left on this one.')
              : [
                  _payable
                      ? tr('{amount} paid', {'amount': amount})
                      : tr('{amount} taken', {'amount': amount}),
                  tr('{amount} still owing', {'amount': Money.amount(left)}),
                ].join(' · '),
          before,
        );
      }
      await _load();
    } on ApiException catch (problem) {
      if (mounted) setState(() => _error = _why(problem));
    }
  }

  void _setSending(bool isSending) {
    if (mounted) setState(() => _sending = isSending);
  }

  /// Said once, with the way to thank them for it.
  void _sayTaken(String words, Set<Object?> before) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        duration: const Duration(seconds: 8),
        content: Text(words),
        action: !_mayWrite
            ? null
            : SnackBarAction(
                label: tr('Thank them'),
                onPressed: () {
                  final paid = _payments
                      .where((payment) => !before.contains(payment['id']))
                      .firstOrNull;
                  if (mounted && paid != null) {
                    unawaited(_write(kind: MessageKind.thanks, paymentId: paid['id'] as String));
                  }
                },
              ),
      ));
  }

  /// Whether this person may write to the customer about what they owe.
  bool get _mayWrite {
    final session = AppScope.of(context).session;
    return !_payable &&
        _row?['customer_id'] != null &&
        (session?.can('credit:followup') ?? false) &&
        !(session?.readOnly ?? false);
  }

  Future<void> _write({MessageKind kind = MessageKind.reminder, String? paymentId}) async {
    await writeToCustomer(
      context,
      customerId: _row!['customer_id'] as String,
      name: _row!['counterparty_name'] as String? ?? '',
      kind: kind,
      paymentId: paymentId,
    );
    if (mounted) await _load();
  }

  /// Put a payment back: taken twice, typed wrong, or a transfer that
  /// never arrived.  Nothing is deleted — the row stays, crossed out, with
  /// the reason beside it — and the amount goes back onto what is owed.
  Future<void> _undoPayment(Map<String, dynamic> payment) async {
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    // Paid at once on several debts, it is one payment, and goes from all.
    final whole = payment['handover_amount'];
    final amount = Money.format(whole ?? payment['amount'], currency: currency);
    final who = _row?['counterparty_name'] as String?;
    final method = _methodLabel(payment['method'] as String?).toLowerCase();
    final when = Money.dateTime(DateTime.tryParse('${payment['paid_at']}'));
    final reason = await askForReason(
      context,
      title: tr('Undo this payment?'),
      body: [
        '$amount, $method, $when.',
        if (_payable)
          who == null
              ? tr('It goes back onto what you owe them.')
              : tr('It goes back onto what you owe {name}.', {'name': who})
        else
          who == null
              ? tr('It goes back onto what they owe.')
              : tr('It goes back onto what {name} owes.', {'name': who}),
        if (whole != null) tr('They paid several debts at once. It is undone on all of them.'),
      ].join(' '),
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

  /// A debt copied wrongly out of the notebook, taken back by whoever just
  /// wrote it down.
  Future<void> _takeBack() async {
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final reason = await askForReason(
      context,
      title: tr('Take this debt back?'),
      body: tr('They no longer owe it. It stays on record, with the reason.'),
      label: tr('Why?'),
      hint: tr('Written on the wrong customer, say'),
      confirm: tr('Take it back'),
      minLength: 3,
    );
    if (reason == null || !mounted) return;
    try {
      await api.post(
        '/credit/transactions/${widget.transactionId}/cancel',
        body: {'reason': reason},
      );
      messenger.showSnackBar(SnackBar(content: Text(tr('Taken back.'))));
      if (mounted) navigator.pop();
    } on ApiException catch (problem) {
      if (mounted) setState(() => _error = _why(problem));
    }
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
  Future<void> _post(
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
      if (!mounted) return;
      final payload = response is Map
          ? Map<String, dynamic>.from(response)
          : <String, dynamic>{};
      messenger.showSnackBar(SnackBar(content: Text(said(payload))));
      await _load();
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() => _error = _why(problem));
    }
  }

  static String _why(ApiException problem) => problem.isNetworkError
      ? tr('No connection. Money owed is never kept on the phone, so this has to wait until you are back online.')
      : problem.message;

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
              onPressed: _openCustomer,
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
                if ((row['what_for'] as String?)?.isNotEmpty ?? false)
                  Text(
                    row['what_for'] as String,
                    style: theme.textTheme.titleMedium,
                  ),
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
                if (_elsewhere > 0) _alsoOwed(context, currency),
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
          // The two things people come here to do.
          if (!_settled && mayTake)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
              child: FilledButton.icon(
                key: const Key('takePayment'),
                onPressed: _sending ? null : _takePayment,
                icon: const Icon(Icons.payments_outlined),
                label: Text(_payable ? tr('Pay them') : tr('Take a payment')),
              ),
            ),
          if (!_settled && _mayWrite)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
              child: OutlinedButton.icon(
                key: const Key('sendReminder'),
                onPressed: _sending ? null : _write,
                icon: const Icon(Icons.sms_outlined),
                label: Text(tr('Send a reminder')),
              ),
            ),
          if (_sending)
            const Padding(
              padding: EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: LinearProgressIndicator(),
            ),
          const SizedBox(height: 8),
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
                if (row['may_take_back'] as bool? ?? false)
                  TextButton.icon(
                    key: const Key('takeBackDebt'),
                    onPressed: _takeBack,
                    icon: const Icon(Icons.undo),
                    label: Text(tr('Take it back')),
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
                  if (payment['handover_amount'] != null)
                    tr('part of {amount} paid at once', {
                      'amount': Money.format(payment['handover_amount'], currency: currency),
                    }),
                  if (payment['by_itself'] as bool? ?? false)
                    tr('by itself, from the bank’s message'),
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

  /// What else is open with them.  A customer's leads to their own screen,
  /// where one payment goes to all of it.
  Widget _alsoOwed(BuildContext context, String currency) {
    final theme = Theme.of(context);
    final amount = Money.format(_elsewhere, currency: currency);
    final count = _alsoOwes.length;
    // A debt out of the paper notebook is not a sale.
    final areSales = _alsoOwes.every((row) => row['sale_id'] != null);
    final words = Text(
      _payable
          ? count == 1
              ? tr('You owe them {amount} more on one other delivery', {'amount': amount})
              : tr('You owe them {amount} more on {count} other deliveries',
                  {'amount': amount, 'count': count})
          : !areSales
              ? tr('Also owes {amount} besides this', {'amount': amount})
              : count == 1
                  ? tr('Also owes {amount} on one other sale', {'amount': amount})
                  : tr('Also owes {amount} on {count} other sales',
                      {'amount': amount, 'count': count}),
      style: theme.textTheme.bodyMedium?.copyWith(fontWeight: FontWeight.w600),
    );
    if (_payable || !(AppScope.of(context).session?.can('customer:view') ?? false)) {
      return Padding(padding: const EdgeInsets.only(top: 8), child: words);
    }
    return InkWell(
      key: const Key('alsoOwes'),
      onTap: _openCustomer,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: words),
            const Icon(Icons.chevron_right, size: 20),
          ],
        ),
      ),
    );
  }

  /// Who they are, everything they owe and what they have bought.
  Future<void> _openCustomer() async {
    await Navigator.of(context).push<void>(MaterialPageRoute(
      builder: (_) => CustomerScreen(customerId: _row!['customer_id'] as String),
    ));
    // They may have paid there.
    if (mounted) await _load();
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

  static String _methodLabel(String? method) => tr(paymentMethods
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
