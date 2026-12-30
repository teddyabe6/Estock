import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../core/units.dart';
import '../models/product.dart';
import '../widgets/common.dart';
import 'product_groups_screen.dart';
import 'stock_product_screen.dart';
import '../l10n/strings.dart';

/// The most products the owner may choose to show with one, as the server
/// allows.
const _maxPicks = 8;

/// Units a small shop sells by, for a shop with few of its own yet.
const _commonUnits = ['pcs', 'kg', 'litre', 'm', 'bag', 'box', 'bottle', 'sack'];

/// Packs a shop buys or sells whole, offered as names to start from; a
/// dozen knows its own size.
const _packNames = <(String, double?)>[
  ('carton', null),
  ('pack', null),
  ('dozen', 12),
  ('sack', null),
  ('box', null),
];

/// A pack being typed into the form: a carton of 24, maybe at 550.
class _PackDraft {
  _PackDraft({
    this.id,
    String name = '',
    String units = '',
    String price = '',
    String barcode = '',
  })  : name = TextEditingController(text: name),
        units = TextEditingController(text: units),
        price = TextEditingController(text: price),
        barcode = TextEditingController(text: barcode);

  factory _PackDraft.of(Pack pack) => _PackDraft(
        id: pack.id,
        name: pack.name,
        units: Money.plain(pack.units),
        price: Money.plain(pack.sellingPrice),
        barcode: pack.barcode ?? '',
      );

  /// The pack it was loaded from, kept when the form is saved.
  final String? id;
  final TextEditingController name;
  final TextEditingController units;
  final TextEditingController price;
  final TextEditingController barcode;

  bool get empty => [name, units, price, barcode]
      .every((field) => field.text.trim().isEmpty);

  double? get many => double.tryParse(units.text.trim());

  Map<String, dynamic> toJson() => {
        if (id != null) 'id': id,
        'name': name.text.trim(),
        'units': units.text.trim(),
        'selling_price': price.text.trim().isEmpty ? null : price.text.trim(),
        'barcode': barcode.text.trim().isEmpty ? null : barcode.text.trim(),
      };

  void dispose() {
    for (final field in [name, units, price, barcode]) {
      field.dispose();
    }
  }
}

/// The marker for "a kind of thing not in the list yet" in the category
/// dropdown; never a category name anybody would type.
const _newCategory = '\u0000new';

final _decimal = FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'));

/// A number typed into a field, or null when the field is empty.
///
/// Anything that is typed but is not a number comes back as NaN, so a
/// form can tell "left empty" from "typed wrong".
double? _typed(TextEditingController field) {
  final text = field.text.trim();
  if (text.isEmpty) return null;
  return double.tryParse(text) ?? double.nan;
}

/// One of a unit, in words: "one piece", not "one pcs".
String oneOf(String unit) => unitLabel(switch (unit) {
      'pcs' || 'pc' => 'piece',
      '' => 'one',
      _ => unit,
    });

/// What a price leaves after what it costs, said as a sentence — or a
/// warning, when it leaves nothing.
String? marginSentence({
  required double? price,
  required double? cost,
  required String unit,
  required String currency,
}) {
  if (price == null || cost == null || price.isNaN || cost.isNaN) return null;
  if (price <= 0 || cost <= 0) return null;
  final left = price - cost;
  if (left < 0) {
    return tr(
        'That is less than it costs you: you lose {amount} on each {unit}.', {
      'amount': Money.price(-left, currency: currency),
      'unit': oneOf(unit),
    });
  }
  return tr('You make {amount} on each {unit}.', {
    'amount': Money.price(left, currency: currency),
    'unit': oneOf(unit),
  });
}

/// Whether [marginSentence] is a warning: the price is below the cost.
bool sellsAtALoss(double? price, double? cost) =>
    price != null &&
    cost != null &&
    !price.isNaN &&
    !cost.isNaN &&
    price > 0 &&
    cost > 0 &&
    price < cost;

/// Add a product, or change one — from the phone, where the shopkeeper is
/// when a new line arrives or a price moves.
///
/// Only the name is needed.  The price, the unit and how many are here are
/// asked for in that order because that is what the till and the shelf need
/// next; codes, the warning level and the online shop are folded away.
class ProductFormScreen extends StatefulWidget {
  const ProductFormScreen({
    super.key,
    this.product,
    this.name,
    this.askStock = true,
    this.branchId,
    this.returnProduct = false,
  });

  /// The product being changed; null to add one.
  final Product? product;

  /// What somebody searched for and did not find, to start the name with.
  final String? name;

  /// Whether to ask how many are here now.  Not when the product is being
  /// added from a delivery: the delivery itself puts them on the shelf, and
  /// asking twice would count them twice.
  final bool askStock;

  /// Where the stock typed here is, when there is more than one branch.
  final String? branchId;

  /// Hand the new product back to whoever opened this, rather than opening
  /// its page — for a delivery that wants it as a line.
  final bool returnProduct;

  @override
  State<ProductFormScreen> createState() => _ProductFormScreenState();
}

class _ProductFormScreenState extends State<ProductFormScreen> {
  Product? get _product => widget.product;
  Variant? get _variant => _product?.defaultVariant;
  bool get _editing => _product != null;

  /// One price for the product, or one per kind of it.  The form edits the
  /// first sort only; kinds are priced from the product page.
  bool get _simple => (_product?.variants.length ?? 1) <= 1;

  late final _name =
      TextEditingController(text: _product?.name ?? widget.name?.trim() ?? '');
  late final _localName = TextEditingController(text: _product?.localName ?? '');
  late final _price =
      TextEditingController(text: Money.plain(_variant?.sellingPrice));
  late final _cost =
      TextEditingController(text: Money.plain(_variant?.purchasePrice));
  final _stock = TextEditingController();
  late final _warnAt =
      TextEditingController(text: Money.plain(_variant?.reorderLevel));
  late final _barcode = TextEditingController(text: _variant?.barcode ?? '');
  late final _sku = TextEditingController(text: _product?.sku ?? '');
  final _otherUnit = TextEditingController();
  final _categoryName = TextEditingController();

  late String _unit = _product?.unitOfMeasure ?? 'pcs';

  /// The packs it also comes in, as typed; only a simple product's.
  late final List<_PackDraft> _packs = [
    for (final pack in _variant?.packs ?? const <Pack>[]) _PackDraft.of(pack),
  ];
  bool _otherUnitChosen = false;
  late String? _category = _product?.categoryName;
  /// In the online shop: a new product starts there, as the shop's own
  /// default does, and whoever may run the shop can switch it off.
  late bool _published = _product?.isPublished ?? true;
  String? _branchId;
  late bool _more = _editing &&
      ((_variant?.barcode ?? '').isNotEmpty ||
          (_product?.sku ?? '').isNotEmpty ||
          (_variant?.reorderLevel ?? '').isNotEmpty);
  bool _busy = false;
  String? _error;

  /// What the owner chose to show with it, in their order.  Null until it
  /// loads, and not offered then: saving over picks never seen would drop
  /// them.
  List<({String id, String name})>? _picks;
  List<String> _picksBefore = const [];
  bool _picksAsked = false;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final branches = state.branches;
    _branchId ??= branches.any((branch) => branch.id == widget.branchId)
        ? widget.branchId
        : branches.firstOrNull?.id;
    if (!_picksAsked && _editing) {
      _picksAsked = true;
      if (state.session?.can('product:manage') ?? false) {
        unawaited(_loadPicks(state));
      }
    }
  }

  Future<void> _loadPicks(AppState state) async {
    try {
      final dynamic answer =
          await state.api.get('/products/${_product!.id}/related-picks');
      final known = {for (final product in state.products) product.id: product};
      final picks = [
        for (final item in (answer as Map)['items'] as List<dynamic>)
          (
            id: (item as Map)['id'] as String,
            // Both names, as everywhere else on the phone, where it has it.
            name: known[item['id']]?.shownName ?? item['name'] as String,
          ),
      ];
      if (!mounted) return;
      setState(() {
        _picks = picks;
        _picksBefore = [for (final pick in picks) pick.id];
      });
    } on ApiException {
      // Offline, or not this person's to change: not offered.
    }
  }

  bool get _picksChanged =>
      _picks != null &&
      jsonEncode([for (final pick in _picks!) pick.id]) !=
          jsonEncode(_picksBefore);

  Future<void> _choosePick(AppState state) async {
    final leaveOut = {_product!.id, for (final pick in _picks!) pick.id};
    final chosen = await showModalBottomSheet<Product>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _ProductPicker(state: state, leaveOut: leaveOut),
    );
    if (chosen == null || !mounted) return;
    setState(() => _picks!.add((id: chosen.id, name: chosen.shownName)));
  }

  @override
  void dispose() {
    for (final field in [
      _name,
      _localName,
      _price,
      _cost,
      _stock,
      _warnAt,
      _barcode,
      _sku,
      _otherUnit,
      _categoryName,
    ]) {
      field.dispose();
    }
    for (final pack in _packs) {
      pack.dispose();
    }
    super.dispose();
  }

  /// The packs as the server takes them: every one typed into, in order.
  List<Map<String, dynamic>> get _packsTyped => [
        for (final pack in _packs)
          if (!pack.empty) pack.toJson(),
      ];

  /// The packs as they were, in the same shape, to tell whether they changed.
  List<Map<String, dynamic>> get _packsBefore => [
        for (final pack in _variant?.packs ?? const <Pack>[])
          {
            'id': pack.id,
            'name': pack.name,
            'units': Money.plain(pack.units),
            'selling_price': pack.sellingPrice == null
                ? null
                : Money.plain(pack.sellingPrice),
            'barcode': (pack.barcode ?? '').isEmpty ? null : pack.barcode,
          },
      ];

  bool get _packsChanged =>
      jsonEncode(_packsTyped) != jsonEncode(_packsBefore);

  /// What is wrong with the packs typed, in words, or null when nothing is.
  String? get _packProblem {
    for (final pack in _packs) {
      if (pack.empty) continue;
      final name = pack.name.text.trim();
      if (name.isEmpty) return tr('Give each pack a name');
      final many = pack.many;
      if (many == null || many <= 0) {
        return tr('Say how many are in one {name}', {'name': name});
      }
      final price = pack.price.text.trim();
      if (price.isNotEmpty && (double.tryParse(price) ?? -1) < 0) {
        return tr('Check the numbers');
      }
    }
    return null;
  }

  /// The units to offer: this shop's own, most used first, then the common
  /// ones it has not used yet.
  List<String> _units(AppState state) {
    final counted = <String, int>{};
    for (final product in state.products) {
      counted.update(product.unitOfMeasure, (n) => n + 1, ifAbsent: () => 1);
    }
    final own = counted.keys.toList()
      ..sort((a, b) => counted[b]!.compareTo(counted[a]!));
    final units = <String>[...own];
    for (final unit in _commonUnits) {
      if (units.length >= 8) break;
      if (!units.contains(unit)) units.add(unit);
    }
    if (!units.contains(_unit)) units.insert(0, _unit);
    return units;
  }

  /// The shop's kinds of goods — those it started with and its own — and
  /// any a product carries that the phone has not heard of yet.
  List<String> _categories(AppState state) {
    final names = {
      for (final group in state.groups) group.name,
      ...state.products.map((product) => product.categoryName).whereType<String>(),
    }.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    if (_product?.categoryName != null && !names.contains(_product!.categoryName)) {
      names.add(_product!.categoryName!);
    }
    return names;
  }

  Future<void> _editGroups(AppState state) async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const ProductGroupsScreen()),
    );
    if (!mounted) return;
    // A kind renamed or removed there cannot stay chosen here.
    setState(() {
      if (_category != null &&
          _category != _newCategory &&
          !_categories(state).contains(_category)) {
        _category = null;
      }
    });
  }

  String get _chosenUnit =>
      _otherUnitChosen ? _otherUnit.text.trim() : _unit;

  String? get _chosenCategory {
    if (_category == _newCategory) {
      final typed = _categoryName.text.trim();
      return typed.isEmpty ? null : typed;
    }
    return _category;
  }

  bool get _numbersRight => [_price, _cost, _stock, _warnAt]
      .map(_typed)
      .every((value) => value == null || (!value.isNaN && value >= 0));

  /// What the edit changes, product by product and price by price.  Only
  /// what changed is sent, so two people changing different things do not
  /// put each other's figures back.
  (Map<String, dynamic>, Map<String, dynamic>) _changes(AppState state) {
    final product = _product!;
    final variant = _variant;
    final session = state.session;
    final seesCost = session?.can('cost:view') ?? false;
    final mayPublish = session?.can('shop:manage') ?? false;

    String plain(String? value) => Money.plain(value);
    final productChanges = <String, dynamic>{
      if (_name.text.trim() != product.name) 'name': _name.text.trim(),
      if (_localName.text.trim() != (product.localName ?? ''))
        'local_name': _localName.text.trim(),
      if (_chosenUnit != product.unitOfMeasure) 'unit_of_measure': _chosenUnit,
      if (_chosenCategory != product.categoryName)
        'category_name': _chosenCategory ?? '',
      if (_simple && _barcode.text.trim() != (variant?.barcode ?? ''))
        'barcode': _barcode.text.trim(),
      if (_sku.text.trim() != (product.sku ?? '')) 'sku': _sku.text.trim(),
      if (mayPublish && _published != product.isPublished)
        'is_published': _published,
      if (_simple && _packsChanged) 'packs': _packsTyped,
    };
    final variantChanges = <String, dynamic>{
      if (_simple && _price.text.trim() != plain(variant?.sellingPrice))
        'selling_price':
            _price.text.trim().isEmpty ? null : _price.text.trim(),
      if (_simple &&
          seesCost &&
          _cost.text.trim() != plain(variant?.purchasePrice))
        'purchase_price': _cost.text.trim().isEmpty ? null : _cost.text.trim(),
      if (_simple && _warnAt.text.trim() != plain(variant?.reorderLevel))
        'reorder_level':
            _warnAt.text.trim().isEmpty ? null : _warnAt.text.trim(),
    };
    return (productChanges, variantChanges);
  }

  Future<void> _save() async {
    final state = AppScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final session = state.session;
    final seesCost = session?.can('cost:view') ?? false;
    final mayPublish = session?.can('shop:manage') ?? false;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      if (_editing) {
        final (productChanges, variantChanges) = _changes(state);
        if (productChanges.isNotEmpty) {
          await state.api.patch('/products/${_product!.id}', body: productChanges);
        }
        if (variantChanges.isNotEmpty && _variant != null) {
          await state.api.patch('/variants/${_variant!.id}', body: variantChanges);
        }
        if (_picksChanged) {
          await state.api.put('/products/${_product!.id}/related-picks', body: {
            'product_ids': [for (final pick in _picks!) pick.id],
          });
          // What the till suggests comes with the catalogue.
          if (session?.relatedAtTill ?? false) unawaited(state.refresh());
        }
        final dynamic fresh = await state.api.get('/products/${_product!.id}');
        await state.putProduct(
          Product.fromJson(Map<String, dynamic>.from(fresh as Map)),
        );
        if (!mounted) return;
        messenger.showSnackBar(SnackBar(content: Text(tr('Saved.'))));
        navigator.pop(true);
        return;
      }

      final stock = _typed(_stock) ?? 0;
      final dynamic created = await state.api.post('/products', body: {
        'name': _name.text.trim(),
        if (_localName.text.trim().isNotEmpty) 'local_name': _localName.text.trim(),
        'unit_of_measure': _chosenUnit,
        if (_price.text.trim().isNotEmpty) 'selling_price': _price.text.trim(),
        if (seesCost && _cost.text.trim().isNotEmpty)
          'purchase_price': _cost.text.trim(),
        if (_chosenCategory != null) 'category_name': _chosenCategory,
        if (widget.askStock && stock > 0) ...{
          'opening_stock': _stock.text.trim(),
          if (_branchId != null) 'branch_id': _branchId,
        },
        if (_warnAt.text.trim().isNotEmpty)
          'reorder_level': _warnAt.text.trim(),
        if (_barcode.text.trim().isNotEmpty) 'barcode': _barcode.text.trim(),
        if (_sku.text.trim().isNotEmpty) 'sku': _sku.text.trim(),
        // Said either way: left out, the server puts it online.
        if (mayPublish) 'is_published': _published,
        if (_packsTyped.isNotEmpty) 'packs': _packsTyped,
      });
      final product =
          Product.fromJson(Map<String, dynamic>.from(created as Map));
      // Into the catalogue on the phone, so the till and the shelves know
      // it straight away; the branch figures catch up behind it.
      await state.putProduct(product);
      unawaited(state.refresh());
      if (!mounted) return;
      messenger.showSnackBar(SnackBar(
          content: Text(tr('Added {name}.|product', {'name': product.name}))));
      if (widget.returnProduct) {
        navigator.pop(product);
      } else {
        await navigator.pushReplacement<void, void>(MaterialPageRoute(
          builder: (_) => StockProductScreen(
            productId: product.id,
            branchId: state.hasManyBranches ? _branchId : null,
          ),
        ));
      }
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('No connection. A product is not kept on the phone until the server has it, so this has to wait until you are back online.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// The button says what will happen — or what is missing.
  (String, bool) _button(AppState state) {
    if (_name.text.trim().isEmpty) return (tr('Give it a name first'), false);
    if (_otherUnitChosen && _otherUnit.text.trim().isEmpty) {
      return (tr('Say what it is sold by'), false);
    }
    if (_category == _newCategory && _categoryName.text.trim().isEmpty) {
      return (tr('Name the new kind'), false);
    }
    if (!_numbersRight) return (tr('Check the numbers'), false);
    final packProblem = _packProblem;
    if (packProblem != null) return (packProblem, false);
    if (_editing) {
      final (productChanges, variantChanges) = _changes(state);
      if (productChanges.isEmpty && variantChanges.isEmpty && !_picksChanged) {
        return (tr('Nothing has changed'), false);
      }
      return (tr('Save the changes'), true);
    }
    final stock = _typed(_stock) ?? 0;
    if (_price.text.trim().isEmpty) return (tr('Add it without a price'), true);
    if (widget.askStock && stock > 0) {
      return (
        tr('Add it · {quantity} {unit} here', {
          'quantity': Money.quantity(stock),
          'unit': unitLabel(_chosenUnit),
        }),
        true,
      );
    }
    return (tr('Add it'), true);
  }

  /// The packs it also comes in: soap by the carton of 24 as well as by the
  /// bar, sugar by the 50 kg sack as well as by the kilo.  The till sells a
  /// pack whole at one tap, and a delivery can be counted in them.
  Widget _packsSection(BuildContext context, String currency) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final unit = unitLabel(_chosenUnit);
    final piecePrice = _typed(_price);
    void changed(_) => setState(() {});

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr('Packs'), style: theme.textTheme.labelLarge),
        Text(
          tr('A carton or a sack of it, bought or sold whole.'),
          style: muted,
        ),
        for (final (index, pack) in _packs.indexed)
          Card(
            key: Key('packCard-$index'),
            margin: const EdgeInsets.only(top: 8),
            child: Padding(
              padding: const EdgeInsets.fromLTRB(12, 4, 4, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          key: Key('packName-$index'),
                          controller: pack.name,
                          textCapitalization: TextCapitalization.sentences,
                          decoration: InputDecoration(
                            labelText: tr('Pack name'),
                            hintText: _packWord('carton'),
                            isDense: true,
                          ),
                          onChanged: changed,
                        ),
                      ),
                      IconButton(
                        tooltip: tr('Remove'),
                        icon: const Icon(Icons.close),
                        onPressed: () => setState(() {
                          _packs.removeAt(index).dispose();
                        }),
                      ),
                    ],
                  ),
                  // A word to start from, while the name is still empty.
                  if (pack.name.text.trim().isEmpty)
                    Padding(
                      padding: const EdgeInsets.only(top: 6, right: 8),
                      child: Wrap(
                        spacing: 6,
                        runSpacing: 4,
                        children: [
                          for (final (word, size) in _packNames)
                            ActionChip(
                              visualDensity: VisualDensity.compact,
                              label: Text(_packWord(word)),
                              onPressed: () => setState(() {
                                pack.name.text = _packWord(word);
                                if (size != null && pack.units.text.isEmpty) {
                                  pack.units.text = Money.plain(size);
                                }
                              }),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: TextField(
                            key: Key('packUnits-$index'),
                            controller: pack.units,
                            textAlign: TextAlign.right,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [_decimal],
                            decoration: InputDecoration(
                              labelText: tr('How many in one?'),
                              suffixText: unit,
                              isDense: true,
                            ),
                            onChanged: changed,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: TextField(
                            key: Key('packPrice-$index'),
                            controller: pack.price,
                            textAlign: TextAlign.right,
                            keyboardType: const TextInputType.numberWithOptions(
                                decimal: true),
                            inputFormatters: [_decimal],
                            decoration: InputDecoration(
                              labelText: tr('Price of one'),
                              suffixText: Money.symbol(currency),
                              // Empty sells it for its pieces' price.
                              hintText: piecePrice == null ||
                                      piecePrice.isNaN ||
                                      pack.many == null
                                  ? null
                                  : Money.amount(lineTotal(pack.many!, piecePrice)),
                              helperText: tr('optional'),
                              isDense: true,
                            ),
                            onChanged: changed,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_more)
                    Padding(
                      padding: const EdgeInsets.only(top: 8, right: 8),
                      child: TextField(
                        key: Key('packBarcode-$index'),
                        controller: pack.barcode,
                        decoration: InputDecoration(
                          labelText: tr('Barcode of the pack'),
                          helperText: tr('optional'),
                          isDense: true,
                        ),
                        onChanged: changed,
                      ),
                    ),
                ],
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('addPack'),
            onPressed: () => setState(() => _packs.add(_PackDraft())),
            icon: const Icon(Icons.add),
            label: Text(tr('Add a pack')),
          ),
        ),
      ],
    );
  }

  /// A pack's name in the shop's language, ready to use: "Carton", ካርቶን.
  String _packWord(String unit) {
    final word = unitLabel(unit);
    return word.isEmpty ? word : word[0].toUpperCase() + word.substring(1);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final session = state.session;
    final currency = session?.currency ?? 'ETB';
    final seesCost = session?.can('cost:view') ?? false;
    final mayPublish = session?.can('shop:manage') ?? false;
    final units = _units(state);
    final categories = _categories(state);
    final unit = oneOf(_chosenUnit);
    final margin = marginSentence(
      price: _typed(_price),
      cost: seesCost ? _typed(_cost) : null,
      unit: unit,
      currency: currency,
    );
    final losing =
        sellsAtALoss(_typed(_price), seesCost ? _typed(_cost) : null);
    final (label, ready) = _button(state);
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    void changed(_) => setState(() {});

    return Scaffold(
      appBar: AppBar(
        title: Text(_editing
            ? tr('Change {name}', {'name': _product!.name})
            : tr('A new product')),
      ),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
          children: [
            TextField(
              key: const Key('productName'),
              controller: _name,
              autofocus: !_editing && _name.text.isEmpty,
              textCapitalization: TextCapitalization.sentences,
              decoration: InputDecoration(
                labelText: tr('What is it called?'),
                hintText: tr('Berbere 1kg, say'),
              ),
              onChanged: changed,
            ),
            const SizedBox(height: 12),
            // Its name in the other language: a search in either finds it.
            TextField(
              key: const Key('productLocalName'),
              controller: _localName,
              decoration: InputDecoration(
                labelText: tr('Other name (optional)'),
                hintText: tr('በርበሬ 1 ኪሎ, say'),
                helperText: tr('In the other language. Search finds either name.'),
              ),
              onChanged: changed,
            ),
            const SizedBox(height: 18),
            Text(tr('Sold by the'), style: theme.textTheme.labelLarge),
            const SizedBox(height: 6),
            Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final option in units)
                  ChoiceChip(
                    key: Key('unit-$option'),
                    label: Text(unitLabel(option)),
                    selected: !_otherUnitChosen && _unit == option,
                    onSelected: (_) => setState(() {
                      _unit = option;
                      _otherUnitChosen = false;
                    }),
                  ),
                ChoiceChip(
                  key: const Key('unit-other'),
                  label: Text(tr('something else')),
                  selected: _otherUnitChosen,
                  onSelected: (_) => setState(() => _otherUnitChosen = true),
                ),
              ],
            ),
            if (_otherUnitChosen)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  key: const Key('unitOther'),
                  controller: _otherUnit,
                  autofocus: true,
                  decoration: InputDecoration(
                    labelText: tr('What is it sold by?'),
                    hintText: tr('dozen, roll, metre'),
                  ),
                  onChanged: changed,
                ),
              ),
            const SizedBox(height: 18),
            if (_simple) ...[
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: TextField(
                      key: const Key('productPrice'),
                      controller: _price,
                      textAlign: TextAlign.right,
                      keyboardType: const TextInputType.numberWithOptions(
                          decimal: true),
                      inputFormatters: [_decimal],
                      decoration: InputDecoration(
                        labelText: tr('Sells for'),
                        suffixText: Money.symbol(currency),
                        helperText: tr('for one {unit}', {'unit': unit}),
                      ),
                      onChanged: changed,
                    ),
                  ),
                  if (seesCost) ...[
                    const SizedBox(width: 12),
                    Expanded(
                      child: TextField(
                        key: const Key('productCost'),
                        controller: _cost,
                        textAlign: TextAlign.right,
                        keyboardType: const TextInputType.numberWithOptions(
                            decimal: true),
                        inputFormatters: [_decimal],
                        decoration: InputDecoration(
                          labelText: tr('It costs you'),
                          suffixText: Money.symbol(currency),
                          helperText: tr('optional'),
                        ),
                        onChanged: changed,
                      ),
                    ),
                  ],
                ],
              ),
              if (margin != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    margin,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: losing
                          ? theme.colorScheme.error
                          : EstockTheme.statusColour('ok', theme.colorScheme),
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
            ] else
              Text(
                tr('Each kind of this product has its own price. Change them from the product page.'),
                style: muted,
              ),
            if (!_editing && widget.askStock) ...[
              const SizedBox(height: 18),
              TextField(
                key: const Key('productStock'),
                controller: _stock,
                textAlign: TextAlign.right,
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
                inputFormatters: [_decimal],
                decoration: InputDecoration(
                  labelText: tr('How many do you have now?'),
                  suffixText: unitLabel(_chosenUnit),
                  helperText: tr('Leave it empty to count them later'),
                ),
                onChanged: changed,
              ),
              if (state.branches.length > 1)
                Padding(
                  padding: const EdgeInsets.only(top: 12),
                  child: DropdownButtonFormField<String>(
                    key: const Key('productBranch'),
                    isExpanded: true,
                    value: _branchId,
                    decoration: InputDecoration(labelText: tr('At')),
                    items: [
                      for (final branch in state.branches)
                        DropdownMenuItem(
                          value: branch.id,
                          child: Text(branch.name),
                        ),
                    ],
                    onChanged: (value) => setState(() => _branchId = value),
                  ),
                ),
            ],
            const SizedBox(height: 18),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: DropdownButtonFormField<String?>(
                    key: const Key('productCategory'),
                    isExpanded: true,
                    value: _category,
                    decoration: InputDecoration(
                      labelText: tr('What kind of thing is it?'),
                      helperText: tr('optional — it groups the shelves'),
                    ),
                    items: [
                      DropdownMenuItem<String?>(
                        value: null,
                        child: Text(tr('Not grouped')),
                      ),
                      for (final name in categories)
                        DropdownMenuItem<String?>(value: name, child: Text(name)),
                      DropdownMenuItem<String?>(
                        value: _newCategory,
                        child: Text(tr('A new kind…')),
                      ),
                    ],
                    onChanged: (value) => setState(() => _category = value),
                  ),
                ),
                // Where the kinds are chosen is where somebody looks to
                // change them.
                Padding(
                  padding: const EdgeInsets.only(top: 4),
                  child: IconButton(
                    key: const Key('editGroups'),
                    tooltip: tr('Change the kinds'),
                    icon: const Icon(Icons.edit_note),
                    onPressed: () => _editGroups(state),
                  ),
                ),
              ],
            ),
            if (_category == _newCategory)
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: TextField(
                  key: const Key('categoryName'),
                  controller: _categoryName,
                  autofocus: true,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: tr('Name the kind'),
                    hintText: tr('Spices, say'),
                  ),
                  onChanged: changed,
                ),
              ),
            // Cartons, sacks, dozens: one price for the product, so only a
            // simple product's packs are set here.
            if (_simple) ...[
              const SizedBox(height: 18),
              _packsSection(context, currency),
            ],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton.icon(
                key: const Key('productMore'),
                onPressed: () => setState(() => _more = !_more),
                icon: Icon(_more ? Icons.expand_less : Icons.expand_more),
                label: Text(_more ? tr('Fewer details') : tr('More details')),
              ),
            ),
            if (_more) ...[
              if (_simple) ...[
                TextField(
                  key: const Key('productWarnAt'),
                  controller: _warnAt,
                  textAlign: TextAlign.right,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
                  inputFormatters: [_decimal],
                  decoration: InputDecoration(
                    labelText: tr('Warn me when it is down to'),
                    suffixText: unitLabel(_chosenUnit),
                    helperText: tr('It shows as running low from there'),
                  ),
                  onChanged: changed,
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('productBarcode'),
                  controller: _barcode,
                  decoration: InputDecoration(
                    labelText: tr('Barcode'),
                    helperText: tr('the number under the stripes, if it has one'),
                  ),
                  onChanged: changed,
                ),
                const SizedBox(height: 12),
              ],
              TextField(
                key: const Key('productSku'),
                controller: _sku,
                decoration: InputDecoration(
                  labelText: tr('Your own code for it'),
                  helperText: tr('optional'),
                ),
                onChanged: changed,
              ),
              if (mayPublish)
                SwitchListTile(
                  key: const Key('productPublished'),
                  contentPadding: EdgeInsets.zero,
                  title: Text(tr('Show it in your online shop')),
                  value: _published,
                  onChanged: (value) => setState(() => _published = value),
                ),
              if (_picks != null) ...[
                const SizedBox(height: 16),
                Text(tr('Show with this product'),
                    style: theme.textTheme.labelLarge),
                const SizedBox(height: 2),
                Text(
                  tr('Optional. Shown first, in this order, in the online shop and at the till.'),
                  style: muted,
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 8,
                  runSpacing: 4,
                  children: [
                    for (final pick in _picks!)
                      InputChip(
                        key: Key('pick-${pick.id}'),
                        label: Text(pick.name),
                        deleteButtonTooltipMessage: tr('Remove'),
                        onDeleted: () => setState(() =>
                            _picks!.removeWhere((each) => each.id == pick.id)),
                      ),
                    if (_picks!.length < _maxPicks)
                      ActionChip(
                        key: const Key('addPick'),
                        avatar: const Icon(Icons.add, size: 16),
                        label: Text(tr('Choose a product')),
                        onPressed: () => _choosePick(state),
                      ),
                  ],
                ),
              ],
            ],
          ],
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(
            16,
            8,
            16,
            12 + MediaQuery.of(context).viewInsets.bottom,
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
              FilledButton(
                key: const Key('productSave'),
                onPressed: ready && !_busy ? _save : null,
                child: Text(label),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Choose one product from the catalogue on the phone: a search box and the
/// list under it.  Pops the product chosen.
class _ProductPicker extends StatefulWidget {
  const _ProductPicker({required this.state, required this.leaveOut});

  final AppState state;

  /// Not offered: the product itself, and those chosen already.
  final Set<String> leaveOut;

  @override
  State<_ProductPicker> createState() => _ProductPickerState();
}

class _ProductPickerState extends State<_ProductPicker> {
  final _query = TextEditingController();

  @override
  void dispose() {
    _query.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final found = widget.state
        .search(_query.text)
        .where((product) => !widget.leaveOut.contains(product.id))
        .take(50)
        .toList();
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.7,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(tr('Show with this product'),
                  style: theme.textTheme.titleMedium),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('pickSearch'),
                controller: _query,
                autofocus: true,
                decoration: InputDecoration(
                  hintText: tr('Search or scan a product'),
                  prefixIcon: const Icon(Icons.search),
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            Expanded(
              child: ListView.builder(
                itemCount: found.length,
                itemBuilder: (context, index) {
                  final product = found[index];
                  return ListTile(
                    key: Key('pickOption-${product.id}'),
                    title: Text(product.shownName),
                    subtitle: product.categoryName == null
                        ? null
                        : Text(product.categoryName!),
                    onTap: () => Navigator.of(context).pop(product),
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Change what one product sells for — the one change made most often,
/// so it is one field and one button, not the whole form.
///
/// Returns true when the price was changed.
Future<bool> changePrice(
  BuildContext context,
  Product product,
  Variant variant,
) async {
  final state = AppScope.of(context);
  final messenger = ScaffoldMessenger.of(context);
  final currency = state.session?.currency ?? 'ETB';
  final answer = await showDialog<(String, String?)>(
    context: context,
    builder: (_) => _PriceDialog(product: product, variant: variant),
  );
  if (answer == null) return false;
  final (price, cost) = answer;
  try {
    await state.api.patch('/variants/${variant.id}', body: {
      'selling_price': price,
      if (cost != null) 'purchase_price': cost,
    });
    final dynamic fresh = await state.api.get('/products/${product.id}');
    await state.putProduct(
      Product.fromJson(Map<String, dynamic>.from(fresh as Map)),
    );
    final name = variant.name == null || variant.name!.isEmpty
        ? product.name
        : '${product.name} — ${variant.name}';
    messenger.showSnackBar(SnackBar(
      content: Text(
        tr('{name} now sells for {price}.', {
          'name': name,
          'price': Money.format(price, currency: currency),
        }),
      ),
    ));
    return true;
  } on ApiException catch (exception) {
    messenger.showSnackBar(SnackBar(
      content: Text(exception.isNetworkError
          ? tr('No connection. The price is as it was; try again when you are back online.')
          : exception.message),
    ));
    return false;
  }
}

class _PriceDialog extends StatefulWidget {
  const _PriceDialog({required this.product, required this.variant});

  final Product product;
  final Variant variant;

  @override
  State<_PriceDialog> createState() => _PriceDialogState();
}

class _PriceDialogState extends State<_PriceDialog> {
  late final _price =
      TextEditingController(text: Money.plain(widget.variant.sellingPrice));
  late final _cost =
      TextEditingController(text: Money.plain(widget.variant.purchasePrice));

  @override
  void dispose() {
    _price.dispose();
    _cost.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final seesCost = state.session?.can('cost:view') ?? false;
    final unit = widget.product.unitOfMeasure;
    final price = _typed(_price);
    final cost = seesCost ? _typed(_cost) : null;
    final valid = price != null &&
        !price.isNaN &&
        price >= 0 &&
        (cost == null || (!cost.isNaN && cost >= 0));
    final priceMoved =
        _price.text.trim() != Money.plain(widget.variant.sellingPrice);
    final costMoved = seesCost &&
        _cost.text.trim() != Money.plain(widget.variant.purchasePrice);
    final margin = marginSentence(
      price: price,
      cost: cost,
      unit: unit,
      currency: currency,
    );
    final losing = sellsAtALoss(price, cost);
    final was = widget.variant.sellingPrice;

    return AlertDialog(
      scrollable: true,
      title: Text(
        widget.variant.name == null || widget.variant.name!.isEmpty
            ? widget.product.name
            : '${widget.product.name} — ${widget.variant.name}',
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            key: const Key('priceNew'),
            controller: _price,
            autofocus: true,
            textAlign: TextAlign.right,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            inputFormatters: [_decimal],
            decoration: InputDecoration(
              labelText: tr('Sells for'),
              suffixText: Money.symbol(currency),
              helperText: was == null
                  ? tr('for one {unit} · no price until now',
                      {'unit': oneOf(unit)})
                  : tr('for one {unit} · was {price}', {
                      'unit': oneOf(unit),
                      'price': Money.price(was, currency: currency),
                    }),
              helperMaxLines: 2,
            ),
            onChanged: (_) => setState(() {}),
          ),
          if (seesCost) ...[
            const SizedBox(height: 12),
            TextField(
              key: const Key('priceCost'),
              controller: _cost,
              textAlign: TextAlign.right,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              inputFormatters: [_decimal],
              decoration: InputDecoration(
                labelText: tr('It costs you'),
                suffixText: Money.symbol(currency),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ],
          if (margin != null)
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Text(
                margin,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: losing
                      ? theme.colorScheme.error
                      : EstockTheme.statusColour('ok', theme.colorScheme),
                  fontWeight: FontWeight.w600,
                ),
              ),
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
            key: const Key('priceSave'),
            onPressed: valid && (priceMoved || costMoved)
                ? () => Navigator.of(context).pop((
                      _price.text.trim(),
                      costMoved
                          ? (_cost.text.trim().isEmpty ? null : _cost.text.trim())
                          : null,
                    ))
                : null,
            child: Text(tr('Save')),
          ),
        ),
      ],
    );
  }
}
