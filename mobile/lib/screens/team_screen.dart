import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/phone.dart';
import '../l10n/strings.dart';
import '../models/session.dart';
import '../widgets/common.dart';

/// What a worker can be made from the phone, each said plainly.
///
/// Making somebody an owner gives them everything, the business itself
/// included; that stays a deliberate step on the web.
const workerRoles = <(String, String, String)>[
  (
    'salesperson',
    'Salesperson',
    'Sells and looks after customers. Does not see costs or profit.',
  ),
  (
    'stock_user',
    'Stock keeper',
    'Receives deliveries, counts and moves stock. Does not sell.',
  ),
  ('manager', 'Manager', 'Runs the shop day to day, and sees the reports.'),
];

/// A role as a person says it: the same words as when adding somebody.
String roleLabel(String? code) {
  for (final (each, label, _) in workerRoles) {
    if (each == code) return tr(label);
  }
  return code == 'owner' ? tr('Owner') : tr((code ?? '').replaceAll('_', ' '));
}

/// The people who work here, and how somebody new joins (PRD 6).
///
/// An owner adds a worker by name and phone number and gets a six-digit
/// code to hand over — in person, or read out on the phone.  The worker
/// types it into the app with their number, and nobody needs an email.  The
/// same kind of code is how a worker who forgot their password gets back in.
class TeamScreen extends StatefulWidget {
  const TeamScreen({super.key});

  @override
  State<TeamScreen> createState() => _TeamScreenState();
}

class _TeamScreenState extends State<TeamScreen> {
  List<Map<String, dynamic>> _members = const [];
  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    try {
      final dynamic data = await api.get('/team');
      if (!mounted) return;
      setState(() {
        _members = (data as List<dynamic>)
            .map((item) => Map<String, dynamic>.from(item as Map))
            .toList();
        _loading = false;
        _offline = false;
        _error = null;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
      });
    }
  }

  Future<void> _add() async {
    final added = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => const _AddWorkerSheet(),
    );
    if (added == null || !mounted) return;
    await _load();
    if (mounted) await showAccessCode(context, added);
  }

  Future<void> _giveCode(Map<String, dynamic> member) async {
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final dynamic given = await api.post('/team/${member['id']}/access-code');
      await _load();
      if (mounted) {
        await showAccessCode(context, Map<String, dynamic>.from(given as Map));
      }
    } on ApiException catch (exception) {
      messenger.showSnackBar(SnackBar(
        content: Text(exception.isNetworkError
            ? tr('Giving a code needs a connection.')
            : exception.message),
      ));
    }
  }

  /// What can be done for one person: see their code again, or give a new
  /// one.  Not for oneself, and not for an owner.
  Future<void> _open(Map<String, dynamic> member) async {
    final state = AppScope.of(context);
    final user = Map<String, dynamic>.from(member['user'] as Map);
    final invited = member['status'] == 'invited';
    final me = user['id'] == state.session?.userId;
    final owner = member['role_name'] == 'owner';
    final code = member['access_code'] as String?;
    if (me || (owner && !invited)) return;

    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) {
        final theme = Theme.of(sheet);
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(user['full_name'] as String? ?? '',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 4),
                Text(
                  invited
                      ? tr('They have not joined yet.')
                      : tr('If they forgot their password, give them a new code.'),
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 16),
                if (code != null) ...[
                  OutlinedButton(
                    key: const Key('showCodeAgain'),
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      showAccessCode(context, member);
                    },
                    child: Text(tr('Show the code again')),
                  ),
                  const SizedBox(height: 8),
                ],
                FilledButton(
                  key: const Key('giveNewCode'),
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    _giveCode(member);
                  },
                  child: Text(tr('Give a new code')),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final mayManage = state.session?.can('user:manage') ?? false;

    return Scaffold(
      appBar: AppBar(title: Text(tr('Staff'))),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? NeedsConnection(onRetry: () {
                    setState(() => _loading = true);
                    _load();
                  })
                : RefreshIndicator(
                    onRefresh: _load,
                    child: ListView(
                      padding: const EdgeInsets.only(bottom: 24),
                      children: [
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                          child: Text(
                            tr('Add a worker with their phone number. You get a 6-digit code to give them; they type it into Suqe on their phone.'),
                            style: theme.textTheme.bodyMedium?.copyWith(
                              color: theme.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                            child: Text(
                              _error!,
                              style: TextStyle(color: theme.colorScheme.error),
                            ),
                          ),
                        if (mayManage)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
                            child: FilledButton.icon(
                              key: const Key('addWorker'),
                              onPressed: _add,
                              icon: const Icon(Icons.person_add_alt_1),
                              label: Text(tr('Add a worker')),
                            ),
                          ),
                        SectionTitle(tr('People who work here')),
                        TileGroup(
                          dividerIndent: 72,
                          children: [
                            for (final member in _members)
                              _row(member, mayManage: mayManage),
                          ],
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  Widget _row(Map<String, dynamic> member, {required bool mayManage}) {
    final user = Map<String, dynamic>.from(member['user'] as Map);
    final name = user['full_name'] as String? ?? '';
    final contact = user['phone'] as String? ?? user['email'] as String? ?? '';
    final role = roleLabel(member['role_name'] as String?);
    final status = member['status'] as String? ?? '';
    return ListTile(
      key: Key('member-${member['id']}'),
      leading: Monogram(name),
      title: Text(name),
      subtitle: Text([role, if (contact.isNotEmpty) contact].join(' · ')),
      trailing: status == 'invited'
          ? StatusChip(status: 'warning', label: tr('not joined yet'))
          : status == 'disabled'
              ? StatusChip(status: 'neutral', label: tr('turned off'))
              : null,
      onTap: mayManage ? () => _open(member) : null,
    );
  }
}

/// The code, big, with what to do with it — and a message to send it in.
Future<void> showAccessCode(BuildContext context, Map<String, dynamic> member) {
  final code = member['access_code'] as String?;
  if (code == null || code.length != 6) return Future.value();
  final name = (Map<String, dynamic>.from(member['user'] as Map))['full_name'] as String? ?? '';
  final joining = member['access_code_purpose'] == 'join';
  final shop = AppScope.of(context).session?.tenantName ?? tr('Suqe');
  final messenger = ScaffoldMessenger.of(context);
  final spaced = '${code.substring(0, 3)} ${code.substring(3)}';

  return showDialog<void>(
    context: context,
    builder: (dialog) {
      final theme = Theme.of(dialog);
      return AlertDialog(
        scrollable: true,
        title: Text(tr('Give {name} this code', {'name': name})),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Read out one digit at a time, as somebody would say it.
            Text(
              spaced,
              key: const Key('accessCode'),
              semanticsLabel: code.split('').join(' '),
              textAlign: TextAlign.center,
              style: theme.textTheme.displaySmall?.copyWith(
                fontWeight: FontWeight.w700,
                letterSpacing: 4,
              ),
            ),
            const SizedBox(height: 12),
            Text(joining
                ? tr('On their phone they open Suqe, tap “I have a code”, and type their phone number and this code. It works for 7 days.')
                : tr('They open Suqe, tap “I have a code”, type their phone number and this code, and choose a new password. It works until tomorrow.')),
          ],
        ),
        actions: [
          TextButton(
            key: const Key('copyCode'),
            onPressed: () async {
              await Clipboard.setData(ClipboardData(
                text: tr('Suqe code for {shop}: {code}. Open Suqe, tap “I have a code”, then type your phone number and this code.', {
                  'shop': shop,
                  'code': code,
                }),
              ));
              messenger.showSnackBar(SnackBar(
                content: Text(tr('Copied. Paste it into a message to send it.')),
              ));
            },
            child: Text(tr('Copy the message')),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(tr('Done')),
          ),
        ],
      );
    },
  );
}

class _AddWorkerSheet extends StatefulWidget {
  const _AddWorkerSheet();

  @override
  State<_AddWorkerSheet> createState() => _AddWorkerSheetState();
}

class _AddWorkerSheetState extends State<_AddWorkerSheet> {
  final _form = GlobalKey<FormState>();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  String _role = workerRoles.first.$1;

  /// Off unless asked: somebody new works in the main branch, the way the
  /// web adds them, and a branch opened later is not theirs by default.
  bool _everyBranch = false;
  Set<String>? _branches;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  /// The branches ticked, starting with the main one.
  Set<String> _chosen(List<Branch> branches) => _branches ??= {
        if (branches.isNotEmpty)
          branches.firstWhere((b) => b.isDefault, orElse: () => branches.first).id,
      };

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final state = AppScope.of(context);
    final chosen = _chosen(state.session?.branches ?? const []);
    final everyBranch = _everyBranch;
    if (!everyBranch && chosen.isEmpty) {
      setState(() => _error = tr('Choose at least one branch'));
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final navigator = Navigator.of(context);
    try {
      final dynamic added = await state.api.post('/team/invite', body: {
        'full_name': _name.text.trim(),
        'phone': _phone.text.trim(),
        'role_name': _role,
        'all_branches': everyBranch,
        if (!everyBranch) 'branch_ids': chosen.toList(),
      });
      navigator.pop(Map<String, dynamic>.from(added as Map));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('Adding a worker needs a connection.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final branches = AppScope.of(context).session?.branches ?? const [];
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Form(
            key: _form,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Add a worker'), style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  const SizedBox(height: 8),
                ],
                TextFormField(
                  key: const Key('addWorkerName'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: tr('Their name')),
                  validator: (value) =>
                      (value ?? '').trim().length < 2 ? tr('Type their name') : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('addWorkerPhone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: tr('Their phone number'),
                    hintText: '0911 22 33 44',
                    errorMaxLines: 3,
                  ),
                  // Their mobile: the number they sign in with, which the
                  // server takes only from Ethio Telecom or Safaricom.
                  validator: (value) => ethiopianMobile(value) != null
                      ? null
                      : tr(
                          'Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44'),
                ),
                const SizedBox(height: 16),
                Text(tr('What they do'), style: theme.textTheme.labelLarge),
                for (final (code, label, explain) in workerRoles)
                  RadioListTile<String>(
                    key: Key('role-$code'),
                    contentPadding: EdgeInsets.zero,
                    value: code,
                    groupValue: _role,
                    title: Text(tr(label)),
                    subtitle: Text(tr(explain)),
                    onChanged: (picked) => setState(() => _role = picked ?? _role),
                  ),
                if (branches.length > 1) ...[
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: Text(tr('Every branch')),
                    value: _everyBranch,
                    onChanged: (value) => setState(() => _everyBranch = value),
                  ),
                  if (!_everyBranch)
                    Wrap(
                      spacing: 8,
                      children: [
                        for (final branch in branches)
                          FilterChip(
                            label: Text(branch.name),
                            selected: _chosen(branches).contains(branch.id),
                            onSelected: (on) => setState(() => on
                                ? _chosen(branches).add(branch.id)
                                : _chosen(branches).remove(branch.id)),
                          ),
                      ],
                    ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('addWorkerSubmit'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Add, and get the code')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
