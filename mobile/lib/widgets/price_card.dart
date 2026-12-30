import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/prices.dart';
import '../screens/product_form_screen.dart' show marginSentence, oneOf, sellsAtALoss;
import 'common.dart';

/// What came of one of the goods that sold too cheaply.
sealed class PriceOutcome {
  const PriceOutcome();
}

/// It sells for [price] now.
class PriceChanged extends PriceOutcome {
  const PriceChanged(this.price, {this.raiseId});

  final double price;

  /// To put this one back; null where it was raised together with others.
  final String? raiseId;
}

/// It stays as it is. [before] is what the server wants back to undo that.
class PriceLeft extends PriceOutcome {
  const PriceLeft({this.before});

  final String? before;
}

/// Its cost was a slip, and at the right one its price is fine.
class CostCorrected extends PriceOutcome {
  const CostCorrected(this.cost);

  final double cost;
}

/// Somebody else was quicker: it sells for [price] now, or is gone.
class PriceTaken extends PriceOutcome {
  const PriceTaken(this.price);

  final double? price;
}

/// One of the goods that sell too cheaply: what it sells for, what it cost
/// the last time, and a better price in one tap (docs/price-warning.md).
///
/// What was decided stays on the card, with a way back, until the page is
/// left: a price changed by a slip of the thumb is put back where it was.
class PriceCard extends StatelessWidget {
  const PriceCard({
    super.key,
    required this.item,
    required this.currency,
    required this.today,
    this.outcome,
    this.isBusy = false,
    this.mayChange = true,
    this.onPrice,
    this.onAnother,
    this.onLeave,
    this.onCorrect,
    this.onUndo,
    this.onPurchase,
  });

  final TooCheap item;
  final String currency;
  final DateTime today;
  final PriceOutcome? outcome;
  final bool isBusy;

  /// Without it there is only something to read.
  final bool mayChange;
  final ValueChanged<double>? onPrice;
  final VoidCallback? onAnother;
  final VoidCallback? onLeave;
  final VoidCallback? onCorrect;
  final VoidCallback? onUndo;
  final VoidCallback? onPurchase;

  String get _one => _oneOf(item.of);

  /// Why it is here, in one sentence.
  String get _why {
    String money(double amount) => Money.price(amount, currency: currency);
    if (item.reason == PriceReason.loss) {
      return item.short <= 0
          ? tr('You make nothing on it.')
          : tr('When you buy it again, you are {amount} short on each {unit}.',
              {'amount': money(item.short), 'unit': _one});
    }
    return item.earned == null
        ? tr('Now you make only {now} on each {unit}.',
            {'now': money(-item.short), 'unit': _one})
        : tr('You used to make {before} on each {unit}. Now it is {now}.',
            {'before': money(item.earned!), 'now': money(-item.short), 'unit': _one});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final outcome = this.outcome;
    final of = item.of;
    return Card(
      key: Key('price-${of.key}'),
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(of.title,
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
            if (of.packName != null)
              Text('${Money.quantity(of.units)} ${unitLabel(of.unit)}',
                  style: theme.textTheme.bodySmall?.copyWith(color: palette.muted)),
            const SizedBox(height: 8),
            if (outcome == null) ..._question(context) else ..._answer(context, outcome),
          ],
        ),
      ),
    );
  }

  List<Widget> _question(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final figure = theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);
    final isLoss = item.reason == PriceReason.loss;
    return [
      SumRow(
        label: tr('You sell it for'),
        amount: Money.price(item.price, currency: currency),
        amountStyle: figure,
      ),
      const SizedBox(height: 4),
      SumRow(
        label: tr('It cost you'),
        amount: Money.price(item.cost, currency: currency),
        amountStyle: figure?.copyWith(color: isLoss ? palette.bad : palette.warn),
      ),
      _where(context),
      const SizedBox(height: 8),
      Text(
        _why,
        style: TextStyle(
            color: isLoss ? palette.bad : palette.warn, fontWeight: FontWeight.w600),
      ),
      if (item.isDoubtful) ...[
        const SizedBox(height: 10),
        WarnNote(
          key: Key('priceDoubt-${item.of.key}'),
          text: tr('The cost is at least twice what it was. Is it right?'),
          action: mayChange ? _correct() : null,
        ),
      ],
      if (mayChange) ..._buttons(context),
    ];
  }

  /// Which purchase says so: whoever is asked why the price went up can
  /// open it and show what was paid.
  Widget _where(BuildContext context) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall?.copyWith(color: context.palette.muted);
    final at = item.boughtAt?.toLocal();
    final purchase = item.purchase;
    final facts = Facts([
      if (at != null) DateUtils.isSameDay(at, today) ? tr('today') : Money.dayMonth(at),
      if (purchase != null) purchase.number,
      purchase?.supplier ?? '',
      if (item.withTransport) tr('with transport'),
    ], style: muted);
    if (at == null && !item.withTransport) return const SizedBox.shrink();
    if (purchase == null || onPurchase == null) {
      return Padding(padding: const EdgeInsets.only(top: 4), child: facts);
    }
    return InkWell(
      key: Key('pricePurchase-${item.of.key}'),
      onTap: onPurchase,
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Expanded(child: facts),
            Icon(Icons.chevron_right, size: 18, color: context.palette.muted),
          ],
        ),
      ),
    );
  }

  List<Widget> _buttons(BuildContext context) {
    final proposed = item.proposed;
    final change = proposed == null
        ? null
        : Text(tr('Change to {price}', {'price': Money.price(proposed)}));
    final go = isBusy || proposed == null ? null : () => onPrice?.call(proposed);
    final key = Key('priceChange-${item.of.key}');
    return [
      const SizedBox(height: 12),
      // A cost that may be wrong is looked at before the price follows it.
      if (change != null)
        item.isDoubtful
            ? OutlinedButton(key: key, onPressed: go, child: change)
            : FilledButton(key: key, onPressed: go, child: change),
      Row(
        children: [
          Expanded(
            child: TextButton(
              key: Key('priceAnother-${item.of.key}'),
              onPressed: isBusy ? null : onAnother,
              child: Text(tr('Another price'), textAlign: TextAlign.center),
            ),
          ),
          Expanded(
            child: TextButton(
              key: Key('priceLeave-${item.of.key}'),
              onPressed: isBusy ? null : onLeave,
              child: Text(tr('Leave it'), textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    ];
  }

  List<Widget> _answer(BuildContext context, PriceOutcome outcome) {
    final palette = context.palette;
    String money(double? amount) => Money.price(amount, currency: currency);
    final (icon, colour, words) = switch (outcome) {
      PriceChanged(:final price) => (
          Icons.check_circle,
          palette.good,
          tr('It sells for {price} now.', {'price': money(price)}),
        ),
      PriceLeft() => (
          Icons.pause_circle_outline,
          palette.info,
          tr('It stays at {price}. You hear of it again when it costs you more.',
              {'price': money(item.price)}),
        ),
      CostCorrected(:final cost) => (
          Icons.check_circle,
          palette.good,
          tr('The cost is {amount} now. The price is fine.', {'amount': money(cost)}),
        ),
      PriceTaken(price: null) => (
          Icons.info_outline,
          palette.warn,
          tr('This is no longer among your goods.'),
        ),
      PriceTaken(:final price) => (
          Icons.info_outline,
          palette.warn,
          tr('Somebody else changed this price meanwhile. It is {price} now.',
              {'price': money(price)}),
        ),
    };
    final back = switch (outcome) {
      PriceChanged(raiseId: _?) => TextButton(
          key: Key('priceUndo-${item.of.key}'),
          onPressed: isBusy ? null : onUndo,
          child: Text(tr('Put the old price back')),
        ),
      PriceLeft() => TextButton(
          key: Key('priceUndo-${item.of.key}'),
          onPressed: isBusy ? null : onUndo,
          child: Text(tr('Undo')),
        ),
      CostCorrected() => _correct(),
      _ => null,
    };
    return [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: colour, size: 22),
          const SizedBox(width: 10),
          Expanded(child: Text(words, style: const TextStyle(fontWeight: FontWeight.w600))),
        ],
      ),
      if (back != null && mayChange)
        Align(alignment: AlignmentDirectional.centerEnd, child: back),
    ];
  }

  /// To type what it really cost, and once more where that was wrong too.
  Widget _correct() => TextButton(
        key: Key('priceCorrect-${item.of.key}'),
        onPressed: isBusy ? null : onCorrect,
        child: Text(tr('Correct the cost')),
      );
}

/// Ask for a price of one's own, higher than the one [now], and say what it
/// leaves. Null when they backed out.
Future<double?> askForPrice(
  BuildContext context, {
  required Priced of,
  required double now,
  required String currency,
  double? cost,
  double? start,
}) =>
    showDialog<double>(
      context: context,
      builder: (_) {
        final was = Money.price(now, currency: currency);
        return _AmountDialog(
          name: 'ownPrice',
          of: of,
          currency: currency,
          start: start,
          label: tr('Sells for'),
          helper: tr('for one {unit} · was {price}', {'unit': _oneOf(of), 'price': was}),
          problem: (typed) => typed > now ? null : tr('Higher than {price}', {'price': was}),
          stands: (typed) => (price: typed, cost: cost),
        );
      },
    );

/// Ask what one of [item] really cost, where its purchase had a slip of the
/// finger: the number on its card, typed again. Null when they backed out.
Future<double?> askForCost(
  BuildContext context, {
  required TooCheap item,
  required String currency,
}) =>
    showDialog<double>(
      context: context,
      builder: (_) => _AmountDialog(
        name: 'realCost',
        of: item.of,
        currency: currency,
        start: item.cost,
        label: tr('It cost you'),
        helper: [
          tr('for one {unit}', {'unit': _oneOf(item.of)}),
          if (item.withTransport) tr('with transport'),
        ].join(' · '),
        stands: (typed) => (price: item.price, cost: typed),
        note: item.purchase == null
            ? null
            : tr('Purchase {number} itself stays as you wrote it.',
                {'number': item.purchase!.number}),
      ),
    );

/// What one of it is called: its pack, or a piece of it.
String _oneOf(Priced of) => of.packName ?? oneOf(of.unit);

/// One amount, and what is earned with it while it is typed.
class _AmountDialog extends StatefulWidget {
  const _AmountDialog({
    required this.name,
    required this.of,
    required this.currency,
    required this.label,
    required this.helper,
    required this.stands,
    this.start,
    this.problem,
    this.note,
  });

  /// Names its box and its button, for the tests.
  final String name;
  final Priced of;
  final String currency;
  final String label;
  final String helper;
  final double? start;

  /// What is wrong with a number, if anything is.
  final String? Function(double typed)? problem;

  /// What one sells for and what it costs, with the number typed.
  final ({double? price, double? cost}) Function(double? typed) stands;
  final String? note;

  @override
  State<_AmountDialog> createState() => _AmountDialogState();
}

class _AmountDialogState extends State<_AmountDialog> {
  late final _amount = TextEditingController(
      text: widget.start == null ? '' : _written(widget.start!));

  /// "2300", "14.50": what the box can read again.
  static String _written(double amount) => amount == amount.roundToDouble()
      ? amount.toStringAsFixed(0)
      : amount.toStringAsFixed(2);

  @override
  void initState() {
    super.initState();
    // The first key typed replaces what stands there.
    _amount.selection = TextSelection(baseOffset: 0, extentOffset: _amount.text.length);
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final typed = double.tryParse(_amount.text.trim());
    final problem = typed == null ? null : widget.problem?.call(typed);
    final isRight = typed != null && typed > 0 && problem == null;
    final (:price, :cost) = widget.stands(typed);
    final margin = marginSentence(
      price: price,
      cost: cost,
      unit: widget.of.packName ?? widget.of.unit,
      currency: widget.currency,
    );
    final small = theme.textTheme.bodySmall;
    void save() => Navigator.of(context).pop(typed);
    return AlertDialog(
      scrollable: true,
      title: Text(widget.of.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: Key(widget.name),
            controller: _amount,
            autofocus: true,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [
              FilteringTextInputFormatter.allow(RegExp(r'^\d{0,12}(\.\d{0,2})?')),
            ],
            decoration: InputDecoration(
              labelText: widget.label,
              suffixText: Money.symbol(widget.currency),
              helperText: widget.helper,
              helperMaxLines: 2,
              errorText: problem,
            ),
            onChanged: (_) => setState(() {}),
            onSubmitted: (_) => isRight ? save() : null,
          ),
          if (margin != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                margin,
                style: small?.copyWith(
                  color: sellsAtALoss(price, cost)
                      ? theme.colorScheme.error
                      : context.palette.good,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          if (widget.note case final note?)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(note, style: small?.copyWith(color: context.palette.muted)),
            ),
        ],
      ),
      actions: [
        DialogActions(
          back: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Back')),
          ),
          confirm: FilledButton(
            key: Key('${widget.name}Save'),
            onPressed: isRight ? save : null,
            child: Text(tr('Save')),
          ),
        ),
      ],
    );
  }
}
