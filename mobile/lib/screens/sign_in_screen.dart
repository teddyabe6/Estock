import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/server_address.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import 'join_screen.dart';
import 'register_screen.dart';

/// Whether [typed] is a whole phone number: nine digits or more once the
/// spaces, dashes and the plus are gone.
bool looksLikePhone(String typed) =>
    RegExp(r'^\d{9,15}$').hasMatch(typed.replaceAll(RegExp(r'[\s\-+()]'), ''));

class SignInScreen extends StatefulWidget {
  const SignInScreen({super.key});

  @override
  State<SignInScreen> createState() => _SignInScreenState();
}

class _SignInScreenState extends State<SignInScreen> {
  /// A phone number or an email: most people who work in a shop have the
  /// first and not the second.
  final _who = TextEditingController();
  final _password = TextEditingController();

  /// Where the server is, in a copy of the app built without one; null in a
  /// build for a shop, which knows its server already.
  TextEditingController? _server;
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;

  /// Whether the password is shown as typed.  Hidden by default, but a
  /// password typed blind on a phone keyboard is a password typed twice.
  bool _showPassword = false;
  String? _error;

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (state.asksForServer && _server == null) {
      // The address used last time, so the next sign-in is two fields again.
      _server = TextEditingController(
        text: state.server.isEmpty ? '' : serverLabel(state.server),
      );
    }
  }

  @override
  void dispose() {
    _who.dispose();
    _password.dispose();
    _server?.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!(_formKey.currentState?.validate() ?? false)) return;
    setState(() {
      _busy = true;
      _error = null;
    });
    final state = AppScope.of(context);
    try {
      final server = _server;
      if (server != null) await state.useServer(server.text);
      await state.signIn(_who.text.trim(), _password.text);
    } on ApiException catch (exception) {
      setState(() => _error = exception.isNetworkError && _server != null
          ? _unreachable(serverLabel(state.server))
          : exception.message);
    } catch (_) {
      setState(() => _error = tr('Could not sign in. Please try again.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Where the server is, for a copy of the app that asks: used before
  /// opening a new shop or using a code, which need the server as much as
  /// signing in does.  False, with the reason shown, when it is not right.
  Future<bool> _serverReady() async {
    final server = _server;
    if (server == null) return true;
    if (apiBaseFor(server.text) == null) {
      setState(() =>
          _error = tr('Enter the server address, like 192.168.1.20:8000'));
      return false;
    }
    await AppScope.of(context).useServer(server.text);
    return true;
  }

  Future<void> _open(Widget screen) async {
    if (!await _serverReady() || !mounted) return;
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => screen),
    );
  }

  /// What to do about a forgotten password, which depends on who you are.
  Future<void> _forgotPassword() async {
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
                Text(tr('Forgot your password?'),
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                Text(tr('If you work in a shop: ask the owner for a new code, then tap “I have a code”.')),
                const SizedBox(height: 10),
                Text(tr('If you are the owner: with an email, open Estock on the web and choose “Forgot password”. Without one, call Estock support and they give you a code.')),
                const SizedBox(height: 18),
                FilledButton(
                  key: const Key('forgotHaveCode'),
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    _open(const JoinScreen());
                  },
                  child: Text(tr('I have a code')),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  /// The language this screen is not in, offered to switch to.
  AppLanguage get _other => currentLanguage == AppLanguage.am
      ? AppLanguage.en
      : AppLanguage.am;

  /// Said when the server the person typed did not answer — most often a
  /// computer on another Wi-Fi, or an address missing its port.
  static String _unreachable(String label) => label.contains(':')
      ? tr('Could not reach {server}. Check the address, that Estock is running on that computer, and that this phone is on the same Wi-Fi.',
          {'server': label})
      : tr('Could not reach {server}. Check the address (it usually ends in :8000), that Estock is running on that computer, and that this phone is on the same Wi-Fi.',
          {'server': label});

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerRight,
                      child: TextButton.icon(
                        key: const Key('signInLanguage'),
                        icon: const Icon(Icons.translate, size: 18),
                        label: Text(_other.name),
                        onPressed: () =>
                            AppScope.of(context).setLanguage(_other),
                      ),
                    ),
                    const SizedBox(height: 4),
                    const Center(child: _BrandMark()),
                    const SizedBox(height: 20),
                    Text(
                      'Estock',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium,
                    ),
                    const SizedBox(height: 4),
                    Text(
                      tr('Your shop, in your pocket.'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                    const SizedBox(height: 28),
                    Card(
                      margin: EdgeInsets.zero,
                      child: Padding(
                        padding: const EdgeInsets.fromLTRB(20, 22, 20, 20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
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
                            if (_server != null) ...[
                              TextFormField(
                                key: const Key('server'),
                                controller: _server,
                                decoration: InputDecoration(
                                  labelText: tr('Server'),
                                  hintText: '192.168.1.20:8000',
                                  helperText:
                                      tr('Where Estock runs: the address its computer shows'),
                                ),
                                keyboardType: TextInputType.url,
                                autocorrect: false,
                                enableSuggestions: false,
                                textInputAction: TextInputAction.next,
                                validator: (value) => apiBaseFor(value ?? '') == null
                                    ? tr('Enter the server address, like 192.168.1.20:8000')
                                    : null,
                              ),
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              key: const Key('email'),
                              controller: _who,
                              decoration: InputDecoration(
                                labelText: tr('Phone number or email'),
                                hintText: '0911 22 33 44',
                              ),
                              keyboardType: TextInputType.emailAddress,
                              autocorrect: false,
                              validator: (value) {
                                final typed = (value ?? '').trim();
                                return typed.contains('@') || looksLikePhone(typed)
                                    ? null
                                    : tr('Type your phone number or email');
                              },
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              key: const Key('password'),
                              controller: _password,
                              decoration: InputDecoration(
                                labelText: tr('Password'),
                                suffixIcon: IconButton(
                                  key: const Key('showPassword'),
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
                              obscureText: !_showPassword,
                              autocorrect: false,
                              enableSuggestions: false,
                              onFieldSubmitted: (_) => _submit(),
                              validator: (value) =>
                                  (value ?? '').isEmpty ? tr('Enter your password') : null,
                            ),
                            const SizedBox(height: 20),
                            FilledButton(
                              key: const Key('signIn'),
                              onPressed: _busy ? null : _submit,
                              child: _busy
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(strokeWidth: 2),
                                    )
                                  : Text(tr('Sign in')),
                            ),
                            TextButton(
                              key: const Key('forgotPassword'),
                              onPressed: _forgotPassword,
                              child: Text(tr('Forgot your password?')),
                            ),
                          ],
                        ),
                      ),
                    ),
                    const SizedBox(height: 16),
                    // The two ways in for somebody without an account yet:
                    // a worker with a code from the owner, and a new shop.
                    OutlinedButton.icon(
                      key: const Key('haveCode'),
                      onPressed: () => _open(const JoinScreen()),
                      icon: const Icon(Icons.pin_outlined),
                      label: Text(tr('I have a code')),
                    ),
                    const SizedBox(height: 8),
                    OutlinedButton.icon(
                      key: const Key('newShop'),
                      onPressed: () => _open(const RegisterScreen()),
                      icon: const Icon(Icons.add_business_outlined),
                      label: Text(tr('Open a new shop')),
                    ),
                    const SizedBox(height: 18),
                    Text(
                      tr('Signing in needs a connection. After that you can keep working offline.'),
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// The app's mark: the shop front, white on the brand's gradient.
class _BrandMark extends StatelessWidget {
  const _BrandMark();

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return Container(
      width: 76,
      height: 76,
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [palette.heroStart, palette.heroEnd],
        ),
        borderRadius: BorderRadius.circular(24),
        boxShadow: [
          BoxShadow(
            color: palette.heroEnd.withValues(alpha: 0.3),
            blurRadius: 18,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: const Icon(Icons.storefront_rounded, color: Colors.white, size: 40),
    );
  }
}
