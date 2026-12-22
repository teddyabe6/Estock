import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/phone.dart';
import '../widgets/guide_link.dart';
import '../widgets/support_contact.dart';
import '../l10n/strings.dart';
import 'phone_code_screen.dart';

/// Open a new shop from the phone, in the app's language.
///
/// It asks only what is needed to start: the shop's name, the owner's name,
/// a phone number to sign in with, and a password.  An email is welcome and
/// never needed — most shop owners sign in with their phone.
///
/// The number has to be an Ethio Telecom (09…) or Safaricom (07…) mobile.
/// While the platform asks new shops to confirm it, a code goes to it by SMS
/// and the shop opens once the code is typed in.
class RegisterScreen extends StatefulWidget {
  const RegisterScreen({super.key});

  @override
  State<RegisterScreen> createState() => _RegisterScreenState();
}

class _RegisterScreenState extends State<RegisterScreen> {
  final _form = GlobalKey<FormState>();
  final _business = TextEditingController();
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _password = TextEditingController();
  final _email = TextEditingController();
  bool _showPassword = false;
  bool _busy = false;
  String? _error;

  /// The number an SMS code confirmed, and the proof of it, kept so that
  /// fixing something else on the form does not cost another SMS.
  (String, String)? _confirmed;

  /// How many days a new shop is free, as the server says; null until it
  /// has said, and when it cannot be reached.
  int? _trialDays;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _askTrial());
  }

  Future<void> _askTrial() async {
    if (!mounted) return;
    final api = AppScope.of(context).api;
    try {
      final dynamic needs = await api.get('/auth/register', anonymous: true);
      final days = needs is Map ? needs['trial_days'] : null;
      if (mounted && days is int) setState(() => _trialDays = days);
    } catch (_) {
      // Offline, or a server from before: say nothing about a free time
      // rather than a length that may not be true.
    }
  }

  /// The line under the title: how long the shop is free, in months when it
  /// is a whole number of them.
  String _intro() {
    final days = _trialDays;
    if (days == null || days <= 0) return tr('It takes a minute.');
    if (days >= 60 && days % 30 == 0) {
      return tr(
        'It takes a minute. Try it free for {count} months.',
        {'count': days ~/ 30},
      );
    }
    return tr(
      'It takes a minute. Try it free for {count} days.',
      {'count': days},
    );
  }

  @override
  void dispose() {
    _business.dispose();
    _name.dispose();
    _phone.dispose();
    _password.dispose();
    _email.dispose();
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
    final phone = ethiopianMobile(_phone.text)!;
    try {
      var proof = _confirmed?.$1 == phone ? _confirmed!.$2 : null;
      if (proof == null) {
        final sent = await _askForCode(state.api, phone);
        if (sent != null) {
          if (mounted) setState(() => _busy = false);
          proof = await navigator.push<String>(MaterialPageRoute(
            builder: (_) => PhoneCodeScreen(phone: phone, sent: sent),
          ));
          // Back without a code: they went to change the number.
          if (proof == null || !mounted) return;
          _confirmed = (phone, proof);
          setState(() => _busy = true);
        }
      }
      await state.register(
        businessName: _business.text,
        fullName: _name.text,
        phone: phone,
        password: _password.text,
        email: _email.text,
        phoneToken: proof,
      );
      // Signed in: underneath, the first screen is now the new shop's.
      navigator.popUntil((route) => route.isFirst);
    } on ApiException catch (exception) {
      if (!mounted) return;
      // A proof that has run out is asked for again on the next try.
      if (exception.code == 'phone_not_verified') _confirmed = null;
      setState(() => _error = exception.isNetworkError
          ? tr('Opening a shop needs a connection.')
          : exception.message);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  /// Asks the server for an SMS code: what it said when one is on its way,
  /// or null when the platform does not ask new shops for one.
  Future<Map<String, dynamic>?> _askForCode(ApiClient api, String phone) async {
    try {
      final dynamic answer = await api.post(
        '/auth/phone-code',
        body: {'phone': phone, 'purpose': 'register'},
        anonymous: true,
      );
      final sent = Map<String, dynamic>.from(answer as Map);
      return sent['required'] == true ? sent : null;
    } on ApiException catch (exception) {
      // A server from before codes has nowhere to send one from.
      if (exception.statusCode == 404) return null;
      rethrow;
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Open a new shop'))),
      body: SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
          child: Form(
            key: _form,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  _intro(),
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
                  key: const Key('registerBusiness'),
                  controller: _business,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(
                    labelText: tr('Name of the shop'),
                    hintText: tr('Abebe General Store, say'),
                  ),
                  validator: (value) => (value ?? '').trim().length < 2
                      ? tr('Type the name of the shop')
                      : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('registerName'),
                  controller: _name,
                  textCapitalization: TextCapitalization.words,
                  decoration: InputDecoration(labelText: tr('Your name')),
                  validator: (value) =>
                      (value ?? '').trim().length < 2 ? tr('Type your name') : null,
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('registerPhone'),
                  controller: _phone,
                  keyboardType: TextInputType.phone,
                  decoration: InputDecoration(
                    labelText: tr('Mobile number'),
                    hintText: '0911 22 33 44',
                    helperText: tr(
                        'Ethio Telecom (09…) or Safaricom (07…). You sign in with it.'),
                    helperMaxLines: 2,
                    errorMaxLines: 3,
                  ),
                  validator: (value) => ethiopianMobile(value) != null
                      ? null
                      : tr(
                          'Use an Ethio Telecom (09…) or Safaricom (07…) mobile number, like 0911 22 33 44'),
                ),
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('registerPassword'),
                  controller: _password,
                  obscureText: !_showPassword,
                  autocorrect: false,
                  enableSuggestions: false,
                  decoration: InputDecoration(
                    labelText: tr('Choose a password'),
                    helperText: tr('At least 8 letters or numbers'),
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
                const SizedBox(height: 12),
                TextFormField(
                  key: const Key('registerEmail'),
                  controller: _email,
                  keyboardType: TextInputType.emailAddress,
                  autocorrect: false,
                  decoration: InputDecoration(
                    labelText: tr('Email (optional)'),
                    helperText: tr('Only if you have one'),
                  ),
                  validator: (value) {
                    final typed = (value ?? '').trim();
                    return typed.isEmpty || typed.contains('@')
                        ? null
                        : tr('That is not an email address');
                  },
                ),
                const SizedBox(height: 16),
                const _AgreeLine(),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('registerSubmit'),
                  onPressed: _busy ? null : _submit,
                  child: _busy
                      ? const SizedBox(
                          height: 20,
                          width: 20,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Text(tr('Open the shop')),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// What opening a shop agrees to, with both pages a tap away in the
/// browser.  Left out until the app knows where they are (it asks the
/// server on start), rather than showing links that go nowhere.
class _AgreeLine extends StatelessWidget {
  const _AgreeLine();

  @override
  Widget build(BuildContext context) {
    final about = AppScope.of(context).about;
    final terms = about.termsUrl;
    final privacy = about.privacyUrl;
    if (terms == null || privacy == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    return Column(
      key: const Key('registerAgree'),
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          tr('By opening a shop, you agree to these:'),
          style: theme.textTheme.bodySmall
              ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
        Wrap(
          spacing: 4,
          children: [
            TextButton(
              key: const Key('registerTerms'),
              onPressed: () => openLink(context, pageInAppLanguage(terms)),
              child: Text(tr('Terms of use')),
            ),
            TextButton(
              key: const Key('registerPrivacy'),
              onPressed: () => openLink(context, pageInAppLanguage(privacy)),
              child: Text(tr('Privacy policy')),
            ),
          ],
        ),
      ],
    );
  }
}
