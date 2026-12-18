import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/phone.dart';
import '../l10n/strings.dart';
import '../widgets/support_contact.dart';
import 'join_screen.dart';

/// A forgotten password, chosen again with a code sent by SMS.
///
/// The number first; then the code and the new password, after which the
/// person is simply signed in.  Where the server cannot send an SMS, the
/// screen says to call support and shows how.  Somebody who works in a shop
/// can still use a code from the owner, as before.
class ForgotPasswordScreen extends StatefulWidget {
  const ForgotPasswordScreen({super.key});

  @override
  State<ForgotPasswordScreen> createState() => _ForgotPasswordScreenState();
}

class _ForgotPasswordScreenState extends State<ForgotPasswordScreen> {
  final _phone = TextEditingController();
  final _code = TextEditingController();
  final _password = TextEditingController();

  /// Null while asking the server whether it can send an SMS.
  bool? _smsWorks;

  /// The number the code went to ("+2519…"), once one has been sent.
  String? _number;
  String _sentTo = '';
  DateTime _resendAt = DateTime.now();
  Timer? _tick;
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askWays());
  }

  @override
  void dispose() {
    _tick?.cancel();
    _phone.dispose();
    _code.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _askWays() async {
    final api = AppScope.of(context).api;
    try {
      final dynamic ways = await api.get('/auth/password-reset', anonymous: true);
      if (!mounted) return;
      setState(() => _smsWorks = (ways as Map)['sms'] as bool? ?? false);
    } catch (_) {
      // Not known (offline, or an older server): offer the phone, and let
      // its answer say whether it works.
      if (mounted) setState(() => _smsWorks = true);
    }
  }

  String _say(ApiException exception) => exception.isNetworkError
      ? tr('A new password needs a connection.')
      : exception.message;

  Future<void> _send({bool again = false}) async {
    final number = again ? _number : ethiopianMobile(_phone.text);
    if (number == null) {
      setState(() => _error = tr(
          'Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44'));
      return;
    }
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic sent = await api.post(
        '/auth/password-reset/phone-code',
        body: {'phone': number},
        anonymous: true,
      );
      if (!mounted) return;
      final answer = Map<String, dynamic>.from(sent as Map);
      setState(() {
        _number = number;
        _sentTo = answer['sent_to'] as String? ?? localPhone(number);
        _resendAt = DateTime.now().add(Duration(
            seconds: (answer['resend_in_seconds'] as num?)?.toInt() ?? 60));
        _code.clear();
      });
      _tick ??= Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
      if (again) {
        messenger.showSnackBar(
            SnackBar(content: Text(tr('A new code is on its way.'))));
      }
    } on ApiException catch (exception) {
      if (mounted) setState(() => _error = _say(exception));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    final number = _number;
    final code = _code.text.trim();
    final password = _password.text;
    if (number == null || code.length < 6 || _busy) return;
    if (password.length < 8) {
      setState(() => _error = tr('Use at least 8 letters or numbers'));
      return;
    }
    final state = AppScope.of(context);
    final navigator = Navigator.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await state.api.post(
        '/auth/password-reset/phone',
        body: {'phone': number, 'code': code, 'password': password},
        anonymous: true,
      );
    } on ApiException catch (exception) {
      if (mounted) {
        setState(() {
          _error = _say(exception);
          _busy = false;
        });
      }
      return;
    }
    try {
      await state.signIn(number, password);
      navigator.popUntil((route) => route.isFirst);
    } on ApiException catch (exception) {
      // The password is changed; signing in is a step they can take.
      navigator.pop();
      messenger.showSnackBar(SnackBar(
        content: Text(exception.isNetworkError
            ? tr('Your password has been changed. Sign in with the new one.')
            : exception.message),
      ));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final codeStep = _number != null;
    return Scaffold(
      appBar: AppBar(
        title: Text(codeStep ? tr('Check your phone') : tr('Forgot your password?')),
      ),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_error != null) ...[
                Container(
                  key: const Key('resetError'),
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
              if (_smsWorks == null)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Center(child: CircularProgressIndicator()),
                )
              else if (_smsWorks == false)
                Text(
                  tr('Call Suqe support to choose a new password.'),
                  key: const Key('resetCallSupport'),
                  style: theme.textTheme.bodyLarge,
                )
              else if (!codeStep)
                ..._numberStep(theme)
              else
                ..._codeStep(theme),
              const SizedBox(height: 24),
              const Divider(),
              const SizedBox(height: 12),
              Text(
                tr('Work in a shop? The owner can also give you a code.'),
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 8),
              OutlinedButton.icon(
                key: const Key('forgotHaveCode'),
                onPressed: _busy
                    ? null
                    : () => Navigator.of(context).pushReplacement(
                          MaterialPageRoute<void>(builder: (_) => const JoinScreen()),
                        ),
                icon: const Icon(Icons.pin_outlined),
                label: Text(tr('I have a code')),
              ),
              const SizedBox(height: 20),
              const SupportContact(),
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _numberStep(ThemeData theme) => [
        Text(
          tr('Type your phone number. We will send a code by SMS.'),
          style: theme.textTheme.bodyLarge,
        ),
        const SizedBox(height: 16),
        TextField(
          key: const Key('resetPhone'),
          controller: _phone,
          keyboardType: TextInputType.phone,
          autofillHints: const [AutofillHints.telephoneNumber],
          decoration: InputDecoration(
            labelText: tr('Mobile number'),
            hintText: '0911 22 33 44',
            helperText: tr('Ethio Telecom (09…) or Safaricom (07…). You sign in with it.'),
          ),
          onSubmitted: (_) => _send(),
        ),
        const SizedBox(height: 20),
        FilledButton(
          key: const Key('resetSend'),
          onPressed: _busy ? null : () => _send(),
          child: _busy
              ? const SizedBox(
                  height: 20,
                  width: 20,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : Text(tr('Send the code')),
        ),
      ];

  List<Widget> _codeStep(ThemeData theme) {
    final wait = _resendAt.difference(DateTime.now()).inSeconds + 1;
    final canResend = !_busy && !DateTime.now().isBefore(_resendAt);
    return [
      Text(
        tr('We sent a code by SMS to {phone}. It works for 10 minutes.',
            {'phone': _sentTo}),
        style: theme.textTheme.bodyLarge,
      ),
      const SizedBox(height: 16),
      TextField(
        key: const Key('resetCode'),
        controller: _code,
        autofocus: true,
        keyboardType: TextInputType.number,
        autofillHints: const [AutofillHints.oneTimeCode],
        inputFormatters: [
          FilteringTextInputFormatter.digitsOnly,
          LengthLimitingTextInputFormatter(6),
        ],
        textAlign: TextAlign.center,
        style: theme.textTheme.headlineSmall?.copyWith(
          letterSpacing: 8,
          fontFeatures: const [FontFeature.tabularFigures()],
        ),
        decoration: InputDecoration(
          labelText: tr('Code from the SMS'),
          hintText: '••••••',
        ),
        onChanged: (_) => setState(() {}),
      ),
      const SizedBox(height: 12),
      TextField(
        key: const Key('resetPassword'),
        controller: _password,
        obscureText: !_showPassword,
        autocorrect: false,
        enableSuggestions: false,
        autofillHints: const [AutofillHints.newPassword],
        decoration: InputDecoration(
          labelText: tr('New password'),
          helperText: tr('At least 8 letters or numbers'),
          suffixIcon: IconButton(
            tooltip:
                _showPassword ? tr('Hide the password') : tr('Show the password'),
            icon: Icon(_showPassword
                ? Icons.visibility_off_outlined
                : Icons.visibility_outlined),
            onPressed: () => setState(() => _showPassword = !_showPassword),
          ),
        ),
        onChanged: (_) => setState(() {}),
        onSubmitted: (_) => _save(),
      ),
      const SizedBox(height: 20),
      FilledButton(
        key: const Key('resetSave'),
        onPressed: _busy || _code.text.trim().length < 6 || _password.text.isEmpty
            ? null
            : _save,
        child: _busy
            ? const SizedBox(
                height: 20,
                width: 20,
                child: CircularProgressIndicator(strokeWidth: 2),
              )
            : Text(tr('Save the new password')),
      ),
      const SizedBox(height: 8),
      TextButton(
        key: const Key('resetResend'),
        onPressed: canResend ? () => _send(again: true) : null,
        child: Text(canResend || _busy
            ? tr('Send the code again')
            : tr('Send the code again in {seconds} seconds', {'seconds': '$wait'})),
      ),
      TextButton(
        key: const Key('resetChangeNumber'),
        onPressed: _busy
            ? null
            : () => setState(() {
                  _number = null;
                  _error = null;
                }),
        child: Text(tr('Change the number')),
      ),
      const SizedBox(height: 4),
      Text(
        tr('No SMS after a minute? Check the number, or call support.'),
        style: theme.textTheme.bodySmall
            ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
      ),
    ];
  }
}
