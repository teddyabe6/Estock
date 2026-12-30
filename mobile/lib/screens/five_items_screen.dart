import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/sync_service.dart' show SyncResult;
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/five_items.dart';
import '../models/session.dart';
import '../widgets/common.dart';
import '../widgets/day_and_branch.dart';
import '../widgets/guide_link.dart';
import 'stock_product_screen.dart';

/// Whoever sells, or counts stock, counts the day's items.
bool mayCountFive(UserSession? session) =>
    session != null &&
    !session.readOnly &&
    session.can('stock:view') &&
    (session.can('stock:count') || session.can('sale:create'));

/// Days gone by are for whoever answers for the shop, or for its stock.
bool _looksBack(UserSession? session) =>
    session != null &&
    session.can('stock:view') &&
    (session.can('report:sales') || session.can('stock:adjust'));

/// Whether there is anything about them that this person may see.
bool seesFiveItems(UserSession? session) => mayCountFive(session) || _looksBack(session);

/// Two minutes a day: the app picks five items, somebody counts them on the
/// shelf, and it says whether any are missing (docs/five-items.md).
///
/// What the books say is never shown before the goods are counted, because
/// the server does not send it: a first number that does not fit is asked
/// for once more, without a word about how far off it is.
class FiveItemsScreen extends StatefulWidget {
  const FiveItemsScreen({super.key, this.day, this.branchId});

  /// Opened on this day, and at [branchId] or, without one, at every branch.
  /// Null is today, at the branch this phone sells from.
  final DateTime? day;
  final String? branchId;

  @override
  State<FiveItemsScreen> createState() => _FiveItemsScreenState();
}

class _FiveItemsScreenState extends State<FiveItemsScreen> {
  late DateTime? _day = widget.day == null ? null : DateUtils.dateOnly(widget.day!);
  late String? _branchId = widget.branchId;
  FiveItems? _data;
  bool _offline = false;
  String? _error;
  bool _busy = false;

  /// Why nothing was picked at a branch, by its id: no stock is written
  /// down there, or nothing that is quick to count.
  final _refused = <String, String>{};

  /// The item whose card is open, and whether it is being counted anew.
  String? _open;
  bool _isAgain = false;

  /// Each card by its item, to bring it into sight.
  final _cards = <String, GlobalKey>{};
  final _summary = GlobalKey();

  final _packs = TextEditingController();
  final _loose = TextEditingController();
  final _firstBox = FocusNode();

  /// Which question the answer on its way belongs to: a slow one about
  /// another day is not this day's.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (widget.day == null) _branchId ??= AppScope.of(context).tillBranch?.id;
      _load();
    });
  }

  @override
  void dispose() {
    _packs.dispose();
    _loose.dispose();
    _firstBox.dispose();
    super.dispose();
  }

  // ----------------------------------------------------------------- //
  // Asking the server
  // ----------------------------------------------------------------- //

  Future<void> _load() async {
    final asked = ++_asked;
    final day = _day;
    try {
      final dynamic answer = await AppScope.of(context).api.get('/stock/spot-check', query: {
        if (day != null) 'day': day.toIso8601String().substring(0, 10),
        if (_branchId != null) 'branch_id': _branchId!,
      });
      if (!mounted || asked != _asked) return;
      final data = FiveItems.fromJson(Map<String, dynamic>.from(answer as Map));
      setState(() {
        _data = data;
        _offline = false;
        _error = null;
        final items = data.branches.expand((branch) => branch.items);
        final stillThere = items.any((item) => item.id == _open);
        if (!stillThere) {
          _open = data.mayCount && data.branches.length == 1
              ? items.where((item) => item.state.isOpen).firstOrNull?.id
              : null;
          _clear();
        }
      });
    } on ApiException catch (problem) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError ? null : problem.message;
      });
    }
  }

  void _turnTo(VoidCallback change) {
    setState(() {
      change();
      _data = null;
      _offline = false;
      _error = null;
      _open = null;
      _clear();
    });
    _load();
  }

  void _clear() {
    _packs.clear();
    _loose.clear();
    _isAgain = false;
  }

  /// Do something to a branch's count, and show it as it is then.
  ///
  /// What was sold on this phone without a connection goes first: until the
  /// books know of it, those goods seem to be missing. [offline] is what to
  /// say without a connection, where there is more to say than that.
  Future<BranchCount?> _change(
    Future<dynamic> Function(ApiClient api) ask, {
    ValueChanged<String>? onRefused,
    String? offline,
  }) async {
    if (_busy) return null;
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      if (state.sync.pendingCount > 0) {
        await state.sync
            .sync()
            .timeout(const Duration(seconds: 20), onTimeout: () => const SyncResult());
      }
      final dynamic answer = await ask(state.api);
      final was = _data;
      // Turned to another day or branch meanwhile: that one is on its way.
      if (!mounted || was == null) return null;
      final fresh = BranchCount.fromJson(Map<String, dynamic>.from(answer as Map));
      // Whatever was asked before knows nothing of this yet.
      _asked++;
      setState(() => _data = was.having(fresh));
      return fresh;
    } on ApiException catch (problem) {
      if (!mounted) return null;
      if (!problem.isNetworkError && onRefused != null) {
        onRefused(problem.message);
        return null;
      }
      messenger.showSnackBar(SnackBar(
        content: Text(problem.isNetworkError
            ? offline ?? tr('No connection. Try again when you are online.')
            : problem.message),
      ));
      // Somebody else was quicker, or the day is over: show it as it is.
      if (!problem.isNetworkError) unawaited(_load());
      return null;
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _begin(BranchCount branch) async {
    final fresh = await _change(
      (api) => api.post('/stock/spot-check', body: {'branch_id': branch.id}),
      onRefused: (why) => setState(() => _refused[branch.id] = why),
    );
    if (fresh == null || !mounted) return;
    setState(() {
      _refused.remove(branch.id);
      _open = fresh.items.where((item) => item.state.isOpen).firstOrNull?.id;
      _clear();
    });
  }

  /// How many were counted, by what stands in the boxes; null for nothing.
  double? _typed(CountedItem item) {
    final packs = int.tryParse(_packs.text);
    final loose = int.tryParse(_loose.text);
    if (packs == null && loose == null) return null;
    return (packs ?? 0) * (item.pack?.units ?? 1.0) + (loose ?? 0);
  }

  Future<void> _save(CountedItem item) async {
    final counted = _typed(item);
    if (counted == null) return;
    final fresh = await _change(
      (api) => api.put(
        '/stock/spot-check/items/${item.id}',
        body: {'counted': Money.plain(counted), 'tries': item.tries},
      ),
      offline: tr('No connection. Your number is still here.'),
    );
    if (fresh == null || !mounted) return;
    final now = fresh.items.firstWhere((one) => one.id == item.id);
    setState(() {
      _clear();
      if (now.state == CountState.right) _open = fresh.after(item.id)?.id;
    });
    if (now.state == CountState.again) {
      // Still at that shelf: straight on to the second number.
      _firstBox.requestFocus();
    } else {
      FocusManager.instance.primaryFocus?.unfocus();
    }
    _bring(_open == null ? _summary : _cards[_open]);
  }

  /// Bring something into sight, once it is drawn.
  void _bring(GlobalKey? what) {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final there = what?.currentContext;
      if (there == null || !there.mounted) return;
      Scrollable.ensureVisible(
        there,
        alignment: 0.1,
        duration: const Duration(milliseconds: 250),
        curve: Curves.easeOut,
      );
    });
  }

  void _turnToItem(CountedItem? item) {
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      _open = item?.id;
      _clear();
    });
    if (item != null) _bring(_cards[item.id]);
  }

  Future<void> _explain(CountedItem item) async {
    final note = await askForReason(
      context,
      title: tr('Do you know why?'),
      confirm: tr('Save'),
      hint: tr('e.g. two broke this morning'),
      initial: item.note,
    );
    if (note == null || !mounted) return;
    await _change(
      (api) => api.put('/stock/spot-check/items/${item.id}/note', body: {'note': note}),
    );
  }

  Future<void> _putRight(CountedItem item) async {
    final count = Money.quantity(item.difference!.abs());
    final isMissing = item.state == CountState.missing;
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(tr('Put the stock right?')),
        content: Text([
          if (isMissing) ...[
            tr('{count} are taken off the stock.', {'count': count}),
            tr('The evening message still says that they were missing.'),
          ] else
            tr('{count} are added to the stock.', {'count': count}),
        ].join(' ')),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(tr('Back')),
            ),
            confirm: FilledButton(
              key: const Key('fivePutRightYes'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('Put right')),
            ),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    final state = AppScope.of(context);
    final fresh = await _change(
      (api) => api.post('/stock/spot-check/items/${item.id}/put-right', body: const {}),
    );
    // The stock list on this phone shows the new number too.
    if (fresh != null) unawaited(state.refresh());
  }

  // ----------------------------------------------------------------- //
  // The page
  // ----------------------------------------------------------------- //

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final data = _data;
    final looksBack = _looksBack(state.session);
    final waitsHere = state.sync.hasUnsyncedWork && (data?.mayCount ?? false);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Count five items'))),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (looksBack || state.hasManyBranches)
                  DayAndBranch(
                    name: 'five',
                    day: _day ?? data?.today ?? DateTime.now(),
                    branchId: _branchId,
                    onDay: looksBack ? (day) => _turnTo(() => _day = day) : null,
                    onBranch: (branch) => _turnTo(() => _branchId = branch),
                  ),
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  ),
                if (waitsHere)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: WarnNote(
                      key: const Key('fiveUnsent'),
                      icon: Icons.cloud_upload_outlined,
                      text: tr('Some sales on this phone are not sent yet. What was sold in them may seem to be missing.'),
                      action: TextButton(
                        onPressed: () => Navigator.of(context).pushNamed('/pending'),
                        child: Text(tr('See what waits')),
                      ),
                    ),
                  ),
                if (data != null)
                  for (final branch in data.branches)
                    ..._branch(data, branch, isOnly: data.branches.length == 1)
                else if (_offline)
                  NeedsConnection(onRetry: _load)
                else if (_error == null)
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (data != null)
                  const Padding(
                    padding: EdgeInsets.only(top: 16),
                    child: Center(child: GuideLink(topic: 'five-items')),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  List<Widget> _branch(FiveItems data, BranchCount branch, {required bool isOnly}) => [
        if (!isOnly) SectionTitle(branch.name),
        if (branch.isStarted) ...[
          _progress(data, branch),
          for (final item in branch.items) _card(data, branch, item),
        ] else if (data.mayCount)
          _offer(branch, isOnly: isOnly)
        else
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 12),
            child: Text(
              data.isToday ? tr('Not counted yet') : tr('Nobody counted on this day'),
              key: Key('fiveNobody-${branch.id}'),
              style: TextStyle(color: context.palette.muted),
            ),
          ),
      ];

  /// What it is, for whoever is about to begin.
  Widget _offer(BranchCount branch, {required bool isOnly}) {
    final palette = context.palette;
    final why = _refused[branch.id];
    final mayWriteStock = AppScope.of(context).session?.can('stock:adjust') ?? false;
    return Card(
      margin: const EdgeInsets.only(top: 12),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (isOnly)
              for (final (icon, colour, words) in [
                (
                  Icons.shuffle,
                  palette.info,
                  tr('The app picks five items of this shop.'),
                ),
                (
                  Icons.pin_outlined,
                  palette.warn,
                  tr('Count them on the shelf, and type how many are there.'),
                ),
                (
                  Icons.fact_check_outlined,
                  palette.good,
                  tr('Then it says whether any are missing.'),
                ),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Row(
                    children: [
                      IconBadge(icon, colour: colour, size: 34),
                      const SizedBox(width: 12),
                      Expanded(child: Text(words)),
                    ],
                  ),
                )
            else
              Padding(
                padding: const EdgeInsets.only(bottom: 12),
                child: Text(tr('Not counted yet')),
              ),
            if (why != null) ...[
              WarnNote(
                key: const Key('fiveRefused'),
                text: why,
                action: mayWriteStock
                    ? TextButton(
                        onPressed: () => Navigator.of(context)
                            .pushNamed('/stock/count', arguments: branch.id),
                        child: Text(tr('Count stock')),
                      )
                    : null,
              ),
              const SizedBox(height: 12),
            ],
            FilledButton(
              key: Key('fiveBegin-${branch.id}'),
              onPressed: _busy ? null : () => _begin(branch),
              child: Text(tr('Begin')),
            ),
            if (isOnly) ...[
              const SizedBox(height: 12),
              Text(
                tr('It takes about two minutes. Nobody knows beforehand which ones come.'),
                textAlign: TextAlign.center,
                style: Theme.of(context).textTheme.bodySmall,
              ),
            ],
          ],
        ),
      ),
    );
  }

  /// How far it is, and in the end what it came to.
  Widget _progress(FiveItems data, BranchCount branch) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final all = branch.items.length;
    final by = branch.countedBy;
    final (icon, colour, words) = !branch.isDone
        ? (
            Icons.hourglass_empty,
            palette.info,
            tr('Counted: {done} of {total}', {'done': branch.done, 'total': all}),
          )
        : branch.wrong > 0
            ? (
                Icons.error_outline,
                palette.warn,
                branch.wrong == 1
                    ? tr('One item does not fit')
                    : tr('{count} items do not fit', {'count': branch.wrong}),
              )
            : (
                Icons.check_circle_outline,
                palette.good,
                all == 1 ? tr('Right') : tr('All {count} are right', {'count': all}),
              );
    return Card(
      key: Key('fiveSummary-${branch.id}'),
      margin: const EdgeInsets.only(top: 12),
      clipBehavior: Clip.antiAlias,
      child: Column(
        key: data.branches.length == 1 ? _summary : null,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(icon, color: colour, size: 26),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(words, style: theme.textTheme.titleMedium),
                      if (branch.isDone && data.isToday && data.mayCount)
                        Text(
                          tr('Done for today. Tomorrow the app picks others.'),
                          style: theme.textTheme.bodySmall,
                        ),
                      if (data.mayLookBack && by != null && branch.countedAt != null)
                        Text(
                          tr('By {name}, {when}.', {
                            'name': by,
                            'when': Money.dateTime(branch.countedAt),
                          }),
                          style: theme.textTheme.bodySmall,
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          if (!branch.isDone)
            LinearProgressIndicator(
              value: all == 0 ? 0 : branch.done / all,
              minHeight: 4,
              color: palette.info,
              backgroundColor: palette.info.withValues(alpha: 0.15),
            ),
        ],
      ),
    );
  }

  // ----------------------------------------------------------------- //
  // One item
  // ----------------------------------------------------------------- //

  Widget _card(FiveItems data, BranchCount branch, CountedItem item) {
    final palette = context.palette;
    final isOpen = _open == item.id;
    final opens = item.state.isOpen ? data.mayCount || item.isTold : item.state.isWrong || data.mayLookBack;
    final counting = isOpen && data.mayCount && item.putRightAt == null &&
        (_isAgain || (item.state.isOpen && !item.isTold));
    return Card(
      key: Key('fiveItem-${item.id}'),
      margin: const EdgeInsets.only(top: 8),
      clipBehavior: Clip.antiAlias,
      child: Column(
        key: _cards.putIfAbsent(item.id, GlobalKey.new),
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ListTile(
            contentPadding: const EdgeInsets.fromLTRB(16, 4, 12, 4),
            // As high open as closed: its picture stays where it is.
            minTileHeight: 72,
            leading: _picture(item),
            title: Text(item.name),
            subtitle: counting ? null : _came(data, item),
            trailing: switch (item.state) {
              CountState.right => Icon(Icons.check_circle, color: palette.good),
              CountState.missing || CountState.more => Icon(Icons.error, color: palette.warn),
              _ when opens => Icon(isOpen ? Icons.expand_less : Icons.expand_more),
              _ => null,
            },
            onTap: opens ? () => _turnToItem(isOpen ? null : item) : null,
          ),
          if (isOpen && opens)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: counting ? _boxes(item) : _details(data, branch, item),
            ),
        ],
      ),
    );
  }

  Widget _picture(CountedItem item) {
    final url = item.imageUrl;
    final letters = Monogram(item.name, size: 44);
    if (url == null) return letters;
    return ClipRRect(
      borderRadius: BorderRadius.circular(12),
      child: Image.network(
        url,
        width: 44,
        height: 44,
        fit: BoxFit.cover,
        errorBuilder: (_, __, ___) => letters,
      ),
    );
  }

  /// What came of it, in one line.
  Widget _came(FiveItems data, CountedItem item) {
    final palette = context.palette;
    TextStyle in_(Color colour) => TextStyle(color: colour, fontWeight: FontWeight.w600);
    final difference = item.difference;
    if (item.state == CountState.toCount) {
      return Text(tr('Not counted yet'), style: TextStyle(color: palette.muted));
    }
    if (item.state == CountState.right) {
      return Facts([Money.quantity(item.counted), tr('Right')], style: in_(palette.good));
    }
    if (difference == null) {
      return Text(tr('Count it once more'), style: in_(palette.warn));
    }
    final count = Money.quantity(difference.abs());
    final worth = item.worth;
    return Facts([
      difference < 0
          ? tr('{count} missing', {'count': count})
          : tr('{count} more than the books say', {'count': count}),
      item.inPacks(difference) ?? '',
      if (worth != null && worth > 0)
        tr('worth {amount}', {'amount': Money.format(worth, currency: data.currency)}),
    ], style: in_(palette.warn));
  }

  /// Where the number is typed: two boxes for what stands there in cartons.
  Widget _boxes(CountedItem item) {
    final theme = Theme.of(context);
    final pack = item.pack;
    final typed = _typed(item);
    final unit = unitLabel(item.unit);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (item.state == CountState.again) ...[
          WarnNote(
            key: const Key('fiveAgainNote'),
            icon: Icons.replay,
            text: tr('That does not fit. Look in other places too, then count once more.'),
          ),
          const SizedBox(height: 12),
        ],
        if (pack == null)
          _box(item, _loose, const Key('fiveLoose'),
              label: tr('How many are there?'), unit: unit, isFirst: true)
        else
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: _box(item, _packs, const Key('fivePacks'),
                    label: pack.name,
                    helper: '${Money.quantity(pack.units)} $unit',
                    isFirst: true),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _box(item, _loose, const Key('fiveLoose'),
                    label: tr('Loose ones'), helper: unit),
              ),
            ],
          ),
        if (pack != null && typed != null) ...[
          const SizedBox(height: 8),
          Text(
            tr('Together {count}', {'count': '${Money.quantity(typed)} $unit'}),
            key: const Key('fiveTogether'),
            style: theme.textTheme.titleSmall,
          ),
        ],
        const SizedBox(height: 12),
        FilledButton(
          key: const Key('fiveSave'),
          onPressed: _busy || typed == null ? null : () => _save(item),
          child: Text(_busy ? tr('Saving…') : tr('Save')),
        ),
      ],
    );
  }

  Widget _box(
    CountedItem item,
    TextEditingController controller,
    Key key, {
    required String label,
    String? unit,
    String? helper,
    bool isFirst = false,
  }) {
    return TextField(
      key: key,
      controller: controller,
      focusNode: isFirst ? _firstBox : null,
      keyboardType: TextInputType.number,
      inputFormatters: [
        FilteringTextInputFormatter.digitsOnly,
        LengthLimitingTextInputFormatter(5),
      ],
      textInputAction:
          isFirst && item.pack != null ? TextInputAction.next : TextInputAction.done,
      style: Theme.of(context).textTheme.titleLarge,
      // With the keyboard up, the button under the box is in sight too.
      scrollPadding: EdgeInsets.fromLTRB(
          20, 20, 20, 20 + MediaQuery.textScalerOf(context).scale(item.pack == null ? 90 : 135)),
      decoration: InputDecoration(labelText: label, suffixText: unit, helperText: helper),
      onChanged: (_) => setState(() {}),
      onSubmitted: isFirst && item.pack != null ? null : (_) => _save(item),
    );
  }

  /// All there is to say of an item that was counted, and what to do next.
  Widget _details(FiveItems data, BranchCount branch, CountedItem item) {
    final theme = Theme.of(context);
    final said = [
      if (item.isTold)
        tr('Counted {counted} against {expected}.', {
          'counted': Money.quantity(item.counted),
          'expected': Money.quantity(item.shouldBe),
        }),
      if (item.state == CountState.again) tr('It was counted only once.'),
      if (item.firstCounted != null)
        tr('At first it was {count}.', {'count': Money.quantity(item.firstCounted)}),
      if (item.fitsSinceTold) tr('It fits only since the app said how many there should be.'),
      if (item.explained != null)
        tr('{count} were sold before the count, on a phone without a connection.',
            {'count': Money.quantity(item.explained)}),
    ];
    final before = item.rightBefore;
    final who = [
      if (item.countedBy != null && item.countedAt != null)
        tr('By {name}, {when}.', {
          'name': item.countedBy,
          'when': Money.dateTime(item.countedAt),
        }),
      if (before != null)
        before.by == null
            ? tr('Last right on {day}.', {'day': Money.date(before.day)})
            : tr('Last right on {day}, counted by {name}.',
                {'day': Money.date(before.day), 'name': before.by}),
      if (item.putRightAt != null)
        item.putRightBy == null
            ? tr('The stock was put right.')
            : tr('The stock was put right by {name}.', {'name': item.putRightBy}),
    ];
    final note = item.note;
    final mayStill = data.mayCount && item.isTold && item.putRightAt == null;
    final next = data.mayCount ? branch.after(item.id) : null;
    final isMissing = (item.difference ?? 0) < 0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        for (final sentence in said) Text(sentence, style: theme.textTheme.bodyLarge),
        if (who.isNotEmpty) ...[
          if (said.isNotEmpty) const SizedBox(height: 4),
          for (final sentence in who) Text(sentence, style: theme.textTheme.bodySmall),
        ],
        if (note != null) ...[
          const SizedBox(height: 10),
          Row(
            key: const Key('fiveNote'),
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(Icons.notes, size: 20, color: context.palette.muted),
              const SizedBox(width: 10),
              Expanded(child: Text(note)),
            ],
          ),
        ],
        if (mayStill) ...[
          const SizedBox(height: 12),
          WarnNote(
            key: const Key('fiveHint'),
            icon: Icons.lightbulb_outline,
            text: isMissing
                ? tr('Was it sold, and the sale not written down? Write it down, then count again.')
                : tr('Did goods come in that are not written down? Write them down, then count again.'),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              Expanded(
                child: OutlinedButton(
                  key: const Key('fiveCountAgain'),
                  onPressed: _busy
                      ? null
                      : () {
                          setState(() {
                            _clear();
                            _isAgain = true;
                          });
                          _firstBox.requestFocus();
                        },
                  child: Text(tr('Count again')),
                ),
              ),
              if (next != null) ...[
                const SizedBox(width: 8),
                Expanded(
                  child: FilledButton(
                    key: const Key('fiveNext'),
                    onPressed: _busy ? null : () => _turnToItem(next),
                    child: Text(tr('Next item')),
                  ),
                ),
              ],
            ],
          ),
        ],
        const SizedBox(height: 4),
        Wrap(
          children: [
            if (mayStill)
              TextButton.icon(
                key: const Key('fiveWhy'),
                onPressed: _busy ? null : () => _explain(item),
                icon: const Icon(Icons.edit_note, size: 20),
                label: Text(note == null ? tr('Do you know why?') : tr('Change the note')),
              ),
            if (item.mayPutRight)
              TextButton.icon(
                key: const Key('fivePutRight'),
                onPressed: _busy ? null : () => _putRight(item),
                icon: const Icon(Icons.build_outlined, size: 18),
                label: Text(tr('Put the stock right')),
              ),
            TextButton.icon(
              key: const Key('fiveHistory'),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => StockProductScreen(
                    productId: item.productId,
                    branchId: AppScope.of(context).hasManyBranches ? branch.id : null,
                  ),
                ),
              ),
              icon: const Icon(Icons.history, size: 20),
              label: Text(tr('What happened to it')),
            ),
          ],
        ),
      ],
    );
  }
}

/// How the day's items stand, on the page that closes the day.
class FiveItemsCard extends StatefulWidget {
  const FiveItemsCard({super.key, required this.day, this.branchId});

  final DateTime day;
  final String? branchId;

  @override
  State<FiveItemsCard> createState() => _FiveItemsCardState();
}

class _FiveItemsCardState extends State<FiveItemsCard> {
  FiveItems? _data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    if (!seesFiveItems(state.session)) return;
    try {
      final dynamic answer = await state.api.get('/stock/spot-check', query: {
        'day': widget.day.toIso8601String().substring(0, 10),
        if (widget.branchId != null) 'branch_id': widget.branchId!,
      });
      if (!mounted) return;
      setState(() => _data = FiveItems.fromJson(Map<String, dynamic>.from(answer as Map)));
    } on ApiException {
      // The day's figures stand without it.
    }
  }

  Future<void> _open() async {
    await Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => FiveItemsScreen(day: widget.day, branchId: widget.branchId),
    ));
    // Only the card asks again: a drawer half counted on its page stays.
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null || data.branches.isEmpty) return const SizedBox.shrink();
    final begun = data.branches.where((branch) => branch.isStarted).toList();
    // A day gone by where nobody counted has nothing to show.
    if (begun.isEmpty && !data.mayCount) return const SizedBox.shrink();

    final palette = context.palette;
    final wrong = begun.fold(0, (sum, branch) => sum + branch.wrong);
    final left = begun.fold(0, (sum, branch) => sum + branch.left);
    final all = begun.fold(0, (sum, branch) => sum + branch.items.length);
    final words = [
      if (wrong > 0)
        wrong == 1 ? tr('One item does not fit') : tr('{count} items do not fit', {'count': wrong}),
      if (left > 0) tr('{items} left to count', {'items': countOf(left, 'item')}),
      if (begun.isNotEmpty && wrong == 0 && left == 0)
        all == 1 ? tr('Right') : tr('All {count} are right', {'count': all}),
      if (begun.isEmpty)
        tr('Two minutes a day. The app picks them.')
      else if (begun.length < data.branches.length)
        tr('Not counted: {branches}', {
          'branches': [
            for (final branch in data.branches)
              if (!branch.isStarted) branch.name,
          ].join(', '),
        }),
    ];
    final colour = wrong > 0
        ? palette.warn
        : begun.isNotEmpty && left == 0
            ? palette.good
            : palette.info;
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        key: const Key('cashFiveItems'),
        leading: IconBadge(Icons.looks_5_outlined, colour: colour),
        title: Text(tr('Count five items')),
        subtitle: Text(words.join('\n')),
        trailing: const Icon(Icons.chevron_right),
        onTap: _open,
      ),
    );
  }
}
