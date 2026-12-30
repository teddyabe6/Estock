import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/money_in.dart' show transfers;
import '../widgets/common.dart';
import '../widgets/day_and_branch.dart';
import 'evening_message_screen.dart';
import 'five_items_screen.dart';
import 'money_in_screen.dart';

/// The ways of paying, in a shopkeeper's words.
const _methods = <String, String>{
  'cash': 'Cash',
  'telebirr': 'Telebirr',
  'cbe_birr': 'CBE Birr',
  'mobile_money': 'Mobile money',
  'bank_transfer': 'Bank transfer',
  'card': 'Card',
  'cheque': 'Cheque',
  'credit_note': 'Credit note',
  'other': 'Other',
};

/// What each way of paying is split into, and whether it went out.
const _parts = <(String, String, bool)>[
  ('sales', 'Taken at the till', false),
  ('debts', 'Debts paid back', false),
  ('refunds', 'Given back', true),
  ('suppliers', 'Paid to suppliers', true),
  ('expenses', 'Expenses', true),
];

/// End of the day: the money by each way of paying, and the drawer.
///
/// No report said what should be in the drawer at closing.  This adds up
/// the day — taken at the till and on debts paid back, less what went out
/// in cash — on top of what was in the drawer that morning.  Somebody counts
/// what is there; the count and the difference are kept.
class EndOfDayScreen extends StatefulWidget {
  const EndOfDayScreen({super.key, this.day});

  /// Opened on this day, rather than on today.
  final DateTime? day;

  @override
  State<EndOfDayScreen> createState() => _EndOfDayScreenState();
}

class _EndOfDayScreenState extends State<EndOfDayScreen> {
  late DateTime _day = widget.day ?? DateTime.now();
  String? _branchId;
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _offline = false;
  String? _error;
  bool _saving = false;

  /// How often the figures came in, for the card below them to come in anew.
  int _shown = 0;

  /// Which question the answer on its way belongs to: a slow one about
  /// another day is not this day's.
  int _asked = 0;
  final _float = TextEditingController();
  final _counted = TextEditingController();
  final _note = TextEditingController();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final branches = AppScope.of(context).session?.branches ?? const [];
      // One branch is its drawer; with several, the till's is where to start.
      _branchId = branches.length == 1
          ? branches.single.id
          : AppScope.of(context).tillBranch?.id;
      _load();
    });
  }

  @override
  void dispose() {
    _float.dispose();
    _counted.dispose();
    _note.dispose();
    super.dispose();
  }

  String get _dayText => _day.toIso8601String().substring(0, 10);

  Future<void> _load() async {
    final asked = ++_asked;
    setState(() => _loading = true);
    final state = AppScope.of(context);
    try {
      final dynamic answer = await state.api.get('/reports/cash-day', query: {
        'day': _dayText,
        if (_branchId != null) 'branch_id': _branchId!,
      });
      if (!mounted || asked != _asked) return;
      _show(Map<String, dynamic>.from(answer as Map));
    } on ApiException catch (error) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _loading = false;
        _offline = error.isNetworkError;
        _error = error.isNetworkError ? null : error.message;
      });
    }
  }

  /// Another day or branch.  What is on the screen is not its, and a count
  /// must not be saved against it.
  void _turnTo(VoidCallback change) {
    setState(() {
      change();
      _data = null;
      _offline = false;
      _error = null;
    });
    _load();
  }

  void _show(Map<String, dynamic> data) {
    final count = data['count'] as Map?;
    setState(() {
      _data = data;
      _shown++;
      _loading = false;
      _offline = false;
      _error = null;
      _float.text = (count?['opening_float'] ?? data['usual_float'] ?? '0') as String;
      _note.text = (count?['note'] as String?) ?? '';
      _counted.clear();
    });
  }

  double get _expected {
    final data = _data;
    if (data == null) return 0;
    return (Money.parse(_float.text.trim()) ?? 0) +
        (Money.parse(data['cash_in']) ?? 0) -
        (Money.parse(data['cash_out']) ?? 0);
  }

  Future<void> _save() async {
    final data = _data;
    final counted = Money.parse(_counted.text.trim());
    if (data == null || counted == null || data['branch_id'] == null) return;
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _saving = true);
    try {
      final dynamic answer = await state.api.put('/reports/cash-day/count', body: {
        'day': data['day'],
        'branch_id': data['branch_id'],
        'opening_float': (Money.parse(_float.text.trim()) ?? 0).toStringAsFixed(2),
        'counted': counted.toStringAsFixed(2),
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
      });
      if (!mounted) return;
      FocusScope.of(context).unfocus();
      _show(Map<String, dynamic>.from(answer as Map));
    } on ApiException catch (error) {
      messenger.showSnackBar(SnackBar(
        content: Text(error.isNetworkError
            ? tr('Saving the count needs a connection.')
            : error.message),
      ));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(tr('End of day'))),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
            children: [
              DayAndBranch(
                name: 'cash',
                day: _day,
                branchId: _branchId,
                onDay: (day) => _turnTo(() => _day = day),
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
              if (data != null)
                ..._figures(context, data)
              else if (_offline)
                NeedsConnection(onRetry: _load)
              else if (_loading)
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _figures(BuildContext context, Map<String, dynamic> data) {
    final theme = Theme.of(context);
    final session = AppScope.of(context).session;
    final currency = data['currency'] as String? ?? 'ETB';
    String money(Object? value) => Money.format(Money.parse(value), currency: currency);
    final ways = ((data['methods'] as List?) ?? const [])
        .map((way) => Map<String, dynamic>.from(way as Map))
        .where((way) =>
            way['method'] == 'cash' ||
            (Money.parse(way['money_in']) ?? 0) != 0 ||
            (Money.parse(way['money_out']) ?? 0) != 0)
        .toList();
    final count = data['count'] as Map?;

    return [
      SectionTitle(tr('Money by each way of paying')),
      Card(
        child: Column(
          children: [
            for (final way in ways)
              ListTile(
                key: Key('cashWay-${way['method']}'),
                title: Text(tr(_methods[way['method']] ?? way['method'] as String)),
                subtitle: Text(
                  [
                    for (final (key, label, out) in _parts)
                      if ((Money.parse(way[key]) ?? 0) != 0)
                        '${tr(label)}: ${out ? '− ' : ''}${money(way[key])}',
                  ].join('\n').ifEmpty(tr('Nothing came in or went out.')),
                ),
                trailing: Text(
                  money(way['net']),
                  style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
      MoneyInCard(
        key: ValueKey('moneyIn-$_shown'),
        day: DateTime.parse(data['day'] as String),
        branchId: data['branch_id'] as String?,
        hasTransfers: ways.any((way) =>
            transfers.contains(way['method']) && (Money.parse(way['money_in']) ?? 0) > 0),
      ),
      if (data['branch_id'] == null)
        Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Text(tr('Choose a branch to count its drawer.')),
        )
      else ...[
        SectionTitle(tr('The drawer at {branch}', {'branch': data['branch_name'] ?? ''})),
        Card(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Should be in the drawer'), style: theme.textTheme.labelLarge),
                Text(
                  Money.format(_expected, currency: currency),
                  key: const Key('cashExpected'),
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(
                  tr('{float} this morning, {in} in, {out} out.', {
                    'float': Money.format(Money.parse(_float.text.trim()) ?? 0, currency: currency),
                    'in': money(data['cash_in']),
                    'out': money(data['cash_out']),
                  }),
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (count != null) ...[
                  const SizedBox(height: 12),
                  _countSaid(context, Map<String, dynamic>.from(count), currency),
                ],
                const SizedBox(height: 16),
                TextField(
                  key: const Key('cashFloat'),
                  controller: _float,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(
                    labelText: tr('In the drawer this morning'),
                    helperText: tr('the change it started with'),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('cashCounted'),
                  controller: _counted,
                  keyboardType: const TextInputType.numberWithOptions(decimal: true),
                  decoration: InputDecoration(labelText: tr('Counted now')),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 12),
                TextField(
                  key: const Key('cashNote'),
                  controller: _note,
                  decoration: InputDecoration(
                    labelText: tr('Note'),
                    hintText: tr('e.g. a 100 birr note was torn'),
                  ),
                ),
                const SizedBox(height: 16),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    key: const Key('cashSave'),
                    onPressed: _saving || Money.parse(_counted.text.trim()) == null
                        ? null
                        : _save,
                    child: Text(count == null ? tr('Save the count') : tr('Count again')),
                  ),
                ),
              ],
            ),
          ),
        ),
      ],
      FiveItemsCard(
        key: ValueKey('fiveItems-$_shown'),
        day: DateTime.parse(data['day'] as String),
        branchId: data['branch_id'] as String?,
      ),
      // The drawer is counted, the transfers and the shelf are looked at: now
      // the one answer.  Opened from there, it is a step back instead.
      if (widget.day == null)
        Card(
          margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          clipBehavior: Clip.antiAlias,
          child: ListTile(
            key: const Key('cashDayAnswer'),
            leading: IconBadge(Icons.nightlight_outlined, colour: context.palette.info),
            title: Text(tr('How did the day go?')),
            subtitle: Text(
              (session?.eveningIsReady ?? false) && !session!.eveningIsOn
                  ? tr('All is good, or where to look. It can come on Telegram every evening.')
                  : tr('All is good, or where to look'),
            ),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) =>
                    EveningMessageScreen(day: DateTime.parse(data['day'] as String)),
              ),
            ),
          ),
        ),
    ];
  }

  Widget _countSaid(BuildContext context, Map<String, dynamic> count, String currency) {
    final theme = Theme.of(context);
    final difference = Money.parse(count['difference']) ?? 0;
    final said = difference == 0
        ? tr('Exactly right.')
        : difference > 0
            ? tr('{amount} more than expected.', {
                'amount': Money.format(difference, currency: currency),
              })
            : tr('{amount} short.', {
                'amount': Money.format(-difference, currency: currency),
              });
    final colour = difference == 0
        ? theme.colorScheme.primary
        : difference > 0
            ? theme.colorScheme.tertiary
            : theme.colorScheme.error;
    return Container(
      key: const Key('cashCount'),
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        border: Border.all(color: colour),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            '${tr('Counted {counted} against {expected}.', {
              'counted': Money.format(Money.parse(count['counted']), currency: currency),
              'expected': Money.format(Money.parse(count['expected']), currency: currency),
            })} $said',
            style: theme.textTheme.bodyMedium?.copyWith(
              color: colour,
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            [
              tr('By {name}, {when}.', {
                'name': count['counted_by_name'] ?? tr('someone'),
                'when': Money.dateTime(count['counted_at']),
              }),
              if (count['note'] != null) count['note'] as String,
            ].join(' '),
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

extension on String {
  String ifEmpty(String other) => isEmpty ? other : this;
}
