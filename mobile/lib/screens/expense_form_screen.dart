import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/offline/outbox.dart';
import '../l10n/strings.dart';
import '../models/expense.dart';

/// Writing down money spent: what it went on, how much, and when.
///
/// Asks only what somebody holding the receipt knows.  Who was paid and a
/// note are there for the owner reading it later, and are only asked for
/// when the money went on "other", where the list says nothing by itself.
class ExpenseFormScreen extends StatefulWidget {
  const ExpenseFormScreen({super.key});

  @override
  State<ExpenseFormScreen> createState() => _ExpenseFormScreenState();
}

const _methods = <(String, String)>[
  ('cash', 'Cash'),
  ('telebirr', 'Telebirr'),
  ('cbe_birr', 'CBE Birr'),
  ('bank_transfer', 'Bank transfer'),
];

class _ExpenseFormScreenState extends State<ExpenseFormScreen> {
  final _amount = TextEditingController();
  final _paidTo = TextEditingController();
  final _note = TextEditingController();
  String? _category;
  String _method = 'cash';

  /// Days before today: 0 today, 1 yesterday; or a day picked by hand.
  int _daysBack = 0;
  DateTime? _picked;
  String? _branchId;
  bool _saving = false;
  String? _error;
  String _idempotencyKey = Outbox.newId();

  @override
  void dispose() {
    _amount.dispose();
    _paidTo.dispose();
    _note.dispose();
    super.dispose();
  }

  double? get _value => double.tryParse(_amount.text.trim().replaceAll(',', ''));

  DateTime get _day {
    final now = DateTime.now();
    return _picked ?? DateTime(now.year, now.month, now.day - _daysBack);
  }

  /// What is still missing, in the order somebody would fix it.
  String? get _missing {
    if (_category == null) return tr('Choose what the money was for');
    final value = _value;
    if (value == null || value <= 0) return tr('Type how much was spent');
    if (_category == 'other' &&
        _note.text.trim().isEmpty &&
        _paidTo.text.trim().isEmpty) {
      return tr('Write what this expense was for');
    }
    return null;
  }

  Future<void> _pickDay() async {
    final now = DateTime.now();
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: now.subtract(const Duration(days: 365)),
      lastDate: now,
    );
    if (picked != null && mounted) setState(() => _picked = picked);
  }

  Future<void> _save() async {
    if (_missing != null) return;
    final state = AppScope.of(context);
    final branches = state.branches;
    setState(() {
      _saving = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    String iso(DateTime day) => day.toIso8601String().substring(0, 10);
    try {
      final dynamic response = await state.api.post('/expenses', body: {
        'category': _category,
        'amount': Money.plain(_value),
        // Today goes unsaid, so the server's own today is used: the phone's
        // clock may be a day out, and today is what was meant.
        if (_picked != null || _daysBack > 0) 'spent_on': iso(_day),
        if (branches.length > 1 && _branchId != null) 'branch_id': _branchId,
        'payment_method': _method,
        if (_paidTo.text.trim().isNotEmpty) 'paid_to': _paidTo.text.trim(),
        if (_note.text.trim().isNotEmpty) 'note': _note.text.trim(),
        'idempotency_key': _idempotencyKey,
      });
      _idempotencyKey = Outbox.newId();
      navigator.pop(Expense.fromJson(Map<String, dynamic>.from(response as Map)));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('No connection. What you typed is still here — try again when you are online.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final currency = state.session?.currency ?? 'ETB';
    final branches = state.branches;
    _branchId ??= branches.map((b) => b.id).firstOrNull;
    final missing = _missing;
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);

    return Scaffold(
      appBar: AppBar(title: Text(tr('Add an expense'))),
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 12, 16, 16),
                children: [
                  Text(tr('What was the money for?'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final category in expenseCategories)
                        ChoiceChip(
                          key: Key('expenseCategory-$category'),
                          label: Text(expenseCategoryLabel(category)),
                          showCheckmark: false,
                          selected: _category == category,
                          onSelected: (_) => setState(() => _category = category),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('expenseAmount'),
                    controller: _amount,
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
                  const SizedBox(height: 16),
                  Text(tr('When?'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      ChoiceChip(
                        label: Text(tr('Today')),
                        showCheckmark: false,
                        selected: _picked == null && _daysBack == 0,
                        onSelected: (_) => setState(() {
                          _picked = null;
                          _daysBack = 0;
                        }),
                      ),
                      ChoiceChip(
                        label: Text(tr('Yesterday')),
                        showCheckmark: false,
                        selected: _picked == null && _daysBack == 1,
                        onSelected: (_) => setState(() {
                          _picked = null;
                          _daysBack = 1;
                        }),
                      ),
                      ChoiceChip(
                        key: const Key('expenseOtherDay'),
                        label: Text(_picked == null
                            ? tr('Another day…')
                            : Money.date(_picked)),
                        showCheckmark: false,
                        selected: _picked != null,
                        onSelected: (_) => _pickDay(),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  Text(tr('Paid with'), style: theme.textTheme.titleSmall),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 6,
                    runSpacing: 6,
                    children: [
                      for (final (value, label) in _methods)
                        ChoiceChip(
                          label: Text(tr(label)),
                          showCheckmark: false,
                          selected: _method == value,
                          onSelected: (_) => setState(() => _method = value),
                        ),
                    ],
                  ),
                  const SizedBox(height: 16),
                  TextField(
                    key: const Key('expensePaidTo'),
                    controller: _paidTo,
                    maxLength: 120,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: tr('Paid to (optional)'),
                      hintText: tr('the landlord, a porter…'),
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('expenseNote'),
                    controller: _note,
                    maxLength: 2000,
                    textCapitalization: TextCapitalization.sentences,
                    decoration: InputDecoration(
                      labelText: _category == 'other'
                          ? tr('What was it for?')
                          : tr('Note (optional)'),
                      counterText: '',
                    ),
                    onChanged: (_) => setState(() {}),
                  ),
                  if (branches.length > 1) ...[
                    const SizedBox(height: 12),
                    DropdownButtonFormField<String>(
                      isExpanded: true,
                      value: _branchId,
                      decoration: InputDecoration(labelText: tr('Branch')),
                      items: [
                        for (final branch in branches)
                          DropdownMenuItem(value: branch.id, child: Text(branch.name)),
                      ],
                      onChanged: (value) => setState(() => _branchId = value),
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  ],
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (missing != null)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 6),
                      child: Text(missing, style: muted, textAlign: TextAlign.center),
                    ),
                  FilledButton(
                    key: const Key('expenseSave'),
                    onPressed: missing != null || _saving ? null : _save,
                    child: Text(_saving ? tr('Saving…') : tr('Save expense')),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
