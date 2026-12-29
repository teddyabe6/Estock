import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../l10n/strings.dart';
import 'common.dart';
import 'money_wait.dart';

/// How money comes, or goes to a supplier.
const paymentMethods = <(String, String)>[
  ('cash', 'Cash'),
  ('telebirr', 'Telebirr'),
  ('cbe_birr', 'CBE Birr'),
  ('bank_transfer', 'Bank transfer'),
];

/// What came of taking a payment.
class PaymentTaken {
  const PaymentTaken(this.amount, [this.answer]);

  final double amount;

  /// What the server said once it was saved.  Null when the money had been
  /// taken off by itself already, and there was nothing to save.
  final Map<String, dynamic>? answer;
}

/// A payment on what somebody owes, from what is typed to the server's
/// answer.  The screen it is taken on keeps one of these while it is open.
///
/// A payment that got no answer may have been saved all the same: the request
/// can reach the server and the reply be lost on the way back.  Typed again,
/// it must carry the same key, so the server records it once.  A new key each
/// time recorded such a payment twice.
class PaymentTaking {
  /// The payment last sent that got no answer: what was typed, the key it
  /// went with, when it was first tried, and the money seen for it.
  ({String typed, String key, DateTime at, MoneySeen? seen})? _unanswered;

  /// How long the same payment typed again counts as the same try.  Long
  /// enough to walk to where there is signal; short enough that the same
  /// amount taken again later in the day is a payment of its own.
  static const _sameTryFor = Duration(minutes: 15);

  /// Ask how much and how it came, see the money where the shop checks it,
  /// and save the payment at [path].
  ///
  /// Null when whoever serves went back without sending anything.  Throws
  /// [ApiException] when the server refused, or could not be reached.
  /// [onSending] is told true while the server is waited for, and false
  /// while a person is.
  Future<PaymentTaken?> take(
    BuildContext context, {
    required String path,
    required double balance,
    String? explained,
    bool paying = false,
    required ValueChanged<bool> onSending,
  }) async {
    final state = AppScope.of(context);
    final taken = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => PaymentSheet(
        balance: balance,
        currency: state.session?.currency ?? 'ETB',
        explained: explained,
        paying: paying,
      ),
    );
    if (taken == null || !context.mounted) return null;

    final typed = jsonEncode(taken);
    final last = _unanswered;
    final again = last != null &&
            last.typed == typed &&
            DateTime.now().difference(last.at) < _sameTryFor
        ? last
        : null;
    final key = again?.key ?? Outbox.newId();
    final amount = double.parse('${taken['amount']}');
    // Where the shop checks its payments, the money is seen first, or its
    // number asked for; the same try again brings what it saw before.
    var seen = again?.seen;
    final method = taken['method'] as String;
    if (seen == null && !paying && (state.session?.checks(method) ?? false)) {
      seen = await waitForMoney(context, amount: amount, method: method);
      if (seen == null || !context.mounted) return null;
    }

    final body = {...taken, ...?seen?.asPayment, 'idempotency_key': key};
    Future<PaymentTaken?> send({bool isAnother = false}) async {
      onSending(true);
      try {
        final dynamic answer = await state.api.post(
          path,
          body: {...body, if (isAnother) 'is_another': true},
        );
        _unanswered = null;
        return PaymentTaken(amount, Map<String, dynamic>.from(answer as Map));
      } on ApiException catch (problem) {
        final noAnswer =
            problem.isNetworkError || problem.isTemporary || problem.isServerError;
        _unanswered = noAnswer
            ? (typed: typed, key: key, at: again?.at ?? DateTime.now(), seen: seen)
            : null;
        // The same money may have written itself down out of the bank's
        // message.  Only whoever stands here knows if this is another.
        if (problem.code != 'already_down' || !context.mounted) rethrow;
        onSending(false);
        final another = await _askWhetherAnother(context, problem.message);
        if (another == null) return null;
        return another ? await send(isAnother: true) : PaymentTaken(amount);
      } finally {
        onSending(false);
      }
    }

    return send();
  }

  static Future<bool?> _askWhetherAnother(BuildContext context, String question) =>
      showDialog<bool>(
        context: context,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          content: Text(question),
          actions: [
            DialogActions(
              back: OutlinedButton(
                key: const Key('samePayment'),
                onPressed: () => Navigator.of(dialog).pop(false),
                child: Text(tr('No, the same one'), textAlign: TextAlign.center),
              ),
              confirm: FilledButton(
                key: const Key('anotherPayment'),
                onPressed: () => Navigator.of(dialog).pop(true),
                child: Text(tr('Yes, another'), textAlign: TextAlign.center),
              ),
            ),
          ],
        ),
      );
}

/// Money across the counter: how much, and how it came.
class PaymentSheet extends StatefulWidget {
  const PaymentSheet({
    super.key,
    required this.balance,
    required this.currency,
    this.explained,
    this.paying = false,
  });

  final double balance;
  final String currency;

  /// What is owed and what becomes of the money, where the balance alone
  /// does not say it.
  final String? explained;

  /// Money going out to a supplier rather than coming in from a customer.
  final bool paying;

  @override
  State<PaymentSheet> createState() => _PaymentSheetState();
}

class _PaymentSheetState extends State<PaymentSheet> {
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
                      widget.explained ??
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
                  for (final entry in paymentMethods)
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
