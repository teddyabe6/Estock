import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../models/stock.dart';
import '../widgets/common.dart';
import 'stock_request_screen.dart';
import '../l10n/strings.dart';

/// Stock moving between branches, and the asking that comes before it (PRD 9).
///
/// A branch that has run out asks; whoever runs the branch being asked allows
/// or refuses; the branch that asked takes it up, and only then does anything
/// move.  All of it is one record, so what was asked for, allowed, refused
/// and actually moved reads as one history rather than two.
///
/// Cards rather than a table: a phone has one column, and three of the four
/// things on a row here are sentences.
class StockTransfersScreen extends StatefulWidget {
  const StockTransfersScreen({super.key});

  @override
  State<StockTransfersScreen> createState() => _StockTransfersScreenState();
}

class _StockTransfersScreenState extends State<StockTransfersScreen> {
  List<StockTransfer> _transfers = const [];
  bool _loading = true;
  bool _offline = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    try {
      final dynamic rows =
          await state.api.get('/stock/transfers', query: {'limit': '100'});
      if (!mounted) return;
      setState(() {
        _transfers = (rows as List<dynamic>)
            .map((item) => StockTransfer.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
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

  Future<void> _act(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    final state = AppScope.of(context);
    try {
      await action();
      await _load();
      // The badge on the Stock tab counts what is still waiting.
      await state.refresh();
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final session = state.session;
    final mine = state.branches.map((branch) => branch.id).toSet();
    final mayAsk = (session?.can('stock:transfer') ?? false) && mine.length > 1;

    final toDecide = _transfers
        .where((transfer) =>
            transfer.awaitsDecision &&
            (session?.can('stock:transfer_approve') ?? false) &&
            mine.contains(transfer.fromBranchId))
        .toList();
    final toAccept = _transfers
        .where((transfer) =>
            transfer.awaitsAcceptance && mine.contains(transfer.toBranchId))
        .toList();
    // Sent by the other branch and not yet said to have arrived.  Until
    // somebody answers, the stock has left one shelf and is on nobody's.
    final onTheWay = _transfers
        .where((transfer) =>
            transfer.awaitsReceipt &&
            (session?.can('stock:transfer') ?? false) &&
            mine.contains(transfer.toBranchId))
        .toList();

    return Scaffold(
      // One way in, not two: the button that says what it does is the one
      // worth keeping.
      appBar: AppBar(title: Text(tr('Transfers'))),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? EmptyState(
                    icon: Icons.cloud_off,
                    title: tr('Transfers need a connection'),
                    message:
                        tr('Asking for stock and answering a request both go straight to the ledger, so neither can wait in the outbox.'),
                  )
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 16),
                      children: [
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
                            child: Text(
                              _error!,
                              style: TextStyle(
                                  color: Theme.of(context).colorScheme.error),
                            ),
                          ),
                        if (toDecide.isNotEmpty) ...[
                          SectionTitle(tr('Waiting for you ({count})',
                              {'count': toDecide.length})),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                            child: Text(
                              tr('Allowing it does not move anything yet — the branch that asked still has to take it up.'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ),
                          for (final transfer in toDecide)
                            _card(context, transfer, _decisionActions(transfer)),
                        ],
                        if (toAccept.isNotEmpty) ...[
                          SectionTitle(tr('Yours to take up ({count})',
                              {'count': toAccept.length})),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                            child: Text(
                              tr('Taking it up moves the stock now: it leaves the other branch and arrives at yours.'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ),
                          for (final transfer in toAccept)
                            _card(context, transfer, _acceptActions(transfer)),
                        ],
                        if (onTheWay.isNotEmpty) ...[
                          SectionTitle(tr('On its way to you ({count})',
                              {'count': onTheWay.length})),
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
                            child: Text(
                              tr('It has already left the other branch. Say so when it arrives, and it goes on your shelves.'),
                              style: Theme.of(context)
                                  .textTheme
                                  .bodySmall
                                  ?.copyWith(
                                    color: Theme.of(context)
                                        .colorScheme
                                        .onSurfaceVariant,
                                  ),
                            ),
                          ),
                          for (final transfer in onTheWay)
                            _card(context, transfer, _arrivalActions(transfer)),
                        ],
                        SectionTitle(tr('Everything between branches')),
                        if (_transfers.isEmpty)
                          EmptyState(
                            icon: Icons.swap_horiz,
                            title: tr('Nothing between branches yet'),
                            message:
                                tr('Ask another branch for stock when you run short, and it will all be recorded here.'),
                          )
                        else
                          for (final transfer in _transfers)
                            _card(context, transfer, const []),
                      ],
                    ),
                  ),
      ),
      // Two ways to start a move, side by side: send what you have to
      // spare, or ask for what you have run out of.  Asking was the only
      // one here, which made loading a lorry for another shop a request
      // somebody then had to allow and somebody else take up.
      bottomNavigationBar: mayAsk && !_loading && !_offline
          ? SafeArea(
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
                child: Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        key: const Key('sendStock'),
                        onPressed:
                            _busy ? null : () => _start(context, send: true),
                        icon: const Icon(Icons.north_east),
                        label: Text(tr('Send stock')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: FilledButton.icon(
                        key: const Key('askForStock'),
                        onPressed:
                            _busy ? null : () => _start(context, send: false),
                        icon: const Icon(Icons.south_west),
                        label: Text(tr('Ask for stock')),
                      ),
                    ),
                  ],
                ),
              ),
            )
          : null,
    );
  }

  Future<void> _start(BuildContext context, {required bool send}) async {
    final state = AppScope.of(context);
    final sent = await Navigator.of(context).push<bool>(
      MaterialPageRoute(
        builder: (_) => StockRequestScreen(sending: send),
      ),
    );
    if (sent ?? false) {
      await _load();
      // The badge on the Stock tab counts what is still waiting.
      await state.refresh();
    }
  }

  /// Ask for the note first, then post.  The client is taken before the
  /// dialog opens, because by the time it closes this widget may be gone and
  /// the context with it.
  Future<void> _answer(
    String path, {
    required String title,
    required String hint,
    required String confirm,
    bool required = false,
  }) async {
    final api = AppScope.of(context).api;
    final note = await _noteDialog(
      title: title,
      hint: hint,
      confirm: confirm,
      required: required,
    );
    if (note == null) return;
    await _act(() async {
      await api.post(path, body: {'note': note.isEmpty ? null : note});
    });
  }

  List<Widget> _decisionActions(StockTransfer transfer) => [
        TextButton(
          onPressed: _busy
              ? null
              : () => _answer(
                    '/stock/transfers/${transfer.id}/approve',
                    title: tr('Allow {reference}?',
                        {'reference': transfer.reference}),
                    hint: tr('Note for the branch that asked (optional)'),
                    confirm: tr('Allow it'),
                  ),
          child: Text(tr('Allow')),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => _answer(
                    '/stock/transfers/${transfer.id}/reject',
                    title: tr('Turn down {reference}?',
                        {'reference': transfer.reference}),
                    hint: tr('Say why — they will read it'),
                    confirm: tr('Turn it down'),
                    required: true,
                  ),
          child: Text(tr('Turn down')),
        ),
      ];

  List<Widget> _acceptActions(StockTransfer transfer) => [
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  final api = AppScope.of(context).api;
                  if (!await _confirmAccept(transfer)) return;
                  await _act(() async {
                    await api.post('/stock/transfers/${transfer.id}/accept');
                  });
                },
          child: Text(tr('Take it')),
        ),
        TextButton(
          onPressed: _busy
              ? null
              : () => _answer(
                    '/stock/transfers/${transfer.id}/cancel',
                    title: tr('No longer need it?'),
                    hint: tr('Why (optional)'),
                    confirm: tr('Cancel the request'),
                  ),
          child: Text(tr('Not any more')),
        ),
      ];

  List<Widget> _arrivalActions(StockTransfer transfer) => [
        FilledButton(
          onPressed: _busy
              ? null
              : () async {
                  final api = AppScope.of(context).api;
                  if (!await _confirmArrival(transfer)) return;
                  await _act(() async {
                    // Everything that was sent, unless somebody says less:
                    // a short delivery is corrected by counting the shelf.
                    await api.post(
                      '/stock/transfers/${transfer.id}/receive',
                      body: {'received': <String, String>{}},
                    );
                  });
                },
          child: Text(tr('It arrived')),
        ),
      ];

  Widget _card(
    BuildContext context,
    StockTransfer transfer,
    List<Widget> actions,
  ) {
    final theme = Theme.of(context);
    final when = transfer.decidedAt ?? transfer.requestedAt;
    final who = transfer.decidedByName ?? transfer.requestedByName;

    return Card(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Expanded(
                  child: Text(
                    transfer.route,
                    style: theme.textTheme.titleSmall
                        ?.copyWith(fontWeight: FontWeight.w600),
                  ),
                ),
                StatusChip(
                  status: transfer.status,
                  label: transfer.statusLabel,
                ),
              ],
            ),
            const SizedBox(height: 6),
            for (final line in transfer.lines)
              Text(
                '${line.name} × ${Money.quantity(line.quantity)}',
                style: theme.textTheme.bodyMedium,
              ),
            if (transfer.note != null && transfer.note!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                '“${transfer.note}”',
                style: theme.textTheme.bodySmall
                    ?.copyWith(fontStyle: FontStyle.italic),
              ),
            ],
            if (transfer.decisionNote != null &&
                transfer.decisionNote!.isNotEmpty) ...[
              const SizedBox(height: 4),
              Text(
                transfer.decisionNote!,
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
            const SizedBox(height: 4),
            Text(
              [
                transfer.reference,
                if (who != null) who,
                if (when != null) Money.dateTime(when),
              ].join(' · '),
              style: theme.textTheme.bodySmall
                  ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
            ),
            if (actions.isNotEmpty) ...[
              const SizedBox(height: 8),
              // Equal halves rather than a right-aligned row: these are the
              // two answers to one question, and both have to be a thumb
              // wide.  (The app's filled buttons ask for the full width, so
              // a plain Row would overflow and draw nothing at all.)
              Row(
                children: [
                  for (final action in actions) ...[
                    Expanded(child: action),
                    if (action != actions.last) const SizedBox(width: 8),
                  ],
                ],
              ),
              const SizedBox(height: 6),
            ] else
              const SizedBox(height: 6),
          ],
        ),
      ),
    );
  }

  /// The note that goes with a decision.  Returns null when the user backs
  /// out, so "no note" and "never mind" cannot be confused.
  Future<String?> _noteDialog({
    required String title,
    required String hint,
    required String confirm,
    bool required = false,
  }) {
    return askForReason(
      context,
      title: title,
      hint: hint,
      confirm: confirm,
      minLength: required ? 1 : 0,
    );
  }

  /// Saying it arrived puts it on the shelves, so it is read back first.
  Future<bool> _confirmArrival(StockTransfer transfer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Did all of it arrive?')),
        content: Text(
          '${transfer.lines.map((line) => '${line.name} × '
              '${Money.quantity(line.quantity)}').join('\n')}\n\n'
          '${tr('goes on the shelves at {branch} now. If some of it is missing, say it arrived and then count the shelf.', {'branch': transfer.toBranchName ?? tr('your branch')})}',
        ),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(tr('Not yet')),
            ),
            confirm: FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('It arrived')),
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }

  /// Taking up a request moves stock, so it is worth one clear sentence first.
  Future<bool> _confirmAccept(StockTransfer transfer) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Bring it across?')),
        content: Text(
          '${transfer.lines.map((line) => '${line.name} × '
              '${Money.quantity(line.quantity)}').join('\n')}\n\n'
          '${tr('leaves {from} and arrives at {to} now.', {'from': transfer.fromBranchName ?? tr('the other branch'), 'to': transfer.toBranchName ?? tr('yours')})}',
        ),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(tr('Back')),
            ),
            confirm: FilledButton(
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('Take it')),
            ),
          ),
        ],
      ),
    );
    return confirmed ?? false;
  }
}
