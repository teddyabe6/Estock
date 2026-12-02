import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// The shop's branches: open one, rename one, close one (PRD 5).
///
/// A new branch starts with every product and none in stock, so the next
/// thing to do is count its shelves; the screen offers that straight away.
class BranchesScreen extends StatefulWidget {
  const BranchesScreen({super.key});

  @override
  State<BranchesScreen> createState() => _BranchesScreenState();
}

class _BranchesScreenState extends State<BranchesScreen> {
  List<Map<String, dynamic>> _branches = const [];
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
      final dynamic data = await api.get('/branches');
      if (!mounted) return;
      setState(() {
        _branches = (data as List<dynamic>)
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

  /// Add a branch, or change [branch].
  Future<void> _edit([Map<String, dynamic>? branch]) async {
    final state = AppScope.of(context);
    final saved = await showModalBottomSheet<Map<String, dynamic>>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (_) => _BranchSheet(branch: branch),
    );
    if (saved == null || !mounted) return;
    await _load();
    // Branches are in the session too: the till and the stock screens list them.
    await state.refresh();
    if (!mounted || branch != null) return;
    final count = state.session?.can('stock:count') ?? false;
    final countNow = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('{name} is open', {'name': saved['name']})),
        content: Text(tr('Every product is there, with none in stock. Count what is on its shelves.')),
        actions: [
          if (count)
            DialogActions(
              back: OutlinedButton(
                onPressed: () => Navigator.of(dialog).pop(false),
                child: Text(tr('Later')),
              ),
              confirm: FilledButton(
                key: const Key('countNewBranch'),
                onPressed: () => Navigator.of(dialog).pop(true),
                child: Text(tr('Count now')),
              ),
            )
          else
            FilledButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(tr('Done')),
            ),
        ],
      ),
    );
    if (countNow == true && mounted) {
      await Navigator.of(context).pushNamed('/stock/count', arguments: saved['id']);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final mayChange = AppScope.of(context).session?.can('branch:manage') ?? false;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Branches'))),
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
                        if (_error != null)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                            child: Text(_error!,
                                style: TextStyle(color: theme.colorScheme.error)),
                          ),
                        if (mayChange)
                          Padding(
                            padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
                            child: FilledButton.icon(
                              key: const Key('addBranch'),
                              onPressed: () => _edit(),
                              icon: const Icon(Icons.add_business_outlined),
                              label: Text(tr('Add a branch')),
                            ),
                          ),
                        SectionTitle(tr('Branches')),
                        TileGroup(
                          dividerIndent: 72,
                          children: [
                            for (final branch in _branches)
                              ListTile(
                                key: Key('branch-${branch['id']}'),
                                leading: const IconBadge(Icons.storefront_outlined),
                                title: Text(branch['name'] as String? ?? ''),
                                subtitle: _where(branch) == null
                                    ? null
                                    : Text(_where(branch)!),
                                trailing: branch['is_default'] == true
                                    ? StatusChip(status: 'ok', label: tr('main|branch'))
                                    : branch['is_active'] == false
                                        ? StatusChip(
                                            status: 'neutral',
                                            label: tr('closed|branch'))
                                        : null,
                                onTap: mayChange ? () => _edit(branch) : null,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
      ),
    );
  }

  static String? _where(Map<String, dynamic> branch) {
    final parts = [
      branch['address'] as String?,
      branch['phone'] as String?,
    ].whereType<String>().where((part) => part.trim().isNotEmpty);
    return parts.isEmpty ? null : parts.join(' · ');
  }
}

class _BranchSheet extends StatefulWidget {
  const _BranchSheet({this.branch});

  final Map<String, dynamic>? branch;

  @override
  State<_BranchSheet> createState() => _BranchSheetState();
}

class _BranchSheetState extends State<_BranchSheet> {
  final _form = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.branch?['name'] as String?);
  late final _phone = TextEditingController(text: widget.branch?['phone'] as String?);
  late final _address =
      TextEditingController(text: widget.branch?['address'] as String?);
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    super.dispose();
  }

  Future<void> _save({bool? active}) async {
    if (!(_form.currentState?.validate() ?? false)) return;
    final api = AppScope.of(context).api;
    final navigator = Navigator.of(context);
    String? orNull(TextEditingController field) =>
        field.text.trim().isEmpty ? null : field.text.trim();
    final body = {
      'name': _name.text.trim(),
      'phone': orNull(_phone),
      'address': orNull(_address),
      if (active != null) 'is_active': active,
    };
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final branch = widget.branch;
      final dynamic saved = branch == null
          ? await api.post('/branches', body: body)
          : await api.patch('/branches/${branch['id']}', body: body);
      navigator.pop(Map<String, dynamic>.from(saved as Map));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('This needs a connection')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _close() async {
    final name = _name.text.trim();
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Close {name}?', {'name': name})),
        content: Text(tr('Nobody can sell there until it opens again.')),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(dialog).pop(false),
              child: Text(tr('Cancel')),
            ),
            confirm: FilledButton(
              key: const Key('closeBranchConfirm'),
              onPressed: () => Navigator.of(dialog).pop(true),
              child: Text(tr('Close it')),
            ),
          ),
        ],
      ),
    );
    if (sure == true) await _save(active: false);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final branch = widget.branch;
    final closed = branch?['is_active'] == false;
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
                Text(branch == null ? tr('Add a branch') : tr('Change the branch'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                if (_error != null) ...[
                  Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                  const SizedBox(height: 8),
                ],
                TextFormField(
                  key: const Key('branchName'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: tr('Name of the branch')),
                  validator: (value) => (value ?? '').trim().isEmpty
                      ? tr('Type the name of the branch')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('branchPhone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(labelText: tr('Phone number (optional)')),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('branchAddress'),
                  controller: _address,
                  decoration: InputDecoration(labelText: tr('Address (optional)')),
                ),
                const SizedBox(height: 16),
                FilledButton(
                  key: const Key('branchSave'),
                  onPressed: _busy ? null : () => _save(),
                  child: Text(branch == null ? tr('Open the branch') : tr('Save')),
                ),
                // The main branch holds the shop's history; it cannot close.
                if (branch != null && branch['is_default'] != true) ...[
                  const SizedBox(height: 8),
                  closed
                      ? OutlinedButton(
                          key: const Key('reopenBranch'),
                          onPressed: _busy ? null : () => _save(active: true),
                          child: Text(tr('Open it again')),
                        )
                      : TextButton(
                          key: const Key('closeBranch'),
                          onPressed: _busy ? null : _close,
                          style: TextButton.styleFrom(
                              foregroundColor: theme.colorScheme.error),
                          child: Text(tr('Close this branch')),
                        ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
