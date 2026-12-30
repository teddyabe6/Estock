import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/prices.dart';
import '../widgets/common.dart';
import '../widgets/price_card.dart' show askForPrice;

/// "+5%", "+12.5%".
String percentUp(double rate) => '+${Money.quantity(rate * 100)}%';

/// A price as it is and as it will be, the way the server takes it.
Map<String, Object?> newPriceLine(Priced of, {required double from, required double to}) => {
      ...of.toJson(),
      // What it was on the screen: one that somebody else has changed since
      // is not changed over their head.
      'price': from.toStringAsFixed(2),
      'to': to.toStringAsFixed(2),
    };

/// "2,150 → 2,300", the new one standing out.
class FromTo extends StatelessWidget {
  const FromTo(this.from, this.to, {super.key});

  final double from;
  final double to;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Text.rich(
      TextSpan(
        text: '${Money.price(from)}  →  ',
        style: TextStyle(color: context.palette.muted),
        children: [
          TextSpan(
            text: Money.price(to),
            style: theme.textTheme.titleSmall
                ?.copyWith(fontWeight: FontWeight.w700, color: theme.colorScheme.onSurface),
          ),
        ],
      ),
    );
  }
}

/// Which goods to raise: a kind of them, or all.  Those that became dearer
/// come first.  Leaves with what was changed.
class RaiseKindsScreen extends StatefulWidget {
  const RaiseKindsScreen({super.key});

  @override
  State<RaiseKindsScreen> createState() => _RaiseKindsScreenState();
}

class _RaiseKindsScreenState extends State<RaiseKindsScreen> {
  List<PriceKind>? _kinds;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final dynamic answer = await AppScope.of(context).api.get('/prices/kinds');
      if (!mounted) return;
      setState(() {
        _kinds = PriceKind.listFrom(answer);
        _offline = false;
        _error = null;
      });
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() {
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError ? null : problem.message;
      });
    }
  }

  Future<void> _choose(PriceKind kind) async {
    final changed = await Navigator.of(context).push<PricesChanged>(
      MaterialPageRoute(builder: (_) => RaisePricesScreen(kind: kind)),
    );
    if (changed != null && mounted) Navigator.of(context).pop(changed);
  }

  @override
  Widget build(BuildContext context) {
    final kinds = _kinds;
    // A shop without kinds of goods has nothing to choose from.
    if (kinds != null && kinds.length == 1) return RaisePricesScreen(kind: kinds.single);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Raise prices'))),
      body: SafeArea(
        child: kinds == null
            ? _offline
                ? NeedsConnection(onRetry: _load)
                : _error != null
                    ? EmptyState(icon: Icons.error_outline, title: _error!)
                    : const Center(child: CircularProgressIndicator())
            : kinds.isEmpty
                ? EmptyState(
                    icon: Icons.sell_outlined,
                    title: tr('No goods with a price yet'),
                  )
                : ListView.builder(
                    padding: const EdgeInsets.only(top: 8, bottom: 24),
                    itemCount: kinds.length,
                    itemBuilder: (context, index) {
                      final kind = kinds[index];
                      return GroupedRow(
                        first: index == 0,
                        last: index == kinds.length - 1,
                        child: ListTile(
                          key: Key('kind-${kind.categoryId ?? kind.scope.code}'),
                          title: Text(nameOfKind(kind)),
                          subtitle: Facts([
                            countOf(kind.goods, 'item'),
                            if (kind.dearer > 0)
                              tr('{count} cost you more now', {'count': kind.dearer}),
                          ]),
                          trailing: const Icon(Icons.chevron_right),
                          onTap: () => _choose(kind),
                        ),
                      );
                    },
                  ),
      ),
    );
  }
}

/// What a kind of goods is called; those of none, and all, have words.
String nameOfKind(PriceKind kind) => switch (kind.scope) {
      RaiseScope.noKind => tr('Not grouped'),
      RaiseScope.all => tr('All goods'),
      _ => kind.name ?? '',
    };

/// The prices of a kind of goods, each as it is and so many percent higher:
/// anything can be left out or given another price, and one tap does it.
/// Leaves with what was changed.
class RaisePricesScreen extends StatefulWidget {
  const RaisePricesScreen({super.key, required this.kind});

  final PriceKind kind;

  @override
  State<RaisePricesScreen> createState() => _RaisePricesScreenState();
}

class _RaisePricesScreenState extends State<RaisePricesScreen> {
  PriceList? _list;

  /// What the server started with: how much dearer these goods became.
  double? _start;

  /// Left out, and given a price by hand, by the key of the price.
  final _out = <String>{};
  final _own = <String, double>{};
  final _search = TextEditingController();
  final _scroll = ScrollController();
  bool _offline = false;
  String? _error;
  bool _loading = true;
  bool _busy = false;
  int _asked = 0;

  /// What was sent and got no answer keeps its key: it is done once.
  String? _key;
  String? _sent;

  /// So many, and it is quicker to search for the ones to leave out.
  static const _many = 15;
  static const _usual = [0.03, 0.05, 0.1];

  /// The server takes no more than five times the price.
  static const _most = 400;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _search.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _load([double? rate]) async {
    final asked = ++_asked;
    setState(() => _loading = true);
    try {
      final dynamic answer = await AppScope.of(context).api.get('/prices/list', query: {
        'scope': widget.kind.scope.code,
        if (widget.kind.categoryId != null) 'category_id': widget.kind.categoryId!,
        if (rate != null) 'rate': rate.toStringAsFixed(4),
      });
      if (!mounted || asked != _asked) return;
      final list = PriceList.fromJson(Map<String, dynamic>.from(answer as Map));
      setState(() {
        // One that was changed today is not raised once more by default.
        if (_list == null) {
          _start = list.rate;
          _out.addAll([
            for (final line in list.lines)
              if (line.justChanged) line.of.key,
          ]);
        }
        _list = list;
        _loading = false;
        _offline = false;
        _error = null;
      });
    } on ApiException catch (problem) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _loading = false;
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError
            ? tr('No connection. Try again when you are online.')
            : problem.message;
      });
    }
  }

  /// What a line will sell for; null where the percentage is too little.
  double? _target(PriceLine line) => _own[line.of.key] ?? line.to;

  Iterable<PriceLine> _chosen(PriceList list) => list.lines
      .where((line) => _target(line) != null && !_out.contains(line.of.key));

  Future<void> _anotherRate() async {
    final percent = await showDialog<double>(
      context: context,
      builder: (_) => const _PercentDialog(most: _most),
    );
    if (percent != null && mounted) await _load(percent / 100);
  }

  Future<void> _anotherPrice(PriceLine line) async {
    final to = await askForPrice(
      context,
      of: line.of,
      now: line.price,
      currency: AppScope.of(context).session?.currency ?? 'ETB',
      cost: line.cost,
      start: _target(line),
    );
    if (to == null || !mounted) return;
    setState(() {
      _own[line.of.key] = to;
      _out.remove(line.of.key);
    });
  }

  Future<void> _raise(PriceList list) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    final navigator = Navigator.of(context);
    final lines = [
      for (final line in _chosen(list))
        newPriceLine(line.of, from: line.price, to: _target(line)!),
    ];
    final wish = '$lines';
    if (_sent != wish) {
      _sent = wish;
      _key = Outbox.newId();
    }
    setState(() => _busy = true);
    try {
      final dynamic answer = await state.api.post('/prices/raise', body: {
        'lines': lines,
        'scope': widget.kind.scope.code,
        if (widget.kind.categoryId != null) 'category_id': widget.kind.categoryId,
        'rate': list.rate.toStringAsFixed(4),
        'idempotency_key': _key,
      });
      final changed = PricesChanged.fromJson(Map<String, dynamic>.from(answer as Map));
      await state.putPrices(changed.all);
      if (mounted) navigator.pop(changed);
    } on ApiException catch (problem) {
      if (!problem.isNetworkError) _sent = null;
      messenger.showSnackBar(SnackBar(
        content: Text(problem.isNetworkError
            ? tr('No connection. Try again when you are online.')
            : problem.message),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final list = _list;
    return Scaffold(
      appBar: AppBar(
        title: Text(nameOfKind(widget.kind)),
        bottom: _loading && list != null
            ? const PreferredSize(
                preferredSize: Size.fromHeight(4),
                child: LinearProgressIndicator(),
              )
            : null,
      ),
      body: SafeArea(
        child: list != null
            ? _page(context, list)
            : _offline
                ? NeedsConnection(onRetry: _load)
                : _error != null
                    ? EmptyState(icon: Icons.error_outline, title: _error!)
                    : const Center(child: CircularProgressIndicator()),
      ),
      bottomNavigationBar: list == null ? null : _button(context, list),
    );
  }

  Widget _button(BuildContext context, PriceList list) {
    final count = _chosen(list).length;
    return Material(
      elevation: 8,
      color: Theme.of(context).colorScheme.surface,
      child: SafeArea(
        top: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
          child: FilledButton(
            key: const Key('raiseGo'),
            onPressed: _busy || _loading || count == 0 ? null : () => _raise(list),
            child: Text(_busy
                ? tr('Saving…')
                : count == 0
                    ? tr('Choose at least one')
                    : count == 1
                        ? tr('Raise 1 price')
                        : tr('Raise {count} prices', {'count': count})),
          ),
        ),
      ),
    );
  }

  Widget _page(BuildContext context, PriceList list) {
    final wanted = _search.text.trim().toLowerCase();
    final shown = [
      for (final line in list.lines)
        if (wanted.isEmpty || line.of.title.toLowerCase().contains(wanted)) line,
    ];
    // What was searched for comes first of all, above the keyboard.
    final above = [
      if (wanted.isEmpty) ..._above(context, list),
      _tickAll(shown),
    ];
    final rows = ListView.builder(
      controller: _scroll,
      padding: const EdgeInsets.only(top: 8, bottom: 24),
      itemCount: above.length + shown.length,
      itemBuilder: (context, index) => index < above.length
          ? above[index]
          : _row(context, shown[index - above.length],
              first: index == above.length, last: index == above.length + shown.length - 1),
    );
    if (list.lines.length <= _many) return rows;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
          child: TextField(
            key: const Key('raiseSearch'),
            controller: _search,
            decoration: InputDecoration(
              hintText: tr('Search for goods'),
              prefixIcon: const Icon(Icons.search),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: tr('Show all goods again'),
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        _searched();
                      },
                    ),
            ),
            onChanged: (_) => _searched(),
          ),
        ),
        Expanded(child: rows),
      ],
    );
  }

  void _searched() {
    setState(() {});
    if (_scroll.hasClients) _scroll.jumpTo(0);
  }

  /// All of those in sight in or out with one tap.
  Widget _tickAll(List<PriceLine> shown) {
    final able = shown.where((line) => _target(line) != null);
    final ticked = able.where((line) => !_out.contains(line.of.key)).length;
    if (able.length < 2) return const SizedBox(height: 12);
    return CheckboxListTile(
      key: const Key('raiseTickAll'),
      contentPadding: const EdgeInsets.fromLTRB(32, 8, 24, 0),
      controlAffinity: ListTileControlAffinity.leading,
      tristate: true,
      value: ticked == 0
          ? false
          : ticked == able.length
              ? true
              : null,
      title: Text(tr('{count} of {total} chosen', {'count': ticked, 'total': able.length})),
      onChanged: _busy
          ? null
          : (_) => setState(() {
                final keys = [for (final line in able) line.of.key];
                ticked == able.length ? _out.addAll(keys) : _out.removeAll(keys);
              }),
    );
  }

  /// Why, and by how much.
  List<Widget> _above(BuildContext context, PriceList list) {
    final theme = Theme.of(context);
    final muted = theme.textTheme.bodyMedium?.copyWith(color: context.palette.muted);
    final rates = {..._usual, if (_start != null) _start!, list.rate}.toList()..sort();
    final percent = Money.quantity(((list.rise ?? 0) * 1000).round() / 10);
    Widget inset(Widget child, {double top = 0}) =>
        Padding(padding: EdgeInsets.fromLTRB(20, top, 20, 0), child: child);
    return [
      // Whether they did become dearer: the reason a customer is given.
      inset(
        Text(
          switch (list.dearer) {
            0 => tr('None of these costs you more now.'),
            1 => tr('1 of {goods} costs you {percent}% more now.',
                {'goods': list.goods, 'percent': percent}),
            _ => [
                tr('{dearer} of {goods} cost you more now.',
                    {'dearer': list.dearer, 'goods': list.goods}),
                tr('Mostly {percent}% more.', {'percent': percent}),
              ].join(' '),
          },
          key: const Key('raiseWhy'),
          style: muted,
        ),
      ),
      inset(
        top: 16,
        Text(tr('How much higher?'), style: theme.textTheme.titleMedium),
      ),
      inset(
        top: 8,
        Wrap(
          spacing: 8,
          runSpacing: 4,
          children: [
            for (final rate in rates)
              ChoiceChip(
                key: Key('rate-${Money.plain(rate * 100)}'),
                label: Text(percentUp(rate)),
                selected: rate == list.rate,
                onSelected: _busy ? null : (_) => _load(rate),
              ),
            ActionChip(
              key: const Key('rateOther'),
              label: Text(tr('Other')),
              onPressed: _busy ? null : _anotherRate,
            ),
          ],
        ),
      ),
      if (_error != null)
        inset(top: 8, Text(_error!, style: TextStyle(color: theme.colorScheme.error))),
      inset(
        top: 12,
        WarnNote(text: tr('Leave out goods whose price the government sets.')),
      ),
    ];
  }

  Widget _row(BuildContext context, PriceLine line, {required bool first, required bool last}) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final key = line.of.key;
    final to = _target(line);
    final small = theme.textTheme.bodySmall;
    final isIn = to != null && !_out.contains(key);
    final cost = line.cost;
    return GroupedRow(
      first: first,
      last: last,
      child: ListTile(
        key: Key('line-$key'),
        contentPadding: const EdgeInsets.fromLTRB(4, 2, 4, 2),
        leading: Checkbox(
          key: Key('tick-$key'),
          value: isIn,
          onChanged: _busy || to == null
              ? null
              : (on) => setState(() => on! ? _out.remove(key) : _out.add(key)),
        ),
        title: Text(line.of.title),
        subtitle: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (to == null)
              Text(tr('Stays at {price}: too little to change it.',
                  {'price': Money.price(line.price)}))
            else
              FromTo(line.price, to),
            if (line.justChanged)
              Text(tr('Its price was just changed'), style: small?.copyWith(color: palette.info)),
            if (cost != null && to != null && to <= cost)
              Text(tr('It costs you {amount}', {'amount': Money.price(cost)}),
                  style: small?.copyWith(color: palette.bad, fontWeight: FontWeight.w600)),
          ],
        ),
        trailing: IconButton(
          key: Key('own-$key'),
          tooltip: tr('Another price'),
          icon: const Icon(Icons.edit_outlined, size: 20),
          onPressed: _busy ? null : () => _anotherPrice(line),
        ),
        onTap: _busy
            ? null
            : to == null
                ? () => _anotherPrice(line)
                : () => setState(() => isIn ? _out.add(key) : _out.remove(key)),
      ),
    );
  }
}

/// By how much, in percent.
class _PercentDialog extends StatefulWidget {
  const _PercentDialog({required this.most});

  final int most;

  @override
  State<_PercentDialog> createState() => _PercentDialogState();
}

class _PercentDialogState extends State<_PercentDialog> {
  final _percent = TextEditingController();

  @override
  void dispose() {
    _percent.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final typed = double.tryParse(_percent.text.trim());
    final isRight = typed != null && typed > 0 && typed <= widget.most;
    void show() => Navigator.of(context).pop(typed);
    return AlertDialog(
      scrollable: true,
      title: Text(tr('How much higher?')),
      content: TextField(
        key: const Key('ratePercent'),
        controller: _percent,
        autofocus: true,
        textAlign: TextAlign.right,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        inputFormatters: [
          FilteringTextInputFormatter.allow(RegExp(r'^\d{0,3}(\.\d?)?')),
        ],
        decoration: InputDecoration(
          labelText: tr('Percent'),
          suffixText: '%',
          errorText: typed != null && typed > widget.most
              ? tr('At most {percent}%', {'percent': widget.most})
              : null,
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => isRight ? show() : null,
      ),
      actions: [
        DialogActions(
          back: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Back')),
          ),
          confirm: FilledButton(
            key: const Key('ratePercentShow'),
            onPressed: isRight ? show : null,
            child: Text(tr('Show')),
          ),
        ),
      ],
    );
  }
}
