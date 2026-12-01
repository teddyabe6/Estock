import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../l10n/strings.dart';
import 'sign_in_screen.dart' show looksLikePhone;

/// Come in with the code a shop owner handed over.
///
/// One screen for both reasons to have a code: a new worker joining the
/// shop, and somebody who forgot their password.  Neither needs an email —
/// only their phone number, the six digits, and a password to keep.
class JoinScreen extends StatefulWidget {
  const JoinScreen({super.key});

  @override
  State<JoinScreen> createState() => _JoinScreenState();
}

class _JoinScreenState extends State<JoinScreen> {
  final _form = GlobalKey<FormState>();
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _name = TextEditingController();
  final _password = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _phone.dispose();
    _code.dispose();
    _name.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_form.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final state = AppScope.of(context);
    final navigator = Navigator.of(context);
    try {
      await state.redeemCode(
        phone: _phone.text,
        code: _code.text,
        password: _password.text,
        fullName: _name.text,
      );
      navigator.popUntil((route) => route.isFirst);
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('Using a code needs a connection.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('I have a code'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  tr('Type your phone number and the 6-digit code the shop owner gave you. It works for a new worker, and for a forgotten password.'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 16),
                if (_error != null) ...[
                  Container(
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
                TextFormField(
                  key: const Key('joinPhone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: tr('Your phone number'),
                    hintText: '0911 22 33 44',
                  ),
                  validator: (value) => looksLikePhone((value ?? '').trim())
                      ? null
                      : tr('Type the whole phone number, like 0911 22 33 44'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('joinCode'),
                  controller: _code,
                  keyboardType: TextInputType.number,
                  inputFormatters: [
                    FilteringTextInputFormatter.digitsOnly,
                    LengthLimitingTextInputFormatter(6),
                  ],
                  style: theme.textTheme.headlineSmall?.copyWith(letterSpacing: 8),
                  decoration: InputDecoration(
                    labelText: tr('The code'),
                    hintText: '123456',
                  ),
                  validator: (value) => RegExp(r'^\d{6}$').hasMatch(value ?? '')
                      ? null
                      : tr('The code has 6 digits'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('joinName'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: tr('Your name'),
                    helperText: tr('Only if you are new'),
                  ),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('joinPassword'),
                  controller: _password,
                  obscureText: !_showPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: tr('Password'),
                    helperText: tr('Choose one of at least 8 letters or numbers. If you already have a password, type that one.'),
                    helperMaxLines: 3,
                    suffixIcon: IconButton(
                      tooltip: _showPassword
                          ? tr('Hide the password')
                          : tr('Show the password'),
                      icon: Icon(_showPassword
                          ? Icons.visibility_off_outlined
                          : Icons.visibility_outlined),
                      onPressed: () =>
                          setState(() => _showPassword = !_showPassword),
                    ),
                  ),
                  validator: (value) => (value ?? '').length < 8
                      ? tr('Use at least 8 letters or numbers')
                      : null,
                ),
                const SizedBox(height: 24),
                FilledButton(
                  key: const Key('joinSubmit'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Continue')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
