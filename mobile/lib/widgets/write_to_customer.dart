import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/phone.dart';
import '../core/text_message.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/debt_page.dart';
import '../screens/pay_to_screen.dart';
import 'support_contact.dart';

/// Write to a customer about what they owe, with the link to their own page
/// (docs/debt-page.md).
///
/// The words come ready and polite.  This person's own phone sends them, by
/// SMS or Telegram: Suqe sends nothing to a customer (PRD 11.4).
///
/// Over when the sheet closes; what was sent shows on the screen behind it
/// once that is loaded again.
Future<void> writeToCustomer(
  BuildContext context, {
  required String customerId,
  required String name,
  MessageKind kind = MessageKind.reminder,
  String? creditId,
  String? paymentId,
}) =>
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (_) => WriteToCustomer(
        customerId: customerId,
        name: name,
        kind: kind,
        creditId: creditId,
        paymentId: paymentId,
      ),
    );

class WriteToCustomer extends StatefulWidget {
  const WriteToCustomer({
    super.key,
    required this.customerId,
    required this.name,
    this.kind = MessageKind.reminder,
    this.creditId,
    this.paymentId,
  });

  final String customerId;
  final String name;
  final MessageKind kind;

  /// The debt a message about something just taken is about.
  final String? creditId;

  /// The payment to thank them for.
  final String? paymentId;

  @override
  State<WriteToCustomer> createState() => _WriteToCustomerState();
}

class _WriteToCustomerState extends State<WriteToCustomer> {
  DebtMessage? _message;
  AppLanguage _language = AppLanguage.am;

  /// The end of the message as this person changed it, in each language.
  final _mine = {
    for (final language in AppLanguage.values) language: TextEditingController(),
  };
  bool _isChanging = false;
  bool _isKept = false;
  bool _isCopied = false;

  /// It was handed over to be sent, and written down with the debts it is
  /// about: by which row, when there is one to take back.
  ({String? id})? _noted;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    for (final words in _mine.values) {
      words.dispose();
    }
    super.dispose();
  }

  String get _path => '/customers/${widget.customerId}/message';

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    try {
      final dynamic said = await api.post(_path, body: {
        'kind': widget.kind.name,
        if (widget.creditId != null) 'credit_id': widget.creditId,
        if (widget.paymentId != null) 'payment_id': widget.paymentId,
      });
      if (!mounted) return;
      final message = DebtMessage.fromJson(Map<String, dynamic>.from(said as Map));
      setState(() {
        // Loaded again, what was typed and chosen stays.
        if (_message == null) {
          _language = message.language;
          for (final MapEntry(key: language, value: text) in message.texts.entries) {
            _mine[language]!.text = text.words ?? '';
          }
        }
        _message = message;
        _error = null;
      });
    } on ApiException catch (problem) {
      _fail(problem);
    }
  }

  void _fail(ApiException problem) {
    if (!mounted) return;
    setState(() => _error =
        problem.isNetworkError ? tr('This needs a connection') : problem.message);
  }

  String _said(DebtMessage message) {
    final text = message.texts[_language]!;
    return [
      text.opening,
      if (text.words != null) _mine[_language]!.text.trim(),
    ].where((part) => part.isNotEmpty).join(' ');
  }

  // ----------------------------------------------------------------- //
  // Sending it
  // ----------------------------------------------------------------- //

  Future<void> _bySms(DebtMessage message) => _hand(
        TextMessage.open(
          phone: message.phone,
          text: '${_said(message)}\n${message.link}',
        ),
      );

  /// Their chat on Telegram with the message in it: by their name there,
  /// else by their number, which opens for those who let others find them by
  /// it.  With neither, Telegram asks whom it is for.
  Future<void> _byTelegram(DebtMessage message) {
    final said = _said(message);
    final to = message.telegram ?? ethiopianMobile(message.phone);
    // Written out by hand: Dart would write a space as "+", and not every
    // Telegram reads that as one.
    final chat = to == null
        ? 'share/url?url=${Uri.encodeComponent(message.link)}&text=${Uri.encodeComponent(said)}'
        : '$to?text=${Uri.encodeComponent('$said\n${message.link}')}';
    return _hand(_open(Uri.parse('https://t.me/$chat')));
  }

  static Future<bool> _open(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<void> _copy(DebtMessage message) async {
    await Clipboard.setData(ClipboardData(text: '${_said(message)}\n${message.link}'));
    if (!mounted) return;
    setState(() => _isCopied = true);
    await _note();
  }

  /// Give it to whatever sends it, and write down that it went.
  Future<void> _hand(Future<bool> opening) async {
    final opened = await opening;
    if (!mounted) return;
    if (!opened) {
      setState(() => _error = tr('This phone has nothing to open that with.'));
      return;
    }
    await _note();
  }

  Future<void> _note() async {
    final api = AppScope.of(context).api;
    final language = _language.locale.languageCode;
    final words = _mine[_language]!.text.trim();
    setState(() => _error = null);
    try {
      if (_isKept) {
        await api.put('/credit/reminder-words', body: {'language': language, 'words': words});
      }
      // Sent two ways, it is one message.
      if (_noted != null) return;
      final dynamic noted = await api.post('$_path/sent', body: {
        'language': language,
        if (widget.paymentId != null) 'payment_id': widget.paymentId,
      });
      if (mounted) setState(() => _noted = (id: (noted as Map)['id'] as String?));
    } on ApiException catch (problem) {
      _fail(problem);
    }
  }

  Future<void> _wasNotSent() async {
    final id = _noted?.id;
    final api = AppScope.of(context).api;
    try {
      if (id != null) await api.delete('$_path/sent/$id');
      if (!mounted) return;
      setState(() {
        _noted = null;
        _isCopied = false;
        _error = null;
      });
    } on ApiException catch (problem) {
      _fail(problem);
    }
  }

  Future<void> _writeAccounts() async {
    await Navigator.of(context).push<void>(
      MaterialPageRoute(builder: (_) => const PayToScreen()),
    );
    if (mounted) await _load();
  }

  // ----------------------------------------------------------------- //

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final message = _message;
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
                tr('Write to {name}', {'name': customerName(widget.name)}),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (message != null)
                ..._letter(context, message)
              else if (_error == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: const Key('messageError'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                if (message == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(onPressed: _load, child: Text(tr('Try again'))),
                  ),
              ],
            ],
          ),
        ),
      ),
    );
  }

  List<Widget> _letter(BuildContext context, DebtMessage message) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final muted = theme.textTheme.bodySmall
        ?.copyWith(color: theme.colorScheme.onSurfaceVariant);
    final mayChange = message.texts[_language]!.words != null;
    final before = message.seen.facts;
    return [
      if (before.isNotEmpty) Text(before.join(' · '), style: muted),
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        children: [
          // The language to read it in is the customer's, not the app's.
          for (final language in AppLanguage.values.reversed)
            ChoiceChip(
              key: Key('messageIn-${language.locale.languageCode}'),
              label: Text(language.name),
              showCheckmark: false,
              selected: _language == language,
              onSelected: (_) => setState(() {
                _language = language;
                _isCopied = false;
              }),
            ),
        ],
      ),
      const SizedBox(height: 8),
      Container(
        key: const Key('messageBubble'),
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        decoration: BoxDecoration(
          color: palette.good.withValues(
              alpha: theme.brightness == Brightness.dark ? 0.2 : 0.1),
          borderRadius: const BorderRadius.only(
            topLeft: Radius.circular(16),
            topRight: Radius.circular(16),
            bottomLeft: Radius.circular(16),
            bottomRight: Radius.circular(4),
          ),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(_said(message), style: theme.textTheme.bodyLarge),
            // As the customer will see it, but not counted as their look.
            InkWell(
              key: const Key('messageLink'),
              onTap: () => openLink(context, seenByTheShop(message.link)),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  message.link,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.primary,
                    decoration: TextDecoration.underline,
                    decorationColor: theme.colorScheme.primary,
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
      if (mayChange && !_isChanging)
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(
            key: const Key('changeWords'),
            onPressed: () => setState(() => _isChanging = true),
            icon: const Icon(Icons.edit_outlined, size: 18),
            label: Text(tr('Change the words')),
          ),
        ),
      if (mayChange && _isChanging) ...[
        const SizedBox(height: 12),
        TextField(
          key: Key('words-${_language.locale.languageCode}'),
          controller: _mine[_language],
          autofocus: true,
          minLines: 2,
          maxLines: 5,
          maxLength: 250,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(
            labelText: tr('Your words at the end'),
            counterText: '',
          ),
          onChanged: (_) => setState(() => _isCopied = false),
        ),
        if (message.mayKeepWords)
          CheckboxListTile(
            key: const Key('keepWords'),
            contentPadding: EdgeInsets.zero,
            controlAffinity: ListTileControlAffinity.leading,
            title: Text(tr('Use these words every time')),
            value: _isKept,
            onChanged: (value) => setState(() => _isKept = value ?? false),
          ),
      ],
      const SizedBox(height: 8),
      Row(
        children: [
          Expanded(
            child: _Way(
              key: const Key('sendSms'),
              icon: Icons.sms_outlined,
              label: tr('SMS'),
              onPressed: () => _bySms(message),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Way(
              key: const Key('sendTelegram'),
              icon: Icons.send_outlined,
              label: tr('Telegram'),
              onPressed: () => _byTelegram(message),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: _Way(
              key: const Key('copyMessage'),
              icon: _isCopied ? Icons.check : Icons.copy,
              label: _isCopied ? tr('Copied') : tr('Copy'),
              isQuiet: true,
              onPressed: () => _copy(message),
            ),
          ),
        ],
      ),
      const SizedBox(height: 8),
      if (_noted != null)
        Row(
          key: const Key('messageNoted'),
          children: [
            Icon(Icons.check_circle, size: 20, color: palette.good),
            const SizedBox(width: 8),
            Expanded(child: Text(tr('Written down: a message today.'))),
            TextButton(
              key: const Key('messageNotSent'),
              onPressed: _wasNotSent,
              child: Text(tr('It was not sent')),
            ),
          ],
        )
      else
        Text(tr('You send it yourself. Suqe sends nothing to your customers.'), style: muted),
      if (!message.hasAccounts && message.mayKeepWords && widget.kind != MessageKind.thanks) ...[
        const SizedBox(height: 8),
        Text(tr('Their page can say where to pay.'), style: muted),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('writeAccounts'),
            onPressed: _writeAccounts,
            child: Text(tr('Write your accounts')),
          ),
        ),
      ],
    ];
  }
}

/// Their page as the shop opens it: not counted as the customer's own look.
Uri seenByTheShop(String link) =>
    Uri.parse(link).replace(queryParameters: const {'shop': '1'});

/// One way to send it: a picture over its name, three of them in a row.
class _Way extends StatelessWidget {
  const _Way({
    super.key,
    required this.icon,
    required this.label,
    required this.onPressed,
    this.isQuiet = false,
  });

  final IconData icon;
  final String label;
  final VoidCallback onPressed;
  final bool isQuiet;

  @override
  Widget build(BuildContext context) {
    final inside = Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 22),
        const SizedBox(height: 4),
        // A third of a small phone is narrow for a long word in big letters.
        FittedBox(fit: BoxFit.scaleDown, child: Text(label, maxLines: 1)),
      ],
    );
    const padding = EdgeInsets.symmetric(horizontal: 6, vertical: 10);
    return isQuiet
        ? OutlinedButton(
            style: OutlinedButton.styleFrom(padding: padding),
            onPressed: onPressed,
            child: inside,
          )
        : FilledButton(
            style: FilledButton.styleFrom(padding: padding),
            onPressed: onPressed,
            child: inside,
          );
  }
}
