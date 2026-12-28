import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/bank_messages.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../core/version.dart';
import '../core/voice.dart';
import '../l10n/strings.dart';
import '../models/money_in.dart';
import '../widgets/common.dart';
import '../widgets/guide_link.dart';
import '../widgets/support_contact.dart';
import '../widgets/voice_tile.dart';
import 'money_in_screen.dart';

/// The payment check, as the shop's owner sets it up (docs/payment-check.md).
///
/// The phone that gets the bank's messages reads them, and the till sees the
/// money come in.  What is read and what never leaves the phone is said
/// before anything is asked for, and one button ends it all.
class PaymentCheckScreen extends StatefulWidget {
  const PaymentCheckScreen({super.key});

  @override
  State<PaymentCheckScreen> createState() => _PaymentCheckScreenState();
}

class _PaymentCheckScreenState extends State<PaymentCheckScreen> with WidgetsBindingObserver {
  PaymentCheck? _check;
  bool _offline = false;
  String? _error;

  /// What this phone does, when this is the owner's app.
  Reading? _reading;
  LookBack? _lookBack;

  /// The banks ticked for this phone, not yet saved.
  Set<String> _chosen = {};
  bool _isChoosing = false;
  bool _showsAllBanks = false;
  bool _busy = false;

  /// Its owner went to the phone's settings to allow it; what they were
  /// doing goes on by itself when they are back.
  bool _isInSettings = false;

  /// Enough of the list to hold the banks most shops use.
  static const _firstBanks = 6;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _load();
      _readPhone();
    });
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_isBack());
  }

  Future<void> _isBack() async {
    final wasInSettings = _isInSettings;
    _isInSettings = false;
    await _readPhone();
    final reading = _reading;
    if (!mounted || !wasInSettings || reading == null || !reading.hasPermission) return;
    if (!reading.isOn && _chosen.isNotEmpty) await _start();
  }

  Future<void> _load() async {
    try {
      final dynamic said = await AppScope.of(context).api.get('/payment-check');
      if (mounted) _show(said);
    } on ApiException catch (problem) {
      if (!mounted) return;
      setState(() {
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError ? null : problem.message;
      });
    }
  }

  void _show(Object? said) => setState(() {
        _check = PaymentCheck.fromJson(Map<String, dynamic>.from(said! as Map));
        _offline = false;
        _error = null;
      });

  void _say(String words) => ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(words)));

  /// What the part that reads messages says of itself: at once what it
  /// knows, then once more when it has spoken with the server.
  Future<void> _readPhone() async {
    if (!BankMessages.isHere) return;
    try {
      _took(await BankMessages.state());
      if (_reading?.isOn != true) return;
      if (_reading!.hasPermission) {
        final lookBack = await BankMessages.lookBack();
        if (mounted) setState(() => _lookBack = lookBack);
      }
      _took(await BankMessages.look());
    } on PlatformException catch (problem) {
      if (mounted) setState(() => _error = problem.message);
    }
  }

  void _took(Reading reading) {
    if (!mounted) return;
    setState(() {
      _reading = reading;
      if (reading.isOn && !_isChoosing) _chosen = {...reading.banks};
    });
  }

  /// Do something with the server or the phone, with the buttons off while
  /// it lasts, and say what went wrong.
  Future<void> _while(Future<void> Function() work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work();
    } on ApiException catch (problem) {
      if (mounted) _say(problem.isNetworkError ? tr('This needs a connection') : problem.message);
    } on PlatformException catch (problem) {
      if (mounted) _say(problem.message ?? tr('Something went wrong.'));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  // ----------------------------------------------------------------- //
  // This phone
  // ----------------------------------------------------------------- //

  String _names(Iterable<String> keys) => [
        for (final bank in _check?.banks ?? const <BankChoice>[])
          if (keys.contains(bank.key)) bank.name,
      ].join(', ');

  Future<void> _turnOn() async {
    final agreed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('What this phone reads')),
        scrollable: true,
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('Suqe reads the messages that come from {banks}, also while the app is closed.', {
              'banks': _names(_chosen),
            })),
            const SizedBox(height: 10),
            Text(tr('It passes on the amount, who paid and the payment number, to your shop and to nobody else.')),
            const SizedBox(height: 10),
            Text(tr('Your balance and all your other messages stay on this phone.')),
          ],
        ),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('Not now')),
            ),
            confirm: FilledButton(
              key: const Key('paymentCheckAgree'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr('I agree')),
            ),
          ),
        ],
      ),
    );
    if (agreed != true || !mounted) return;
    if (await _mayRead() && mounted) await _start();
  }

  /// Android's own question.  When it no longer asks, how to allow it.
  Future<bool> _mayRead() async {
    var may = MayRead.no;
    await _while(() async => may = await BankMessages.askPermission());
    if (!mounted) return false;
    switch (may) {
      case MayRead.yes:
        return true;
      case MayRead.no:
        _say(tr('Without that, this app cannot read the bank’s messages.'));
      case MayRead.settings:
        await _showHowToAllow();
    }
    return false;
  }

  Future<void> _showHowToAllow() => showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (context) => SafeArea(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(tr('Allow it in the phone’s settings'),
                    style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 12),
                for (final (number, step) in [
                  tr('Tap the button below. This app’s page opens.'),
                  // Android greys it out for an app that is not from its
                  // store, until its owner says so in the corner menu.
                  if (_reading?.mayBeRestricted ?? false)
                    tr('Tap ⋮ at the top, then “Allow restricted settings”. If it is not there, go on.'),
                  tr('Tap Permissions, then SMS, then Allow.'),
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
                FilledButton(
                  key: const Key('paymentCheckSettings'),
                  onPressed: () {
                    Navigator.of(context).pop();
                    _isInSettings = true;
                    unawaited(_while(BankMessages.openSettings));
                  },
                  child: Text(tr('Open the settings')),
                ),
              ],
            ),
          ),
        ),
      );

  Future<void> _start() => _while(() async {
        final state = AppScope.of(context);
        final dynamic said = await state.api.post('/payment-check/phones', body: {
          'name': _reading?.name.isNotEmpty ?? false ? _reading!.name : tr('Phone'),
          'banks': _chosen.toList(),
          'app_version': appVersion,
        });
        final answer = Map<String, dynamic>.from(said as Map);
        final id = answer['id'] as String;
        try {
          _took(await BankMessages.start(
            server: state.server,
            shop: state.session!.tenantId,
            phone: id,
            key: answer['key'] as String,
            rules: answer['rules'],
          ));
        } on PlatformException {
          // The server must not wait for a phone that never started.
          await state.api.delete('/payment-check/phones/$id');
          rethrow;
        }
        if (!mounted) return;
        _show(answer['settings']);
        // The till on this phone looks for the money from now on as well.
        unawaited(state.refresh());
        unawaited(_readPhone());
      });

  Future<void> _saveBanks() => _while(() async {
        final dynamic said = await AppScope.of(context).api.patch(
          '/payment-check/phones/${_reading!.phone}',
          body: {'banks': _chosen.toList()},
        );
        final answer = Map<String, dynamic>.from(said as Map);
        final reading = await BankMessages.changeBanks(answer['rules']);
        if (!mounted) return;
        _isChoosing = false;
        _took(reading);
        _show(answer['settings']);
        unawaited(AppScope.of(context).refresh());
        unawaited(_readPhone());
      });

  Future<bool> _isSure(String title, String text, String confirm) async {
    final sure = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(text),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('Cancel')),
            ),
            confirm: FilledButton(
              key: const Key('paymentCheckSure'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(confirm),
            ),
          ),
        ],
      ),
    );
    return (sure ?? false) && mounted;
  }

  Future<void> _turnOff() async {
    if (!await _isSure(
      tr('Stop reading the bank’s messages?'),
      tr('The till no longer sees the money come in from this phone.'),
      tr('Stop'),
    )) {
      return;
    }
    await _while(() async {
      await BankMessages.stop();
      if (!mounted) return;
      setState(() {
        _reading = Reading(
          hasPermission: _reading?.hasPermission ?? false,
          name: _reading?.name ?? '',
          mayBeRestricted: _reading?.mayBeRestricted ?? false,
        );
        _lookBack = null;
        _isChoosing = false;
      });
      await _load();
      if (mounted) unawaited(AppScope.of(context).refresh());
    });
  }

  // ----------------------------------------------------------------- //
  // The shop
  // ----------------------------------------------------------------- //

  Future<void> _switchTill(bool on) => _while(() async {
        final state = AppScope.of(context);
        final dynamic said = await state.api.patch('/payment-check', body: {'at_till': on});
        if (!mounted) return;
        _show(said);
        unawaited(state.refresh());
      });

  Future<void> _stopPhone(PaymentPhone phone) async {
    if (!await _isSure(
      tr('Stop {phone}?', {'phone': phone.name}),
      tr('It passes nothing on any more. To begin again, turn it on on that phone.'),
      tr('Stop'),
    )) {
      return;
    }
    await _while(() async {
      final dynamic said =
          await AppScope.of(context).api.delete('/payment-check/phones/${phone.id}');
      if (!mounted) return;
      _show(said);
      if (phone.id == _reading?.phone) {
        await BankMessages.stop();
        await _readPhone();
      }
      if (mounted) unawaited(AppScope.of(context).refresh());
    });
  }

  // ----------------------------------------------------------------- //
  // What is on the screen
  // ----------------------------------------------------------------- //

  @override
  Widget build(BuildContext context) {
    final check = _check;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Payment check'))),
      body: SafeArea(
        child: check == null
            ? _offline
                ? NeedsConnection(onRetry: _load)
                : _error != null
                    ? EmptyState(icon: Icons.error_outline, title: _error!)
                    : const Center(child: CircularProgressIndicator())
            : RefreshIndicator(
                onRefresh: () async {
                  await _load();
                  await _readPhone();
                },
                child: ListView(
                  padding: const EdgeInsets.only(bottom: 32),
                  children: [
                    _whatItIs(),
                    const Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: Padding(
                        padding: EdgeInsets.fromLTRB(8, 4, 20, 0),
                        child: GuideLink(
                          key: Key('paymentCheckGuide'),
                          topic: 'payment-check',
                        ),
                      ),
                    ),
                    SectionTitle(tr('This phone')),
                    Card(
                      margin: const EdgeInsets.symmetric(horizontal: 16),
                      clipBehavior: Clip.antiAlias,
                      child: _thisPhone(check),
                    ),
                    if (_lookBack != null) ..._howWellItReads(_lookBack!),
                    SectionTitle(tr('At the till')),
                    _till(check),
                    if (check.phones.isNotEmpty) ...[
                      SectionTitle(tr('Phones that read messages')),
                      _phones(check),
                    ],
                  ],
                ),
              ),
      ),
    );
  }

  Widget _whatItIs() {
    final theme = Theme.of(context);
    final palette = context.palette;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('Know that the money came in before the goods go out.'),
            style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
          ),
          for (final (icon, colour, words) in [
            (Icons.sms_outlined, palette.info, tr('The bank’s message comes to your phone, as it does today.')),
            (Icons.point_of_sale, palette.good, tr('The till shows how much came in and from whom, and says it aloud.')),
            (Icons.fact_check_outlined, palette.warn, tr('In the evening you see money without a sale, and sales without money.')),
            (Icons.lock_outline, palette.muted, tr('Your balance and your other messages are never passed on.')),
          ])
            Padding(
              padding: const EdgeInsets.only(top: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, size: 20, color: colour),
                  const SizedBox(width: 12),
                  Expanded(child: Text(words)),
                ],
              ),
            ),
        ],
      ),
    );
  }

  Widget _thisPhone(PaymentCheck check) {
    if (!BankMessages.isHere) return _needsTheOwnersApp(check);
    final reading = _reading;
    if (reading == null) {
      return const Padding(
        padding: EdgeInsets.all(24),
        child: Center(child: CircularProgressIndicator()),
      );
    }
    final palette = context.palette;
    final theme = Theme.of(context);
    if (!reading.isOn) {
      return Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (reading.trouble == 'stopped') ...[
              _Note(
                key: const Key('paymentCheckStopped'),
                icon: Icons.link_off,
                text: tr('This phone was stopped from the list below. Turn it on again if it should go on.'),
              ),
              const SizedBox(height: 12),
            ],
            Text(tr('Which bank’s messages come to this phone?'), style: theme.textTheme.titleSmall),
            ..._bankChips(check),
            const SizedBox(height: 12),
            FilledButton(
              key: const Key('paymentCheckOn'),
              onPressed: _busy || _chosen.isEmpty ? null : _turnOn,
              child: Text(tr('Turn it on')),
            ),
          ],
        ),
      );
    }

    final trouble = switch (reading.trouble) {
      _ when !reading.hasPermission => tr('Android does not let this app read messages any more, so nothing is passed on.'),
      'offline' when reading.waiting > 0 => tr('No connection. It passes on what came in when the connection is back.'),
      'offline' => tr('No connection just now. It goes on by itself.'),
      'server' => tr('Suqe did not answer. It tries again by itself.'),
      'update' => tr('This app is too old. Get the new one, and it goes on.'),
      _ => null,
    };
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ListTile(
          key: const Key('paymentCheckIsOn'),
          leading: IconBadge(
            trouble == null ? Icons.check_circle_outline : Icons.error_outline,
            colour: trouble == null ? palette.good : palette.warn,
          ),
          title: Text(tr('It reads messages from {banks}', {'banks': _names(reading.banks)})),
          subtitle: Text(
            reading.toldAt == null
                ? tr('Nothing passed on yet')
                : tr('Last in touch: {when}', {'when': Money.dateTime(reading.toldAt)}),
          ),
        ),
        if (trouble != null)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _Note(
              key: const Key('paymentCheckTrouble'),
              icon: Icons.info_outline,
              text: trouble,
              action: !reading.hasPermission
                  ? TextButton(
                      key: const Key('paymentCheckAllow'),
                      onPressed: _busy
                          ? null
                          : () async {
                              if (await _mayRead()) await _readPhone();
                            },
                      child: Text(tr('Allow it')),
                    )
                  : reading.trouble == 'update' && check.ownerAppUrl != null
                      ? TextButton(
                          onPressed: () => openLink(context, Uri.parse(check.ownerAppUrl!)),
                          child: Text(tr('Get the new one')),
                        )
                      : null,
            ),
          ),
        if (!reading.worksAsleep)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 12),
            child: _Note(
              key: const Key('paymentCheckAsleep'),
              icon: Icons.battery_saver_outlined,
              text: tr('To save its battery the phone may hold this app back, and the money shows late at the till.'),
              action: TextButton(
                onPressed: _busy
                    ? null
                    : () {
                        _isInSettings = true;
                        unawaited(_while(BankMessages.askToWorkAsleep));
                      },
                child: Text(tr('Let it work always')),
              ),
            ),
          ),
        const Divider(height: 1),
        if (_isChoosing)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                ..._bankChips(check),
                const SizedBox(height: 8),
                FilledButton(
                  key: const Key('paymentCheckSaveBanks'),
                  onPressed: _busy || _chosen.isEmpty ? null : _saveBanks,
                  child: Text(tr('Save')),
                ),
              ],
            ),
          )
        else
          ListTile(
            key: const Key('paymentCheckBanks'),
            title: Text(tr('Change the banks')),
            trailing: const Icon(Icons.chevron_right),
            onTap: () => setState(() => _isChoosing = true),
          ),
        const Divider(height: 1),
        ListTile(
          key: const Key('paymentCheckOff'),
          title: Text(tr('Turn it off'), style: TextStyle(color: theme.colorScheme.error)),
          onTap: _busy ? null : _turnOff,
        ),
      ],
    );
  }

  List<Widget> _bankChips(PaymentCheck check) {
    final shown = [
      for (final (index, bank) in check.banks.indexed)
        if (_showsAllBanks || index < _firstBanks || _chosen.contains(bank.key)) bank,
    ];
    final unknown = [
      for (final bank in check.banks)
        if (!bank.isKnown && _chosen.contains(bank.key)) bank.key,
    ];
    return [
      const SizedBox(height: 8),
      Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final bank in shown)
            FilterChip(
              key: Key('bank-${bank.key}'),
              label: Text(bank.name),
              selected: _chosen.contains(bank.key),
              onSelected: (on) => setState(() {
                on ? _chosen.add(bank.key) : _chosen.remove(bank.key);
              }),
            ),
          if (shown.length < check.banks.length)
            ActionChip(
              key: const Key('moreBanks'),
              label: Text(tr('More banks')),
              onPressed: () => setState(() => _showsAllBanks = true),
            ),
        ],
      ),
      if (unknown.isNotEmpty)
        Padding(
          padding: const EdgeInsets.only(top: 8),
          child: Text(
            tr('We have not seen a message from {banks} yet. Turned on, this page shows whether yours are read.', {
              'banks': _names(unknown),
            }),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ),
    ];
  }

  /// The usual app cannot read messages at all: what to do instead.
  Widget _needsTheOwnersApp(PaymentCheck check) {
    final isApple = defaultTargetPlatform == TargetPlatform.iOS;
    return Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            isApple
                ? tr('An iPhone lets no app read messages. Turn it on on the Android phone that gets them, or let the till ask for the payment number.')
                : tr('This app cannot read messages. The owner’s app can: put it on the one phone that gets the bank’s messages. It takes the place of this app, and everything in it stays.'),
          ),
          if (!isApple) ...[
            const SizedBox(height: 12),
            if (check.ownerAppUrl != null) ...[
              FilledButton.icon(
                key: const Key('ownersApp'),
                onPressed: () => openLink(context, Uri.parse(check.ownerAppUrl!)),
                icon: const Icon(Icons.download_outlined),
                label: Text(tr('Get the owner’s app')),
              ),
              // Google's Play Protect may stop it: it asks for messages, and
              // comes from a website. A cable gets round that.
              const SizedBox(height: 12),
              SupportContact(lead: tr('If the phone will not install it, Suqe support can help:')),
            ] else
              SupportContact(lead: tr('Ask Suqe support for the owner’s app:')),
          ],
        ],
      ),
    );
  }

  /// Proof, out of the owner's own messages, that theirs are read.
  List<Widget> _howWellItReads(LookBack lookBack) {
    final theme = Theme.of(context);
    final unread = lookBack.unread;
    return [
      SectionTitle(tr('Your messages of the last 30 days')),
      Card(
        key: const Key('paymentCheckLookBack'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                lookBack.read == 0
                    ? tr('No message about money coming in was found.')
                    : tr('Messages read: {count}. The last:', {'count': lookBack.read}),
                style: theme.textTheme.titleSmall,
              ),
              for (final one in lookBack.last)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Facts([
                    Money.format(one.amount),
                    if (one.payer != null) one.payer!,
                    Money.dateTime(one.at),
                  ]),
                ),
              if (unread.isNotEmpty) ...[
                const SizedBox(height: 12),
                _Note(
                  key: const Key('paymentCheckUnread'),
                  icon: Icons.help_outline,
                  text: tr('Not read: {count}. They speak of money, in words we do not know yet.', {
                    'count': unread.length,
                  }),
                  action: TextButton(
                    onPressed: () => _showUnread(unread),
                    child: Text(tr('Help us read them')),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              Text(
                tr('This look back stays on this phone.'),
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      ),
    ];
  }

  Future<void> _showUnread(List<UnreadMessage> unread) {
    final text = unread.take(5).map((one) => '${one.bank}: ${one.text}').join('\n\n');
    return showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Names, numbers and amounts are hidden already. Send this to Suqe support, and we teach the app to read them.'),
              ),
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  border: Border.all(color: this.context.palette.line),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: SelectableText(text, key: const Key('unreadText')),
              ),
              const SizedBox(height: 12),
              FilledButton.icon(
                key: const Key('unreadCopy'),
                onPressed: () async {
                  final messenger = ScaffoldMessenger.of(this.context);
                  final navigator = Navigator.of(context);
                  await Clipboard.setData(ClipboardData(text: text));
                  navigator.pop();
                  messenger.showSnackBar(SnackBar(content: Text(tr('Copied'))));
                },
                icon: const Icon(Icons.copy, size: 18),
                label: Text(tr('Copy')),
              ),
              const SizedBox(height: 12),
              const SupportContact(),
            ],
          ),
        ),
      ),
    );
  }

  Widget _till(PaymentCheck check) {
    final palette = context.palette;
    final watched = {
      for (final phone in check.phones) ...phone.banks,
    }.join(', ');
    return TileGroup(
      dividerIndent: 68,
      children: [
        SwitchListTile(
          key: const Key('atTill'),
          secondary: IconBadge(Icons.hourglass_top, colour: palette.info),
          title: Text(
            check.phones.isEmpty ? tr('Ask for the payment number') : tr('Wait for the money'),
          ),
          subtitle: Text(
            check.phones.isEmpty
                ? tr('When no phone reads the messages. A number that was used before is refused.')
                : tr('Before a sale paid to {banks} is saved. Whoever sells can always go on without it.', {
                    'banks': watched,
                  }),
          ),
          value: check.atTill,
          onChanged: _busy ? null : _switchTill,
        ),
        const VoiceTile(),
        ListTile(
          key: const Key('voiceHear'),
          leading: IconBadge(Icons.play_arrow, colour: palette.good),
          title: Text(tr('Hear how it sounds')),
          onTap: () => Voice.moneyIn(VoiceTile.example, evenIfOff: true),
        ),
        ListTile(
          key: const Key('paymentCheckMoneyIn'),
          leading: IconBadge(Icons.fact_check_outlined, colour: palette.warn),
          title: Text(tr('Money that came in')),
          subtitle: Text(tr('Today’s, beside today’s sales')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute<void>(builder: (_) => const MoneyInScreen()),
          ),
        ),
      ],
    );
  }

  Widget _phones(PaymentCheck check) {
    final palette = context.palette;
    return TileGroup(
      dividerIndent: 68,
      children: [
        for (final phone in check.phones)
          ListTile(
            key: Key('phone-${phone.id}'),
            leading: IconBadge(
              Icons.phone_android,
              colour: phone.isQuiet ? palette.warn : palette.good,
            ),
            title: Text(
              phone.id == _reading?.phone
                  ? tr('{phone} (this phone)', {'phone': phone.name})
                  : phone.name,
            ),
            subtitle: Facts([
              if (phone.ownerName != null) phone.ownerName!,
              phone.banks.join(', '),
              phone.lastSeenAt == null
                  ? tr('not heard from yet')
                  : tr('heard from {when}', {'when': Money.dateTime(phone.lastSeenAt)}),
              if (phone.isQuiet) tr('quiet for too long'),
            ]),
            trailing: TextButton(
              key: Key('stop-${phone.id}'),
              onPressed: _busy ? null : () => _stopPhone(phone),
              child: Text(tr('Stop')),
            ),
          ),
      ],
    );
  }
}

/// A word about something that is not as it should be, and what to do.
class _Note extends StatelessWidget {
  const _Note({super.key, required this.icon, required this.text, this.action});

  final IconData icon;
  final String text;
  final Widget? action;

  @override
  Widget build(BuildContext context) {
    final colour = context.palette.warn;
    return Container(
      padding: EdgeInsets.fromLTRB(12, 12, 12, action == null ? 12 : 4),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: 0.12),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, size: 20, color: colour),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [Text(text), if (action != null) action!],
            ),
          ),
        ],
      ),
    );
  }
}
