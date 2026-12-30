import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/money.dart';
import '../models/product.dart';
import '../models/session.dart';
import '../models/stock.dart';
import '../widgets/common.dart';
import 'five_items_screen.dart' show mayCountFive;
import 'stock_product_screen.dart';
import '../l10n/strings.dart';

/// What is on the shelves, branch by branch.
///
/// The one question this screen exists to answer is "how many have we got",
/// asked on the shop floor with a customer waiting — so it is served from the
/// device, it is one tap from the bottom bar, and the figure is the largest
/// thing on the row.
///
/// For a shop with one branch that is all it is.  For a shop with several,
/// the figure has to say *which* branch, or it is worse than no figure at
/// all: 114 across the business is no comfort to the branch holding none of
/// them.  The chips pick the branch; tapping a product says where the rest
/// of it is.
/// Everything on this tab that changes stock, behind one button with a
/// word on it.
///
/// There used to be two icons here — a lorry and a checklist — which told
/// somebody who had never seen the app nothing at all, and there was no way
/// in to the two commonest things that happen to a shelf: a delivery
/// arriving, and something breaking.  One labelled button costs no more
/// room than the icons did, and what it opens says each job in the words
/// somebody would use for it.
List<Widget> stockTabActions(BuildContext context, AppState state) {
  final session = state.session;
  if (session == null) return const [];
  if (_stockJobs(state).isEmpty) return const [];
  return [
    Padding(
      padding: const EdgeInsets.only(right: 8),
      child: TextButton.icon(
        key: const Key('updateStock'),
        onPressed: () => showStockJobs(context, state),
        // No badge: what is waiting is said as a sentence above the list,
        // and a number on a plus sign says nothing the sentence does not.
        icon: const Icon(Icons.add_circle_outline),
        label: Text(tr('Update stock')),
      ),
    ),
  ];
}

/// One thing that can happen to stock, as the menu offers it.
class _StockJob {
  const _StockJob(this.icon, this.title, this.explain, this.route, {this.badge = 0});

  final IconData icon;
  final String title;
  final String explain;
  final String route;
  final int badge;
}

/// The jobs this user may do, in the order they tend to happen.
List<_StockJob> _stockJobs(AppState state) {
  final session = state.session;
  if (session == null) return const [];
  final many = state.branches.length > 1;
  return [
    if (session.can('purchase:create') && session.can('stock:receive'))
      const _StockJob(
        Icons.inventory_outlined,
        'New purchase',
        'What you bought, and what it cost',
        '/stock/receive',
      ),
    if (session.can('stock:adjust'))
      const _StockJob(
        Icons.fact_check_outlined,
        'Count a shelf',
        'Write down what is really there',
        '/stock/count',
      ),
    if (session.can('stock:adjust') && mayCountFive(session))
      const _StockJob(
        Icons.looks_5_outlined,
        'Count five items',
        'Two minutes a day. The app picks them.',
        '/stock/five',
      ),
    if (session.can('stock:adjust'))
      const _StockJob(
        Icons.report_gmailerrorred_outlined,
        'Something broke or went missing',
        'Take it off the books, with a reason',
        '/stock/adjust',
      ),
    if (session.can('stock:transfer') && many)
      _StockJob(
        Icons.local_shipping_outlined,
        'Move between branches',
        'Ask another branch, or take up what is waiting',
        '/stock/transfers',
        badge: state.transfersNeedingMe,
      ),
    if (session.can('product:manage'))
      const _StockJob(
        Icons.add_box_outlined,
        'Start selling something new',
        'Add a product you do not have yet',
        '/products/new',
      ),
  ];
}

/// The menu itself: what happened, in words.
Future<void> showStockJobs(BuildContext context, AppState state) {
  final jobs = _stockJobs(state);
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // As high as its list: held to half a small screen, the last jobs would be
    // out of sight, with nothing to say that they are there.
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      return SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(tr('What happened?'), style: theme.textTheme.titleMedium),
            ),
            Flexible(
              child: ListView(
                shrinkWrap: true,
                children: [
                  for (final job in jobs)
                    ListTile(
                      leading: CircleAvatar(
                        backgroundColor: theme.colorScheme.secondaryContainer,
                        foregroundColor:
                            theme.colorScheme.onSecondaryContainer,
                        child: Icon(job.icon),
                      ),
                      title: Text(tr(job.title)),
                      subtitle: Text(tr(job.explain)),
                      trailing: job.badge > 0
                          ? Badge.count(count: job.badge)
                          : const Icon(Icons.chevron_right),
                      onTap: () {
                        Navigator.of(sheet).pop();
                        Navigator.of(context).pushNamed(job.route);
                      },
                    ),
                ],
              ),
            ),
            const SizedBox(height: 8),
          ],
        ),
      );
    },
  );
}

/// The orders a stock list can be put in.
///
/// Column and direction as one choice, not two: "fewest here" is a thing
/// somebody wants, where "quantity, ascending" is two things they have to
/// assemble.  By category is an order too — ask for the rows that way and a
/// category's products arrive together, which is all grouping is.
enum _Order {
  name('A–Z'),
  urgent('Most urgent'),
  fewest('Fewest here'),
  most('Most here'),
  category('By category');

  const _Order(this.label);
  final String label;
}

/// How much each status is worth worrying about, so "most urgent" is one
/// obvious order rather than the alphabet's opinion of the words.
const _urgency = {'out_of_stock': 0, 'critical': 1, 'warning': 2, 'ok': 3};

class StockScreen extends StatefulWidget {
  const StockScreen({super.key, this.lowOnly = false});

  /// Opened to answer "what needs restocking", so it starts narrowed.
  final bool lowOnly;

  @override
  State<StockScreen> createState() => _StockScreenState();
}

class _StockScreenState extends State<StockScreen> {
  final _search = TextEditingController();
  late bool _lowOnly = widget.lowOnly;
  _Order _order = _Order.name;

  /// Null means every category.  Held by name: the catalogue on the device
  /// knows a product's category by name and nothing here needs its id.
  String? _category;

  /// Null means every branch together.  A user assigned to one branch starts
  /// on it: that is the shelf they are standing in front of.
  String? _branchId;
  bool _pickedABranch = false;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final branches = state.branches;
    final many = branches.length > 1;

    // Settled once, from the branches the user can see, and theirs to change
    // after that.
    if (!_pickedABranch && !many) {
      _branchId = branches.length == 1 ? branches.first.id : null;
    }

    final products = _visible(state);
    final rows = _rows(products);

    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 8, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    hintText: tr('Search stock'),
                    prefixIcon: Icon(Icons.search),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ),
              _sortAndFilter(context),
            ],
          ),
        ),
        _filters(context, branches, many),
        _transferPrompt(context, state),
        _countPrompt(context, state),
        Expanded(
          child: products.isEmpty
              ? _empty(state)
              : RefreshIndicator(
                  onRefresh: state.refresh,
                  child: ListView.builder(
                    // One past the rows: the last says how fresh the figures
                    // above it are, which matters most offline.
                    itemCount: rows.length + 1,
                    itemBuilder: (context, index) {
                      if (index == rows.length) return _freshness(context, state);
                      final row = rows[index];
                      if (row is! Product) return _heading(context, row as String);
                      // Products between two headings read as one group.
                      return GroupedRow(
                        first: index == 0 || rows[index - 1] is! Product,
                        last: index == rows.length - 1 || rows[index + 1] is! Product,
                        dividerIndent: 72,
                        child: _row(context, state, row),
                      );
                    },
                  ),
                ),
        ),
      ],
    );
  }

  /// Products matching the search and the filters, in the chosen order.
  List<Product> _visible(AppState state) {
    var products =
        state.search(_search.text).where((product) => product.trackStock).toList();
    if (_lowOnly) {
      products = products.where((product) => _status(state, product) != 'ok').toList();
    }
    if (_category != null) {
      products =
          products.where((product) => product.categoryName == _category).toList();
    }
    // Alphabetical first, then stable-sorted by the chosen column, so the
    // products under one heading never read backwards.
    products.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    switch (_order) {
      case _Order.name:
        break;
      case _Order.urgent:
        products = _stableBy(products, (p) => _urgency[_status(state, p)] ?? 9);
      case _Order.fewest:
        products = _stableBy(products, (p) => _held(state, p).$1 ?? 0);
      case _Order.most:
        products = _stableBy(products, (p) => -(_held(state, p).$1 ?? 0));
      case _Order.category:
        // Uncategorised last: not a heading anybody wants at the top.
        products = _stableBy(products, (p) => p.categoryName?.toLowerCase() ?? '\uffff');
    }
    return products;
  }

  /// Sorted by one key, keeping the order of anything that ties.
  List<T> _stableBy<T, K extends Comparable<Object>>(
    List<T> items,
    K Function(T) key,
  ) {
    final keyed = [
      for (var i = 0; i < items.length; i++) (key(items[i]), i, items[i]),
    ];
    keyed.sort((a, b) {
      final by = a.$1.compareTo(b.$1);
      return by != 0 ? by : a.$2.compareTo(b.$2);
    });
    return [for (final entry in keyed) entry.$3];
  }

  /// The list as it is drawn: a heading before each run of one category,
  /// and nothing extra in any other order.
  List<Object> _rows(List<Product> products) {
    if (_order != _Order.category) return products;
    final rows = <Object>[];
    String? last;
    for (final product in products) {
      final heading = product.categoryName ?? tr('No category');
      if (heading != last) {
        rows.add(heading);
        last = heading;
      }
      rows.add(product);
    }
    return rows;
  }

  /// What this product is worth worrying about, at the branch in view.
  String _status(AppState state, Product product) {
    if (!state.branchStock.isEmpty) {
      return state.branchStock.statusFor(product.id, _branchId);
    }
    return product.stockStatus ?? 'ok';
  }

  /// How many of it are here, and how many are elsewhere.
  (double?, double) _held(AppState state, Product product) {
    final spread = state.branchStock.forProduct(product.id);
    if (spread == null) {
      // No branch picture yet: the catalogue's own figure is the business's.
      return (Money.parse(product.quantityOnHand), 0);
    }
    final here = spread.at(_branchId);
    return (here, _branchId == null ? 0 : spread.total - here);
  }

  Widget _filters(BuildContext context, List<Branch> branches, bool many) {
    return SizedBox(
      // Tall enough for a chip's 48-pixel tap target, whatever the chip
      // itself looks like.
      height: 52,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        children: [
          FilterChip(
            label: Text(tr('Needs restocking')),
            selected: _lowOnly,
            onSelected: (value) => setState(() => _lowOnly = value),
          ),
          if (many) ...[
            const VerticalDivider(width: 17, indent: 10, endIndent: 10),
            _branchChip(label: tr('All branches'), id: null),
            for (final branch in branches)
              _branchChip(label: branch.name, id: branch.id),
          ],
        ],
      ),
    );
  }

  /// Every category the catalogue actually uses, in order.
  List<String> _categories(BuildContext context) {
    final seen = <String>{};
    for (final product in AppScope.of(context).products) {
      final name = product.categoryName;
      if (product.trackStock && name != null && name.isNotEmpty) seen.add(name);
    }
    final all = seen.toList()
      ..sort((a, b) => a.toLowerCase().compareTo(b.toLowerCase()));
    return all;
  }

  /// A heading over the products that share a category.
  Widget _heading(BuildContext context, String label) {
    final theme = Theme.of(context);
    // A label above its group, lined up with the rows' text.
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.fromLTRB(20, 14, 20, 6),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  /// One button for the order and the category, beside the search box.
  ///
  /// Not another chip: the branch chips are the most used control on this
  /// screen and anything placed ahead of them pushes them off the edge of a
  /// phone.  A dot says the list is not in its plain order, so a filter left
  /// on yesterday cannot quietly explain a figure today.
  Widget _sortAndFilter(BuildContext context) {
    final touched = _order != _Order.name || _category != null;
    return IconButton(
      tooltip: tr('Sort and filter'),
      icon: touched
          ? Badge(
              smallSize: 8,
              child: const Icon(Icons.tune),
            )
          : const Icon(Icons.tune),
      onPressed: () => _openSortAndFilter(context),
    );
  }

  void _openSortAndFilter(BuildContext context) {
    final categories = _categories(context);
    showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      builder: (sheet) => StatefulBuilder(
        builder: (sheet, redrawSheet) {
          void change(void Function() apply) {
            redrawSheet(apply);
            setState(apply);
          }

          return SafeArea(
            child: ConstrainedBox(
              // Never more than most of the screen, so the list behind it is
              // still there to come back to.
              constraints: BoxConstraints(
                maxHeight: MediaQuery.of(sheet).size.height * 0.8,
              ),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  // The choices scroll; the way out does not go with them.
                  Flexible(
                    child: ListView(
                      shrinkWrap: true,
                      children: [
                        _sheetHeading(sheet, tr('Order|sort')),
                        for (final order in _Order.values)
                          RadioListTile<_Order>(
                            value: order,
                            groupValue: _order,
                            dense: true,
                            title: Text(tr(order.label)),
                            onChanged: (picked) =>
                                change(() => _order = picked ?? _order),
                          ),
                        if (categories.isNotEmpty) ...[
                          const Divider(height: 1),
                          _sheetHeading(sheet, tr('Category')),
                          for (final name in <String?>[null, ...categories])
                            RadioListTile<String?>(
                              value: name,
                              groupValue: _category,
                              dense: true,
                              title: Text(name ?? tr('Any category')),
                              onChanged: (picked) =>
                                  change(() => _category = picked),
                            ),
                        ],
                      ],
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 8, 16, 16),
                    child: SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () => Navigator.of(sheet).pop(),
                        child: Text(tr('Done')),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }

  Widget _sheetHeading(BuildContext context, String label) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 4),
      child: Text(
        label.toUpperCase(),
        style: theme.textTheme.labelSmall?.copyWith(
          fontWeight: FontWeight.w700,
          letterSpacing: 0.6,
          color: theme.colorScheme.onSurfaceVariant,
        ),
      ),
    );
  }

  Widget _branchChip({required String label, required String? id}) {
    return Padding(
      padding: const EdgeInsets.only(right: 6),
      child: ChoiceChip(
        label: Text(label),
        showCheckmark: false,
        selected: _branchId == id,
        onSelected: (_) => setState(() {
          _branchId = id;
          _pickedABranch = true;
        }),
      ),
    );
  }

  /// Stock waiting on this user, said as a sentence.
  ///
  /// It was a number on a lorry in the corner of the screen, which is a
  /// badge on a riddle.  Something that needs doing should say what it is.
  Widget _transferPrompt(BuildContext context, AppState state) {
    final waiting = state.transfersNeedingMe;
    if (waiting == 0) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          key: const Key('transferPrompt'),
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context).pushNamed('/stock/transfers'),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.local_shipping_outlined,
                    color: theme.colorScheme.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    waiting == 1
                        ? tr('One move between branches is waiting for you')
                        : tr('{count} moves between branches are waiting for you',
                            {'count': waiting}),
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w600,
                      color: theme.colorScheme.onSecondaryContainer,
                    ),
                  ),
                ),
                Icon(Icons.chevron_right,
                    color: theme.colorScheme.onSecondaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }

  /// A branch with nothing recorded is not an empty branch — it is a branch
  /// nobody has counted.  Saying so is the difference between the two.
  Widget _countPrompt(BuildContext context, AppState state) {
    final session = state.session;
    if (session == null || !session.can('stock:adjust')) {
      return const SizedBox.shrink();
    }
    final waiting = state.branchesToCount;
    if (waiting.isEmpty) return const SizedBox.shrink();
    final first = waiting.first;
    final theme = Theme.of(context);

    return Padding(
      padding: const EdgeInsets.fromLTRB(12, 4, 12, 0),
      child: Material(
        color: theme.colorScheme.secondaryContainer,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => Navigator.of(context)
              .pushNamed('/stock/count', arguments: first.branchId),
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Icon(Icons.fact_check_outlined,
                    color: theme.colorScheme.onSecondaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        waiting.length == 1
                            ? tr('{branch} has nothing recorded',
                                {'branch': first.branchName})
                            : tr('{count} branches have nothing recorded',
                                {'count': waiting.length}),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodyMedium?.copyWith(
                          fontWeight: FontWeight.w600,
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                      Text(
                        tr('Count what is on the shelves'),
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: theme.colorScheme.onSecondaryContainer,
                        ),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right,
                    color: theme.colorScheme.onSecondaryContainer),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _row(BuildContext context, AppState state, Product product) {
    final theme = Theme.of(context);
    final (here, elsewhere) = _held(state, product);
    final status = _status(state, product);
    final short = _short(state, product);

    return ListTile(
      // The product's own page: where it is, what can be done about it,
      // and what has happened to it.
      onTap: () => Navigator.of(context).push<void>(
        MaterialPageRoute(
          builder: (_) => StockProductScreen(
            productId: product.id,
            branchId: _branchId,
          ),
        ),
      ),
      leading: Monogram(product.shownName),
      title: Text(product.shownName),
      subtitle: _subtitle(state, product, elsewhere),
      // Shrinks a little rather than spill out of the row, on a phone set
      // to big text.
      trailing: FittedBox(
        fit: BoxFit.scaleDown,
        alignment: Alignment.centerRight,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          crossAxisAlignment: CrossAxisAlignment.end,
          children: [
            Text.rich(
              TextSpan(
                children: [
                  TextSpan(
                    text: Money.quantity(here),
                    style: theme.textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  TextSpan(
                    text: ' ${unitLabel(product.unitOfMeasure)}',
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
              ),
            ),
            // Beside the figure, the chip has to be about the same thing the
            // figure is about.  With every branch in view the figure is the
            // business's own total, and "164 bag — out of stock" beside it
            // reads as a broken app rather than as four empty shelves; so
            // there the chip counts the shelves instead.
            if (status != 'ok')
              StatusChip(
                status: status,
                label: short.isEmpty
                    ? stockLabel(status)
                    : short.length == 1
                        ? tr('1 branch short')
                        : tr('{count} branches short', {'count': short.length}),
              ),
          ],
        ),
      ),
    );
  }

  /// The branches short of this product, worst first — empty unless the
  /// list is showing all of them, and unless there is more than one.
  List<ShortBranch> _short(AppState state, Product product) =>
      _branchId == null && state.branchStock.branches.length > 1
          ? state.branchStock.shortBranches(product.id)
          : const [];

  /// What is worth saying under the name: the emptiest shelf and how
  /// little is on it, which branch has the rest of it, or failing those
  /// what kind of thing it is.
  ///
  /// With every branch in view a figure can be healthy and a shelf still
  /// empty, so the shop to go and look at is the useful thing to say — a
  /// total of 91 across five branches is no help to the one with seven.
  /// The count of the others is on the chip, so it is not repeated here:
  /// one line, naming one shop, is what somebody acts on.
  ///
  /// The category is left out when it is already the answer to the question
  /// — under its own heading, or with the list filtered to it — where it
  /// would be the same word on every row.
  Widget? _subtitle(AppState state, Product product, double elsewhere) {
    final saidAlready = _category != null || _order == _Order.category;
    final worst = _short(state, product).firstOrNull;
    final parts = [
      if (worst != null)
        worst.isEmpty
            ? tr('None left at {branch}', {'branch': worst.name})
            : tr('Down to {quantity} {unit} at {branch}', {
                'quantity': Money.quantity(worst.quantity),
                'unit': unitLabel(product.unitOfMeasure),
                'branch': worst.name,
              }),
      if (elsewhere > 0)
        tr('{quantity} {unit} at other branches', {
          'quantity': Money.quantity(elsewhere),
          'unit': unitLabel(product.unitOfMeasure),
        }),
      if (!saidAlready && product.categoryName != null) product.categoryName!,
    ];
    if (parts.isEmpty) return null;
    return Text(parts.join(' · '));
  }

  Widget _empty(AppState state) {
    if (_category != null) {
      return EmptyState(
        icon: Icons.sell_outlined,
        title: tr('Nothing in {category}', {'category': _category}),
        message: _lowOnly
            ? tr('Nothing in this category needs restocking here.')
            : tr('Pick another category, or clear the filter.'),
      );
    }
    if (_lowOnly) {
      return EmptyState(
        icon: Icons.inventory_2_outlined,
        title: tr('Nothing needs restocking'),
        // "Here" is only true when a branch is in view; with all of them
        // showing, there is no here.
        message: _branchId == null
            ? tr('Every tracked product is above its reorder level at every branch.')
            : tr('Every tracked product is above its reorder level here.'),
      );
    }
    if (_search.text.trim().isNotEmpty) {
      final typed = _search.text.trim();
      // Not finding something is, as often as not, the moment it turns
      // out to be new: so the way to add it is right here, with its name
      // already typed.
      final mayAdd = state.session?.can('product:manage') ?? false;
      return ListView(
        children: [
          EmptyState(
            icon: Icons.search_off,
            title: tr('Nothing matches that'),
            message: mayAdd
                ? tr('Try part of the name — or, if it is new, add it.')
                : tr('Try part of the name, the SKU, or scan the barcode.'),
          ),
          if (mayAdd)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: FilledButton.tonalIcon(
                key: const Key('addFromSearch'),
                onPressed: () => Navigator.of(context)
                    .pushNamed('/products/new', arguments: typed),
                icon: const Icon(Icons.add),
                label: Text(tr('Add “{name}” as a new product', {'name': typed})),
              ),
            ),
        ],
      );
    }
    final mayAdd = state.session?.can('product:manage') ?? false;
    return ListView(
      children: [
        EmptyState(
          icon: Icons.inventory_2_outlined,
          title: tr('No products'),
          message: mayAdd
              ? tr('Add the first thing you sell, and it appears here.')
              : tr('Products appear here once they are added.'),
        ),
        // A new shop's first job, right where it is missing — not behind
        // "Update stock", which does not say that it adds products.
        if (mayAdd)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 24),
            child: FilledButton.icon(
              key: const Key('addFirstProduct'),
              onPressed: () => Navigator.of(context).pushNamed('/products/new'),
              icon: const Icon(Icons.add),
              label: Text(tr('Add your first product')),
            ),
          ),
      ],
    );
  }

  Widget _freshness(BuildContext context, AppState state) {
    if (state.catalogueFetchedAt == null) return const SizedBox(height: 16);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      child: Text(
        tr('Figures from {time}',
            {'time': Money.dateTime(state.catalogueFetchedAt)}),
        textAlign: TextAlign.center,
        style: Theme.of(context).textTheme.bodySmall?.copyWith(
              color: Theme.of(context).colorScheme.onSurfaceVariant,
            ),
      ),
    );
  }
}
