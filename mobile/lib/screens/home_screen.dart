import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../models/stock.dart';
import '../widgets/common.dart';
import '../widgets/getting_started.dart';
import 'sales_history_screen.dart';
import 'stock_product_screen.dart';
import '../l10n/strings.dart';

/// Today's figures and what needs attention.
///
/// With no connection it shows what it can from the device and says so, rather
/// than showing a spinner or, worse, stale numbers presented as current.
class HomeScreen extends StatefulWidget {
  const HomeScreen({super.key});

  @override
  State<HomeScreen> createState() => _HomeScreenState();
}

class _HomeScreenState extends State<HomeScreen> {
  Map<String, dynamic>? _dashboard;
  bool _loading = true;
  bool _offline = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  /// Whether the guide had something left to do while this screen has been
  /// up, so finishing the last step says so instead of just vanishing.
  bool _guideHadWork = false;

  /// A shop opened on this phone a moment ago is greeted once: what it was
  /// given to start with, and what to do first.
  ///
  /// Only once Home is the screen on top.  The new shop's Home is built
  /// while the sign-up form is still closing over it, and a welcome opened
  /// then would close with the form.
  void _welcome() {
    if (!mounted) return;
    final state = AppScope.of(context);
    if (!state.justOpenedShop) return;
    if (!(ModalRoute.of(context)?.isCurrent ?? true)) return;
    state.justOpenedShop = false;
    showWelcome(context);
  }

  /// The figures as they were when last fetched, and how many sales were
  /// still waiting to be sent then.
  int? _loadedVersion;
  int _pendingSeen = 0;
  Future<void>? _inFlight;

  /// Whether Home was the screen on top when last asked.
  bool? _wasOnTop;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    final pending = state.sync.pendingCount;
    // Home stays alive behind the other tabs, so a sale at the till, a
    // delivery, or sales sent after a spell offline would otherwise leave
    // this morning's figures here: fetch them again when they move.
    final moved = _loadedVersion != null && state.dataVersion != _loadedVersion;
    final sent = pending < _pendingSeen;
    _pendingSeen = pending;
    if (moved || sent) _load();
    // Asking whether Home is on top also asks to hear when that changes:
    // the welcome waits for the sign-up form to close.
    final onTop = ModalRoute.of(context)?.isCurrent ?? true;
    if (state.justOpenedShop && onTop) {
      WidgetsBinding.instance.addPostFrameCallback((_) => _welcome());
    }
    // Coming back to Home from a screen opened over it — a credit payment
    // taken, a worker added — is coming back to figures that may have
    // moved: "customers owe you" still said what the customer had just
    // paid, and the guide still asked for the worker just added.
    if (onTop && _wasOnTop == false) _load();
    _wasOnTop = onTop;
  }

  /// One fetch at a time; asking again while one is on its way waits for it,
  /// and figures that moved meanwhile are fetched once more after.
  Future<void> _load() => _inFlight ??= _fetch().whenComplete(() {
        _inFlight = null;
        if (mounted && AppScope.of(context).dataVersion != _loadedVersion) {
          _load();
        }
      });

  Future<void> _fetch() async {
    final state = AppScope.of(context);
    _loadedVersion = state.dataVersion;
    try {
      final dynamic data = await state.api.get('/dashboard');
      if (!mounted) return;
      setState(() {
        _dashboard = Map<String, dynamic>.from(data as Map);
        _offline = false;
        _loading = false;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _offline = exception.isNetworkError;
        _loading = false;
      });
    }
  }

  /// One line for each kind of thing waiting, each opening where it is
  /// dealt with.  Nothing at all when nothing waits: an empty "to do" is
  /// one more thing to read.
  Widget _updateNudge(BuildContext context, AppState state) {
    final link = state.update.downloadUrl;
    return TileGroup(
      dividerIndent: 70,
      children: [
        ListTile(
          key: const Key('updateNudge'),
          leading: IconBadge(Icons.system_update_rounded,
              colour: Theme.of(context).colorScheme.primary),
          title: Text(tr('A new version of Suqe is ready')),
          subtitle: Text(link == null
              ? tr('Ask Suqe support for the new one.')
              : tr('Get it when you have a moment.')),
          onTap: link == null
              ? null
              : () => launchUrl(Uri.parse(link), mode: LaunchMode.externalApplication),
          trailing: IconButton(
            key: const Key('dismissUpdate'),
            tooltip: tr('Not now'),
            icon: const Icon(Icons.close),
            onPressed: state.dismissUpdate,
          ),
        ),
      ],
    );
  }

  /// How many of today's items are still to be counted at the branch this
  /// phone sells from: 0 where nobody has begun, null where nothing waits.
  ///
  /// The server names only the branches where this person counts them, and
  /// before the evening nobody is reminded to begin.
  int? _fiveLeft(AppState state) {
    final here = state.hasManyBranches ? state.tillBranch?.id : null;
    final row = ((_dashboard?['to_count'] as List<dynamic>?) ?? const [])
        .cast<Map<dynamic, dynamic>>()
        .where((row) => here == null || row['branch_id'] == here)
        .firstOrNull;
    if (row == null) return null;
    if (row['is_started'] == true) return (row['left'] as num?)?.toInt() ?? 0;
    return DateTime.now().hour >= _evening ? 0 : null;
  }

  /// The hour from which a shop begins to close its day.
  static const _evening = 17;

  List<Widget> _waiting(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    final navigator = Navigator.of(context);
    final rows = <Widget>[];

    void line(
      Key key,
      IconData icon,
      Color colour,
      String title,
      String? subtitle,
      String route,
    ) {
      rows.add(ListTile(
        key: key,
        leading: IconBadge(icon, colour: colour),
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => navigator.pushNamed(route),
      ));
    }

    final palette = context.palette;

    final orders = state.shopOrdersWaiting;
    final slips = state.shopSlipsToCheck;
    if (orders > 0) {
      line(
        const Key('homeOrders'),
        Icons.storefront_outlined,
        palette.warn,
        orders == 1
            ? tr('1 online order needs you')
            : tr('{count} online orders need you', {'count': orders}),
        slips > 0
            ? (slips == 1
                ? tr('1 customer says they have paid')
                : tr('{count} customers say they have paid', {'count': slips}))
            : null,
        '/shop',
      );
    }
    if (state.shopQuestions > 0) {
      line(
        const Key('homeQuestions'),
        Icons.help_outline,
        palette.info,
        tr('{questions} from customers',
            {'questions': countOf(state.shopQuestions, 'question')}),
        null,
        '/shop',
      );
    }
    if (state.transfersNeedingMe > 0) {
      line(
        const Key('homeTransfers'),
        Icons.move_down_outlined,
        theme.colorScheme.primary,
        tr('{transfers} to answer',
            {'transfers': countOf(state.transfersNeedingMe, 'stock transfer')}),
        null,
        '/stock/transfers',
      );
    }
    // What was bought at a new cost, and still sells at the old price.
    final prices = _dashboard?['prices'] as Map<dynamic, dynamic>?;
    final atLoss = (prices?['loss'] as num?)?.toInt() ?? 0;
    final toLookAt = atLoss + ((prices?['less'] as num?)?.toInt() ?? 0);
    if (toLookAt > 0) {
      line(
        const Key('homePrices'),
        Icons.price_change_outlined,
        atLoss > 0 ? palette.bad : palette.warn,
        toLookAt == 1
            ? tr('1 price to look at')
            : tr('{count} prices to look at', {'count': toLookAt}),
        atLoss == 0
            ? tr('You earn much less than before.')
            : toLookAt == 1
                ? tr('It earns you nothing.')
                : atLoss == 1
                    ? tr('1 of them earns you nothing.')
                    : tr('{count} of them earn you nothing.', {'count': atLoss}),
        '/prices',
      );
    }
    final left = _fiveLeft(state);
    if (left != null) {
      line(
        const Key('homeFiveItems'),
        Icons.looks_5_outlined,
        palette.good,
        tr('Count five items'),
        left == 0
            ? tr('Two minutes a day. The app picks them.')
            : tr('{items} left to count', {'items': countOf(left, 'item')}),
        '/stock/five',
      );
    }
    if (rows.isEmpty) return const [];
    return [
      SectionTitle(tr('Waiting for you')),
      TileGroup(dividerIndent: 70, children: rows),
    ];
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final session = state.session;
    final currency = session?.currency ?? 'ETB';
    final today = _dashboard?['today'] as Map<String, dynamic>?;
    final receivables = _dashboard?['receivables'] as Map<String, dynamic>?;
    final payables = _dashboard?['payables'] as Map<String, dynamic>?;
    // Only when there is something owed: a shop that pays on the spot has
    // no use for a tile saying it owes nothing.
    final owesSuppliers =
        payables != null && (Money.parse(payables['total_outstanding']) ?? 0) > 0;
    final lowStock = (_dashboard?['low_stock'] as List<dynamic>?) ?? const [];
    final maySeeSales = session?.can('sale:view') ?? false;
    final maySeeStock = session?.can('stock:view') ?? false;
    // Only once the server has said what is done: guessing from the phone
    // alone would tell a shop open for years to make its first sale.
    final setup = _dashboard?['setup'] as List<dynamic>?;
    final guideWork = setup != null && guideHasWork(state, setup);
    if (guideWork) _guideHadWork = true;
    final showGuide = setup != null &&
        !state.guideHidden &&
        (session?.can('business:manage') ?? false) &&
        (guideWork || _guideHadWork);

    return RefreshIndicator(
      onRefresh: () async {
        await state.refresh();
        await _load();
      },
      child: ListView(
        padding: const EdgeInsets.only(bottom: 24),
        children: [
          // Who and where, and how today is going, in one place at the top.
          _hero(context, state, today, currency, maySeeSales),
          // A new shop's next step, straight under the greeting: until the
          // basics are in, nothing else on this screen means much.
          if (showGuide) GettingStartedCard(setup: setup),
          // A newer app is out; this one still works, so a word and no more.
          if (state.update.nudge) _updateNudge(context, state),
          // What is waiting on whoever holds the phone, straight after: the
          // figures say how the day went, this says what to do next.
          ..._waiting(context, state),
          if (_loading)
            const SizedBox.shrink()
          else if (_offline && _dashboard == null)
            EmptyState(
              icon: Icons.cloud_off,
              title: tr('Today\'s figures need a connection'),
              message:
                  tr('You can still record sales and look up stock. Figures update when you are back online.'),
            )
          else ...[
            if (receivables != null) ...[
              SectionTitle(
                tr('Money owed'),
                trailing: TextButton(
                  onPressed: () => Navigator.of(context).pushNamed('/credit'),
                  child: Text(tr('See all')),
                ),
              ),
              _grid(context, [
                StatTile(
                  icon: Icons.account_balance_wallet_outlined,
                  label: tr('Customers owe you'),
                  value: Money.format(receivables['total_outstanding'],
                      currency: currency),
                  note: owedBy(receivables),
                  onTap: () => Navigator.of(context).pushNamed('/credit'),
                ),
                StatTile(
                  icon: Icons.schedule_rounded,
                  accent: (Money.parse(receivables['overdue']) ?? 0) > 0
                      ? Theme.of(context).colorScheme.error
                      : context.palette.muted,
                  label: tr('Overdue'),
                  value: Money.format(receivables['overdue'], currency: currency),
                  tone: (Money.parse(receivables['overdue']) ?? 0) > 0
                      ? Theme.of(context).colorScheme.error
                      : null,
                  onTap: () => Navigator.of(context).pushNamed('/credit'),
                ),
                // The other side of the same book: deliveries taken on
                // credit, which the phone can now record and so has to be
                // able to show.
                if (owesSuppliers)
                  StatTile(
                    key: const Key('homePayables'),
                    icon: Icons.local_shipping_outlined,
                    accent: context.palette.warn,
                    label: tr('You owe suppliers'),
                    value: Money.format(payables['total_outstanding'],
                        currency: currency),
                    note: owedBy(payables, toSuppliers: true),
                    onTap: () =>
                        Navigator.of(context).pushNamed('/credit/payables'),
                  ),
              ]),
            ],
            SectionTitle(
              tr('Low stock'),
              trailing: lowStock.isEmpty || !maySeeStock
                  ? null
                  : TextButton(
                      onPressed: () =>
                          Navigator.of(context).pushNamed('/stock/low'),
                      child: Text(tr('See all')),
                    ),
            ),
            if (lowStock.isEmpty)
              TileGroup(
                children: [
                  ListTile(
                    leading: IconBadge(
                      Icons.check_rounded,
                      colour: context.palette.good,
                    ),
                    title: Text(tr('Nothing needs restocking right now.')),
                  ),
                ],
              )
            else
              // The same product can be short at one branch and fine at
              // another; without the branch they read as the same row twice.
              // The worst few, not the whole list: the list has a screen of
              // its own, and five rows here leave the rest of today in
              // sight.
              TileGroup(
                dividerIndent: 70,
                children: lowStock.take(5).map((item) {
                final row = Map<String, dynamic>.from(item as Map);
                final branch = row['branch_name'] as String?;
                final productId = row['product_id'] as String?;
                final unit = state.products
                    .where((p) => p.id == productId)
                    .map((p) => unitLabel(p.unitOfMeasure))
                    .firstOrNull;
                final severity = row['severity'] as String? ?? '';
                return ListTile(
                  leading: IconBadge(
                    Icons.inventory_2_outlined,
                    colour: EstockTheme.statusColour(
                      severity,
                      Theme.of(context).colorScheme,
                    ),
                  ),
                  title: Text(row['name'] as String? ?? ''),
                  subtitle: Text(
                    [
                      if (state.hasManyBranches && branch != null) branch,
                      tr('{quantity} {unit} left', {
                        'quantity': Money.quantity(row['quantity']),
                        'unit': unit ?? '',
                      }).replaceAll('  ', ' '),
                    ].join(' · '),
                  ),
                  trailing: StatusChip(
                    status: row['severity'] as String? ?? '',
                    label: stockLabel(row['severity'] as String? ?? ''),
                  ),
                  // A short shelf opens the product: where the rest of it
                  // is, and what can be done about it.
                  onTap: productId == null || !maySeeStock
                      ? null
                      : () => Navigator.of(context).push<void>(
                            MaterialPageRoute(
                              builder: (_) => StockProductScreen(
                                productId: productId,
                                branchId: state.hasManyBranches
                                    ? row['branch_id'] as String?
                                    : null,
                              ),
                            ),
                          ),
                );
              }).toList(),
              ),
          ],
        ],
      ),
    );
  }

  /// The top of the screen: a greeting, whose shop it is, and today's
  /// takings large enough to read from across the counter, with the
  /// three figures that explain them underneath. Opens today's sales.
  Widget _hero(
    BuildContext context,
    AppState state,
    Map<String, dynamic>? today,
    String currency,
    bool maySeeSales,
  ) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final session = state.session;
    final firstName = (session?.fullName ?? '').trim().split(' ').first;
    final hour = DateTime.now().hour;
    final greeting = hour < 12
        ? tr('Good morning')
        : hour < 17
            ? tr('Good afternoon')
            : tr('Good evening');
    final soft = Colors.white.withValues(alpha: 0.78);

    Widget figure(String value, String label, {int flex = 7}) => Expanded(
          flex: flex,
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 9),
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.13),
              borderRadius: BorderRadius.circular(14),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(
                    value,
                    // One line, said outright: the row asks each box how
                    // tall it wants to be, and a sum too long for its box
                    // answered for two lines although it is drawn smaller,
                    // on one.
                    maxLines: 1,
                    softWrap: false,
                    style: theme.textTheme.titleMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontFeatures: EstockTheme.figures,
                    ),
                  ),
                ),
                // Two lines if need be: a cut-off word ("የተሸጡ ዕቃ…") is
                // harder to read than a taller box.
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(color: soft),
                ),
              ],
            ),
          ),
        );

    final figures = today == null
        ? const <Widget>[]
        : [
            figure('${today['sale_count'] ?? 0}', tr('sales made')),
            figure(Money.quantity(today['items_sold']), tr('items sold')),
            // A sum of money is longer than a count, and in a box the width
            // of the other two it was drawn much smaller than they were to
            // fit.  It has a little more of the row: as much as the counts
            // can give up and still say "sales made" on one line.
            if (today['gross_profit'] != null)
              figure(
                Money.format(today['gross_profit'], currency: currency),
                tr('profit'),
                flex: 8,
              ),
          ];

    return Container(
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.heroStart, palette.heroEnd],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: palette.heroEnd.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(24),
          onTap: today != null && maySeeSales ? () => _openSales(context) : null,
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 18, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  firstName.isEmpty
                      ? greeting
                      : tr('{greeting}, {name}',
                          {'greeting': greeting, 'name': firstName}),
                  style: theme.textTheme.labelMedium?.copyWith(color: soft),
                ),
                const SizedBox(height: 2),
                Text(
                  session?.tenantName ?? tr('Suqe'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.titleLarge?.copyWith(color: Colors.white),
                ),
                Text(
                  tr('Today, {date}', {'date': Money.date(DateTime.now())}),
                  style: theme.textTheme.bodySmall?.copyWith(color: soft),
                ),
                if (today != null) ...[
                  const SizedBox(height: 18),
                  Text(
                    tr('SALES TODAY'),
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: soft,
                      letterSpacing: 0.8,
                    ),
                  ),
                  FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: Alignment.centerLeft,
                    child: Text(
                      Money.format(today['net_sales'], currency: currency),
                      style: theme.textTheme.displaySmall?.copyWith(
                        color: Colors.white,
                        fontFeatures: EstockTheme.figures,
                      ),
                    ),
                  ),
                  const SizedBox(height: 14),
                  // As tall as the tallest: a name that takes two lines
                  // ("የተሸጡ ዕቃዎች") made its box taller than the two beside it.
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (var i = 0; i < figures.length; i++) ...[
                          if (i > 0) const SizedBox(width: 8),
                          figures[i],
                        ],
                      ],
                    ),
                  ),
                ] else if (_loading) ...[
                  const SizedBox(height: 18),
                  const SizedBox(
                    width: 22,
                    height: 22,
                    child: CircularProgressIndicator(
                      strokeWidth: 2.4,
                      color: Colors.white,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _openSales(BuildContext context) => Navigator.of(context).push<void>(
        MaterialPageRoute(builder: (_) => const SalesHistoryScreen()),
      );

  /// Two tiles to a row on a phone, four on a tablet, each row as tall as
  /// its tallest tile so the cards line up.
  Widget _grid(BuildContext context, List<Widget> tiles) {
    final columns = MediaQuery.sizeOf(context).width > 624 ? 4 : 2;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 11),
      child: Column(
        children: [
          for (var i = 0; i < tiles.length; i += columns)
            IntrinsicHeight(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  for (var j = i; j < i + columns; j++)
                    Expanded(
                      child: j < tiles.length ? tiles[j] : const SizedBox.shrink(),
                    ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

/// Who the money is owed by, in people where the server says how many and
/// in sales where it does not.
///
/// It used to read "6 balance(s)": a count of rows, with the plural left
/// for the reader to work out.  Three unpaid sales to one customer are one
/// person to chase.
String owedBy(Map<String, dynamic> summary, {bool toSuppliers = false}) {
  final people = (summary['party_count'] as num?)?.toInt() ?? 0;
  final sales = (summary['transaction_count'] as num?)?.toInt() ?? 0;
  if (toSuppliers) {
    if (people > 0) {
      return people == 1
          ? tr('to 1 supplier')
          : tr('to {count} suppliers', {'count': people});
    }
    return sales == 1
        ? tr('1 unpaid delivery')
        : tr('{count} unpaid deliveries', {'count': sales});
  }
  if (people > 0) {
    return people == 1
        ? tr('from 1 customer')
        : tr('from {count} customers', {'count': people});
  }
  return sales == 1
      ? tr('1 unpaid sale')
      : tr('{count} unpaid sales', {'count': sales});
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
