import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../core/units.dart';
import '../models/prices.dart' show TooCheap;
import '../models/product.dart';
import '../models/stock.dart';
import '../models/supplier.dart';
import '../widgets/common.dart';
import 'prices_screen.dart';
import 'product_form_screen.dart';
import 'supplier_form_screen.dart';
import '../l10n/strings.dart';

const _methods = <(String, String)>[
  ('cash', 'Cash'),
  ('telebirr', 'Telebirr'),
  ('cbe_birr', 'CBE Birr'),
  ('bank_transfer', 'Bank transfer'),
];

const _duePresets = <(String?, String)>[
  (null, 'No date agreed'),
  ('7_days', 'In 7 days'),
  ('15_days', 'In 15 days'),
  ('30_days', 'In 30 days'),
];

class _Line {
  _Line({
    required this.product,
    required this.quantity,
    required this.cost,
    this.pack,
  });

  final Product product;
  final TextEditingController quantity;
  final TextEditingController cost;

  /// Counted in this pack — 2 cartons — or null for the product's own unit.
  Pack? pack;

  double get many => double.tryParse(quantity.text.trim()) ?? 0;
  double? get each => double.tryParse(cost.text.trim());
  double get total => lineTotal(many, each ?? 0);

  /// How many of the product's own unit arrive: 2 cartons of 24 are 48.
  double get pieces => many * (pack?.units ?? 1);

  /// What one of what is counted sells for, where it has a price.
  double? get price =>
      Money.parse(pack == null ? product.defaultVariant?.sellingPrice : pack!.price);

  /// What the line counts, in words: "Carton", or the unit, "kg".
  String get counted =>
      pack?.name ?? unitLabel(product.unitOfMeasure);

  /// What one of [pack] — or one piece, with none — cost last time, where
  /// this user may see cost: a price that has not moved is nothing to type.
  String costOf(Pack? pack) {
    final piece = Money.parse(product.defaultVariant?.purchasePrice);
    if (pack == null) return Money.plain(piece);
    final last = Money.parse(pack.purchasePrice);
    if (last != null) return Money.plain(last);
    return piece == null ? '' : Money.plain(lineTotal(pack.units, piece));
  }

  void dispose() {
    quantity.dispose();
    cost.dispose();
  }
}

/// The marker for "a supplier not in the list yet" in the supplier choice;
/// never an id the server would hand out.
const _newSupplier = '\u0000new-supplier';

/// A delivery arriving: what came, how many, and what it cost (PRD 11.2).
///
/// This is how stock gets into a shop, and it happens at the back door with
/// a delivery note in one hand — so it belongs on the phone more than
/// anywhere.  It asks only what is written on that note.  Shared transport,
/// repricing and the rest of what a purchase can carry stay on the web,
/// where there is a desk to do them at.
class StockReceiveScreen extends StatefulWidget {
  const StockReceiveScreen({
    super.key,
    this.productId,
    this.branchId,
    this.supplierId,
  });

  /// Opened from a product, so that product starts on the list.
  final String? productId;

  /// The branch somebody was looking at when they opened it.
  final String? branchId;

  /// Opened from a supplier, so who it came from is already said.
  final String? supplierId;

  @override
  State<StockReceiveScreen> createState() => _StockReceiveScreenState();
}

class _StockReceiveScreenState extends State<StockReceiveScreen> {
  final _search = TextEditingController();
  final _paid = TextEditingController();
  final _lines = <_Line>[];

  List<TransferBranch> _branches = const [];
  List<Map<String, dynamic>> _suppliers = const [];
  String? _branchId;
  String? _supplierId;
  String _method = 'cash';
  String? _duePreset;

  /// Until somebody types in the box it follows the total: paying for a
  /// delivery in full is the usual thing.
  bool _paidTouched = false;

  bool _loading = true;
  bool _saving = false;
  bool _offline = false;
  String? _error;
  String _idempotencyKey = Outbox.newId();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    _paid.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    try {
      final dynamic rows = await state.api.get('/stock/branches');
      List<Map<String, dynamic>> suppliers = const [];
      if (state.session?.can('supplier:view') ?? false) {
        try {
          final dynamic page =
              await state.api.get('/suppliers', query: {'limit': '200'});
          suppliers = ((page as Map<String, dynamic>)['items'] as List<dynamic>)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList();
        } on ApiException {
          // Who it came from is optional, so a failed list is not a failed
          // delivery.
        }
      }
      if (!mounted) return;
      final branches = (rows as List<dynamic>)
          .map((item) =>
              TransferBranch.fromJson(Map<String, dynamic>.from(item as Map)))
          .where((branch) => branch.isMine && branch.locationId != null)
          .toList();
      setState(() {
        _branches = branches;
        _suppliers = suppliers;
        if (suppliers.any((supplier) => supplier['id'] == widget.supplierId)) {
          _supplierId = widget.supplierId;
        }
        _branchId = branches.any((b) => b.branchId == widget.branchId)
            ? widget.branchId
            : branches.map((b) => b.branchId).firstOrNull;
        _offline = false;
        _loading = false;
      });
      final id = widget.productId;
      if (id != null) {
        final product = state.products.where((p) => p.id == id).firstOrNull;
        if (product != null) _add(product);
      }
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
        _loading = false;
      });
    }
  }

  /// Who it came from, once somebody has said.  The title carries it, so a
  /// delivery opened from a supplier's page says whose it is before the
  /// first product is added — the choice itself only shows after that.
  String? get _supplierName => _suppliers
      .where((supplier) => supplier['id'] == _supplierId)
      .map((supplier) => supplier['name'] as String?)
      .firstOrNull;

  /// Bumped whenever the supplier choice is reset from outside, so the
  /// dropdown shows what was really chosen rather than "A new supplier…".
  int _supplierPick = 0;

  /// A supplier the shop has never bought from, added on the spot and
  /// said to be who this came from.
  Future<void> _addSupplier() async {
    final known = _suppliers.map(Supplier.fromJson).toList();
    final supplier = await Navigator.of(context).push<Supplier>(
      MaterialPageRoute(
        builder: (_) => SupplierFormScreen(returnSupplier: true, known: known),
      ),
    );
    if (!mounted) return;
    setState(() {
      _supplierPick += 1;
      if (supplier != null) {
        _suppliers = [
          ..._suppliers,
          {'id': supplier.id, 'name': supplier.name, 'phone': supplier.phone},
        ];
        _supplierId = supplier.id;
      }
    });
  }

  /// A product the shop has never had, added and put on this delivery.
  ///
  /// The form is not asked how many are here: the delivery says that, and
  /// asking twice would count them twice.
  Future<void> _addNew(String name) async {
    final product = await Navigator.of(context).push<Product>(
      MaterialPageRoute(
        builder: (_) => ProductFormScreen(
          name: name,
          askStock: false,
          returnProduct: true,
          branchId: _branchId,
        ),
      ),
    );
    if (product != null && mounted) _add(product);
  }

  void _add(Product product) {
    if (product.defaultVariant == null) return;
    if (_lines.any((line) => line.product.id == product.id)) {
      setState(_search.clear);
      return;
    }
    // A delivery of something that comes in packs usually comes in the
    // biggest of them: cartons, not loose bars.  One tap changes it.
    final packs = product.defaultVariant!.packs;
    final pack = packs.isEmpty ? null : packs.last;
    setState(() {
      final line = _Line(
        product: product,
        quantity: TextEditingController(),
        cost: TextEditingController(),
        pack: pack,
      );
      line.cost.text = line.costOf(pack);
      _lines.add(line);
      _search.clear();
    });
  }

  double get _total => _lines.fold(0, (sum, line) => sum + line.total);

  double get _paidAmount => _paidTouched
      ? (double.tryParse(_paid.text.trim()) ?? 0)
      : _total;

  double get _owing => (_total - _paidAmount).clamp(0, double.infinity);
  bool get _overpaid => _paidAmount > _total;

  /// What is still missing, in the order somebody would fix it.
  String? get _missing {
    if (_lines.isEmpty) return tr('Add what arrived');
    if (_lines.any((line) => line.many <= 0)) return tr('Type how many arrived');
    if (_lines.any((line) => line.each == null)) {
      return tr('Type what each one cost');
    }
    if (_overpaid) return tr('Paid is more than the delivery cost');
    return null;
  }

  Future<bool> _confirm(String currency) async {
    final theme = Theme.of(context);
    final where = _branches
        .where((b) => b.branchId == _branchId)
        .map((b) => b.branchName)
        .firstOrNull;
    final ok = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.of(sheet).size.height * 0.75,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      tr('Add this to the shelves?'),
                      style: theme.textTheme.titleMedium,
                    ),
                    Text(
                      [
                        if (where != null) tr('At {branch}', {'branch': where}),
                        Money.format(_total, currency: currency),
                        if (_owing > 0)
                          tr('{amount} still to pay',
                              {'amount': Money.amount(_owing)}),
                      ].join(' · '),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              Flexible(
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final line in _lines)
                      ListTile(
                        dense: true,
                        title: Text(line.product.shownName),
                        subtitle: Text(
                          [
                            tr('at {amount} each',
                                {'amount': Money.amount(line.each)}),
                            // Cartons on the note, pieces on the shelf.
                            if (line.pack != null)
                              '= ${Money.quantity(line.pieces)} '
                                  '${unitLabel(line.product.unitOfMeasure)}',
                          ].join(' · '),
                        ),
                        trailing: Text(
                          '+${Money.quantity(line.many)} ${line.counted}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                      ),
                  ],
                ),
              ),
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: DialogActions(
                  back: OutlinedButton(
                    onPressed: () => Navigator.of(sheet).pop(false),
                    child: Text(tr('Not yet')),
                  ),
                  confirm: FilledButton(
                    key: const Key('receiveConfirm'),
                    onPressed: () => Navigator.of(sheet).pop(true),
                    child: Text(tr('Add it')),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return ok ?? false;
  }

  Future<void> _save() async {
    if (_missing != null || _branchId == null) return;
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    // A delivery writes quantities and costs straight to the books, and a
    // slipped nought here is thirty sacks nobody has.  Read it back first.
    if (!await _confirm(currency)) return;
    if (!mounted) return;

    setState(() {
      _saving = true;
      _error = null;
    });
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    try {
      final dynamic response = await state.api.post('/purchases', body: {
        'branch_id': _branchId,
        'lines': [
          for (final line in _lines)
            {
              'variant_id': line.product.defaultVariant!.id,
              if (line.pack != null) 'pack_id': line.pack!.id,
              'quantity': Money.plain(line.many),
              'unit_cost': Money.plain(line.each),
            }
        ],
        if (_supplierId != null) 'supplier_id': _supplierId,
        'amount_paid': _paidAmount.toStringAsFixed(2),
        'payment_method': _method,
        if (_owing > 0 && _duePreset != null) 'due_date_preset': _duePreset,
        'idempotency_key': _idempotencyKey,
      });
      final answer = Map<String, dynamic>.from(response as Map);
      final number = (answer['purchase'] as Map?)?['number'] as String?;
      messenger.showSnackBar(SnackBar(
        content: Text(
          _lines.length == 1
              ? tr(
                  number == null
                      ? '{quantity} {unit} of {product} added.'
                      : '{quantity} {unit} of {product} added · {number}.',
                  {
                    'quantity': Money.quantity(_lines.first.many),
                    'unit': _lines.first.counted,
                    'product': _lines.first.product.shownName,
                    'number': number,
                  },
                )
              : tr(
                  number == null
                      ? '{count} products added.'
                      : '{count} products added · {number}.',
                  {'count': _lines.length, 'number': number},
                ),
        ),
      ));
      _idempotencyKey = Outbox.newId();
      await state.refresh();
      // What it cost may have made some of it too cheap to sell as it was.
      final tooCheap = TooCheap.listFrom(answer['too_low']);
      if (tooCheap.isEmpty) {
        navigator.pop(true);
      } else {
        await navigator.pushReplacement<void, bool>(
          MaterialPageRoute(builder: (_) => PricesScreen(bought: tooCheap)),
          result: true,
        );
      }
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('No connection. A delivery changes stock and cost together, so it cannot wait in the outbox — what you typed is still here.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(_supplierName == null
            ? tr('New purchase')
            : tr('Purchase from {supplier}', {'supplier': _supplierName})),
      ),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? EmptyState(
                    icon: Icons.cloud_off,
                    title: tr('Receiving needs a connection'),
                    message:
                        tr('A delivery changes stock and cost together, so it cannot wait in the outbox the way a sale can.'),
                  )
                : _branches.isEmpty
                    ? EmptyState(
                        icon: Icons.store_outlined,
                        title: tr('No branch to receive at'),
                        message: _error ??
                            tr('You are not assigned to a branch that holds stock.'),
                      )
                    : _form(context),
      ),
    );
  }

  Widget _form(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final maySupplier = state.session?.can('supplier:manage') ?? false;
    final results = _search.text.trim().isEmpty
        ? const <Product>[]
        : state
            .search(_search.text)
            .where((p) => p.trackStock)
            .take(6)
            .toList();
    final missing = _missing;

    return Column(
      children: [
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
            children: [
              if (_branches.length > 1) ...[
                DropdownButtonFormField<String>(
                  isExpanded: true,
                  value: _branchId,
                  decoration:
                      InputDecoration(labelText: tr('Where it arrived')),
                  items: [
                    for (final branch in _branches)
                      DropdownMenuItem(
                        value: branch.branchId,
                        child: Text(branch.branchName),
                      ),
                  ],
                  onChanged: (value) => setState(() => _branchId = value),
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('receiveSearch'),
                controller: _search,
                decoration: InputDecoration(
                  hintText: tr('What arrived?'),
                  prefixIcon: Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
              for (final product in results)
                ListTile(
                  dense: true,
                  title: Text(product.shownName),
                  trailing: const Icon(Icons.add),
                  onTap: () => _add(product),
                ),
              // Something on the delivery note the shop has never stocked:
              // add it here and it goes straight onto this delivery.
              if (results.isEmpty &&
                  _search.text.trim().isNotEmpty &&
                  (state.session?.can('product:manage') ?? false))
                ListTile(
                  key: const Key('receiveNewProduct'),
                  dense: true,
                  leading: const Icon(Icons.add_box_outlined),
                  title: Text(tr('Add “{name}” as a new product',
                      {'name': _search.text.trim()})),
                  subtitle: Text(tr('It goes onto this delivery')),
                  onTap: () => _addNew(_search.text.trim()),
                ),
              const SizedBox(height: 8),
              if (_lines.isEmpty)
                Text(
                  tr('Search above and tap each product on the delivery note.'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              for (final line in _lines) _lineCard(context, line, currency),
              if (_lines.isNotEmpty) ...[
                const SizedBox(height: 4),
                // Asked even before the first supplier exists, when this
                // user may add one: otherwise a new shop could never say
                // who delivered.
                if (_suppliers.isNotEmpty || maySupplier) ...[
                  DropdownButtonFormField<String?>(
                    key: ValueKey('receiveSupplier-$_supplierPick'),
                    isExpanded: true,
                    value: _supplierId,
                    decoration:
                        InputDecoration(labelText: tr('Who it came from')),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(tr('Not recorded')),
                      ),
                      for (final supplier in _suppliers)
                        DropdownMenuItem<String?>(
                          value: supplier['id'] as String,
                          child: Text(supplier['name'] as String? ?? ''),
                        ),
                      if (maySupplier)
                        DropdownMenuItem<String?>(
                          value: _newSupplier,
                          child: Text(tr('A new supplier…')),
                        ),
                    ],
                    onChanged: (value) => value == _newSupplier
                        ? _addSupplier()
                        : setState(() => _supplierId = value),
                  ),
                  const SizedBox(height: 12),
                ],
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        key: const Key('receivePaid'),
                        controller: _paid,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [
                          FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                        ],
                        decoration: InputDecoration(
                          labelText: tr('Paid now'),
                          // Until somebody types, the box shows what will
                          // be recorded: all of it.
                          hintText: Money.amount(_total),
                          errorText: _overpaid
                              ? tr('More than the delivery cost.')
                              : null,
                        ),
                        onChanged: (_) => setState(() => _paidTouched = true),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: DropdownButtonFormField<String>(
                        isExpanded: true,
                        value: _method,
                        decoration:
                            InputDecoration(labelText: tr('Paid by')),
                        items: [
                          for (final entry in _methods)
                            DropdownMenuItem(
                              value: entry.$1,
                              child: Text(tr(entry.$2)),
                            ),
                        ],
                        onChanged: (value) =>
                            setState(() => _method = value ?? 'cash'),
                      ),
                    ),
                  ],
                ),
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    _paidTouched
                        ? (_owing > 0
                            ? tr('{amount} still to pay the supplier.', {
                                'amount':
                                    Money.format(_owing, currency: currency),
                              })
                            : tr('Paid in full.'))
                        : tr('Leave it empty if you paid for all of it.'),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: _owing > 0
                          ? const Color(0xFF9A6200)
                          : theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
                if (_owing > 0) ...[
                  const SizedBox(height: 12),
                  DropdownButtonFormField<String?>(
                    isExpanded: true,
                    value: _duePreset,
                    decoration:
                        InputDecoration(labelText: tr('Pay the rest by')),
                    items: [
                      for (final entry in _duePresets)
                        DropdownMenuItem<String?>(
                          value: entry.$1,
                          child: Text(Money.dueChoice(entry.$1, entry.$2)),
                        ),
                    ],
                    onChanged: (value) => setState(() => _duePreset = value),
                  ),
                ],
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  style: TextStyle(color: theme.colorScheme.error),
                ),
              ],
            ],
          ),
        ),
        Material(
          elevation: 8,
          color: theme.colorScheme.surface,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (_lines.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: SumRow(
                      label: tr('Delivery cost'),
                      amount: Money.format(_total, currency: currency),
                      labelStyle: theme.textTheme.titleMedium,
                      amountStyle: theme.textTheme.titleLarge
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                FilledButton(
                  key: const Key('receiveSave'),
                  onPressed: _saving || missing != null ? null : _save,
                  // A disabled button that does not say what is missing is
                  // a dead end.
                  child: Text(
                    _saving ? tr('Saving…') : missing ?? tr('Add to the shelves'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Said while the cost is typed: at this cost there is nothing to earn at
  /// the price it has.  Either the cost is a slip, or the price has to go up,
  /// and the next page is where it does.
  static String? _noGain(_Line line, String currency) {
    final price = line.price;
    final cost = line.each;
    if (price == null || cost == null || price <= 0 || cost < price) return null;
    final sellsFor = {'price': Money.price(price, currency: currency)};
    return cost == price
        ? tr('You sell it for {price}, so you make nothing on it.', sellsFor)
        : tr('You sell it for {price}. That is less than this cost.', sellsFor);
  }

  /// One product on the delivery note: how many, in what, and what each cost.
  Widget _lineCard(BuildContext context, _Line line, String currency) {
    final theme = Theme.of(context);
    final unit = line.counted;
    final packs = line.product.defaultVariant?.packs ?? const <Pack>[];

    /// Counted in another pack, or in pieces: the cost follows, unless
    /// somebody has typed one of their own.
    void countIn(Pack? pack) => setState(() {
          final typedOwn = line.cost.text.trim() != line.costOf(line.pack);
          line.pack = pack;
          if (!typedOwn) line.cost.text = line.costOf(pack);
        });
    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(12, 8, 4, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    line.product.shownName,
                    style: theme.textTheme.titleSmall,
                  ),
                ),
                IconButton(
                  tooltip: tr('Remove'),
                  icon: const Icon(Icons.close),
                  onPressed: () => setState(() {
                    _lines.remove(line);
                    line.dispose();
                  }),
                ),
              ],
            ),
            // What the delivery note counts it in: loose, or by the pack.
            if (packs.isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(right: 8, bottom: 8),
                child: Wrap(
                  spacing: 6,
                  runSpacing: 4,
                  children: [
                    ChoiceChip(
                      key: Key('receiveIn-${line.product.id}-own'),
                      label: Text(unitLabel(line.product.unitOfMeasure)),
                      selected: line.pack == null,
                      onSelected: (_) => countIn(null),
                    ),
                    for (final pack in packs)
                      ChoiceChip(
                        key: Key('receiveIn-${line.product.id}-${pack.id}'),
                        label: Text(packLabel(pack, line.product.unitOfMeasure)),
                        selected: line.pack?.id == pack.id,
                        onSelected: (_) => countIn(pack),
                      ),
                  ],
                ),
              ),
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: line.quantity,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: tr('How many'),
                        suffixText: unit,
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: TextField(
                      controller: line.cost,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [
                        FilteringTextInputFormatter.allow(RegExp(r'[0-9.]')),
                      ],
                      decoration: InputDecoration(
                        labelText: line.pack == null
                            ? tr('Cost each')
                            : tr('Cost of one {pack}',
                                {'pack': line.pack!.name}),
                        isDense: true,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ),
                ],
              ),
            ),
            if (line.many > 0 && line.each != null)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    [
                      '${Money.quantity(line.many)} × '
                          '${Money.amount(line.each)} = '
                          '${Money.format(line.total, currency: currency)}',
                      if (line.pack != null)
                        '${Money.quantity(line.pieces)} '
                            '${unitLabel(line.product.unitOfMeasure)}',
                    ].join(' · '),
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: theme.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ),
            if (_noGain(line, currency) case final String words)
              Padding(
                padding: const EdgeInsets.only(top: 6, right: 8),
                child: Text(
                  words,
                  key: Key('receiveNoGain-${line.product.id}'),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.error,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
