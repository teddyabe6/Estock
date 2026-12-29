import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../l10n/strings.dart';

/// What a customer already owed, copied out of the paper notebook
/// (docs/debt-page.md): no sale, and no goods leave the shelf.
///
/// Answers true once one is saved.
class OldDebtScreen extends StatefulWidget {
  const OldDebtScreen({super.key, required this.customerId, required this.name});

  final String customerId;
  final String name;

  @override
  State<OldDebtScreen> createState() => _OldDebtScreenState();
}

class _OldDebtScreenState extends State<OldDebtScreen> {
  final _amount = TextEditingController();
  final _whatFor = TextEditingController();

  /// Today, unless the notebook says another.
  DateTime? _takenOn;

  /// Null while no day was agreed.
  DateTime? _payBy;
  bool _saving = false;
  String? _error;

  /// Sent again after an answer that was lost, it is still one debt.
  final _idempotencyKey = Outbox.newId();

  @override
  void dispose() {
    _amount.dispose();
    _whatFor.dispose();
    super.dispose();
  }

  double get _value => double.tryParse(_amount.text.trim().replaceAll(',', '')) ?? 0;

  static DateTime get _today {
    final now = DateTime.now();
    return DateTime(now.year, now.month, now.day);
  }

  static DateTime _inDays(int days) {
    final today = _today;
    return DateTime(today.year, today.month, today.day + days);
  }

  Future<DateTime?> _pick({required DateTime from, required DateTime to, DateTime? shown}) =>
      showDatePicker(
        context: context,
        initialDate: shown ?? _today,
        firstDate: from,
        lastDate: to,
      );

  Future<void> _pickTakenOn() async {
    final day = await _pick(from: _inDays(-365 * 10), to: _today, shown: _takenOn);
    if (day != null && mounted) setState(() => _takenOn = day);
  }

  Future<void> _pickPayBy() async {
    final day = await _pick(from: _inDays(-365 * 10), to: _inDays(365 * 2), shown: _payBy);
    if (day != null && mounted) setState(() => _payBy = day);
  }

  Future<void> _save() async {
    final api = AppScope.of(context).api;
    final navigator = Navigator.of(context);
    String iso(DateTime day) => day.toIso8601String().substring(0, 10);
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await api.post('/customers/${widget.customerId}/debts', body: {
        'amount': Money.plain(_value),
        // Today goes unsaid, and is the server's own: this phone's clock may
        // be a day out.
        if (_takenOn != null) 'issued_on': iso(_takenOn!),
        if (_payBy != null) 'due_date': iso(_payBy!),
        if (_whatFor.text.trim().isNotEmpty) 'what_for': _whatFor.text.trim(),
        'idempotency_key': _idempotencyKey,
      });
      navigator.pop(true);
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = problem.isNetworkError
            ? tr('No connection. What you typed is still here — try again when you are online.')
            : problem.message;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final currency = AppScope.of(context).session?.currency ?? 'ETB';
    final inAWeek = _inDays(7);
    final inAMonth = _inDays(30);
    final isOtherDay = _payBy != null && _payBy != inAWeek && _payBy != inAMonth;

    Widget day(String label, DateTime? value, {required bool selected, required VoidCallback onTap, Key? key}) =>
        ChoiceChip(
          key: key,
          label: Text(value == null ? label : '$label · ${Money.dayMonth(value)}'),
          showCheckmark: false,
          selected: selected,
          onSelected: (_) => onTap(),
        );

    return Scaffold(
      appBar: AppBar(title: Text(tr('Write an old debt'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  Text(
                    customerName(widget.name),
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    tr('What they owed before you had Suqe. No stock is taken off.'),
                    style: theme.textTheme.bodyMedium
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('oldDebtAmount'),
                    controller: _amount,
                    autofocus: true,
                    keyboardType: const TextInputType.numberWithOptions(decimal: true),
                    inputFormatters: [
                      FilteringTextInputFormatter.allow(RegExp(r'[0-9.,]')),
                    ],
                    decoration: InputDecoration(
                      labelText: tr('How much?'),
                      suffixText: Money.symbol(currency),
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('oldDebtWhatFor'),
                    controller: _whatFor,
                    maxLength: 255,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: tr('What for'),
                      hintText: tr('optional — sugar and oil, say'),
                      counterText: '',
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(tr('When they took it'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      day(
                        tr('Today'),
                        null,
                        selected: _takenOn == null,
                        onTap: () => setState(() => _takenOn = null),
                      ),
                      ChoiceChip(
                        key: const Key('oldDebtTakenOn'),
                        label: Text(_takenOn == null ? tr('Another day…') : Money.date(_takenOn)),
                        showCheckmark: false,
                        selected: _takenOn != null,
                        onSelected: (_) => _pickTakenOn(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(tr('To be paid by'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      day(
                        tr('No date agreed'),
                        null,
                        selected: _payBy == null,
                        onTap: () => setState(() => _payBy = null),
                      ),
                      day(
                        tr('In 7 days'),
                        inAWeek,
                        key: const Key('oldDebtInAWeek'),
                        selected: _payBy == inAWeek,
                        onTap: () => setState(() => _payBy = inAWeek),
                      ),
                      day(
                        tr('In 30 days'),
                        inAMonth,
                        selected: _payBy == inAMonth,
                        onTap: () => setState(() => _payBy = inAMonth),
                      ),
                      ChoiceChip(
                        key: const Key('oldDebtPayBy'),
                        label: Text(isOtherDay ? Money.date(_payBy) : tr('Another day…')),
                        showCheckmark: false,
                        selected: isOtherDay,
                        onSelected: (_) => _pickPayBy(),
                      ),
                    ],
                  ),
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: FilledButton(
                key: const Key('oldDebtSave'),
                onPressed: _value > 0 && !_saving ? _save : null,
                child: Text(_saving ? tr('Saving…') : tr('Save')),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
