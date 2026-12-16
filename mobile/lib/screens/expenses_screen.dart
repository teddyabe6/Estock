import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/expense.dart';
import '../widgets/common.dart';
import 'expense_form_screen.dart';
import 'reports_screen.dart' show reportQuery;

/// Money spent that bought no stock — rent, wages, transport, tea — and
/// where it went.
///
/// Whoever pays for something writes it down here.  The owner, and a
/// manager for their branches, sees every expense and the totals by what
/// the money went on; anybody else sees what they wrote down themselves.
/// A mistake is cancelled with a reason, never deleted, and leaves the
/// totals.
class ExpensesScreen extends StatefulWidget {
  const ExpensesScreen({super.key, this.today});

  /// Today, for tests; the real one otherwise.
  final DateTime? today;

  @override
  State<ExpensesScreen> createState() => _ExpensesScreenState();
}

const _periods = <(String, String)>[
  ('today', 'Today'),
  ('7d', 'Last 7 days'),
  ('month', 'This month'),
  ('year', 'This year'),
];

class _ExpensesScreenState extends State<ExpensesScreen> {
  String _period = 'month';
  List<Expense> _expenses = const [];
  double _listTotal = 0;
  int _count = 0;
  Map<String, dynamic>? _summary;
  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  DateTime get _today => widget.today ?? DateTime.now();

  static String _iso(DateTime day) => day.toIso8601String().substring(0, 10);

  /// The first day of [_period], as the server counts it — or as the phone's
  /// calendar does, when "this month" is an Ethiopian month.
  String _from() {
    final query = reportQuery(_period, _today);
    final from = query['date_from'];
    if (from != null) return from;
    final today = DateTime(_today.year, _today.month, _today.day);
    switch (_period) {
      case 'today':
        return _iso(today);
      case '7d':
        return _iso(today.subtract(const Duration(days: 6)));
      case 'year':
        return _iso(DateTime(today.year));
      default:
        return _iso(DateTime(today.year, today.month));
    }
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    final state = AppScope.of(context);
    final seesAll = state.session?.can('expense:view') ?? false;
    try {
      final dynamic page = await state.api.get('/expenses', query: {
        'limit': '200',
        'date_from': _from(),
      });
      Map<String, dynamic>? summary;
      if (seesAll) {
        final dynamic report = await state.api
            .get('/reports/expenses', query: reportQuery(_period, _today));
        summary = Map<String, dynamic>.from(report as Map);
      }
      if (!mounted) return;
      final payload = Map<String, dynamic>.from(page as Map);
      setState(() {
        _expenses = (payload['items'] as List<dynamic>)
            .map((item) => Expense.fromJson(Map<String, dynamic>.from(item as Map)))
            .toList();
        _count = (payload['total'] as num?)?.toInt() ?? _expenses.length;
        _listTotal = Money.parse(payload['total_amount']) ?? 0;
        _summary = summary;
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

  Future<void> _add() async {
    final saved = await Navigator.of(context).push<Expense>(
      MaterialPageRoute(builder: (_) => const ExpenseFormScreen()),
    );
    if (saved == null || !mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(tr('Expense {number} saved: {amount} for {what}.', {
        'number': saved.number,
        'amount': Money.format(saved.amount, currency: saved.currency),
        'what': expenseCategoryLabel(saved.category),
      })),
    ));
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final session = state.session;
    final mayAdd = (session?.can('expense:create') ?? false) && !(session?.readOnly ?? false);

    return Scaffold(
      appBar: AppBar(title: Text(tr('Expenses'))),
      floatingActionButton: mayAdd
          ? FloatingActionButton.extended(
              key: const Key('expenseAdd'),
              onPressed: _add,
              icon: const Icon(Icons.add),
              label: Text(tr('Add an expense')),
            )
          : null,
      body: SafeArea(
        child: Column(
          children: [
            SizedBox(
              // Tall enough for a chip's 48-pixel tap target.
              height: 52,
              child: ListView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.symmetric(horizontal: 12),
                children: [
                  for (final (value, label) in _periods)
                    Padding(
                      padding: const EdgeInsets.only(right: 6),
                      child: ChoiceChip(
                        label: Text(tr(label)),
                        showCheckmark: false,
                        selected: _period == value,
                        onSelected: (_) {
                          setState(() => _period = value);
                          _load();
                        },
                      ),
                    ),
                ],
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
        title: tr('Expenses need a connection'),
        message: tr('Connect to the internet, then pull down to try again.'),
      );
    }
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final seesAll = state.session?.can('expense:view') ?? false;
    final summary = _summary;

    return RefreshIndicator(
      onRefresh: _load,
      child: ListView(
        padding: const EdgeInsets.only(bottom: 96),
        children: [
          if (seesAll && summary != null) ..._whereItWent(context, summary, currency),
          SectionTitle(seesAll ? tr('Every expense') : tr('What you wrote down')),
          if (_expenses.isEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
              child: Text(
                tr('Nothing spent in this period'),
                style: TextStyle(color: Theme.of(context).colorScheme.onSurfaceVariant),
              ),
            )
          else ...[
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 4),
              child: Text(
                tr('{count} · {amount}, cancelled ones left out', {
                  'count': countOf(_count, 'expense'),
                  'amount': Money.format(_listTotal, currency: currency),
                }),
                style: Theme.of(context).textTheme.bodySmall?.copyWith(
                      color: Theme.of(context).colorScheme.onSurfaceVariant,
                    ),
              ),
            ),
            for (final expense in _expenses) _row(context, expense),
          ],
        ],
      ),
    );
  }

  /// The month's spending by what it went on, biggest first, each with a
  /// bar for its share of the whole.
  List<Widget> _whereItWent(
      BuildContext context, Map<String, dynamic> summary, String currency) {
    final theme = Theme.of(context);
    final total = Money.parse(summary['total']) ?? 0;
    final rows = (summary['by_category'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final people = (summary['by_person'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    return [
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: 11),
        child: StatTile(
          key: const Key('expensesSpent'),
          label: tr('Spent'),
          value: Money.format(total, currency: currency),
          note: countOf((summary['count'] as num?)?.toInt() ?? 0, 'expense'),
          icon: Icons.payments_outlined,
          accent: context.palette.warn,
        ),
      ),
      if (rows.isNotEmpty) ...[
        SectionTitle(tr('Where the money went')),
        for (final row in rows)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 6, 20, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(expenseCategoryLabel('${row['category']}')),
                    ),
                    Text(
                      Money.format(row['total'], currency: currency),
                      style: const TextStyle(fontWeight: FontWeight.w600),
                    ),
                  ],
                ),
                const SizedBox(height: 4),
                ClipRRect(
                  borderRadius: BorderRadius.circular(4),
                  child: LinearProgressIndicator(
                    value: total > 0 ? (Money.parse(row['total']) ?? 0) / total : 0,
                    minHeight: 6,
                    backgroundColor: theme.colorScheme.surfaceContainerHighest,
                  ),
                ),
              ],
            ),
          ),
      ],
      if (people.length > 1) ...[
        SectionTitle(tr('Who spent it')),
        for (final row in people)
          ListTile(
            dense: true,
            title: Text('${row['name'] ?? tr('Someone who has left')}'),
            trailing: Text(Money.format(row['total'], currency: currency)),
          ),
      ],
    ];
  }

  Widget _row(BuildContext context, Expense expense) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final mine = expense.recordedById == state.session?.userId;
    final said = [expense.paidTo, expense.note]
        .whereType<String>()
        .where((text) => text.trim().isNotEmpty)
        .join(' · ');
    return ListTile(
      key: Key('expense-${expense.id}'),
      title: Text(expenseCategoryLabel(expense.category)),
      subtitle: Facts([
        if (said.isNotEmpty) said,
        Money.date(expense.spentOn),
        expense.number,
        if (!mine && expense.recordedByName != null) expense.recordedByName!,
        if (expense.isCancelled)
          tr('Cancelled: {reason}', {'reason': expense.voidReason ?? ''}),
      ]),
      trailing: Column(
        mainAxisAlignment: MainAxisAlignment.center,
        crossAxisAlignment: CrossAxisAlignment.end,
        children: [
          Text(
            Money.format(expense.amount, currency: expense.currency),
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
              decoration: expense.isCancelled ? TextDecoration.lineThrough : null,
              color: expense.isCancelled ? theme.colorScheme.onSurfaceVariant : null,
            ),
          ),
          if (expense.isCancelled)
            StatusChip(status: 'voided', label: tr('Cancelled')),
        ],
      ),
      onTap: () => _open(expense),
    );
  }

  /// One expense in full, and the way to cancel it for whoever may.
  Future<void> _open(Expense expense) async {
    final state = AppScope.of(context);
    final session = state.session;
    final mayCancel = !expense.isCancelled &&
        !(session?.readOnly ?? false) &&
        ((session?.can('expense:view') ?? false) ||
            expense.recordedById == session?.userId);
    final cancel = await showModalBottomSheet<bool>(
      context: context,
      showDragHandle: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        final muted = theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(expenseCategoryLabel(expense.category),
                    style: theme.textTheme.titleMedium),
                Text(
                  Money.format(expense.amount, currency: expense.currency),
                  style: theme.textTheme.headlineSmall,
                ),
                const SizedBox(height: 8),
                Facts([
                  expense.number,
                  Money.date(expense.spentOn),
                  _method(expense.paymentMethod),
                  if (expense.branchName != null && state.hasManyBranches)
                    expense.branchName!,
                ]),
                if ((expense.paidTo ?? '').isNotEmpty)
                  Text(tr('Paid to {name}', {'name': expense.paidTo}), style: muted),
                if ((expense.note ?? '').isNotEmpty) Text(expense.note!, style: muted),
                if (expense.recordedByName != null)
                  Text(tr('Written down by {name}', {'name': expense.recordedByName}),
                      style: muted),
                if (expense.isCancelled)
                  Text(
                    tr('Cancelled by {name}: {reason}', {
                      'name': expense.voidedByName ?? '',
                      'reason': expense.voidReason ?? '',
                    }),
                    style: muted?.copyWith(color: theme.colorScheme.error),
                  ),
                if (mayCancel) ...[
                  const SizedBox(height: 12),
                  OutlinedButton.icon(
                    key: const Key('expenseCancel'),
                    onPressed: () => Navigator.of(sheet).pop(true),
                    icon: const Icon(Icons.undo),
                    label: Text(tr('Cancel this expense')),
                  ),
                ],
              ],
            ),
          ),
        );
      },
    );
    if (cancel != true || !mounted) return;
    final reason = await askForReason(
      context,
      title: tr('Why cancel {number}?', {'number': expense.number}),
      body: tr('It stays in the list, marked, and leaves the totals.'),
      label: tr('Reason'),
      confirm: tr('Cancel it'),
      minLength: 3,
    );
    if (reason == null || !mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      await state.api.post('/expenses/${expense.id}/void', body: {'reason': reason});
      messenger.showSnackBar(SnackBar(
        content: Text(tr('{number} is cancelled.', {'number': expense.number})),
      ));
      await _load();
    } on ApiException catch (exception) {
      messenger.showSnackBar(SnackBar(
        content: Text(exception.isNetworkError
            ? tr('No connection. Try again when you are online.')
            : exception.message),
      ));
    }
  }

  static String _method(String method) => switch (method) {
        'cash' => tr('Cash'),
        'telebirr' => tr('Telebirr'),
        'cbe_birr' => tr('CBE Birr'),
        'bank_transfer' => tr('Bank transfer'),
        'mobile_money' => tr('Mobile money'),
        'card' => tr('Card'),
        'cheque' => tr('Cheque'),
        _ => tr('Other|payment'),
      };
}
