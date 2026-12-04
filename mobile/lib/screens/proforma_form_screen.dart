import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../models/customer.dart';
import '../models/product.dart';
import '../widgets/common.dart';
import 'sale_screen.dart' show CustomerPicker, QuantityDialog;
import 'shop_order_screen.dart';
import '../l10n/strings.dart';

/// A proforma the shop writes for a customer who asked for prices — the way
/// most proformas start: a phone call, or somebody at the counter asking
/// for their office.  Who it is for and what they want, and nothing else:
/// prices come from the catalogue, and can still be changed on the
/// proforma itself, which opens next, before it is sent.
class NewProformaScreen extends StatefulWidget {
  const NewProformaScreen({super.key});

  @override
  State<NewProformaScreen> createState() => _NewProformaScreenState();
}

class _Line {
  _Line({required this.variantId, required this.name, required this.unitPrice});

  final String variantId;
  final String name;
  final double unitPrice;
  double quantity = 1;

  double get total => quantity * unitPrice;
}

class _NewProformaScreenState extends State<NewProformaScreen> {
  final _search = TextEditingController();
  final _lines = <_Line>[];
  Customer? _customer;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  double get _total => _lines.fold(0, (sum, line) => sum + line.total);

  bool get _ready => _customer != null && _lines.isNotEmpty && !_busy;

  void _add(Product product) {
    final variant = product.defaultVariant;
    if (variant == null) return;
    setState(() {
      final existing =
          _lines.where((line) => line.variantId == variant.id).firstOrNull;
      if (existing != null) {
        existing.quantity += 1;
      } else {
        _lines.add(_Line(
          variantId: variant.id,
          name: product.shownName,
          unitPrice: Money.parse(variant.sellingPrice) ?? 0,
        ));
      }
      _search.clear();
    });
  }

  Future<void> _pickCustomer() async {
    final state = AppScope.of(context);
    final picked = await showModalBottomSheet<Customer?>(
      context: context,
      isScrollControlled: true,
      builder: (_) => CustomerPicker(
        state: state,
        selected: _customer,
        allowWalkIn: false,
      ),
    );
    if (!mounted || picked == null || picked.id.isEmpty) return;
    setState(() => _customer = picked);
  }

  Future<void> _askQuantity(_Line line) async {
    final typed = await showDialog<double>(
      context: context,
      builder: (_) => QuantityDialog(name: line.name, quantity: line.quantity),
    );
    if (!mounted || typed == null) return;
    setState(() {
      if (typed <= 0) {
        _lines.remove(line);
      } else {
        line.quantity = typed;
      }
    });
  }

  Future<void> _prepare() async {
    final state = AppScope.of(context);
    final customer = _customer!;
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic created = await state.api.post('/shop/quotations', body: {
        'customer_id': customer.id,
        'customer_name': customer.name,
        if (customer.phone != null) 'customer_phone': customer.phone,
        if (customer.company != null) 'customer_company': customer.company,
        'lines': [
          for (final line in _lines)
            {
              'variant_id': line.variantId,
              'quantity': Money.plain(line.quantity)
            },
        ],
      });
      if (!mounted) return;
      final order = MaterialPageRoute<bool>(
        builder: (_) =>
            ShopOrderScreen(orderId: (created as Map)['id'] as String),
      );
      // The proforma takes this form's place, and the list behind waits
      // for the proforma to close — not this form — before it reloads.
      Navigator.of(context).pushReplacement(order, result: order.popped);
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = exception.isNetworkError
            ? tr(
                'A proforma needs a connection. Try again when you are back online.')
            : exception.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final matches = _search.text.trim().isEmpty
        ? const <Product>[]
        : state.search(_search.text).take(6).toList();
    final customer = _customer;

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('New proforma')),
        actions: const [HelpButton(HelpTopic.priceOffer)],
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Text(_error!,
                      style: TextStyle(color: theme.colorScheme.error)),
                ),
              FilledButton.icon(
                key: const Key('prepareProforma'),
                onPressed: _ready ? _prepare : null,
                icon: const Icon(Icons.request_quote_outlined),
                label:
                    Text(_busy ? tr('Preparing…') : tr('Prepare the proforma')),
              ),
            ],
          ),
        ),
      ),
      body: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: Text(
              tr('A price offer for a customer. It is not a sale, and stock does not move.'),
              style: muted,
            ),
          ),
          SectionTitle(tr('For whom?')),
          TileGroup(children: [
            ListTile(
              key: const Key('proformaCustomer'),
              leading: const Icon(Icons.person_outline),
              title: Text(customer?.name ?? tr('Choose the customer')),
              subtitle: customer?.phone == null ? null : Text(customer!.phone!),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : _pickCustomer,
            ),
          ]),
          SectionTitle(tr('What do they want?')),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: TextField(
              key: const Key('proformaSearch'),
              controller: _search,
              decoration: InputDecoration(
                hintText: tr('Search for a product'),
                prefixIcon: const Icon(Icons.search),
              ),
              onChanged: (_) => setState(() {}),
            ),
          ),
          if (matches.isNotEmpty)
            TileGroup(children: [
              for (final product in matches)
                ListTile(
                  title: Text(product.shownName),
                  subtitle: Text(Money.format(
                      product.defaultVariant?.sellingPrice,
                      currency: currency)),
                  trailing: const Icon(Icons.add_circle_outline),
                  onTap: () => _add(product),
                ),
            ])
          else if (_search.text.trim().isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(tr('No product has that name.'), style: muted),
            ),
          if (_lines.isNotEmpty) ...[
            TileGroup(children: [
              for (final line in _lines)
                ListTile(
                  key: Key('proformaLine-${line.variantId}'),
                  title: Text(line.name),
                  subtitle: Text('${Money.quantity(line.quantity)} × '
                      '${Money.format(line.unitPrice, currency: currency)}'),
                  trailing: Text(
                    Money.format(line.total, currency: currency),
                    style: theme.textTheme.titleSmall,
                  ),
                  onTap: _busy ? null : () => _askQuantity(line),
                ),
            ]),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
              child: Text(tr('Tap a line to change how many.'), style: muted),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
              child: Row(
                children: [
                  Expanded(
                      child: Text(tr('Total'),
                          style: theme.textTheme.titleMedium)),
                  Text(
                    Money.format(_total, currency: currency),
                    key: const Key('proformaTotal'),
                    style: theme.textTheme.titleMedium,
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}
