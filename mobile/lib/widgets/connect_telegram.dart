import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/evening.dart';
import 'scan_code.dart';

/// Lead somebody to press START at Suqe's bot on Telegram, and notice when
/// they have.  Answers whether a Telegram was connected.
Future<bool> connectTelegram(BuildContext context, {required EveningMessage before}) async {
  final connected = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (_) => _Connect(before: before),
  );
  return connected ?? false;
}

class _Connect extends StatefulWidget {
  const _Connect({required this.before});

  final EveningMessage before;

  @override
  State<_Connect> createState() => _ConnectState();
}

class _ConnectState extends State<_Connect> with WidgetsBindingObserver {
  /// How often to ask whether START was pressed.  Coming back to the app asks
  /// at once.
  static const _every = Duration(seconds: 3);

  ConnectCode? _code;
  bool _isTooOld = false;
  bool _showsOther = false;
  bool _isCopied = false;
  bool _isOffline = false;
  String? _error;

  /// Set once a Telegram is connected.
  EveningMessage? _now;

  Timer? _asking;
  Timer? _ending;
  bool _isAsking = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _newCode());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  void _stop() {
    _asking?.cancel();
    _ending?.cancel();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_look());
  }

  Future<void> _newCode() async {
    _stop();
    setState(() {
      _code = null;
      _isTooOld = false;
      _isCopied = false;
      _isOffline = false;
      _error = null;
    });
    try {
      final dynamic said = await AppScope.of(context).api.post('/evening-message/code');
      if (!mounted) return;
      final code = ConnectCode.fromJson(Map<String, dynamic>.from(said as Map));
      setState(() => _code = code);
      _asking = Timer.periodic(_every, (_) => _look());
      _ending = Timer(code.lasts, () {
        _stop();
        setState(() => _isTooOld = true);
      });
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() {
        _isOffline = problem.isNetworkError;
        _error = problem.isNetworkError ? tr('This needs a connection') : problem.message;
      });
    }
  }

  /// Whether START was pressed.  A question that gets no answer is asked
  /// again soon, so nothing is said about it.
  Future<void> _look() async {
    if (_isAsking || _code == null || _now != null) return;
    _isAsking = true;
    try {
      final dynamic said = await AppScope.of(context).api.get('/evening-message');
      final now = EveningMessage.fromJson(Map<String, dynamic>.from(said as Map));
      if (!mounted || !now.isConnected || now.linkedAt == widget.before.linkedAt) return;
      _stop();
      setState(() => _now = now);
      // The other pages offer it to whoever has not got it yet.
      unawaited(AppScope.of(context).refresh());
    } on ApiException {
      // Asked again in a moment.
    } finally {
      _isAsking = false;
    }
  }

  /// Telegram's own kind of address first: it opens the app without passing
  /// by t.me, which has been blocked in Ethiopia at times.
  Future<void> _open(ConnectCode code) async {
    setState(() => _error = null);
    final app = Uri(
      scheme: 'tg',
      host: 'resolve',
      queryParameters: {'domain': code.username, 'start': code.number},
    );
    if (!kIsWeb && await _launch(app)) return;
    if (await _launch(Uri.parse(code.link)) || !mounted) return;
    setState(() => _error = tr('This phone has nothing to open that with.'));
  }

  static Future<bool> _launch(Uri uri) async {
    try {
      return await launchUrl(uri, mode: LaunchMode.externalApplication);
    } catch (_) {
      return false;
    }
  }

  Future<void> _copy(ConnectCode code) async {
    await Clipboard.setData(ClipboardData(text: code.number));
    if (mounted) setState(() => _isCopied = true);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final (code, now) = (_code, _now);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (now != null)
              ..._connected(context, now)
            else ...[
              Text(
                tr('Connect Telegram'),
                style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (_isTooOld)
                ..._tooOld()
              else if (code != null)
                ..._steps(context, code)
              else if (_error == null)
                const Padding(
                  padding: EdgeInsets.all(32),
                  child: Center(child: CircularProgressIndicator()),
                ),
              if (_error != null) ...[
                const SizedBox(height: 12),
                Text(
                  _error!,
                  key: const Key('connectError'),
                  style: TextStyle(color: theme.colorScheme.error),
                ),
                if (_isOffline)
                  Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: TextButton(onPressed: _newCode, child: Text(tr('Try again'))),
                  ),
              ],
            ],
          ],
        ),
      ),
    );
  }

  List<Widget> _steps(BuildContext context, ConnectCode code) {
    final theme = Theme.of(context);
    return [
      const SizedBox(height: 12),
      for (final (number, step) in [
        tr('Tap the button below. Telegram opens.'),
        tr('Press START there, at the bottom.'),
        tr('Come back here.'),
      ].indexed)
        Padding(
          padding: const EdgeInsets.only(bottom: 10),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CircleAvatar(
                radius: 12,
                child: Text('${number + 1}', style: const TextStyle(fontSize: 13)),
              ),
              const SizedBox(width: 12),
              Expanded(child: Text(step)),
            ],
          ),
        ),
      const SizedBox(height: 8),
      FilledButton.icon(
        key: const Key('openTelegram'),
        onPressed: () => _open(code),
        icon: const Icon(Icons.send_outlined, size: 18),
        label: Text(tr('Open Telegram')),
      ),
      const SizedBox(height: 12),
      Row(
        mainAxisAlignment: MainAxisAlignment.center,
        children: [
          const SizedBox.square(
            dimension: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(tr('Waiting for you to press START…'), style: theme.textTheme.bodySmall),
          ),
        ],
      ),
      const SizedBox(height: 4),
      if (!_showsOther)
        TextButton(
          key: const Key('otherPhone'),
          onPressed: () => setState(() => _showsOther = true),
          child: Text(tr('Is Telegram on another phone?')),
        )
      else
        ..._onAnotherPhone(context, code),
    ];
  }

  /// A shop's shared phone often has no Telegram; its owner's does.
  List<Widget> _onAnotherPhone(BuildContext context, ConnectCode code) {
    final theme = Theme.of(context);
    return [
      const Divider(height: 28),
      Text(tr('Point that phone’s camera at this, then press START there.')),
      const SizedBox(height: 12),
      Center(child: ScanCode(code.scan, label: tr('Connect Telegram'))),
      const SizedBox(height: 16),
      Text(tr('Or send this number to @{bot} on Telegram:', {'bot': code.username})),
      Row(
        children: [
          Expanded(
            child: SelectableText(
              code.spaced,
              key: const Key('connectNumber'),
              style: theme.textTheme.headlineSmall?.copyWith(
                fontFeatures: EstockTheme.figures,
                letterSpacing: 1,
              ),
            ),
          ),
          TextButton.icon(
            key: const Key('copyNumber'),
            onPressed: () => _copy(code),
            icon: Icon(_isCopied ? Icons.check : Icons.copy, size: 18),
            label: Text(_isCopied ? tr('Copied') : tr('Copy')),
          ),
        ],
      ),
    ];
  }

  List<Widget> _tooOld() => [
        const SizedBox(height: 12),
        Text(tr('This took too long, so the number no longer works.')),
        const SizedBox(height: 16),
        FilledButton(
          key: const Key('newNumber'),
          onPressed: _newCode,
          child: Text(tr('Begin again')),
        ),
      ];

  List<Widget> _connected(BuildContext context, EveningMessage now) {
    final theme = Theme.of(context);
    return [
      Icon(Icons.check_circle, size: 56, color: context.palette.good),
      const SizedBox(height: 12),
      Text(
        tr('Telegram is connected'),
        key: const Key('isConnected'),
        textAlign: TextAlign.center,
        style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
      ),
      const SizedBox(height: 6),
      Text(
        [
          if (now.chatName != null) tr('It goes to {name}.', {'name': now.chatName}),
          tr('The first message is there already.'),
        ].join(' '),
        textAlign: TextAlign.center,
      ),
      const SizedBox(height: 20),
      FilledButton(
        key: const Key('connectDone'),
        onPressed: () => Navigator.of(context).pop(true),
        child: Text(tr('Got it')),
      ),
    ];
  }
}
