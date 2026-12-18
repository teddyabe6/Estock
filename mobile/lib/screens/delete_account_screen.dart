import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';

/// Deleting one's own account (Google Play; Proclamation 1321/2024).
///
/// Says first what goes with it: for somebody who works in a shop, only the
/// account, at once; for a shop's only owner, the shop and all its records
/// after a wait they can change their mind in.  The password proves it is
/// them, and a box to tick says they understood.
class DeleteAccountScreen extends StatefulWidget {
  const DeleteAccountScreen({super.key});

  @override
  State<DeleteAccountScreen> createState() => _DeleteAccountScreenState();
}

class _DeleteAccountScreenState extends State<DeleteAccountScreen> {
  final _password = TextEditingController();

  /// What deleting would take with it; null until the server has said.
  List<Map<String, dynamic>>? _shops;
  int _days = 30;
  bool _understood = false;
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _preview());
  }

  @override
  void dispose() {
    _password.dispose();
    super.dispose();
  }

  String _say(ApiException exception) => exception.isNetworkError
      ? tr('Deleting the account needs a connection.')
      : exception.message;

  Future<void> _preview() async {
    final api = AppScope.of(context).api;
    try {
      final dynamic reply = await api.get('/auth/account/deletion');
      if (!mounted) return;
      final answer = Map<String, dynamic>.from(reply as Map);
      setState(() {
        _days = (answer['grace_days'] as num?)?.toInt() ?? 30;
        _shops = [
          for (final shop in (answer['shops'] as List<dynamic>? ?? const []))
            Map<String, dynamic>.from(shop as Map),
        ];
      });
    } on ApiException catch (exception) {
      if (mounted) setState(() => _error = _say(exception));
    }
  }

  Future<void> _delete() async {
    if (_busy || !_understood || _password.text.isEmpty) return;
    final state = AppScope.of(context);
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    Map<String, dynamic> outcome;
    try {
      final dynamic reply = await state.api.post(
        '/auth/account/delete',
        body: {'password': _password.text},
      );
      outcome = Map<String, dynamic>.from(reply as Map);
    } on ApiException catch (exception) {
      if (mounted) {
        setState(() {
          _error = _say(exception);
          _busy = false;
        });
      }
      return;
    }
    if (!mounted) return;
    // The password is typed; the keyboard would only squeeze what comes next.
    FocusScope.of(context).unfocus();
    if (outcome['erased_now'] == true) {
      await showDialog<void>(
        context: context,
        barrierDismissible: false,
        builder: (dialog) => AlertDialog(
          scrollable: true,
          title: Text(tr('Your account is deleted')),
          content: Text(tr('You can no longer sign in. Thank you for using Suqe.')),
          actions: [
            FilledButton(
              key: const Key('deletedClose'),
              onPressed: () => Navigator.of(dialog).pop(),
              child: Text(tr('Close')),
            ),
          ],
        ),
      );
      await state.signOut();
      navigator.popUntil((route) => route.isFirst);
      return;
    }
    // The shop waits for its day; every screen now says which.
    await state.refresh();
    if (!mounted) return;
    final shops = [
      for (final shop in (outcome['shops'] as List<dynamic>? ?? const []))
        Map<String, dynamic>.from(shop as Map),
    ];
    await showDialog<void>(
      context: context,
      builder: (dialog) => AlertDialog(
        scrollable: true,
        title: Text(tr('Your shop will be deleted')),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final shop in shops)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(tr('{shop} and all its records will be deleted on {date}.', {
                  'shop': '${shop['name']}',
                  'date': Money.date(shop['erase_on']),
                })),
              ),
            Text(tr('Changed your mind? Tap “Keep the shop” at the top of the screen before that day.')),
          ],
        ),
        actions: [
          FilledButton(
            key: const Key('scheduledClose'),
            onPressed: () => Navigator.of(dialog).pop(),
            child: Text(tr('Close')),
          ),
        ],
      ),
    );
    navigator.popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final shops = _shops;
    final owner = shops != null && shops.isNotEmpty;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Delete your account'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Container(
                  key: const Key('deleteError'),
                  padding: const EdgeInsets.all(12),
                  decoration: BoxDecoration(
                    color: theme.colorScheme.errorContainer,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Text(
                    _error!,
                    style: TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              if (shops == null && _error == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (shops != null) ...[
                if (owner) ...[
                  Text(
                    tr('You are the only owner of {shops}.', {
                      'shops': shops.map((shop) => '${shop['name']}').join(', '),
                    }),
                    style: theme.textTheme.titleMedium,
                  ),
                  const SizedBox(height: 8),
                  Text(tr('The shop and all its records will be deleted {days} days after you confirm.',
                      {'days': '$_days'})),
                  const SizedBox(height: 8),
                  Text(tr('Its online shop closes at once. Until the day, you can keep the shop.')),
                  const SizedBox(height: 8),
                  Text(
                    tr('Take a copy first: on the web, Reports and Credit can download your records.'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ] else ...[
                  Text(tr('Your account is deleted at once.'),
                      style: theme.textTheme.titleMedium),
                  const SizedBox(height: 8),
                  Text(tr('You leave every shop and can no longer sign in.')),
                  const SizedBox(height: 8),
                  Text(
                    tr('Your name stays on the sales you made. They are the shop\'s records.'),
                    style: theme.textTheme.bodySmall
                        ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                  ),
                ],
                const SizedBox(height: 20),
                TextField(
                  key: const Key('deletePassword'),
                  controller: _password,
                  obscureText: !_showPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: tr('Your password'),
                    helperText: tr('To prove it is you'),
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? tr('Hide the password')
                          : tr('Show the password'),
                      icon: Icon(_showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () => setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                  onChanged: (_) => setState(() {}),
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  key: const Key('deleteUnderstood'),
                  contentPadding: EdgeInsets.zero,
                  controlAffinity: ListTileControlAffinity.leading,
                  value: _understood,
                  title: Text(owner
                      ? tr('I understand my shop will be deleted')
                      : tr('I understand this cannot be undone')),
                  onChanged: (value) => setState(() => _understood = value ?? false),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('deleteAccount'),
                  style: FilledButton.styleFrom(
                    backgroundColor: theme.colorScheme.error,
                    foregroundColor: theme.colorScheme.onError,
                  ),
                  onPressed: _busy || !_understood || _password.text.isEmpty
                      ? null
                      : _delete,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Delete my account')),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}
