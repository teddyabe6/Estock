import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../l10n/strings.dart';

/// The code an SMS brought, typed in to show a new shop's number is the
/// owner's own and reaches them.
///
/// Answers with the proof of the number (a token for the sign-up), or with
/// nothing when the person goes back to change the number.
class PhoneCodeScreen extends StatefulWidget {
  const PhoneCodeScreen({super.key, required this.phone, required this.sent});

  /// The number the code went to, as "+2519…".
  final String phone;

  /// What the server said when it sent the code: where to, and how soon
  /// another may be asked for.
  final Map<String, dynamic> sent;

  @override
  State<PhoneCodeScreen> createState() => _PhoneCodeScreenState();
}

class _PhoneCodeScreenState extends State<PhoneCodeScreen> {
  final _code = TextEditingController();
  late String _sentTo = widget.sent['sent_to'] as String? ?? widget.phone;
  late DateTime _resendAt = _after(widget.sent);
  Timer? _tick;
  bool _busy = false;
  String? _error;

  static DateTime _after(Map<String, dynamic> sent) => DateTime.now()
      .add(Duration(seconds: (sent['resend_in_seconds'] as num?)?.toInt() ?? 60));

  @override
  void initState() {
    super.initState();
    // The countdown to "Send the code again".
    _tick = Timer.periodic(const Duration(seconds: 1), (_) {
      if (mounted) setState(() {});
    });
  }

  @override
  void dispose() {
    _tick?.cancel();
    _code.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final code = _code.text.trim();
    if (code.length < 6 || _busy) return;
    final api = AppScope.of(context).api;
    final navigator = Navigator.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic proof = await api.post(
        '/auth/phone-code/verify',
        body: {'phone': widget.phone, 'code': code, 'purpose': 'register'},
        anonymous: true,
      );
      navigator.pop((proof as Map)['phone_token'] as String);
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('Checking the code needs a connection.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resend() async {
    final api = AppScope.of(context).api;
    final messenger = ScaffoldMessenger.of(context);
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final dynamic sent = await api.post(
        '/auth/phone-code',
        body: {'phone': widget.phone, 'purpose': 'register'},
        anonymous: true,
      );
      if (!mounted) return;
      final answer = Map<String, dynamic>.from(sent as Map);
      setState(() {
        _sentTo = answer['sent_to'] as String? ?? _sentTo;
        _resendAt = _after(answer);
        _code.clear();
      });
      messenger.showSnackBar(
          SnackBar(content: Text(tr('A new code is on its way.'))));
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _error = exception.isNetworkError
          ? tr('Checking the code needs a connection.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final wait = _resendAt.difference(DateTime.now()).inSeconds + 1;
    final canResend = !_busy && !DateTime.now().isBefore(_resendAt);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Check your phone'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('We sent a code by SMS to {phone}. It works for 10 minutes.',
                    {'phone': _sentTo}),
                style: theme.textTheme.bodyLarge,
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
                    style:
                        TextStyle(color: theme.colorScheme.onErrorContainer),
                  ),
                ),
                const SizedBox(height: 16),
              ],
              TextField(
                key: const Key('phoneCode'),
                controller: _code,
                autofocus: true,
                keyboardType: TextInputType.number,
                autofillHints: const [AutofillHints.oneTimeCode],
                inputFormatters: [
                  FilteringTextInputFormatter.digitsOnly,
                  LengthLimitingTextInputFormatter(6),
                ],
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall
                    ?.copyWith(letterSpacing: 8, fontFeatures: const [
                  FontFeature.tabularFigures(),
                ]),
                decoration: InputDecoration(
                  labelText: tr('Code from the SMS'),
                  hintText: '••••••',
                ),
                // Six numbers are the whole code: no need to look for a
                // button with the keyboard in the way.
                onChanged: (typed) {
                  setState(() {});
                  if (typed.length == 6) _confirm();
                },
                onSubmitted: (_) => _confirm(),
              ),
              const SizedBox(height: 20),
              FilledButton(
                key: const Key('phoneCodeConfirm'),
                onPressed:
                    _busy || _code.text.trim().length < 6 ? null : _confirm,
                child: _busy
                    ? const SizedBox(
                        height: 20,
                        width: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      )
                    : Text(tr('Confirm and open the shop')),
              ),
              const SizedBox(height: 8),
              TextButton(
                key: const Key('phoneCodeResend'),
                onPressed: canResend ? _resend : null,
                child: Text(canResend || _busy
                    ? tr('Send the code again')
                    : tr('Send the code again in {seconds} seconds',
                        {'seconds': '$wait'})),
              ),
              TextButton(
                key: const Key('phoneCodeChange'),
                onPressed: _busy ? null : () => Navigator.of(context).pop(),
                child: Text(tr('Change the number')),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
