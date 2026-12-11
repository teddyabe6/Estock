import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../l10n/strings.dart';
import '../models/product_group.dart';
import '../widgets/common.dart';

/// The kinds of goods the shop's products are grouped under: the few a new
/// shop starts with, and its own.  Rename one, remove one, add one.
///
/// Changes need a connection; the list itself is the phone's copy when
/// there is none, so the kinds can still be looked at.
class ProductGroupsScreen extends StatefulWidget {
  const ProductGroupsScreen({super.key});

  @override
  State<ProductGroupsScreen> createState() => _ProductGroupsScreenState();
}

class _ProductGroupsScreenState extends State<ProductGroupsScreen> {
  bool _loading = true;
  bool _busy = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final state = AppScope.of(context);
    await state.refreshGroups();
    if (mounted) setState(() => _loading = false);
  }

  /// Run a change, and say plainly what went wrong if it did not happen.
  Future<void> _change(Future<void> Function() work, String done) async {
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await work();
      messenger.showSnackBar(SnackBar(content: Text(done)));
    } on ApiException catch (exception) {
      messenger.showSnackBar(SnackBar(
        content: Text(exception.isNetworkError
            ? tr('Changing the kinds needs a connection.')
            : exception.message),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _add() async {
    final state = AppScope.of(context);
    final name = await _askName(context, title: tr('Add a kind'));
    if (name == null || !mounted) return;
    await _change(() => state.addGroup(name), tr('{name} added.', {'name': name}));
  }

  Future<void> _rename(ProductGroup group) async {
    final state = AppScope.of(context);
    final name = await _askName(context, title: tr('Rename'), current: group.name);
    if (name == null || name == group.name || !mounted) return;
    await _change(
      () => state.renameGroup(group, name),
      tr('Now called {name}.', {'name': name}),
    );
  }

  Future<void> _remove(ProductGroup group) async {
    final state = AppScope.of(context);
    final sure = await showDialog<bool>(
      context: context,
      builder: (dialog) => AlertDialog(
        title: Text(tr('Remove {name}?', {'name': group.name})),
        content: Text(group.productCount == 0
            ? tr('No product is in it.')
            : tr('{products} are in it. They stay, with no kind.',
                {'products': countOf(group.productCount, 'product')})),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialog).pop(false),
            child: Text(tr('Cancel')),
          ),
          FilledButton(
            key: const Key('confirmRemoveGroup'),
            onPressed: () => Navigator.of(dialog).pop(true),
            child: Text(tr('Remove')),
          ),
        ],
      ),
    );
    if (sure != true || !mounted) return;
    await _change(
      () => state.removeGroup(group),
      tr('{name} removed.', {'name': group.name}),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final state = AppScope.of(context);
    final groups = [...state.groups]
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

    return Scaffold(
      appBar: AppBar(
        title: Text(tr('Kinds of goods')),
        actions: const [HelpButton(HelpTopic.productGroups)],
      ),
      floatingActionButton: FloatingActionButton.extended(
        key: const Key('addGroup'),
        onPressed: _busy ? null : _add,
        icon: const Icon(Icons.add),
        label: Text(tr('Add a kind')),
      ),
      body: SafeArea(
        child: _loading && groups.isEmpty
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: const EdgeInsets.only(bottom: 96),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                    child: Text(
                      tr('Kinds put your goods in groups, so they are easy to find.'),
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                  if (_busy) const LinearProgressIndicator(),
                  if (groups.isEmpty)
                    EmptyState(
                      icon: Icons.category_outlined,
                      title: tr('No kinds yet'),
                      message: tr('Add one, like Drinks or Clothes.'),
                    )
                  else
                    TileGroup(
                      dividerIndent: 70,
                      children: [
                        for (final group in groups)
                          ListTile(
                            key: Key('group-${group.id}'),
                            leading: const IconBadge(Icons.category_outlined),
                            title: Text(group.name),
                            subtitle: Text(group.productCount == 0
                                ? tr('No products yet')
                                : countOf(group.productCount, 'product')),
                            onTap: _busy ? null : () => _rename(group),
                            trailing: IconButton(
                              key: Key('removeGroup-${group.id}'),
                              tooltip: tr('Remove'),
                              icon: const Icon(Icons.delete_outline),
                              onPressed: _busy ? null : () => _remove(group),
                            ),
                          ),
                      ],
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
                    child: Text(
                      tr('Tap a kind to change its name.'),
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                ],
              ),
      ),
    );
  }
}

/// Ask for a kind's name; null if the question was put away.
Future<String?> _askName(
  BuildContext context, {
  required String title,
  String? current,
}) =>
    showDialog<String>(
      context: context,
      builder: (_) => _NameDialog(title: title, current: current),
    );

/// The question itself, owning its text box so the box outlives the
/// dialog's closing animation.
class _NameDialog extends StatefulWidget {
  const _NameDialog({required this.title, this.current});

  final String title;
  final String? current;

  @override
  State<_NameDialog> createState() => _NameDialogState();
}

class _NameDialogState extends State<_NameDialog> {
  late final _name = TextEditingController(text: widget.current);

  @override
  void dispose() {
    _name.dispose();
    super.dispose();
  }

  void _done() {
    final name = _name.text.trim();
    if (name.isNotEmpty) Navigator.of(context).pop(name);
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: TextField(
        key: const Key('groupName'),
        controller: _name,
        autofocus: true,
        textCapitalization: TextCapitalization.sentences,
        decoration: InputDecoration(
          labelText: tr('Name of the kind'),
          hintText: tr('Spices, say'),
        ),
        onSubmitted: (_) => _done(),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr('Cancel')),
        ),
        FilledButton(
          key: const Key('saveGroup'),
          onPressed: _done,
          child: Text(tr('Save')),
        ),
      ],
    );
  }
}
