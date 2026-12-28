import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../core/voice.dart';
import '../l10n/strings.dart';
import '../models/money_in.dart';
import 'support_contact.dart';

/// What the till found out about the money for a payment, to send with it.
class MoneySeen {
  const MoneySeen({this.arrivalId, this.number});

  /// The money itself, out of the bank's message.
  final String? arrivalId;

  /// The number on the customer's phone, whose message has not come.  The
  /// server ties the two when it does.
  final String? number;

  Map<String, String> get asPayment => {
        if (arrivalId != null) 'arrival_id': arrivalId!,
        if (number != null) 'reference': number!,
      };
}

/// Wait until the money for a payment is seen to come into the owner's
/// account, before the goods go over the counter.
///
/// With a [number] the customer already sent, that is what is looked for.
///
/// In a shop where no phone reads the bank's messages there is nothing to
/// wait for: the number on the customer's phone is asked for instead.
///
/// Null when whoever serves goes back to change something.  They may always
/// go on without: a till that cannot sell is worse than a payment looked for
/// in the evening.
Future<MoneySeen?> waitForMoney(
  BuildContext context, {
  required double amount,
  required String method,
  String? number,
}) {
  final state = AppScope.of(context);
  return showModalBottomSheet<MoneySeen>(
    context: context,
    isScrollControlled: true,
    isDismissible: false,
    enableDrag: false,
    builder: (_) => MoneyWait(
      api: state.api,
      amount: amount,
      method: method,
      currency: state.session?.currency ?? 'ETB',
      number: number,
      byNumber: state.session?.asksForNumber ?? false,
    ),
  );
}

class MoneyWait extends StatefulWidget {
  const MoneyWait({
    super.key,
    required this.api,
    required this.amount,
    required this.method,
    required this.currency,
    this.number,
    this.byNumber = false,
  });

  final ApiClient api;
  final double amount;
  final String method;
  final String currency;
  final String? number;

  /// No message will come: only the number can be looked up.
  final bool byNumber;

  /// How long the good news stays on the screen before the till goes on:
  /// long enough to read who paid.
  static const shownFor = Duration(milliseconds: 2200);

  @override
  State<MoneyWait> createState() => _MoneyWaitState();
}

/// A bank's number for a transfer, or telebirr's, wherever it stands.
final _aNumber = RegExp(
  r'FT[0-9]{5}[0-9A-Z]{5}|(?<![0-9A-Z])(?=[0-9]*[A-Z])(?=[A-Z]*[0-9])[0-9A-Z]{10}(?![0-9A-Z])',
);

/// The number in what was typed or pasted — it may be the bank's whole
/// message — for when the server, which finds it the same way, cannot be
/// asked.
@visibleForTesting
String tidyNumber(String typed) {
  final text = typed.toUpperCase();
  final found = _aNumber.firstMatch(text)?.group(0);
  if (found != null) return found;
  final last = text.split(RegExp('[/=]')).lastWhere((part) => part.isNotEmpty, orElse: () => '');
  final plain = last.replaceAll(RegExp('[^0-9A-Z]'), '');
  return plain.length > 40 ? plain.substring(0, 40) : plain;
}

class _MoneyWaitState extends State<MoneyWait> {
  Timer? _next;
  final _waited = Stopwatch()..start();
  MoneyLook? _look;

  /// The server could not be asked just now.
  bool _isCut = false;

  /// The customer's money.
  MoneyArrival? _found;

  bool _isTyping = false;
  bool _isChecking = false;
  final _number = TextEditingController();

  /// Why the number was not taken.  A number used before, or money that is
  /// less than the price, is what the whole check is there to catch.
  ({String why, bool isWarning})? _refused;

  /// The number typed, once the server has said that nobody has used it, and
  /// the bank's own page for it.
  ({String number, String? page, bool isChecked})? _new;

  String get _amount => widget.amount.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    _isTyping = widget.byNumber || widget.number != null;
    if (!widget.byNumber) unawaited(_ask());
    if (widget.number case final number?) {
      _number.text = number;
      unawaited(_check());
    }
  }

  @override
  void dispose() {
    _next?.cancel();
    _number.dispose();
    super.dispose();
  }

  void _askAgain() {
    // Quick while the customer has the phone in their hand, slower after.
    final soon = _waited.elapsed < const Duration(minutes: 2);
    _next = Timer(Duration(seconds: soon ? 2 : 6), _ask);
  }

  Future<void> _ask() async {
    try {
      final dynamic said = await widget.api.get('/payment-check/find', query: {
        'amount': _amount,
        'method': widget.method,
      });
      if (!mounted || _found != null) return;
      final look = MoneyLook.fromJson(Map<String, dynamic>.from(said as Map));
      // No phone reads that bank's messages any more: nothing to wait for.
      if (!look.isWatched) return Navigator.of(context).pop(const MoneySeen());
      setState(() {
        _look = look;
        _isCut = false;
      });
      for (final money in look.arrivals) {
        if (money.id == look.taken || (_new != null && money.reference == _new!.number)) {
          return _isIn(money);
        }
      }
    } on ApiException {
      if (!mounted || _found != null) return;
      setState(() => _isCut = true);
    }
    _askAgain();
  }

  void _isIn(MoneyArrival money) {
    _next?.cancel();
    FocusScope.of(context).unfocus();
    setState(() => _found = money);
    HapticFeedback.heavyImpact();
    unawaited(Voice.moneyIn(money.amount));
    _next = Timer(MoneyWait.shownFor, _goOn);
  }

  void _goOn() {
    _next?.cancel();
    Navigator.of(context).pop(MoneySeen(arrivalId: _found!.id));
  }

  Future<void> _check() async {
    final typed = _number.text.trim();
    if (typed.isEmpty || _isChecking) return;
    setState(() {
      _isChecking = true;
      _refused = null;
      _new = null;
    });
    try {
      final dynamic said = await widget.api.post('/payment-check/number', body: {
        'number': typed,
        'amount': _amount,
        'method': widget.method,
      });
      if (!mounted || _found != null) return;
      final answer = Map<String, dynamic>.from(said as Map);
      if (answer['arrival'] case final Map<dynamic, dynamic> money) {
        return _isIn(MoneyArrival.fromJson(Map<String, dynamic>.from(money)));
      }
      setState(() => _new = (
            number: answer['reference'] as String? ?? tidyNumber(typed),
            page: answer['receipt_url'] as String?,
            isChecked: true,
          ));
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() {
        if (problem.isPermanent) {
          final isWarning = const {'money_used', 'money_short'}.contains(problem.code);
          if (isWarning) HapticFeedback.heavyImpact();
          _refused = (why: problem.message, isWarning: isWarning);
        } else {
          // Not a word about the number: it goes with the payment all the
          // same, and is looked at when it gets there.
          _new = (number: tidyNumber(typed), page: null, isChecked: false);
        }
      });
    } finally {
      if (mounted) setState(() => _isChecking = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        wayOfPaying(widget.method),
                        style: theme.textTheme.titleMedium,
                      ),
                    ),
                  ),
                  if (_found == null)
                    IconButton(
                      key: const Key('moneyWaitBack'),
                      tooltip: tr('Back'),
                      icon: const Icon(Icons.close),
                      onPressed: () => Navigator.of(context).pop(),
                    ),
                ],
              ),
              Text(
                Money.format(widget.amount, currency: widget.currency),
                style: theme.textTheme.headlineMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              Padding(
                padding: const EdgeInsets.only(top: 16, right: 8),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: _found == null ? _waiting(theme) : _in(theme, _found!),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _in(ThemeData theme, MoneyArrival money) {
    final good = EstockTheme.statusColour('ok', theme.colorScheme);
    return [
      Icon(Icons.check_circle, key: const Key('moneyIsIn'), size: 84, color: good),
      const SizedBox(height: 8),
      Semantics(
        liveRegion: true,
        child: Text(
          tr('The money is in'),
          textAlign: TextAlign.center,
          style: theme.textTheme.titleLarge?.copyWith(color: good, fontWeight: FontWeight.w700),
        ),
      ),
      Text(
        '${money.payer} · ${money.bank}',
        textAlign: TextAlign.center,
        style: theme.textTheme.bodyLarge,
      ),
      if (money.amount > widget.amount + 0.004)
        Text(
          tr('{amount} came in: more than asked.', {
            'amount': Money.format(money.amount, currency: widget.currency),
          }),
          textAlign: TextAlign.center,
          style: theme.textTheme.bodyMedium,
        ),
      const SizedBox(height: 16),
      FilledButton(
        key: const Key('moneyWaitGoOn'),
        onPressed: _goOn,
        child: Text(tr('Continue')),
      ),
    ];
  }

  List<Widget> _waiting(ThemeData theme) {
    final quiet = theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final look = _look;
    return [
      if (widget.byNumber) ...[
        if (widget.number == null)
          Text(tr('Ask the customer to pay now, then type the payment number.'), style: quiet),
      ] else if (_isCut)
        _Said(
          key: const Key('moneyWaitCut'),
          icon: Icons.cloud_off,
          title: tr('It cannot be checked just now'),
          text: tr('There is no connection. Look at the message on the customer’s phone.'),
        )
      else ...[
        Row(
          children: [
            const SizedBox.square(
              dimension: 22,
              child: CircularProgressIndicator(strokeWidth: 3),
            ),
            const SizedBox(width: 14),
            Expanded(
              child: Text(
                tr('Waiting for the money'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w600),
              ),
            ),
          ],
        ),
        if (widget.number == null) ...[
          const SizedBox(height: 6),
          Text(
            tr('Ask the customer to pay now. It shows here when the bank’s message comes.'),
            style: quiet,
          ),
        ],
        if (look != null && look.isQuiet) ...[
          const SizedBox(height: 12),
          _Said(
            key: const Key('moneyWaitQuiet'),
            icon: Icons.phonelink_erase,
            title: tr('The owner’s phone is not heard from'),
            text: look.lastSeenAt == null
                ? tr('Type the number from the customer’s phone.')
                : tr('Last heard from: {when}. Type the number from the customer’s phone.', {
                    'when': Money.dateTime(look.lastSeenAt),
                  }),
          ),
        ],
      ],
      if (look != null && look.arrivals.isNotEmpty) ...[
        const SizedBox(height: 16),
        Text(tr('Is it one of these?'), style: theme.textTheme.titleSmall),
        for (final money in look.arrivals)
          ListTile(
            key: Key('moneyPick-${money.id}'),
            contentPadding: EdgeInsets.zero,
            title: Text(money.payer),
            subtitle: Text([
              money.bank,
              money.minutesAgo < 1
                  ? tr('just now')
                  : tr('{minutes} min ago', {'minutes': money.minutesAgo}),
              if (money.reference != null) money.reference!,
            ].join(' · ')),
            trailing: TextButton(
              onPressed: () => _isIn(money),
              child: Text(tr('This one')),
            ),
            onTap: () => _isIn(money),
          ),
      ],
      const SizedBox(height: 16),
      if (_isTyping) ..._typing(theme) else ...[
        OutlinedButton.icon(
          key: const Key('moneyWaitType'),
          onPressed: () => setState(() => _isTyping = true),
          icon: const Icon(Icons.dialpad, size: 20),
          label: Text(tr('Type the number')),
        ),
        const SizedBox(height: 4),
      ],
      TextButton(
        key: const Key('moneyWaitSkip'),
        onPressed: () => Navigator.of(context).pop(const MoneySeen()),
        child: Text(tr('Save without checking')),
      ),
    ];
  }

  List<Widget> _typing(ThemeData theme) {
    final fresh = _new;
    final refused = _refused;
    return [
      TextField(
        key: const Key('moneyNumber'),
        controller: _number,
        autofocus: widget.number == null,
        autocorrect: false,
        enableSuggestions: false,
        textCapitalization: TextCapitalization.characters,
        // Room for the bank's whole message, pasted. A box of one line drops
        // the line breaks, and the number would run into the next word.
        minLines: 1,
        maxLines: 3,
        inputFormatters: [LengthLimitingTextInputFormatter(1000)],
        // Still the keyboard of one line, whose key asks.
        keyboardType: TextInputType.text,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          labelText: tr('Payment number'),
          helperText: tr('In the message on the customer’s phone, like DAB1C2D3E4.'),
          helperMaxLines: 2,
          errorText: refused == null || refused.isWarning ? null : refused.why,
          errorMaxLines: 4,
        ),
        // Another number is another question.
        onChanged: (_) {
          if (refused != null || fresh != null) {
            setState(() {
              _refused = null;
              _new = null;
            });
          }
        },
        onSubmitted: (_) => _check(),
      ),
      const SizedBox(height: 12),
      if (refused != null && refused.isWarning) ...[
        _Said(
          key: const Key('moneyNumberRefused'),
          icon: Icons.report,
          colour: theme.colorScheme.error,
          title: refused.why,
          text: tr('Do not hand over the goods for this number.'),
        ),
        const SizedBox(height: 12),
      ],
      if (fresh == null)
        FilledButton(
          key: const Key('moneyNumberCheck'),
          onPressed: _isChecking ? null : _check,
          child: Text(_isChecking ? tr('Checking…') : tr('Check the number')),
        )
      else ...[
        _Said(
          key: const Key('moneyNumberNew'),
          icon: widget.byNumber ? Icons.info_outline : Icons.hourglass_empty,
          title: !fresh.isChecked
              ? tr('The number could not be checked')
              : widget.byNumber
                  ? tr('This number was not used before')
                  : tr('Not used before, but its money is not seen yet'),
          text: switch ((fresh.isChecked, widget.byNumber, fresh.page)) {
            (false, true, _) => tr('It is kept with the payment.'),
            (false, false, _) => tr('It is kept with the payment and checked later.'),
            (true, true, null) =>
              tr('Look at the amount and the time on the customer’s phone.'),
            (true, true, _) => tr('See the amount on the bank’s own page.'),
            (true, false, null) => tr('Wait a little for the bank’s message.'),
            (true, false, _) => tr('Wait a little, or look at the bank’s own page.'),
          },
        ),
        const SizedBox(height: 8),
        if (fresh.page != null)
          OutlinedButton.icon(
            key: const Key('moneyNumberPage'),
            onPressed: () => openLink(context, Uri.parse(fresh.page!)),
            icon: const Icon(Icons.open_in_new, size: 18),
            label: Text(tr('See the bank’s page')),
          ),
        const SizedBox(height: 8),
        FilledButton(
          key: const Key('moneyNumberSave'),
          onPressed: () => Navigator.of(context).pop(MoneySeen(number: fresh.number)),
          child: Text(tr('Save with this number')),
        ),
      ],
      const SizedBox(height: 4),
    ];
  }
}

/// Something whoever serves should know, in a box of its own.
class _Said extends StatelessWidget {
  const _Said({
    super.key,
    required this.icon,
    this.colour,
    required this.title,
    required this.text,
  });

  final IconData icon;
  final Color? colour;
  final String title;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colour = this.colour ?? context.palette.warn;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colour, size: 22),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: theme.textTheme.titleSmall),
                Text(text, style: theme.textTheme.bodyMedium),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
