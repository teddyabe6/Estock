import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../core/offline/outbox.dart';
import '../core/units.dart';
import '../models/customer.dart';
import '../models/debt_page.dart';
import '../models/product.dart';
import '../models/session.dart';
import '../widgets/common.dart';
import '../widgets/money_wait.dart';
import '../widgets/write_to_customer.dart';
import 'sale_detail_screen.dart';
import 'sales_history_screen.dart';
import '../l10n/strings.dart';

class _CartLine {
  _CartLine({
    required this.productId,
    required this.variantId,
    required this.name,
    required this.unitPrice,
    required this.unit,
    this.pack,
    this.taxRate,
    this.quantity = 1,
  });

  /// The product, for what the branch selling it has on its shelf.
  final String productId;
  final String variantId;
  final String name;

  /// The price of one of what the line counts: a bar, a kilo, a carton.
  final double unitPrice;

  /// The product's own unit — pcs, kg — which stock is counted in.
  final String unit;

  /// Sold by this pack, so the line counts cartons; null for the product's
  /// own unit.
  final Pack? pack;
  double quantity;

  /// The product's own tax, as a share; null to take the shop's.
  final double? taxRate;

  /// How many of the product's own unit one of [quantity] is.
  double get units => pack?.units ?? 1;

  /// Weighed or measured, so asked as an amount rather than counted.
  bool get measured => pack == null && isMeasured(unit);

  double get total => lineTotal(quantity, unitPrice);

  bool same(String variant, Pack? other) =>
      variantId == variant && pack?.id == other?.id;
}

const _paymentMethods = <(String, String)>[
  ('cash', 'Cash'),
  ('telebirr', 'Telebirr'),
  ('cbe_birr', 'CBE Birr'),
  ('bank_transfer', 'Bank transfer'),
];

const _duePresets = <(String?, String)>[
  (null, 'No due date'),
  ('today', 'Today'),
  ('tomorrow', 'Tomorrow'),
  ('7_days', 'In 7 days'),
  ('15_days', 'In 15 days'),
  ('30_days', 'In 30 days'),
];

/// What the till offers besides selling: the sales already made.
///
/// The tab opens the till rather than the list, because a counter sells all
/// day and looks a sale up only when a customer comes back. The list is one
/// tap away for when they do.
List<Widget> salesTabActions(BuildContext context, AppState state) {
  if (!(state.session?.can('sale:view') ?? false)) return const [];
  return [
    IconButton(
      tooltip: tr('Sales already made'),
      icon: const Icon(Icons.receipt_long_outlined),
      onPressed: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => const SalesHistoryScreen()),
      ),
    ),
  ];
}

/// Record a sale. Works with or without a connection.
///
/// Offline, the sale is captured in the outbox with an idempotency key and
/// replayed when the device reconnects. The interface says plainly that such a
/// sale is waiting to sync rather than implying it is already in the books.
class SaleScreen extends StatefulWidget {
  const SaleScreen({super.key});

  @override
  State<SaleScreen> createState() => _SaleScreenState();
}

class _SaleScreenState extends State<SaleScreen> {
  final _search = TextEditingController();
  final _searchFocus = FocusNode();
  final _paid = TextEditingController();
  final _lines = <_CartLine>[];

  String _method = 'cash';

  /// A second way the customer pays (part cash, part Telebirr), or null
  /// while it is paid one way.
  String? _method2;
  final _paid2 = TextEditingController();
  String? _duePreset;
  Customer? _customer;
  bool _busy = false;

  /// The item last found by name or barcode, whose companions the till
  /// suggests when the shop turned that on.  Picking a suggestion leaves it
  /// be, so two or three can be picked in a row.
  String? _suggestFor;
  // One key per cart, so a double tap cannot post the sale twice.
  String _idempotencyKey = Outbox.newId();

  @override
  void initState() {
    super.initState();
    // What gets the room the keyboard leaves depends on what is being typed
    // into: the search, or the amount received.
    _searchFocus.addListener(_refocused);
    // Whether the money is being typed, which puts the suggestions away.
    FocusManager.instance.addListener(_refocused);
  }

  void _refocused() {
    if (mounted) setState(() {});
  }

  /// Something other than the search is being typed into — the money — and
  /// needs the room the keyboard leaves.
  bool get _typingElsewhere {
    final focused = FocusManager.instance.primaryFocus;
    if (focused == null || focused == _searchFocus) return false;
    return focused.context?.findAncestorWidgetOfExactType<EditableText>() !=
        null;
  }

  @override
  void dispose() {
    FocusManager.instance.removeListener(_refocused);
    _searchFocus.removeListener(_refocused);
    _searchFocus.dispose();
    _search.dispose();
    _paid.dispose();
    _paid2.dispose();
    super.dispose();
  }

  /// The shop's tax, for a product with no rate of its own.
  double get _shopTax => AppScope.of(context).session?.defaultTaxRate ?? 0;

  /// The tax the server will add: each line's own, to the cent, as it does.
  double get _tax {
    final shop = _shopTax;
    final cents = _lines.fold<int>(
      0,
      (sum, line) =>
          sum + (lineTax(line.total, line.taxRate ?? shop) * 100).round(),
    );
    return cents / 100;
  }

  /// What the sale comes to, tax included: the figure the server records.
  /// Without the tax the till took too little, and the server either
  /// refused the sale or left the tax as a debt on the customer.
  double get _total {
    final cents = _lines.fold<int>(
      0,
      (sum, line) => sum + (line.total * 100).round(),
    );
    return (cents + (_tax * 100).round()) / 100;
  }

  /// What was handed over, which is not the same as what the sale is worth.
  double get _received => _amount1 + _amount2;

  double get _amount1 => double.tryParse(_paid.text.trim()) ?? 0;

  /// The second way's amount, nothing while it is paid one way.
  double get _amount2 =>
      _method2 == null ? 0 : (double.tryParse(_paid2.text.trim()) ?? 0);

  /// The cash among what was handed over: change can only come out of it
  /// when the sale is paid two ways.
  double get _cashReceived =>
      (_method == 'cash' ? _amount1 : 0) + (_method2 == 'cash' ? _amount2 : 0);

  /// What goes in the books, per way: what was handed over less the change.
  /// Paid one way, the change comes off it whatever the way; paid two, it
  /// comes off the cash.
  List<Map<String, String>> get _paymentsBody {
    final rows = <(String, int)>[
      (_method, (_amount1 * 100).round()),
      if (_method2 != null) (_method2!, (_amount2 * 100).round()),
    ];
    var change = (_change * 100).round();
    final cents = [for (final row in rows) row.$2];
    for (var index = rows.length - 1; index >= 0 && change > 0; index--) {
      if (rows.length > 1 && rows[index].$1 != 'cash') continue;
      final taken = math.min(change, cents[index]);
      cents[index] -= taken;
      change -= taken;
    }
    return [
      for (var index = 0; index < rows.length; index++)
        if (cents[index] > 0)
          {'method': rows[index].$1, 'amount': (cents[index] / 100).toStringAsFixed(2)},
    ];
  }

  /// Pay the rest a second way: what the first leaves, by the first way
  /// not already used.
  void _splitPayment() {
    setState(() {
      final second = _paymentMethods
          .map((entry) => entry.$1)
          .firstWhere((method) => method != _method, orElse: () => 'cash');
      _method2 = second;
      // The first way keeps what it was; when it was the whole total, the
      // cashier lowers it and the second takes the rest as it changes.
      final left = _total - _amount1;
      _paid2.text = left > 0 ? left.toStringAsFixed(2) : '';
    });
  }

  /// The basket changed: paid one way, the whole new total; paid two, the
  /// second way takes whatever the first leaves.
  void _resetPaid() {
    if (_method2 == null) {
      _paid.text = _total.toStringAsFixed(2);
    } else {
      final left = _total - _amount1;
      _paid2.text = left > 0 ? left.toStringAsFixed(2) : '';
    }
  }

  /// Back to paying one way, in full: the first way was lowered for the
  /// second, not because the customer is short.
  void _unsplitPayment() {
    setState(() {
      _method2 = null;
      _paid2.clear();
      _paid.text = _total.toStringAsFixed(2);
    });
  }

  /// What goes in the books: a sale is worth what it is worth, however big
  /// the note was.  Recording the note itself would overstate the day's
  /// takings by the change, and the server refuses it outright.
  double get _paidAmount => _received > _total ? _total : _received;

  /// What to hand back across the counter.  The one number a till is for
  /// and the one this screen never showed: typing what the customer
  /// actually gave you used to fail the sale with "could not be saved".
  double get _change => (_received - _total).clamp(0, double.infinity);

  double get _balance => (_total - _paidAmount).clamp(0, double.infinity);

  /// Round amounts somebody is likely to be handed, just above the total.
  ///
  /// A counter deals in notes, not in exact change: for 2,160 the customer
  /// holds out 2,200 or 3,000, and typing it should be one tap rather than
  /// a sum done in the head while they wait.
  List<double> get _notes {
    if (_total <= 0) return const [];
    final steps = [50, 100, 500, 1000, 5000];
    final seen = <double>{};
    for (final step in steps) {
      final up = (_total / step).ceil() * step.toDouble();
      if (up > _total) seen.add(up);
    }
    final sorted = seen.toList()..sort();
    return sorted.take(3).toList();
  }

  void _add(
    Product product, {
    Pack? pack,
    double quantity = 1,
    bool suggest = true,
  }) {
    final variant = product.defaultVariant;
    if (variant == null) return;
    setState(() {
      if (suggest) _suggestFor = product.id;
      // A carton and loose bars of the same soap are two lines: two prices.
      final existing =
          _lines.where((line) => line.same(variant.id, pack)).firstOrNull;
      if (existing != null) {
        existing.quantity = roundQuantity(existing.quantity + quantity);
      } else {
        _lines.add(_CartLine(
          productId: product.id,
          variantId: variant.id,
          name: product.shownName,
          unitPrice:
              Money.parse(pack != null ? pack.price : variant.sellingPrice) ??
                  0,
          unit: product.unitOfMeasure,
          pack: pack,
          quantity: roundQuantity(quantity),
          taxRate: Money.parse(variant.taxRate),
        ));
      }
      _search.clear();
      _resetPaid();
    });
  }

  /// A tap on a product: one piece, one pack — or, for what is weighed or
  /// measured, the question of how much.  Found by name or barcode, it is
  /// the one whose companions are suggested; a suggestion itself is not.
  Future<void> _pick(Product product, {Pack? pack, bool suggest = true}) async {
    if (pack == null && isMeasured(product.unitOfMeasure)) {
      final state = AppScope.of(context);
      final amount = await showModalBottomSheet<double>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => MeasureSheet(
          name: product.shownName,
          unit: product.unitOfMeasure,
          price: Money.parse(product.defaultVariant?.sellingPrice) ?? 0,
          currency: state.session?.currency ?? 'ETB',
        ),
      );
      if (!mounted || amount == null || amount <= 0) return;
      _add(product, quantity: amount, suggest: suggest);
      return;
    }
    _add(product, pack: pack, suggest: suggest);
  }

  /// What goes with the item last found, as the catalogue on the phone
  /// has it, so it works offline: less what the basket holds already and
  /// what this shelf has run out of.  Only while that item is in the basket,
  /// and only when the owner turned this on.
  List<Product> _suggestions(AppState state) {
    final anchor = _suggestFor;
    if (state.session?.relatedAtTill != true || anchor == null) {
      return const [];
    }
    if (!_lines.any((line) => line.productId == anchor)) return const [];
    final byId = {for (final product in state.products) product.id: product};
    final related = byId[anchor]?.relatedIds ?? const <String>[];
    final inBasket = {for (final line in _lines) line.productId};
    final found = <Product>[];
    for (final id in related) {
      final product = byId[id];
      if (product == null || inBasket.contains(id)) continue;
      if (product.defaultVariant == null) continue;
      final onHand = _onHand(state, product);
      if (onHand != null && onHand <= 0) continue;
      found.add(product);
      if (found.length == 6) break;
    }
    return found;
  }

  /// "Goes well with …" and a chip for each, a tap to add one.  Scrolls
  /// sideways, so it is one row however many there are.
  Widget _relatedRow(
    BuildContext context,
    AppState state,
    List<Product> suggestions,
    String currency,
  ) {
    final theme = Theme.of(context);
    final anchor =
        state.products.where((each) => each.id == _suggestFor).firstOrNull;
    return Padding(
      key: const Key('relatedRow'),
      padding: const EdgeInsets.only(bottom: 8),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              tr('Goes well with {name}', {'name': anchor?.shownName ?? ''}),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelLarge?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 4),
          SingleChildScrollView(
            scrollDirection: Axis.horizontal,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              children: [
                for (final product in suggestions)
                  Padding(
                    padding: const EdgeInsetsDirectional.only(end: 8),
                    child: ActionChip(
                      key: Key('related-${product.id}'),
                      avatar: const Icon(Icons.add, size: 16),
                      label: Text(_relatedLabel(product, currency)),
                      onPressed: () => _pick(product, suggest: false),
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  /// A suggestion's name and price; by the kilo, where it is weighed.
  String _relatedLabel(Product product, String currency) {
    final price =
        Money.format(product.defaultVariant?.sellingPrice, currency: currency);
    final unit = product.unitOfMeasure;
    return isMeasured(unit)
        ? '${product.shownName} · $price / ${unitLabel(unit)}'
        : '${product.shownName} · $price';
  }

  /// How many of the product's own unit the basket holds of this one, across
  /// its lines: two cartons and three loose bars are 51 bars.
  double _inBasket(String variantId) => _lines
      .where((line) => line.variantId == variantId)
      .fold(0, (sum, line) => sum + line.quantity * line.units);

  /// The payments, each with the money that was seen for it.  Where an
  /// owner's phone reads the bank's messages, the till waits for the money
  /// first; where none can, it asks for the payment's number.  Null when
  /// whoever serves went back to change something.
  Future<List<Map<String, String>>?> _seenPayments(AppState state) async {
    final payments = <Map<String, String>>[];
    for (final payment in _paymentsBody) {
      if (!(state.session?.checks(payment['method']) ?? false)) {
        payments.add(payment);
        continue;
      }
      final seen = await waitForMoney(
        context,
        // What was sent, change and all: 1,300 for a sale of 1,250 comes in
        // as 1,300.
        amount: _method2 == null ? _amount1 : double.parse(payment['amount']!),
        method: payment['method']!,
      );
      if (seen == null || !mounted) return null;
      payments.add({...payment, ...seen.asPayment});
    }
    return payments;
  }

  Future<void> _complete() async {
    if (_lines.isEmpty) return;
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);

    // Credit needs somebody who can be asked to pay: not nobody, and not
    // the walk-in customer, who is nobody with a name.
    if (_balance > 0 && (_customer == null || _customer!.isWalkIn)) {
      messenger.showSnackBar(SnackBar(
        content: Text(_customer == null
            ? tr('Choose a customer before selling on credit.')
            : tr(
                'A walk-in customer cannot buy on credit. Choose who is buying.')),
      ));
      await _pickCustomer();
      return;
    }
    // Paid two ways, the change has to come out of the cash.
    if (_method2 != null && _change > _cashReceived + 0.004) {
      messenger.showSnackBar(SnackBar(
        content: Text(tr('Change can only be given from cash. Lower the other amounts.')),
      ));
      return;
    }
    // Nobody chosen is the walk-in customer, where the shop has one, so
    // its page shows the sales nobody else was named on.
    final customer = _customer ?? state.walkInCustomer;

    final payments = await _seenPayments(state);
    if (payments == null || !mounted) return;

    setState(() => _busy = true);
    try {
      final body = <String, dynamic>{
        'lines': _lines
            .map((line) => {
                  'variant_id': line.variantId,
                  if (line.pack != null) 'pack_id': line.pack!.id,
                  'quantity': roundQuantity(line.quantity).toString(),
                  // What the customer was charged.  The server takes it as
                  // the shop's price when it was one between the price list
                  // coming in and the sale, not only today's.
                  'unit_price': line.unitPrice.toStringAsFixed(2),
                })
            .toList(),
        // A sale may reach the server much later, under somebody else
        // signed in, after a price changed: who made it, when, and from
        // which price list go with it.
        if (state.session != null) 'salesperson_id': state.session!.userId,
        'sold_at': DateTime.now().toUtc().toIso8601String(),
        if (state.catalogueFetchedAt != null)
          'prices_from': state.catalogueFetchedAt!.toUtc().toIso8601String(),
        'payments': payments,
        if (customer != null) 'customer_id': customer.id,
        if (_balance > 0 && _duePreset != null) 'due_date_preset': _duePreset,
        // Where the goods come off the shelf.  Without it the server takes
        // the main branch for anybody with more than one.
        if (state.tillBranch != null) 'branch_id': state.tillBranch!.id,
        'idempotency_key': _idempotencyKey,
      };

      final result = await state.sync.submit(
        path: '/sales',
        body: body,
        summary: tr('Sale · {amount}', {
          'amount':
              Money.format(_total, currency: state.session?.currency ?? 'ETB'),
        }),
      );

      if (!mounted) return;

      // A sale the server threw out is not a sale waiting to sync.  The
      // basket stays exactly as it was, so whatever was wrong can be put
      // right and the customer is not asked to start again; and the
      // rejected copy goes, because the work is still here on the screen.
      if (result.isRefused) {
        await state.sync.dismissRejected(result.entryId!);
        if (!mounted) return;
        setState(() {});
        messenger.showSnackBar(SnackBar(
          duration: const Duration(seconds: 8),
          content: Text(result.reason ?? tr('The sale was not accepted.')),
        ));
        return;
      }

      final change = _change;
      final number = (result.body?['sale'] as Map?)?['number'] as String?;
      final saleId = (result.body?['sale'] as Map?)?['id'] as String?;
      final debtId = result.body?['credit_transaction_id'] as String?;
      final session = state.session;
      messenger.showSnackBar(SnackBar(
        duration: Duration(seconds: debtId == null ? 4 : 8),
        content: Text(result.isQueued
            ? tr('Saved on this phone. It will sync when you are back online.')
            : change > 0
                ? tr('Sale {number} recorded. Change {change}.', {
                    'number': number,
                    'change': Money.format(change,
                        currency: state.session?.currency ?? 'ETB'),
                  })
                : tr('Sale {number} recorded.', {'number': number})),
        action: debtId != null &&
                customer != null &&
                (session?.can('credit:followup') ?? false)
            // Whoever took it on credit is told what they took and when to
            // pay, while they still remember it the same way.
            ? SnackBarAction(
                label: tr('Write to them'),
                onPressed: () => unawaited(writeToCustomer(
                  navigator.context,
                  customerId: customer.id,
                  name: customer.name,
                  kind: MessageKind.taken,
                  creditId: debtId,
                )),
              )
            // The customer standing there usually wants the receipt, and this
            // is the one moment the app knows exactly which sale they mean.
            : saleId == null || !(session?.can('sale:view') ?? false)
                ? null
                : SnackBarAction(
                    label: tr('Receipt'),
                    onPressed: () => navigator.push(
                      MaterialPageRoute(
                        builder: (_) => SaleDetailScreen(saleId: saleId),
                      ),
                    ),
                  ),
      ));

      setState(() {
        _lines.clear();
        _paid.clear();
        _method2 = null;
        _paid2.clear();
        _customer = null;
        _duePreset = null;
        _suggestFor = null;
        _idempotencyKey = Outbox.newId();
      });
      // Refresh stock figures where possible; harmless when offline.
      unawaited(state.refresh());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickCustomer() async {
    final state = AppScope.of(context);
    final picked = await showModalBottomSheet<Customer?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CustomerPicker(state: state, selected: _customer),
    );
    if (!mounted || picked == null) return;
    setState(() => _customer = picked.id.isEmpty ? null : picked);
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final matches = _search.text.trim().isEmpty
        ? const <Product>[]
        : state.search(_search.text).take(8).toList();
    // Not while typing the next search, whose results have the room, nor
    // while typing the money, which needs it.
    final suggestions = _search.text.trim().isEmpty && !_typingElsewhere
        ? _suggestions(state)
        : const <Product>[];

    return CustomMultiChildLayout(
      delegate: _TillLayout(
        searching: _searchFocus.hasFocus,
        emptyBasket: _lines.isEmpty,
        // Room for the pack buttons under a product, where it has any.
        leastFound: matches.any((p) =>
                (p.defaultVariant?.packs ?? const <Pack>[]).isNotEmpty)
            ? 230
            : 160,
      ),
      children: [
        LayoutId(
          id: _TillPart.search,
          // Scrolls only when there is not even room for the box itself: a
          // phone turned sideways with the keyboard up.
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (state.tillBranches.length > 1) _branchBar(context, state),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: TextField(
                    key: const Key('productSearch'),
                    controller: _search,
                    focusNode: _searchFocus,
                    decoration: InputDecoration(
                      hintText: tr('Search or scan a product'),
                      prefixIcon: const Icon(Icons.search),
                      suffixIcon: _search.text.isEmpty
                          ? null
                          : IconButton(
                              icon: const Icon(Icons.close),
                              onPressed: () => setState(_search.clear),
                            ),
                    ),
                    onChanged: (_) => setState(() {}),
                    onSubmitted: (value) {
                      // A barcode scanner types fast and ends with Enter.  A
                      // carton's own code adds the carton, not one bar.
                      final found = state.findCode(value);
                      if (found != null) {
                        _pick(found.$1, pack: found.$2);
                      } else if (matches.isNotEmpty) {
                        _pick(matches.first);
                      }
                    },
                  ),
                ),
                // Typing and seeing nothing come up reads as a broken
                // screen; say that nothing has that name, so the next try is
                // another word.
                if (matches.isEmpty && _search.text.trim().isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
                    child: Text(
                      tr('No product called “{typed}”.',
                          {'typed': _search.text.trim()}),
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                if (suggestions.isNotEmpty)
                  _relatedRow(context, state, suggestions, currency),
              ],
            ),
          ),
        ),
        if (matches.isNotEmpty)
          LayoutId(
            id: _TillPart.found,
            // As tall as what was found, up to the room the layout gives it.
            child: ListView(
              shrinkWrap: true,
              children: [
                for (final product in matches)
                  _match(context, product, currency),
              ],
            ),
          ),
        LayoutId(
          id: _TillPart.basket,
          // A line drawn over the top rather than a divider laid out, so a
          // basket given no room at all still fits in it.
          child: DecoratedBox(
            position: DecorationPosition.foreground,
            decoration: BoxDecoration(
              border: Border(
                top: BorderSide(color: Theme.of(context).dividerColor),
              ),
            ),
            child: _lines.isEmpty
                // "Search above" under what the search has just found is
                // a picture in the way: the results have the screen.
                ? matches.isNotEmpty
                    ? const SizedBox.shrink()
                    : EmptyState(
                        icon: Icons.shopping_basket_outlined,
                        title: tr('Nothing added yet'),
                        // With nothing in the catalogue there is nothing to
                        // search for; say where the things to sell come from.
                        message: state.products.isEmpty
                            ? tr(
                                'There is nothing to sell yet. Add what you sell under Stock first.')
                            : tr('Search above, or scan a barcode.'),
                      )
                : ListView.builder(
                    itemCount: _lines.length,
                    itemBuilder: (context, index) =>
                        _basketLine(context, index, currency),
                  ),
          ),
        ),
        // The button before the panel: the panel is drawn over the shadow
        // the button casts upward, so the two read as one.
        if (_lines.isNotEmpty) ...[
          LayoutId(
            id: _TillPart.complete,
            child: _completeButton(context, currency),
          ),
          LayoutId(
            id: _TillPart.payment,
            child: _paymentPanel(context, currency),
          ),
        ],
      ],
    );
  }

  /// Where this sale comes out of, for somebody who may sell from more than
  /// one branch: said every time, and changed in two taps.  Selling in Bole
  /// with the phone set to the main branch takes the main branch's stock
  /// while the goods leave Bole's shelf.
  Widget _branchBar(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    final branch = state.tillBranch!;
    return Material(
      color: context.palette.brandTint,
      child: InkWell(
        key: const Key('tillBranch'),
        onTap: () => _chooseBranch(state),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Icon(Icons.storefront_outlined,
                  size: 20, color: context.palette.brandStrong),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr('Selling from {branch}', {'branch': branch.name}),
                  style: theme.textTheme.bodyMedium
                      ?.copyWith(fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 8),
              Text(
                tr('Change'),
                style: theme.textTheme.labelLarge
                    ?.copyWith(color: theme.colorScheme.primary),
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Which of this person's branches the till sells from.
  Future<void> _chooseBranch(AppState state) async {
    final current = state.tillBranch;
    final chosen = await showModalBottomSheet<Branch>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        return SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.only(bottom: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                  child: Text(tr('Which branch are you selling from?'),
                      style: theme.textTheme.titleMedium),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    tr('The goods come off that branch\'s shelf.'),
                    style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant),
                  ),
                ),
                for (final branch in state.tillBranches)
                  ListTile(
                    key: Key('tillBranch-${branch.id}'),
                    leading: Icon(
                      branch.id == current?.id
                          ? Icons.radio_button_checked
                          : Icons.radio_button_unchecked,
                      color: branch.id == current?.id
                          ? theme.colorScheme.primary
                          : null,
                    ),
                    title: Text(branch.name),
                    subtitle: branch.isDefault ? Text(tr('Main branch')) : null,
                    onTap: () => Navigator.of(sheet).pop(branch),
                  ),
              ],
            ),
          ),
        );
      },
    );
    if (chosen == null || !mounted) return;
    await state.chooseTillBranch(chosen);
    if (mounted) setState(() {});
  }

  /// What the device last knew is on the shelf of the branch this till
  /// sells from, in the product's own unit.  Advisory only — the server
  /// decides.  Null for what is not counted.
  double? _onHand(AppState state, Product product) {
    if (!product.trackStock) return null;
    final spread = state.branchStock.forProduct(product.id);
    final branch = state.tillBranch;
    // With one branch the catalogue's figure is that branch's; with more,
    // the branch picture says what is at the one selling.
    if (spread != null && branch != null && state.hasManyBranches) {
      return spread.at(branch.id);
    }
    return Money.parse(product.quantityOnHand) ?? 0;
  }

  double? _onHandOf(AppState state, String productId) {
    final product =
        state.products.where((each) => each.id == productId).firstOrNull;
    return product == null ? null : _onHand(state, product);
  }

  /// A product found by the search.  A tap sells one of the product's own
  /// unit — or asks how much, for what is weighed — and each pack it comes
  /// in is a button of its own, so a whole carton is one tap too.
  Widget _match(BuildContext context, Product product, String currency) {
    final variant = product.defaultVariant;
    final packs = variant?.packs ?? const <Pack>[];
    final unit = product.unitOfMeasure;
    final onHand = _onHand(AppScope.of(context), product);
    final about = Text([
      if (product.otherName != null) product.otherName!,
      onHand != null
          ? tr('{quantity} on hand', {
              'quantity': '${Money.quantity(onHand)} ${unitLabel(unit)}'.trim(),
            })
          : tr('Not stocked'),
    ].join(' · '));
    final price = Money.format(variant?.sellingPrice, currency: currency);
    return ListTile(
      key: Key('match-${product.id}'),
      dense: true,
      title: Text(product.shownName),
      subtitle: packs.isEmpty
          ? about
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                about,
                const SizedBox(height: 4),
                Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    for (final pack in packs)
                      ActionChip(
                        key: Key('pack-${pack.id}'),
                        visualDensity: VisualDensity.compact,
                        avatar: const Icon(Icons.add, size: 16),
                        label: Text(
                          '${packLabel(pack, unit)} · ${Money.amount(pack.price)}',
                        ),
                        onPressed: () => _pick(product, pack: pack),
                      ),
                  ],
                ),
              ],
            ),
      // What is weighed is priced by the kilo, and says so.
      trailing: Text(
        isMeasured(unit) ? '$price / ${unitLabel(unit)}' : price,
      ),
      onTap: () => _pick(product),
    );
  }

  /// "1.5 kg", or just "3": a line's quantity with what it counts, where
  /// that is weighed.  A pack is said on its own line above the sum.
  String _howMuch(_CartLine line) {
    final count = Money.quantity(line.quantity);
    if (line.measured) return '$count ${unitLabel(line.unit)}';
    return count;
  }

  /// One thing in the basket, with its sum shown.
  ///
  /// The price alone was all this said, so three coffees read "720.00" and
  /// the customer querying the total had nothing to check it against — the
  /// printed receipt did the arithmetic and the screen in front of them
  /// did not.
  Widget _basketLine(BuildContext context, int index, String currency) {
    final line = _lines[index];
    final available = _onHandOf(AppScope.of(context), line.productId);
    final short = available != null && _inBasket(line.variantId) > available;
    final many = line.quantity != 1 || line.pack != null || line.measured;

    final sum = many
        ? '${_howMuch(line)} × '
            '${Money.amount(line.unitPrice)} = '
            '${Money.format(line.total, currency: currency)}'
        : Money.format(line.unitPrice, currency: currency);

    return ListTile(
      title: Text(line.name),
      subtitle: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          // The pack on a line of its own, so the sum under it is never cut
          // short beside the buttons.
          if (line.pack != null) Text(packLabel(line.pack!, line.unit)),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              Text(sum),
              if (short)
                StatusChip(
                  status: 'warning',
                  label: tr('only {quantity} known', {
                    'quantity':
                        '${Money.quantity(available)} ${unitLabel(line.unit)}'
                            .trim(),
                  }),
                ),
            ],
          ),
        ],
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          IconButton(
            icon: const Icon(Icons.remove_circle_outline),
            onPressed: () => setState(() {
              if (line.quantity <= 1) {
                _lines.removeAt(index);
              } else {
                line.quantity -= 1;
              }
              _resetPaid();
            }),
          ),
          // Twelve sacks used to be eleven taps.  The figure is the way in
          // to typing one, so it is drawn as something you can press.
          InkWell(
            onTap: () => _askQuantity(line),
            borderRadius: BorderRadius.circular(8),
            child: Container(
              constraints: const BoxConstraints(minWidth: 36),
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 4),
              decoration: BoxDecoration(
                border: Border.all(color: Theme.of(context).dividerColor),
                borderRadius: BorderRadius.circular(8),
              ),
              child: Text(
                Money.quantity(line.quantity),
                textAlign: TextAlign.center,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          IconButton(
            icon: const Icon(Icons.add_circle_outline),
            onPressed: () => setState(() {
              line.quantity += 1;
              _resetPaid();
            }),
          ),
        ],
      ),
    );
  }

  /// Type a quantity rather than tapping up to it — or, for what is
  /// weighed, the weight or the money again.
  Future<void> _askQuantity(_CartLine line) async {
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    final Future<double?> asked;
    if (line.measured) {
      asked = showModalBottomSheet<double>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => MeasureSheet(
          name: line.name,
          unit: line.unit,
          price: line.unitPrice,
          currency: currency,
          quantity: line.quantity,
          changing: true,
        ),
      );
    } else {
      asked = showDialog<double>(
        context: context,
        builder: (_) => QuantityDialog(
          name: line.pack == null
              ? line.name
              : '${line.name} · ${packLabel(line.pack!, line.unit)}',
          quantity: line.quantity,
        ),
      );
    }
    final typed = await asked;
    if (!mounted || typed == null) return;
    setState(() {
      if (typed <= 0) {
        _lines.remove(line);
      } else {
        line.quantity = roundQuantity(typed);
      }
      _resetPaid();
    });
  }

  /// How the money is paid, who is buying, and the sums.
  ///
  /// It scrolls inside whatever room the till gives it: with the keyboard
  /// up for the amount received there is not room for all of it, and it
  /// used to run off the bottom of the screen.
  Widget _paymentPanel(BuildContext context, String currency) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    return ClipRect(
      clipper: const _OpenAbove(),
      child: Material(
        elevation: 8,
        color: theme.colorScheme.surface,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 4),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _method,
                      decoration: InputDecoration(
                        labelText: tr('Payment'),
                        isDense: true,
                      ),
                      items: _paymentMethods
                          .map((entry) => DropdownMenuItem(
                                value: entry.$1,
                                child: Text(tr(entry.$2)),
                              ))
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _method = value ?? 'cash'),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      key: const Key('amountPaid'),
                      controller: _paid,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: InputDecoration(
                        labelText: tr('Received'),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {
                        // Lowering the first way leaves the rest to the second.
                        if (_method2 != null) {
                          final left = _total - _amount1;
                          _paid2.text = left > 0 ? left.toStringAsFixed(2) : '';
                        }
                      }),
                    ),
                  ),
                ],
              ),
              if (_method2 != null) ...[
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        key: const Key('paymentMethod2'),
                        isExpanded: true,
                        value: _method2,
                        decoration: InputDecoration(
                          labelText: tr('Another way to pay'),
                          isDense: true,
                        ),
                        items: _paymentMethods
                            .map((entry) => DropdownMenuItem(
                                  value: entry.$1,
                                  child: Text(tr(entry.$2)),
                                ))
                            .toList(),
                        onChanged: (value) =>
                            setState(() => _method2 = value ?? _method2),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('amountPaid2'),
                        controller: _paid2,
                        keyboardType:
                            const TextInputType.numberWithOptions(decimal: true),
                        decoration: InputDecoration(
                          labelText: tr('Amount'),
                          isDense: true,
                          suffixIcon: IconButton(
                            key: const Key('unsplitPayment'),
                            tooltip: tr('Remove this payment'),
                            icon: const Icon(Icons.close, size: 18),
                            onPressed: _unsplitPayment,
                          ),
                        ),
                        onChanged: (_) => setState(() {}),
                      ),
                    ),
                  ],
                ),
              ] else
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton.icon(
                    key: const Key('splitPayment'),
                    style: TextButton.styleFrom(
                      padding: const EdgeInsets.symmetric(horizontal: 4),
                      visualDensity: VisualDensity.compact,
                    ),
                    onPressed: _splitPayment,
                    icon: const Icon(Icons.call_split, size: 18),
                    label: Text(tr('Split the payment')),
                  ),
                ),
              // The notes somebody is actually holding out, so the amount
              // received is one tap rather than a sum done in the head.
              if (_notes.isNotEmpty && _method2 == null) ...[
                const SizedBox(height: 8),
                Wrap(
                  spacing: 8,
                  children: [
                    for (final note in _notes)
                      ActionChip(
                        label: Text(Money.amount(note)),
                        onPressed: () => setState(
                          () => _paid.text = note.toStringAsFixed(2),
                        ),
                      ),
                  ],
                ),
              ],
              const SizedBox(height: 8),
              ListTile(
                key: const Key('customerRow'),
                contentPadding: EdgeInsets.zero,
                dense: true,
                leading: const Icon(Icons.person_outline),
                title: Text(customerName(_customer?.name ??
                    state.walkInCustomer?.name ??
                    tr('Walk-in customer'))),
                subtitle: Text(
                  _customer?.phone ??
                      (_balance > 0
                          ? tr('A customer is needed for credit')
                          : tr('Optional for a cash sale')),
                ),
                trailing: TextButton(
                  onPressed: _pickCustomer,
                  child: Text(_customer == null ? tr('Choose') : tr('Change')),
                ),
              ),
              if (_balance > 0) ...[
                const SizedBox(height: 12),
                DropdownButtonFormField<String?>(
                  isExpanded: true,
                  value: _duePreset,
                  decoration: InputDecoration(
                    labelText: tr('Payment due'),
                    isDense: true,
                  ),
                  items: _duePresets
                      .map((entry) => DropdownMenuItem(
                            value: entry.$1,
                            child: Text(Money.dueChoice(entry.$1, entry.$2)),
                          ))
                      .toList(),
                  onChanged: (value) => setState(() => _duePreset = value),
                ),
                const SizedBox(height: 4),
                Text(
                  _duePreset == null
                      ? tr(
                          'Without a due date this stays outstanding, but is never marked overdue.')
                      : tr(
                          'A reminder is scheduled for staff. Nothing is sent to the customer.'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
              const SizedBox(height: 12),
              // Said apart, so the customer can see why the total is more
              // than the prices on the lines.
              if (_tax > 0)
                SumRow(
                  key: const Key('saleTax'),
                  label: tr('Tax'),
                  amount: Money.format(_tax, currency: currency),
                ),
              SumRow(
                label: tr('Total'),
                amount: Money.format(_total, currency: currency),
                labelStyle: theme.textTheme.titleMedium,
                amountStyle: theme.textTheme.titleLarge
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              // The number the counter is waiting on, said as plainly as
              // the total and in the same place every time.
              if (_change > 0)
                SumRow(
                  label: tr('Change|money'),
                  amount: Money.format(_change, currency: currency),
                  labelStyle: theme.textTheme.titleMedium,
                  amountStyle: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    color: EstockTheme.statusColour('ok', theme.colorScheme),
                  ),
                ),
              if (_balance > 0)
                SumRow(
                  label: tr('On credit'),
                  amount: Money.format(_balance, currency: currency),
                  labelStyle: theme.textTheme.bodyMedium,
                  amountStyle: theme.textTheme.titleMedium?.copyWith(
                    color: const Color(0xFF9A6200),
                    fontWeight: FontWeight.w600,
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  /// Always in view under the panel, whatever room is left for the rest.
  Widget _completeButton(BuildContext context, String currency) {
    final theme = Theme.of(context);
    return ClipRect(
      clipper: const _OpenAbove(),
      child: Material(
        elevation: 8,
        color: theme.colorScheme.surface,
        child: SafeArea(
          top: false,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
            child: FilledButton(
              key: const Key('completeSale'),
              onPressed: _busy ? null : _complete,
              child: Text(_busy
                  ? tr('Saving…')
                  : _change > 0
                      ? tr('Complete sale · {change} change', {
                          'change': Money.format(_change, currency: currency)
                        })
                      : tr('Complete sale · {total}', {
                          'total': Money.format(_total, currency: currency)
                        })),
            ),
          ),
        ),
      ),
    );
  }
}

/// The parts of the till.
enum _TillPart { search, found, basket, payment, complete }

/// Gives the till's parts room in the order that matters when there is not
/// enough of it: the search box, then the button that completes the sale,
/// then what is being typed into — what the search found while searching,
/// otherwise the payment details — and the basket gets what is left.
///
/// A column gave the payment panel all it asked for, so with the keyboard
/// up to type the amount received, the panel ran off the bottom of the
/// screen ("bottom overflowed").
class _TillLayout extends MultiChildLayoutDelegate {
  _TillLayout({
    required this.searching,
    required this.emptyBasket,
    required this.leastFound,
  });

  /// The search box has the keyboard.
  final bool searching;

  /// Nothing has been added yet, so there is no basket to keep room for.
  final bool emptyBasket;

  /// The least what the search found is offered beside a basket: two
  /// products and the top of a third, so it is plain the list scrolls.
  final double leastFound;

  @override
  void performLayout(Size size) {
    var room = size.height;
    Size place(_TillPart part, {double? atMost}) {
      if (!hasChild(part)) return Size.zero;
      final laid = layoutChild(
        part,
        BoxConstraints(
          minWidth: size.width,
          maxWidth: size.width,
          maxHeight: math.max(0, math.min(room, atMost ?? room)),
        ),
      );
      room -= laid.height;
      return laid;
    }

    final search = place(_TillPart.search);
    final complete = place(_TillPart.complete);
    // What was found had 160 whatever the screen: two and a half products
    // above the picture of an empty basket, on a phone with room for eight.
    // With nothing in the basket it takes the room there is.  Beside a
    // basket it takes two fifths of the screen: no more than before with the
    // keyboard up, four products or so without it.
    final foundAtMost = emptyBasket
        ? double.infinity
        : math.max(leastFound, size.height * 0.4);
    final Size found;
    final Size payment;
    if (searching) {
      found = place(_TillPart.found, atMost: foundAtMost);
      payment = place(_TillPart.payment);
    } else {
      payment = place(_TillPart.payment);
      found = place(_TillPart.found, atMost: foundAtMost);
    }
    layoutChild(
      _TillPart.basket,
      BoxConstraints.tightFor(width: size.width, height: math.max(0, room)),
    );

    positionChild(_TillPart.search, Offset.zero);
    if (hasChild(_TillPart.found)) {
      positionChild(_TillPart.found, Offset(0, search.height));
    }
    positionChild(_TillPart.basket, Offset(0, search.height + found.height));
    if (hasChild(_TillPart.payment)) {
      positionChild(
        _TillPart.payment,
        Offset(0, size.height - complete.height - payment.height),
      );
    }
    if (hasChild(_TillPart.complete)) {
      positionChild(
          _TillPart.complete, Offset(0, size.height - complete.height));
    }
  }

  @override
  bool shouldRelayout(_TillLayout oldDelegate) =>
      oldDelegate.searching != searching ||
      oldDelegate.emptyBasket != emptyBasket ||
      oldDelegate.leastFound != leastFound;
}

/// Lets a panel's shadow fall upward, over what is above it, and nowhere
/// else: the payment details and the button under them read as one panel.
class _OpenAbove extends CustomClipper<Rect> {
  const _OpenAbove();

  @override
  Rect getClip(Size size) => Rect.fromLTRB(0, -24, size.width, size.height);

  @override
  bool shouldReclip(_OpenAbove oldClipper) => false;
}

/// How much of something weighed or measured: 1.5 kg off the scale, or the
/// 50 birr's worth the customer asked for.
///
/// Either is one field; the other is worked out as it is typed, so the
/// counter never does the sum in their head.  Pops the quantity, rounded to
/// the gram the server keeps.
class MeasureSheet extends StatefulWidget {
  const MeasureSheet({
    super.key,
    required this.name,
    required this.unit,
    required this.price,
    required this.currency,
    this.quantity,
    this.changing = false,
  });

  final String name;

  /// The product's own unit: kg, litre, metre.
  final String unit;

  /// The price of one [unit].
  final double price;
  final String currency;

  /// What to start from: what the line holds now when [changing] it, else
  /// one, so a plain kilo is a tap and "Add".
  final double? quantity;
  final bool changing;

  @override
  State<MeasureSheet> createState() => _MeasureSheetState();
}

class _MeasureSheetState extends State<MeasureSheet> {
  late final _amount =
      TextEditingController(text: Money.plain(widget.quantity ?? 1));
  final _money = TextEditingController();
  final _amountFocus = FocusNode();
  final _moneyFocus = FocusNode();
  bool _byMoney = false;

  @override
  void initState() {
    super.initState();
    // Chosen whole, so the weight off the scale types straight over it.
    _amount.selection =
        TextSelection(baseOffset: 0, extentOffset: _amount.text.length);
  }

  @override
  void dispose() {
    _amount.dispose();
    _money.dispose();
    _amountFocus.dispose();
    _moneyFocus.dispose();
    super.dispose();
  }

  double? get _quantity {
    final field = _byMoney ? _money : _amount;
    final typed = double.tryParse(field.text.trim());
    if (typed == null || typed <= 0) return null;
    if (!_byMoney) return roundQuantity(typed);
    if (widget.price <= 0) return null;
    return roundQuantity(typed / widget.price);
  }

  void _done() {
    final quantity = _quantity;
    if (quantity != null && quantity > 0) Navigator.of(context).pop(quantity);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final unit = unitLabel(widget.unit);
    final quantity = _quantity;
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final field = _byMoney ? _money : _amount;
    final chips =
        _byMoney ? const <double>[20, 50, 100, 200] : commonAmounts(widget.unit);

    return Padding(
      padding:
          EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(widget.name, style: theme.textTheme.titleMedium),
            Text(
              tr('{price} for one {unit}', {
                'price': Money.format(widget.price, currency: widget.currency),
                'unit': unit,
              }),
              style: muted,
            ),
            const SizedBox(height: 12),
            // The weight off the scale, or the money the customer holds out.
            SegmentedButton<bool>(
              segments: [
                ButtonSegment(
                  value: false,
                  icon: const Icon(Icons.scale_outlined),
                  label: Text(tr('By amount')),
                ),
                ButtonSegment(
                  value: true,
                  icon: const Icon(Icons.payments_outlined),
                  label: Text(tr('By money')),
                ),
              ],
              selected: {_byMoney},
              onSelectionChanged: (choice) {
                setState(() => _byMoney = choice.first);
                // The other box takes the typing straight away: a box that
                // has to be tapped first is a second tap at a busy counter.
                WidgetsBinding.instance.addPostFrameCallback((_) {
                  if (mounted) (_byMoney ? _moneyFocus : _amountFocus).requestFocus();
                });
              },
            ),
            const SizedBox(height: 12),
            TextField(
              key: Key(_byMoney ? 'measureMoney' : 'measureAmount'),
              controller: field,
              focusNode: _byMoney ? _moneyFocus : _amountFocus,
              autofocus: true,
              textAlign: TextAlign.right,
              keyboardType: const TextInputType.numberWithOptions(decimal: true),
              decoration: InputDecoration(
                labelText:
                    _byMoney ? tr('For how much money?') : tr('How much?'),
                suffixText: _byMoney ? Money.symbol(widget.currency) : unit,
              ),
              onChanged: (_) => setState(() {}),
              onSubmitted: (_) => _done(),
            ),
            const SizedBox(height: 8),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final chip in chips)
                  ActionChip(
                    label: Text(_byMoney
                        ? Money.amount(chip)
                        : '${Money.quantity(chip)} $unit'),
                    onPressed: () =>
                        setState(() => field.text = Money.plain(chip)),
                  ),
              ],
            ),
            const SizedBox(height: 12),
            if (quantity != null)
              Text(
                '${Money.quantity(quantity)} $unit = '
                '${Money.format(lineTotal(quantity, widget.price), currency: widget.currency)}',
                key: const Key('measureResult'),
                textAlign: TextAlign.right,
                style: theme.textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
            const SizedBox(height: 12),
            DialogActions(
              back: OutlinedButton(
                onPressed: () => Navigator.of(context).pop(),
                child: Text(tr('Cancel')),
              ),
              confirm: FilledButton(
                key: const Key('measureDone'),
                onPressed: quantity == null ? null : _done,
                child: Text(widget.changing ? tr('Set') : tr('Add')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}


/// Ask how many of one thing, for a quantity nobody wants to tap up to.
///
/// It owns its own field, and so its own controller: disposing one the
/// moment `showDialog` returns throws, because the dialog is still on
/// screen animating away and rebuilding the field as it goes.
class QuantityDialog extends StatefulWidget {
  const QuantityDialog({super.key, required this.name, required this.quantity});

  /// What it is a quantity of, as the dialog's title.
  final String name;
  final double quantity;

  @override
  State<QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<QuantityDialog> {
  late final TextEditingController _field =
      TextEditingController(text: Money.plain(widget.quantity));

  @override
  void dispose() {
    _field.dispose();
    super.dispose();
  }

  void _done() =>
      Navigator.of(context).pop(double.tryParse(_field.text.trim()));

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.name),
      content: TextField(
        key: const Key('howMany'),
        controller: _field,
        autofocus: true,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: InputDecoration(labelText: tr('How many?')),
        onSubmitted: (_) => _done(),
      ),
      actions: [
        DialogActions(
          back: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Cancel')),
          ),
          confirm: FilledButton(
            onPressed: _done,
            child: Text(tr('Set')),
          ),
        ),
      ],
    );
  }
}

/// Pick a customer from the list held on the device, or add one.
///
/// Returns the chosen customer, a customer with an empty id for "walk-in"
/// (clearing the selection), or null when dismissed.
class CustomerPicker extends StatefulWidget {
  const CustomerPicker({
    super.key,
    required this.state,
    this.selected,
    this.allowWalkIn = true,
  });

  final AppState state;
  final Customer? selected;

  /// False where somebody has to be named — a proforma is written out to
  /// a person or an office, never to "walk-in".
  final bool allowWalkIn;

  @override
  State<CustomerPicker> createState() => _CustomerPickerState();
}

class _CustomerPickerState extends State<CustomerPicker> {
  final _query = TextEditingController();
  final _newName = TextEditingController();
  final _newPhone = TextEditingController();
  bool _adding = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _query.dispose();
    _newName.dispose();
    _newPhone.dispose();
    super.dispose();
  }

  Future<void> _create() async {
    if (_newName.text.trim().isEmpty) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final customer = await widget.state.createCustomer(
        name: _newName.text,
        phone: _newPhone.text,
      );
      if (mounted) Navigator.of(context).pop(customer);
    } on ApiException catch (exception) {
      setState(() => _error = exception.isNetworkError
          ? tr(
              'Adding a customer needs a connection. Pick an existing one, or take cash for now.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    // The walk-in customer is the button at the top, not a row as well.
    final walkIn = widget.state.walkInCustomer;
    final matches = widget.state
        .searchCustomers(_query.text)
        .where((customer) => !customer.isWalkIn)
        .take(30)
        .toList();
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Row(
                children: [
                  Expanded(
                    child: Text(tr('Customer'),
                        style: theme.textTheme.titleMedium),
                  ),
                  if (widget.allowWalkIn)
                    TextButton(
                      key: const Key('walkInButton'),
                      onPressed: () => Navigator.of(context).pop(
                        Customer(
                            id: '',
                            name: walkIn?.name ?? tr('Walk-in customer')),
                      ),
                      child: Text(tr('Walk-in')),
                    ),
                ],
              ),
            ),
            if (_adding) ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error != null)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Text(_error!,
                            style: TextStyle(color: theme.colorScheme.error)),
                      ),
                    TextField(
                      key: const Key('newCustomerName'),
                      controller: _newName,
                      autofocus: true,
                      decoration: InputDecoration(labelText: tr('Name')),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      key: const Key('newCustomerPhone'),
                      controller: _newPhone,
                      keyboardType: TextInputType.phone,
                      decoration:
                          InputDecoration(labelText: tr('Phone (optional)')),
                    ),
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: OutlinedButton(
                            onPressed: () => setState(() => _adding = false),
                            child: Text(tr('Back')),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: FilledButton(
                            key: const Key('saveCustomer'),
                            onPressed: _busy ? null : _create,
                            child: Text(_busy ? tr('Saving…') : tr('Save')),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ] else ...[
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: TextField(
                  key: const Key('customerSearch'),
                  controller: _query,
                  autofocus: true,
                  decoration: InputDecoration(
                    hintText: tr('Search by name or phone'),
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              ListTile(
                leading: const Icon(Icons.person_add_outlined),
                title: Text(tr('Add a new customer')),
                subtitle: widget.state.sync.isOnline
                    ? null
                    : Text(tr('Needs a connection')),
                onTap: () => setState(() => _adding = true),
              ),
              const Divider(height: 1),
              Expanded(
                child: matches.isEmpty
                    ? EmptyState(
                        icon: Icons.person_search_outlined,
                        title: tr('No matching customer'),
                        message: tr('Try another name, or add them.'),
                      )
                    : ListView.builder(
                        itemCount: matches.length,
                        itemBuilder: (context, index) {
                          final customer = matches[index];
                          return ListTile(
                            title: Text(customer.name),
                            subtitle: customer.phone == null
                                ? null
                                : Text(customer.phone!),
                            selected: customer.id == widget.selected?.id,
                            onTap: () => Navigator.of(context).pop(customer),
                          );
                        },
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
