import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/debt_page.dart';
import '../widgets/common.dart';
import '../widgets/guide_link.dart';

/// Where this shop's customers pay: the accounts on each customer's own page
/// (docs/debt-page.md), and for whoever serves to read out to one.
///
/// Whoever changes a number here has the customers' money sent to themselves,
/// so only the owner may, and every change is written down with who made it.
class PayToScreen extends StatefulWidget {
  const PayToScreen({super.key});

  @override
  State<PayToScreen> createState() => _PayToScreenState();
}

class _PayToScreenState extends State<PayToScreen> {
  PayTo? _payTo;
  bool _offline = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    try {
      final dynamic said = await api.get('/business/pay-to');
      if (!mounted) return;
      setState(() {
        _payTo = PayTo.fromJson(Map<String, dynamic>.from(said as Map));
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

  /// Every change is saved at once: there is nothing left to press after it.
  Future<void> _save(List<PayAccount> accounts, String said) async {
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic answer = await api.put('/business/pay-to', body: {
        'accounts': [for (final one in accounts) one.toJson()],
      });
      if (!mounted) return;
      setState(() => _payTo = PayTo.fromJson(Map<String, dynamic>.from(answer as Map)));
      messenger
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(content: Text(said)));
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() => _error =
          problem.isNetworkError ? tr('This needs a connection') : problem.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Add an account, or change or take off the one at [index].
  Future<void> _edit([int? index]) async {
    final payTo = _payTo!;
    final answer = await showModalBottomSheet<({PayAccount? account})>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => _AccountSheet(
        payTo: payTo,
        account: index == null ? null : payTo.accounts[index],
      ),
    );
    if (answer == null || !mounted) return;
    final accounts = [...payTo.accounts];
    final account = answer.account;
    if (account == null) {
      accounts.removeAt(index!);
    } else if (index == null) {
      accounts.add(account);
    } else {
      accounts[index] = account;
    }
    await _save(accounts, account == null ? tr('Removed.') : tr('Saved.'));
  }

  Future<void> _copy(PayAccount account) async {
    final messenger = ScaffoldMessenger.of(context);
    await Clipboard.setData(ClipboardData(text: account.bare));
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(tr('Copied'))));
  }

  @override
  Widget build(BuildContext context) {
    final payTo = _payTo;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Where customers pay'))),
      body: SafeArea(
        child: payTo != null
            ? _body(context, payTo)
            : _offline
                ? NeedsConnection(onRetry: _load)
                : _error != null
                    ? EmptyState(icon: Icons.error_outline, title: _error!)
                    : const Center(child: CircularProgressIndicator()),
      ),
    );
  }

  Widget _body(BuildContext context, PayTo payTo) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final muted = theme.textTheme.bodyMedium
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final readOnly = AppScope.of(context).session?.readOnly ?? false;
    final mayChange = payTo.mayChange && !readOnly;
    return ListView(
      padding: const EdgeInsets.fromLTRB(0, 12, 0, 32),
      children: [
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 20),
          child: Text(
            tr('Your accounts show on each customer’s own page, with a button to copy the number.'),
            style: muted,
          ),
        ),
        const Align(
          alignment: AlignmentDirectional.centerStart,
          child: Padding(
            padding: EdgeInsets.fromLTRB(8, 4, 20, 0),
            child: GuideLink(key: Key('payToGuide'), topic: 'remind'),
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
            child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ),
        const SizedBox(height: 12),
        if (payTo.accounts.isEmpty)
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 8, 20, 8),
            child: Text(
              mayChange ? tr('None yet.') : tr('None yet. The owner of the shop writes them.'),
              key: const Key('payToNone'),
            ),
          )
        else
          TileGroup(
            dividerIndent: 68,
            children: [
              for (final (index, account) in payTo.accounts.indexed)
                ListTile(
                  key: Key('payTo-$index'),
                  leading: IconBadge(Icons.account_balance_outlined, colour: palette.good),
                  // The number is what is read out, and typed by the customer.
                  title: Text(
                    account.spoken,
                    style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
                  ),
                  subtitle: Text(
                    [account.bankName, if (account.name case final name?) name].join('\n'),
                  ),
                  trailing: IconButton(
                    key: Key('payToCopy-$index'),
                    tooltip: tr('Copy'),
                    icon: const Icon(Icons.copy, size: 20),
                    onPressed: () => _copy(account),
                  ),
                  onTap: mayChange && !_busy ? () => _edit(index) : null,
                ),
            ],
          ),
        if (mayChange && payTo.accounts.length < PayTo.most)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
            child: OutlinedButton.icon(
              key: const Key('payToAdd'),
              onPressed: _busy ? null : _edit,
              icon: const Icon(Icons.add),
              label: Text(tr('Add an account')),
            ),
          ),
        if (_busy)
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: LinearProgressIndicator(),
          ),
      ],
    );
  }
}

/// A bank we have no name for, which the owner types.
const _otherBank = 'other';

/// One account: which bank, the number, and whose name is on it.
///
/// Answers with the account, with none to take it off, or with nothing at
/// all when whoever opened it goes back.
class _AccountSheet extends StatefulWidget {
  const _AccountSheet({required this.payTo, this.account});

  final PayTo payTo;
  final PayAccount? account;

  @override
  State<_AccountSheet> createState() => _AccountSheetState();
}

class _AccountSheetState extends State<_AccountSheet> {
  late String _bank;
  final _typedBank = TextEditingController();
  final _number = TextEditingController();
  final _name = TextEditingController();

  @override
  void initState() {
    super.initState();
    final account = widget.account;
    if (account == null) {
      final others = widget.payTo.accounts;
      // The first they have not written yet: telebirr, for most.
      _bank = widget.payTo.banks
              .map((bank) => bank.key)
              .where((key) => !others.any((one) => one.bank == key))
              .firstOrNull ??
          _otherBank;
      // The name on it is most often the same person's.
      _name.text = others.firstOrNull?.name ?? '';
    } else {
      final isKnown = widget.payTo.banks.any((bank) => bank.key == account.bank);
      _bank = isKnown ? account.bank : _otherBank;
      if (!isKnown) _typedBank.text = account.bank;
      _number.text = account.number;
      _name.text = account.name ?? '';
    }
  }

  @override
  void dispose() {
    _typedBank.dispose();
    _number.dispose();
    _name.dispose();
    super.dispose();
  }

  bool get _isPhone => PayAccount.paidByPhone.contains(_bank);

  bool get _isReady =>
      _number.text.trim().isNotEmpty &&
      (_bank != _otherBank || _typedBank.text.trim().isNotEmpty);

  void _done() => Navigator.of(context).pop((
        account: PayAccount(
          bank: _bank == _otherBank ? _typedBank.text.trim() : _bank,
          bankName: '',
          name: _name.text.trim(),
          number: _number.text.trim(),
        ),
      ));

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                widget.account == null ? tr('Add an account') : tr('Change this account'),
                style: theme.textTheme.titleMedium,
              ),
              const SizedBox(height: 16),
              DropdownButtonFormField<String>(
                key: const Key('payToBank'),
                isExpanded: true,
                value: _bank,
                decoration: InputDecoration(labelText: tr('Bank')),
                items: [
                  for (final bank in widget.payTo.banks)
                    DropdownMenuItem(value: bank.key, child: Text(bank.name)),
                  DropdownMenuItem(value: _otherBank, child: Text(tr('Another bank'))),
                ],
                onChanged: (value) => setState(() => _bank = value ?? _bank),
              ),
              if (_bank == _otherBank) ...[
                const SizedBox(height: 12),
                TextField(
                  key: const Key('payToTypedBank'),
                  controller: _typedBank,
                  maxLength: 60,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: tr('Name of the bank'),
                    counterText: '',
                  ),
                  onChanged: (_) => setState(() {}),
                ),
              ],
              const SizedBox(height: 12),
              TextField(
                key: const Key('payToNumber'),
                controller: _number,
                maxLength: 40,
                keyboardType: _isPhone ? TextInputType.phone : TextInputType.text,
                decoration: InputDecoration(
                  labelText: _isPhone ? tr('Phone number') : tr('Account number'),
                  counterText: '',
                ),
                onChanged: (_) => setState(() {}),
              ),
              const SizedBox(height: 12),
              TextField(
                key: const Key('payToName'),
                controller: _name,
                maxLength: 80,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: tr('Name on the account'),
                  hintText: tr('optional'),
                  counterText: '',
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                key: const Key('payToSave'),
                onPressed: _isReady ? _done : null,
                child: Text(tr('Save')),
              ),
              if (widget.account != null)
                TextButton(
                  key: const Key('payToRemove'),
                  onPressed: () => Navigator.of(context).pop((account: null)),
                  child: Text(
                    tr('Remove'),
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }
}
