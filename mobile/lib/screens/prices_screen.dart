import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/prices.dart';
import '../models/product.dart';
import '../models/session.dart';
import '../widgets/common.dart';
import '../widgets/guide_link.dart';
import '../widgets/price_card.dart';
import 'purchases_screen.dart' show PurchaseDetailScreen;
import 'raise_prices_screen.dart';

/// Whoever may see what goods cost sees which of them sell too cheaply.
bool seesPrices(UserSession? session) =>
    session != null && session.can('cost:view') && session.can('product:view');

/// What the shop sells too cheaply since it last bought it, each with a
/// better price in one tap; raising many at once; and the last raises, to
/// put back (docs/price-warning.md).
class PricesScreen extends StatefulWidget {
  const PricesScreen({super.key, this.bought});

  /// Opened right after a purchase, on what was bought: these, as the server
  /// said them when it saved it.  Null shows all there is.
  final List<TooCheap>? bought;

  @override
  State<PricesScreen> createState() => _PricesScreenState();
}

class _PricesScreenState extends State<PricesScreen> {
  late List<TooCheap>? _items = widget.bought;
  late bool _mayChange = widget.bought != null;
  List<PriceRaise> _raises = const [];
  bool _offline = false;
  String? _error;
  bool _busy = false;

  /// What came of each, by its price's key.
  final _came = <String, PriceOutcome>{};

  /// Several changed in one go here: they are put back in one go too.
  ({String id, int count, Set<String> keys})? _together;

  /// The key each wish was sent with, until there is an answer to it: sent
  /// again after the connection broke, it is done once.
  final _keys = <String, String>{};

  /// Which question the answer on its way belongs to.
  int _asked = 0;
  final _scroll = ScrollController();

  bool get _isPurchase => widget.bought != null;

  @override
  void initState() {
    super.initState();
    if (!_isPurchase) WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _scroll.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------------- //
  // Asking the server
  // ----------------------------------------------------------------- //

  /// Ask for the list. What was decided on this page stays on it where
  /// [keepsAnswers], though the server has no more to say about it.
  Future<void> _load({bool keepsAnswers = false}) async {
    final asked = ++_asked;
    try {
      final dynamic answer = await AppScope.of(context).api.get('/prices');
      if (!mounted || asked != _asked) return;
      final found = PricesToLookAt.fromJson(Map<String, dynamic>.from(answer as Map));
      setState(() {
        if (!keepsAnswers) {
          _came.clear();
          _together = null;
        }
        _items = _merged(found.items);
        _raises = found.raises;
        _mayChange = found.mayChange;
        _offline = false;
        _error = null;
      });
    } on ApiException catch (problem) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError ? null : problem.message;
      });
    }
  }

  /// [fresh], in the order the page has now: nothing moves under a thumb.
  /// Where it speaks [onlyOf] one of the goods, the others stay as they are.
  List<TooCheap> _merged(List<TooCheap> fresh, {String? onlyOf}) {
    final byKey = {for (final item in fresh) item.of.key: item};
    final now = _items ?? const [];
    return [
      for (final item in now)
        if (byKey.remove(item.of.key) case final TooCheap one)
          one
        else if (_came.containsKey(item.of.key) ||
            (onlyOf != null && item.of.variantId != onlyOf))
          item,
      // After a purchase, only what was bought.
      if (!_isPurchase || onlyOf != null) ...byKey.values,
    ];
  }

  /// Ask for a change, with the buttons off while it lasts.  Null, and a
  /// word about it, when it did not work.
  Future<Map<String, dynamic>?> _ask(
    String wish,
    Future<dynamic> Function(ApiClient api, String key) ask,
  ) async {
    if (_busy) return null;
    final api = AppScope.of(context).api;
    setState(() => _busy = true);
    try {
      final dynamic answer = await ask(api, _keys.putIfAbsent(wish, Outbox.newId));
      _keys.remove(wish);
      return Map<String, dynamic>.from(answer as Map);
    } on ApiException catch (problem) {
      if (!problem.isNetworkError) _keys.remove(wish);
      if (mounted) {
        _say(problem.isNetworkError
            ? tr('No connection. Try again when you are online.')
            : problem.message);
      }
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _say(String words) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(words)));

  // ----------------------------------------------------------------- //
  // Changing prices
  // ----------------------------------------------------------------- //

  /// Give each of these its new price.
  Future<void> _raise(Map<TooCheap, double> wanted) async {
    final lines = [
      for (final MapEntry(key: item, value: to) in wanted.entries)
        newPriceLine(item.of, from: item.price, to: to),
    ];
    final answer = await _ask(
      'raise $lines',
      (api, key) =>
          api.post('/prices/raise', body: {'lines': lines, 'idempotency_key': key}),
    );
    if (answer == null || !mounted) return;
    final changed = PricesChanged.fromJson(answer);
    final now = {for (final one in changed.prices) _keyOf(one): Money.parse(one.price)!};
    final taken = {for (final one in changed.leftOut) one.of.key: one.price};
    setState(() {
      for (final item in wanted.keys) {
        final key = item.of.key;
        if (now[key] case final double price) {
          _came[key] = PriceChanged(price, raiseId: now.length == 1 ? changed.id : null);
        } else if (taken.containsKey(key)) {
          _came[key] = PriceTaken(taken[key]);
        }
      }
      if (now.length > 1) {
        _together = (id: changed.id!, count: now.length, keys: now.keys.toSet());
      }
    });
    await AppScope.of(context).putPrices(changed.all);
  }

  static String _keyOf(PriceNow one) =>
      Priced(variantId: one.variantId, packId: one.packId, name: '').key;

  Future<void> _another(TooCheap item) async {
    final to = await askForPrice(
      context,
      of: item.of,
      now: item.price,
      currency: _currency,
      cost: item.cost,
      start: item.isDoubtful ? null : item.proposed,
    );
    if (to != null && mounted) await _raise({item: to});
  }

  /// All that is proposed, after one look at it.
  Future<void> _raiseAll(List<TooCheap> items) async {
    final sure = await _confirmAll(items);
    if (sure && mounted) await _raise({for (final item in items) item: item.proposed!});
  }

  Future<void> _leave(TooCheap item) async {
    final answer = await _ask(
      'leave ${item.of.key}',
      (api, _) => api.post('/prices/leave', body: {
        ...item.of.toJson(),
        // The cost they were looking at: one from a purchase that was saved
        // meanwhile is still news.
        'cost': item.cost.toStringAsFixed(2),
      }),
    );
    if (answer == null || !mounted) return;
    setState(() => _came[item.of.key] = PriceLeft(before: answer['before'] as String?));
  }

  Future<void> _undo(TooCheap item) async {
    final key = item.of.key;
    switch (_came[key]) {
      case PriceChanged(:final raiseId?):
        await _putBack(raiseId, {key});
      case PriceLeft(:final before):
        final answer = await _ask(
          'look again $key',
          (api, _) =>
              api.post('/prices/leave', body: {...item.of.toJson(), 'cost': before}),
        );
        if (answer != null && mounted) setState(() => _came.remove(key));
      default:
    }
  }

  /// Put a raise back: every price nobody has changed again since.
  Future<PricesChanged?> _putBack(String raiseId, Set<String> keys) async {
    final answer = await _ask(
      'put back $raiseId',
      (api, _) => api.post('/prices/raises/$raiseId/put-back', body: const {}),
    );
    if (answer == null || !mounted) return null;
    final changed = PricesChanged.fromJson(answer);
    final taken = {for (final one in changed.leftOut) one.of.key: one.price};
    setState(() {
      for (final key in keys) {
        if (taken.containsKey(key)) {
          _came[key] = PriceTaken(taken[key]);
        } else {
          _came.remove(key);
        }
      }
      if (_together?.id == raiseId) _together = null;
      _raises = [for (final one in _raises) if (one.id != raiseId) one];
    });
    await AppScope.of(context).putPrices(changed.all);
    if (mounted) _sayPutBack(changed);
    return changed;
  }

  void _sayPutBack(PricesChanged changed) {
    final back = changed.prices.length, stayed = changed.leftOut.length;
    _say([
      if (back == 1) tr('1 price is as it was.'),
      if (back > 1) tr('{count} prices are as they were.', {'count': back}),
      if (stayed > 0) tr('{count} stayed: changed again since then.', {'count': stayed}),
    ].join(' '));
  }

  /// One of the last raises, which may be days old: asked first.
  Future<void> _putBackOld(PriceRaise raise) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(tr('Put the old prices back?')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(_named(raise), style: const TextStyle(fontWeight: FontWeight.w600)),
            const SizedBox(height: 8),
            Text(tr('A price that was changed again since then stays.')),
          ],
        ),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(tr('Back')),
            ),
            confirm: FilledButton(
              key: const Key('pricesPutBackYes'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('Put back')),
            ),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    // What was too cheap before it is so again.
    if (await _putBack(raise.id, const {}) != null && mounted) {
      await _load(keepsAnswers: true);
    }
  }

  /// The cost was a slip of the finger: the price may be right after all.
  Future<void> _correct(TooCheap item) async {
    final state = AppScope.of(context);
    final typed = await askForCost(context, item: item, currency: _currency);
    if (typed == null || !mounted) return;
    final key = item.of.key;
    final answer = await _ask(
      'cost $key $typed',
      (api, _) => api.post('/prices/cost',
          body: {...item.of.toJson(), 'cost': typed.toStringAsFixed(2)}),
    );
    if (answer == null) return;
    if (mounted) {
      final cost = Money.parse(answer['cost']) ?? typed;
      // Of these goods and their packs, what sells too cheaply even so.
      final still = TooCheap.listFrom(answer['too_low']);
      setState(() {
        _items = [for (final one in _items!) one.of.key == key ? one.at(cost) : one];
        _came[key] = CostCorrected(cost);
        for (final one in still) {
          _came.remove(one.of.key);
        }
        _items = _merged(still, onlyOf: item.of.variantId);
      });
    }
    // The phone's own copy says what it cost, too.
    try {
      final dynamic now = await state.api.get('/products/${item.of.productId}');
      await state.putProduct(Product.fromJson(Map<String, dynamic>.from(now as Map)));
    } on ApiException {
      // Then the next refresh brings it.
    }
  }

  Future<void> _openPurchase(TooCheap item) async {
    final id = item.purchase?.id;
    if (id == null) return;
    final purchase =
        await _ask('purchase $id', (api, _) => api.get('/purchases/$id'));
    if (purchase == null || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => PurchaseDetailScreen(purchase: purchase)),
    );
  }

  /// Raise a kind of goods, or let somebody choose one.
  Future<void> _raiseMany([({String id, String name})? kind]) async {
    final changed = await Navigator.of(context).push<PricesChanged>(
      MaterialPageRoute(
        builder: (_) => kind == null
            ? const RaiseKindsScreen()
            : RaisePricesScreen(
                kind: PriceKind(
                    scope: RaiseScope.kind, categoryId: kind.id, name: kind.name)),
      ),
    );
    if (changed == null || !mounted) return;
    if (changed.id case final String id) {
      setState(() {
        _together = (
          id: id,
          count: changed.prices.length,
          keys: {for (final one in changed.prices) _keyOf(one)},
        );
        for (final one in changed.prices) {
          _came.remove(_keyOf(one));
        }
      });
      // What came of it stands on top, and they come from the end of the page.
      if (_scroll.hasClients) _scroll.jumpTo(0);
    }
    if (changed.leftOut.isNotEmpty) {
      _say(tr('{count} left alone: somebody else changed the price meanwhile.',
          {'count': changed.leftOut.length}));
    }
    await _load(keepsAnswers: true);
  }

  // ----------------------------------------------------------------- //
  // The page
  // ----------------------------------------------------------------- //

  String get _currency => AppScope.of(context).session?.currency ?? 'ETB';

  @override
  Widget build(BuildContext context) {
    final items = _items;
    final body = items != null
        ? _list(context, items)
        : _offline
            ? NeedsConnection(onRetry: _load)
            : _error != null
                ? EmptyState(icon: Icons.error_outline, title: _error!)
                : const Center(child: CircularProgressIndicator());
    return Scaffold(
      appBar: AppBar(title: Text(tr('Prices to look at'))),
      body: SafeArea(child: body),
      bottomNavigationBar: _isPurchase ? _done(context, items ?? const []) : null,
    );
  }

  /// After a purchase this page came by itself: there is a way on.  What is
  /// still open waits on Home.
  Widget _done(BuildContext context, List<TooCheap> items) {
    final isOpen = items.any((item) => !_came.containsKey(item.of.key));
    void leave() => Navigator.of(context).pop();
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: isOpen
              ? OutlinedButton(
                  key: const Key('pricesDone'), onPressed: leave, child: Text(tr('Later')))
              : FilledButton(
                  key: const Key('pricesDone'), onPressed: leave, child: Text(tr('Done'))),
        ),
      ),
    );
  }

  Widget _list(BuildContext context, List<TooCheap> items) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: context.palette.muted);
    final open = [
      for (final item in items)
        if (!_came.containsKey(item.of.key)) item,
    ];
    final sure = [
      for (final item in open)
        if (item.proposed != null && !item.isDoubtful) item,
    ];
    final together = _together;
    final above = <Widget>[
      if (_error != null)
        Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
      if (together != null) _bar(context, together.id, together.count, together.keys),
      if (items.isEmpty)
        EmptyState(
          icon: Icons.check_circle_outline,
          title: tr('Nothing sells too cheaply'),
          message: tr('When you buy at a higher price, you see here which price to raise.'),
        )
      else if (open.isNotEmpty)
        Text(
          _isPurchase
              ? open.length == 1
                  ? tr('This price is too low for what you just paid.')
                  : tr('These prices are too low for what you just paid.')
              : open.length == 1
                  ? tr('This price is too low for what you last paid.')
                  : tr('These prices are too low for what you last paid.'),
          style: muted,
        ),
      if (_mayChange && sure.length > 1)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: FilledButton.tonalIcon(
            key: const Key('pricesAll'),
            onPressed: _busy ? null : () => _raiseAll(sure),
            icon: const Icon(Icons.done_all),
            label: Text(tr('Change them all')),
          ),
        ),
    ];
    final below = <Widget>[
      if (_mayChange) ..._many(context, items),
      ..._lately(context),
      const Padding(
        padding: EdgeInsets.only(top: 16),
        child: Center(child: GuideLink(topic: 'price-warning')),
      ),
    ];
    final today = DateTime.now();
    return RefreshIndicator(
      onRefresh: _load,
      // Built as they come into sight: after a bad week it may be a hundred.
      child: ListView.builder(
        controller: _scroll,
        physics: const AlwaysScrollableScrollPhysics(),
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 32),
        itemCount: above.length + items.length + below.length,
        itemBuilder: (context, index) {
          if (index < above.length) return above[index];
          if (index >= above.length + items.length) {
            return below[index - above.length - items.length];
          }
          final item = items[index - above.length];
          return PriceCard(
            item: item,
            currency: _currency,
            today: today,
            outcome: _came[item.of.key],
            isBusy: _busy,
            mayChange: _mayChange,
            onPrice: (to) => _raise({item: to}),
            onAnother: () => _another(item),
            onLeave: () => _leave(item),
            onCorrect: () => _correct(item),
            onUndo: () => _undo(item),
            onPurchase: () => _openPurchase(item),
          );
        },
      ),
    );
  }

  /// Several were changed in one go: said once, with one way back.
  Widget _bar(BuildContext context, String id, int count, Set<String> keys) {
    final good = context.palette.good;
    return Container(
      key: const Key('pricesTogether'),
      margin: const EdgeInsets.only(bottom: 12),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 2),
      decoration: BoxDecoration(
        color: good.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.check_circle, size: 20, color: good),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  count == 1
                      ? tr('1 price changed')
                      : tr('{count} prices changed', {'count': count}),
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
            ],
          ),
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: TextButton(
              key: const Key('pricesTogetherBack'),
              onPressed: _busy
                  ? null
                  : () async {
                      // What is on the list again once they are back.
                      if (await _putBack(id, keys) != null && mounted) {
                        await _load(keepsAnswers: true);
                      }
                    },
              child: Text(tr('Put the old prices back')),
            ),
          ),
        ],
      ),
    );
  }

  /// All goods of a kind in one go: of those on this page first.
  List<Widget> _many(BuildContext context, List<TooCheap> items) {
    final kinds = {
      for (final item in items)
        if (item.kind case final kind?) kind.id: kind,
    };
    final info = context.palette.info;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 6),
        child: Text(tr('Raise many at once'), style: _heading(context)),
      ),
      TileGroup(
        margin: EdgeInsets.zero,
        dividerIndent: 70,
        children: [
          for (final kind in kinds.values.take(3))
            ListTile(
              key: Key('raiseKind-${kind.id}'),
              leading: IconBadge(Icons.trending_up, colour: info),
              title: Text(tr('All of {kind}', {'kind': kind.name})),
              trailing: const Icon(Icons.chevron_right),
              onTap: _busy ? null : () => _raiseMany(kind),
            ),
          ListTile(
            key: const Key('raiseMany'),
            leading: IconBadge(Icons.category_outlined, colour: info),
            title: Text(kinds.isEmpty
                ? tr('One kind of goods, or all of them')
                : tr('Another kind of goods, or all of them')),
            trailing: const Icon(Icons.chevron_right),
            onTap: _busy ? null : _raiseMany,
          ),
        ],
      ),
    ];
  }

  TextStyle? _heading(BuildContext context) =>
      Theme.of(context).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700);

  List<Widget> _lately(BuildContext context) {
    final raises = [for (final one in _raises) if (one.id != _together?.id) one];
    if (raises.isEmpty) return const [];
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(4, 24, 4, 6),
        child: Text(tr('Raised lately'), style: _heading(context)),
      ),
      TileGroup(
        margin: EdgeInsets.zero,
        children: [
          for (final raise in raises)
            ListTile(
              key: Key('raise-${raise.id}'),
              title: Text(_named(raise)),
              subtitle: Facts([
                if (raise.only case final only?)
                  '${Money.price(only.from)} → ${Money.price(only.to)}'
                else if (raise.rate case final rate?)
                  percentUp(rate),
                raise.by ?? '',
                Money.dateTime(raise.madeAt),
              ]),
              trailing: _mayChange
                  ? IconButton(
                      key: Key('raiseBack-${raise.id}'),
                      tooltip: tr('Put the old prices back'),
                      icon: const Icon(Icons.undo),
                      onPressed: _busy ? null : () => _putBackOld(raise),
                    )
                  : null,
            ),
        ],
      ),
    ];
  }

  /// "Cement PPC", "Building: 12 prices", "All goods: 80 prices".
  static String _named(PriceRaise raise) {
    final many = raise.count == 1
        ? tr('1 price')
        : tr('{count} prices', {'count': raise.count});
    final which = switch (raise.scope) {
      RaiseScope.kind => raise.name,
      RaiseScope.noKind => tr('Not grouped'),
      RaiseScope.all => tr('All goods'),
      RaiseScope.picked => null,
    };
    return raise.only?.title ?? (which == null ? many : '$which: $many');
  }

  /// Each price as it is and as it will be, before all of them change.
  Future<bool> _confirmAll(List<TooCheap> items) async {
    final theme = Theme.of(context);
    final sure = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      isScrollControlled: true,
      useSafeArea: true,
      builder: (sheet) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(sheet).height * 0.8),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(tr('Change these prices?'), style: theme.textTheme.titleMedium),
              ),
              Flexible(
                child: ListView.builder(
                  shrinkWrap: true,
                  itemCount: items.length,
                  itemBuilder: (context, index) => ListTile(
                    dense: true,
                    title: Text(items[index].of.title),
                    subtitle: FromTo(items[index].price, items[index].proposed!),
                  ),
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
                    key: const Key('pricesAllYes'),
                    onPressed: () => Navigator.of(sheet).pop(true),
                    child: Text(tr('Change {count} prices', {'count': items.length})),
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
    return sure ?? false;
  }
}
