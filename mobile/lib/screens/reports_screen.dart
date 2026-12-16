import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/calendar.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// How the shop is doing, on the phone (PRD 15).
///
/// The figures an owner asks about most — what was sold, what it made,
/// what sold best, what the stock is worth and who owes — for a period
/// picked with one tap.  "This month" and "this year" follow the calendar
/// the phone uses, so in the Ethiopian calendar this month starts on the
/// 1st of the Ethiopian month.
class ReportsScreen extends StatefulWidget {
  const ReportsScreen({super.key, this.today});

  /// Today, for tests; the real one otherwise.
  final DateTime? today;

  @override
  State<ReportsScreen> createState() => _ReportsScreenState();
}

const _periods = <(String, String)>[
  ('today', 'Today'),
  ('yesterday', 'Yesterday'),
  ('7d', 'Last 7 days'),
  ('30d', 'Last 30 days'),
  ('month', 'This month'),
  ('year', 'This year'),
];

const _paymentMethods = {
  'cash': 'Cash',
  'telebirr': 'Telebirr',
  'cbe_birr': 'CBE Birr',
  'bank_transfer': 'Bank transfer',
  'credit': 'On credit',
};

/// What to ask the server for [period]: its own word for it, or the days
/// themselves when the month or year is an Ethiopian one.
Map<String, String> reportQuery(String period, DateTime today) {
  if (!usesEthiopianCalendar || (period != 'month' && period != 'year')) {
    return {'period': period};
  }
  final day = EthiopianDate.fromGregorian(today);
  final start = (period == 'month' ? day.firstOfMonth : day.firstOfYear).toGregorian();
  String iso(DateTime date) => date.toIso8601String().substring(0, 10);
  return {'period': 'custom', 'date_from': iso(start), 'date_to': iso(today)};
}

class _ReportsScreenState extends State<ReportsScreen> {
  String _period = 'today';
  Map<String, dynamic>? _sales;
  Map<String, dynamic>? _products;
  Map<String, dynamic>? _stock;
  Map<String, dynamic>? _credit;
  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    final session = state.session;
    final query = reportQuery(_period, widget.today ?? DateTime.now());
    Future<Map<String, dynamic>?> fetch(String permission, String path,
        [Map<String, String>? params]) async {
      if (!(session?.can(permission) ?? false)) return null;
      return Map<String, dynamic>.from(
          await state.api.get(path, query: params) as Map);
    }

    try {
      final results = await Future.wait([
        fetch('report:sales', '/reports/sales', query),
        fetch('report:sales', '/reports/products', {...query, 'limit': '10'}),
        fetch('report:inventory', '/reports/inventory'),
        fetch('report:credit', '/reports/credit', {'kind': 'receivable'}),
      ]);
      if (!mounted) return;
      setState(() {
        _sales = results[0];
        _products = results[1];
        _stock = results[2];
        _credit = results[3];
        _loading = false;
        _offline = false;
        _error = null;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
      });
    }
  }

  void _pick(String period) {
    if (period == _period) return;
    setState(() {
      _period = period;
      _loading = true;
    });
    _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Reports'))),
      body: SafeArea(
        child: Column(
          children: [
            // All six in sight, on two rows if need be: a choice that has to
            // be swiped sideways to be found is a choice most people miss.
            Container(
              width: double.infinity,
              padding: const EdgeInsets.fromLTRB(12, 8, 12, 4),
              child: Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final (key, label) in _periods)
                    ChoiceChip(
                      key: Key('period-$key'),
                      label: Text(tr(label)),
                      selected: _period == key,
                      onSelected: (_) => _pick(key),
                    ),
                ],
              ),
            ),
            Expanded(
              child: _loading
                  ? const Center(child: CircularProgressIndicator())
                  : _offline
                      ? NeedsConnection(onRetry: () {
                          setState(() => _loading = true);
                          _load();
                        })
                      : RefreshIndicator(
                          onRefresh: _load,
                          child: ListView(
                            padding: const EdgeInsets.only(bottom: 32),
                            children: [
                              if (_error != null)
                                Padding(
                                  padding: const EdgeInsets.all(20),
                                  child: Text(_error!,
                                      style: TextStyle(color: theme.colorScheme.error)),
                                ),
                              ..._salesPart(context),
                              ..._productsPart(context),
                              ..._stockPart(context),
                              ..._creditPart(context),
                            ],
                          ),
                        ),
            ),
          ],
        ),
      ),
    );
  }

  String get _currency => AppScope.of(context).session?.currency ?? 'ETB';

  String _money(Object? value) => Money.format(value, currency: _currency);

  Widget _pair(Widget left, Widget right) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [Expanded(child: left), Expanded(child: right)],
        ),
      );

  List<Widget> _salesPart(BuildContext context) {
    final report = _sales;
    if (report == null) return const [];
    final summary = Map<String, dynamic>.from(report['summary'] as Map);
    final count = (summary['sale_count'] as num?)?.toInt() ?? 0;
    final profit = summary['gross_profit'];
    final discounts = Money.parse(summary['discounts']) ?? 0;
    final cameBack = Money.parse(summary['returns_value']) ?? 0;
    final methods = (report['by_payment_method'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .where((row) => (Money.parse(row['total']) ?? 0) != 0)
        .toList();
    final days = (report['by_day'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .where((row) => ((row['sale_count'] as num?) ?? 0) > 0)
        .toList()
        .reversed
        .take(31)
        .toList();

    return [
      SectionTitle(tr('Sales')),
      _pair(
        StatTile(
          key: const Key('reportSold'),
          label: tr('Sold'),
          value: _money(summary['net_sales']),
          note: countOf(count, 'sale'),
          icon: Icons.point_of_sale,
        ),
        profit == null
            ? StatTile(
                label: tr('Items sold'),
                value: Money.quantity(summary['items_sold']),
                icon: Icons.inventory_2_outlined,
              )
            : StatTile(
                key: const Key('reportProfit'),
                label: tr('Profit'),
                value: _money(profit),
                note: tr('after what the goods cost'),
                icon: Icons.trending_up,
              ),
      ),
      // What running the shop cost over the same days, and what the sales
      // left after it: the owner's "did we make money?".
      if (summary['expenses'] != null)
        _pair(
          StatTile(
            key: const Key('reportExpenses'),
            label: tr('Expenses'),
            value: _money(summary['expenses']),
            icon: Icons.payments_outlined,
            onTap: () => Navigator.of(context).pushNamed('/expenses'),
          ),
          summary['profit_after_expenses'] == null
              ? const SizedBox.shrink()
              : StatTile(
                  key: const Key('reportProfitAfterExpenses'),
                  label: tr('Profit after expenses'),
                  value: _money(summary['profit_after_expenses']),
                  tone: (Money.parse(summary['profit_after_expenses']) ?? 0) < 0
                      ? Theme.of(context).colorScheme.error
                      : null,
                  icon: Icons.savings_outlined,
                ),
        ),
      // Profit is worked out after returns, so the reader is told of them.
      if (cameBack > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(tr('Came back: {amount}', {'amount': _money(cameBack)})),
        ),
      if (discounts > 0)
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 0),
          child: Text(tr('Discounts given: {amount}', {'amount': _money(discounts)})),
        ),
      if (methods.isNotEmpty) ...[
        SectionTitle(tr('How they paid')),
        TileGroup(children: [
          for (final row in methods)
            ListTile(
              dense: true,
              title: Text(tr(_paymentMethods[row['method']] ??
                  '${row['method']}'.replaceAll('_', ' '))),
              trailing: Text(_money(row['total'])),
            ),
        ]),
      ],
      if (days.length > 1) ...[
        SectionTitle(tr('Day by day')),
        TileGroup(children: [
          for (final row in days)
            ListTile(
              dense: true,
              title: Text(Money.date(row['date'])),
              subtitle: Text(countOf((row['sale_count'] as num).toInt(), 'sale')),
              trailing: Text(_money(row['total'])),
            ),
        ]),
      ],
    ];
  }

  List<Widget> _productsPart(BuildContext context) {
    final report = _products;
    if (report == null) return const [];
    final rows = (report['products'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    if (rows.isEmpty) return const [];
    return [
      SectionTitle(tr('Sold the most')),
      TileGroup(children: [
        for (final (index, row) in rows.indexed)
          ListTile(
            dense: true,
            leading: CircleAvatar(radius: 14, child: Text('${index + 1}')),
            title: Text(row['name'] as String? ?? ''),
            subtitle: Text(tr('{count} sold', {'count': Money.quantity(row['quantity_sold'])})),
            trailing: Text(_money(row['revenue'])),
          ),
      ]),
    ];
  }

  List<Widget> _stockPart(BuildContext context) {
    final report = _stock;
    if (report == null) return const [];
    final atCost = report['value_at_cost'];
    final low = (report['low_stock_count'] as num?)?.toInt() ?? 0;
    return [
      SectionTitle(tr('Stock now')),
      _pair(
        StatTile(
          key: const Key('reportStockValue'),
          label: atCost == null ? tr('Worth, at selling price') : tr('Worth, at cost'),
          value: _money(atCost ?? report['potential_sales_value']),
          note: countOf((report['product_count'] as num?)?.toInt() ?? 0, 'product'),
          icon: Icons.inventory_2_outlined,
        ),
        StatTile(
          label: tr('Running low'),
          value: '$low',
          note: tr('tap to see them'),
          icon: Icons.warning_amber_outlined,
          tone: low > 0 ? context.palette.warn : null,
          onTap: () => Navigator.of(context).pushNamed('/stock/low'),
        ),
      ),
    ];
  }

  List<Widget> _creditPart(BuildContext context) {
    final report = _credit;
    if (report == null) return const [];
    final summary = Map<String, dynamic>.from(report['summary'] as Map);
    final overdue = Money.parse(summary['overdue']) ?? 0;
    return [
      SectionTitle(tr('Customers owe')),
      _pair(
        StatTile(
          key: const Key('reportOwed'),
          label: tr('Owed to you'),
          value: _money(summary['total_outstanding']),
          note: countOf((summary['party_count'] as num?)?.toInt() ?? 0, 'customer'),
          icon: Icons.account_balance_wallet_outlined,
          onTap: () => Navigator.of(context).pushNamed('/credit'),
        ),
        StatTile(
          label: tr('Late'),
          value: _money(overdue),
          note: tr('Due in 7 days: {amount}', {'amount': _money(summary['due_within_7_days'])}),
          icon: Icons.schedule,
          tone: overdue > 0 ? Theme.of(context).colorScheme.error : null,
        ),
      ),
    ];
  }
}
