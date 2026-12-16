import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// Every purchase, newest first, found again by its number.
///
/// A purchase is goods bought to sell.  Saving one puts the stock on the
/// shelf at once and gives it a number — P-2026-000014 — which stays on the
/// stock it added and on what is owed to the supplier.  Here it is found by
/// that number, by the supplier, or by the number on the supplier's invoice.
class PurchasesScreen extends StatefulWidget {
  const PurchasesScreen({super.key});

  @override
  State<PurchasesScreen> createState() => _PurchasesScreenState();
}

class _PurchasesScreenState extends State<PurchasesScreen> {
  final _search = TextEditingController();
  List<Map<String, dynamic>> _purchases = const [];
  int _total = 0;
  bool _loading = true;
  bool _offline = false;
  String? _error;
  Timer? _typing;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _typing?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool get _mayRead {
    final session = AppScope.of(context).session;
    // A purchase is a cost document: reading one back needs cost access too.
    return (session?.can('purchase:view') ?? false) &&
        (session?.can('cost:view') ?? false);
  }

  bool get _mayBuy {
    final session = AppScope.of(context).session;
    return (session?.can('purchase:create') ?? false) &&
        (session?.can('stock:receive') ?? false) &&
        !(session?.readOnly ?? false);
  }

  /// Search once somebody stops typing, not once per letter.
  void _searchLater() {
    _typing?.cancel();
    _typing = Timer(const Duration(milliseconds: 350), () {
      if (mounted) _load();
    });
  }

  Future<void> _load() async {
    if (!_mayRead) {
      setState(() => _loading = false);
      return;
    }
    setState(() => _loading = true);
    final state = AppScope.of(context);
    try {
      final needle = _search.text.trim();
      final dynamic page = await state.api.get('/purchases', query: {
        'limit': '100',
        if (needle.isNotEmpty) 'q': needle,
      });
      if (!mounted) return;
      final payload = Map<String, dynamic>.from(page as Map);
      setState(() {
        _purchases = (payload['items'] as List<dynamic>)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _total = (payload['total'] as num?)?.toInt() ?? _purchases.length;
        _offline = false;
        _error = null;
        _loading = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
        _loading = false;
      });
    }
  }

  Future<void> _buy() async {
    final saved = await Navigator.of(context).pushNamed('/stock/receive');
    if (saved == true && mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Purchases'))),
      floatingActionButton: _mayBuy
          ? FloatingActionButton.extended(
              key: const Key('purchaseNew'),
              onPressed: _buy,
              icon: const Icon(Icons.add),
              label: Text(tr('New purchase')),
            )
          : null,
      body: SafeArea(
        child: !_mayRead
            ? EmptyState(
                icon: Icons.local_shipping_outlined,
                title: tr('You can record purchases, but not see their costs.'),
                message: tr('Ask the owner if you need to see past purchases.'),
              )
            : Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                    child: TextField(
                      key: const Key('purchaseSearch'),
                      controller: _search,
                      textInputAction: TextInputAction.search,
                      decoration: InputDecoration(
                        hintText: tr('Number, supplier or their invoice'),
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        suffixIcon: _search.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.close),
                                onPressed: () {
                                  _search.clear();
                                  _load();
                                },
                              ),
                      ),
                      onChanged: (_) {
                        setState(() {});
                        _searchLater();
                      },
                      onSubmitted: (_) => _load(),
                    ),
                  ),
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                      child: Text(
                        _error!,
                        style: TextStyle(color: Theme.of(context).colorScheme.error),
                      ),
                    ),
                  Expanded(child: _body(context)),
                ],
              ),
      ),
    );
  }

  Widget _body(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    if (_offline) {
      return EmptyState(
        icon: Icons.cloud_off,
        title: tr('Purchases need a connection'),
        message: tr('Connect to the internet, then pull down to try again.'),
      );
    }
    if (_purchases.isEmpty) {
      return EmptyState(
        icon: Icons.local_shipping_outlined,
        title: _search.text.trim().isEmpty
            ? tr('No purchases yet')
            : tr('Nothing matches that'),
        message: _search.text.trim().isEmpty
            ? tr('Record what you buy from suppliers. The stock goes up as you save.')
            : tr('Try the number, or part of the supplier\'s name.'),
      );
    }
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          if (_total > _purchases.length)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(
                tr('The newest {count} of {total}. Search to find an older one.',
                    {'count': _purchases.length, 'total': _total}),
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ),
          for (final purchase in _purchases) _row(context, purchase, currency),
        ],
      ),
    );
  }

  Widget _row(BuildContext context, Map<String, dynamic> purchase, String currency) {
    final theme = Theme.of(context);
    final owed = Money.parse(purchase['balance_due']) ?? 0;
    final state = AppScope.of(context);
    return ListTile(
      key: Key('purchase-${purchase['id']}'),
      title: Text(
        '${purchase['supplier_name'] ?? tr('No supplier')}',
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
      ),
      subtitle: Facts([
        '${purchase['number']}',
        Money.dateTime(DateTime.tryParse('${purchase['received_at']}')),
        goodsOf(purchase),
        if (state.hasManyBranches && purchase['branch_name'] != null)
          '${purchase['branch_name']}',
        if (owed > 0) tr('{amount} still owed', {'amount': Money.amount(owed)}),
      ]),
      trailing: Text(
        Money.format(purchase['total_amount'], currency: currency),
        style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
      ),
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute(builder: (_) => PurchaseDetailScreen(purchase: purchase)),
      ),
    );
  }

  /// What came, in a few words: the first two things and how many more.
  static String goodsOf(Map<String, dynamic> purchase) {
    final lines = ((purchase['lines'] as List<dynamic>?) ?? const [])
        .map((line) => Map<String, dynamic>.from(line as Map))
        .toList();
    if (lines.isEmpty) return '';
    final named = lines
        .take(2)
        .map((line) =>
            '${line['description']} × ${Money.quantity(line['quantity'])}')
        .join(', ');
    return lines.length > 2
        ? tr('{first} and {rest} more', {'first': named, 'rest': lines.length - 2})
        : named;
  }
}

/// One purchase: what was bought, at what cost, and what is still owed.
class PurchaseDetailScreen extends StatelessWidget {
  const PurchaseDetailScreen({super.key, required this.purchase});

  final Map<String, dynamic> purchase;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = '${purchase['currency'] ?? 'ETB'}';
    final owed = Money.parse(purchase['balance_due']) ?? 0;
    final shared = (Money.parse(purchase['transport_cost']) ?? 0) +
        (Money.parse(purchase['other_costs']) ?? 0);
    final lines = ((purchase['lines'] as List<dynamic>?) ?? const [])
        .map((line) => Map<String, dynamic>.from(line as Map))
        .toList();
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: Text('${purchase['number']}')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.only(bottom: 32),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 16, 20, 4),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${purchase['supplier_name'] ?? tr('No supplier')}',
                    style: theme.textTheme.titleLarge,
                  ),
                  const SizedBox(height: 4),
                  Facts([
                    Money.dateTime(DateTime.tryParse('${purchase['received_at']}')),
                    if (purchase['branch_name'] != null) '${purchase['branch_name']}',
                    if (purchase['received_by_name'] != null)
                      tr('Written down by {name}', {'name': purchase['received_by_name']}),
                  ]),
                  if ((purchase['supplier_invoice_ref'] ?? '').toString().isNotEmpty)
                    Text(
                      tr('Their invoice: {number}',
                          {'number': purchase['supplier_invoice_ref']}),
                      style: muted,
                    ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 11),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: StatTile(
                      label: tr('Total'),
                      value: Money.format(purchase['total_amount'], currency: currency),
                    ),
                  ),
                  Expanded(
                    child: StatTile(
                      label: tr('Still owed'),
                      value: Money.format(owed, currency: currency),
                      tone: owed > 0 ? theme.colorScheme.error : null,
                    ),
                  ),
                ],
              ),
            ),
            SectionTitle(tr('What you bought')),
            for (final line in lines)
              ListTile(
                dense: true,
                title: Text('${line['description']}'),
                subtitle: Text(
                  [
                    '${Money.quantity(line['quantity'])}'
                        '${line['pack_name'] != null ? ' ${line['pack_name']}' : ''}',
                    tr('at {amount} each', {'amount': Money.amount(line['unit_cost'])}),
                  ].join(' · '),
                ),
                trailing: Text(
                  Money.amount(line['line_total']),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            if (shared > 0)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text(
                  tr('Transport and other costs: {amount}, shared across the products.',
                      {'amount': Money.format(shared, currency: currency)}),
                  style: muted,
                ),
              ),
            if ((purchase['note'] ?? '').toString().isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                child: Text('${purchase['note']}', style: muted),
              ),
          ],
        ),
      ),
    );
  }
}
