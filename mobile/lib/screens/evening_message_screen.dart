import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/evening.dart';
import '../widgets/common.dart';
import '../widgets/connect_telegram.dart';
import '../widgets/guide_link.dart';
import 'end_of_day_screen.dart';
import 'five_items_screen.dart';
import 'money_in_screen.dart';
import 'sales_history_screen.dart';
import 'stock_by_hand_screen.dart';

/// How the day went, in one answer: all is good, or where to look; and
/// having it come every evening on Telegram (docs/evening-message.md).
///
/// The answer is read here just as well, so that a shop without Telegram, or
/// a day when Telegram cannot be reached, misses nothing.
class EveningMessageScreen extends StatefulWidget {
  const EveningMessageScreen({super.key, this.day});

  /// Opened on this day, rather than on today.
  final DateTime? day;

  @override
  State<EveningMessageScreen> createState() => _EveningMessageScreenState();
}

class _EveningMessageScreenState extends State<EveningMessageScreen> with WidgetsBindingObserver {
  /// Null for today, whichever day that is where the shop is.
  late DateTime? _day = widget.day == null ? null : DateUtils.dateOnly(widget.day!);
  late DateTime _today = DateUtils.dateOnly(DateTime.now());
  DayAnswer? _answer;
  EveningMessage? _message;
  bool _offline = false;
  String? _error;
  bool _busy = false;

  /// Which question the answer on its way belongs to: a slow one about
  /// another day is not this day's.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) unawaited(_load());
  }

  Future<void> _load() async {
    final asked = ++_asked;
    final api = AppScope.of(context).api;
    final day = _day;
    try {
      final [dynamic answer, dynamic message] = await Future.wait<dynamic>([
        api.get('/evening-message/day', query: {
          if (day != null) 'on': day.toIso8601String().substring(0, 10),
        }),
        api.get('/evening-message'),
      ]);
      if (!mounted || asked != _asked) return;
      setState(() {
        _answer = DayAnswer.fromJson(Map<String, dynamic>.from(answer as Map));
        _today = _answer!.today;
        _message = _read(message);
        _offline = false;
        _error = null;
      });
    } on ApiException catch (problem) {
      if (!mounted || asked != _asked) return;
      setState(() {
        _offline = problem.isNetworkError;
        _error = problem.isNetworkError ? null : problem.message;
      });
    }
  }

  static EveningMessage _read(Object? said) =>
      EveningMessage.fromJson(Map<String, dynamic>.from(said! as Map));

  void _turnTo(DateTime day) {
    setState(() {
      _day = day == _today ? null : day;
      _answer = null;
      _offline = false;
      _error = null;
    });
    _load();
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day ?? _today,
      firstDate: _today.subtract(const Duration(days: 365)),
      lastDate: _today,
    );
    if (picked != null && mounted) _turnTo(picked);
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    // The drawer may have been counted there, or money found its sale.
    if (mounted) await _load();
  }

  Future<void> _openNamed(String page) async {
    await Navigator.of(context).pushNamed(page);
    if (mounted) await _load();
  }

  /// Where a line of the answer about [day] is looked into.
  Future<void> _lookInto(LinePlace place, DateTime day) => switch (place) {
        LinePlace.drawer => _open(EndOfDayScreen(day: day)),
        LinePlace.moneyIn => _open(MoneyInScreen(day: day)),
        LinePlace.sales => _open(SalesHistoryScreen(day: day)),
        LinePlace.cancelled => _open(SalesHistoryScreen(day: day, isCancelled: true)),
        LinePlace.shelf => _open(FiveItemsScreen(day: day)),
        LinePlace.stock => _open(StockByHandScreen(day: day)),
        LinePlace.debts => _openNamed('/credit'),
        LinePlace.orders => _openNamed('/shop'),
        LinePlace.prices => _openNamed('/prices'),
        LinePlace.restock => _openNamed('/stock/low'),
      };

  // ----------------------------------------------------------------- //
  // On Telegram
  // ----------------------------------------------------------------- //

  /// Do something with the server, with the buttons off while it lasts, and
  /// say what went wrong.
  Future<void> _while(Future<void> Function(ApiClient api) work) async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      await work(AppScope.of(context).api);
    } on ApiException catch (problem) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text(
            problem.isNetworkError ? tr('This needs a connection') : problem.message,
          ),
        ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _change(Map<String, Object> what) => _while((api) async {
        final dynamic said = await api.patch('/evening-message', body: what);
        if (mounted) setState(() => _message = _read(said));
      });

  Future<void> _connect(EveningMessage message) async {
    if (await connectTelegram(context, before: message) && mounted) await _load();
  }

  Future<void> _turn(bool on) async {
    final state = AppScope.of(context);
    await _change({'is_on': on});
    // The end of the day offers it to whoever does not have it.
    unawaited(state.refresh());
  }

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
              key: const Key('eveningSure'),
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(confirm),
            ),
          ),
        ],
      ),
    );
    return (sure ?? false) && mounted;
  }

  Future<void> _disconnect() async {
    if (!await _isSure(
      tr('Disconnect Telegram?'),
      tr('The message no longer comes. You can connect again any time.'),
      tr('Disconnect'),
    )) {
      return;
    }
    await _while((api) async {
      await api.delete('/evening-message');
      if (!mounted) return;
      unawaited(AppScope.of(context).refresh());
      await _load();
    });
  }

  Future<void> _stopOther(OtherReader other) async {
    if (!await _isSure(
      tr('Stop it for {name}?', {'name': other.name}),
      tr('The evening message no longer comes to them. While they see the day’s sales, they can connect again.'),
      tr('Stop'),
    )) {
      return;
    }
    await _while((api) async {
      await api.delete('/evening-message/others/${other.id}');
      if (mounted) await _load();
    });
  }

  Future<void> _chooseTime(EveningMessage message) async {
    final chosen = await showModalBottomSheet<int>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(tr('When should it come?'), style: Theme.of(sheet).textTheme.titleMedium),
              const SizedBox(height: 4),
              Text(
                tr('Best after you close, when the drawer is counted.'),
                style: Theme.of(sheet).textTheme.bodySmall,
              ),
              const SizedBox(height: 12),
              Wrap(
                spacing: 8,
                runSpacing: 4,
                children: [
                  for (final time in message.times)
                    ChoiceChip(
                      key: Key('comesAt-$time'),
                      label: Text(sayTime(time)),
                      showCheckmark: false,
                      selected: time == message.sendAt,
                      onSelected: (_) => Navigator.of(sheet).pop(time),
                    ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
    if (chosen != null && chosen != message.sendAt && mounted) {
      await _change({'send_at': chosen});
    }
  }

  // ----------------------------------------------------------------- //
  // What is on the screen
  // ----------------------------------------------------------------- //

  @override
  Widget build(BuildContext context) {
    final (answer, message) = (_answer, _message);
    return Scaffold(
      appBar: AppBar(title: Text(tr('Evening message'))),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.only(bottom: 32),
            children: [
              _days(),
              // An answer from before is not today's: without a connection
              // nothing here may look as if it were.
              if (_offline)
                NeedsConnection(onRetry: _load)
              else if (_error != null)
                EmptyState(icon: Icons.error_outline, title: _error!)
              else ...[
                if (answer != null)
                  _said(answer)
                else
                  const Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                if (message != null) ...[
                  SectionTitle(tr('On Telegram every evening')),
                  _onTelegram(message),
                  if (message.others.isNotEmpty) ...[
                    SectionTitle(tr('Who else gets it')),
                    _others(message.others),
                  ],
                  const Align(
                    alignment: AlignmentDirectional.centerStart,
                    child: Padding(
                      padding: EdgeInsets.fromLTRB(8, 12, 20, 0),
                      child: GuideLink(key: Key('eveningGuide'), topic: 'evening-message'),
                    ),
                  ),
                ],
              ],
            ],
          ),
        ),
      ),
    );
  }

  /// ‹ Today ›
  Widget _days() {
    final day = _day ?? _today;
    return Padding(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
      child: Row(
        children: [
          IconButton(
            key: const Key('dayBefore'),
            tooltip: tr('The day before'),
            onPressed: () => _turnTo(DateUtils.addDaysToDate(day, -1)),
            icon: const Icon(Icons.chevron_left),
          ),
          Expanded(
            child: Center(
              child: TextButton.icon(
                key: const Key('eveningDay'),
                onPressed: _pickDay,
                icon: const Icon(Icons.event_outlined, size: 18),
                label: Text(sayDay(day, _today)),
              ),
            ),
          ),
          IconButton(
            key: const Key('dayAfter'),
            tooltip: tr('The next day'),
            onPressed: day.isBefore(_today)
                ? () => _turnTo(DateUtils.addDaysToDate(day, 1))
                : null,
            icon: const Icon(Icons.chevron_right),
          ),
        ],
      ),
    );
  }

  Widget _said(DayAnswer answer) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final (icon, colour) = switch (answer.state) {
      DayState.look => (Icons.visibility_outlined, palette.warn),
      _ when !answer.isOver => (Icons.schedule, palette.info),
      DayState.good || DayState.fine => (Icons.check_circle_outline, palette.good),
      DayState.plain || DayState.empty => (Icons.nightlight_outlined, palette.info),
    };
    final dark = theme.brightness == Brightness.dark;
    return Card(
      key: const Key('dayAnswer'),
      margin: const EdgeInsets.symmetric(horizontal: 16),
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Container(
            color: colour.withValues(alpha: dark ? 0.2 : 0.1),
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(icon, color: colour, size: 28),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        answer.headline,
                        key: const Key('dayHeadline'),
                        style: theme.textTheme.titleLarge,
                      ),
                      if (answer.shop != null) ...[
                        const SizedBox(height: 2),
                        Text(answer.shop!, style: theme.textTheme.bodySmall),
                      ],
                    ],
                  ),
                ),
              ],
            ),
          ),
          for (final (index, group) in answer.groups.indexed) ...[
            if (index > 0) const Divider(height: 1, indent: 16, endIndent: 16),
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [for (final line in group) _line(line, answer.day)],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _line(AnswerLine line, DateTime day) {
    final palette = context.palette;
    final place = line.place;
    final leads = place != null && line.asksForMore;
    final mark = switch (line.kind) {
      LineKind.look => (Icons.error_outline, palette.warn),
      LineKind.good => (Icons.check, palette.good),
      LineKind.unchecked => (Icons.radio_button_unchecked, palette.muted),
      LineKind.waiting => (Icons.hourglass_empty, palette.info),
      LineKind.note => (Icons.info_outline, palette.muted),
      _ => null,
    };
    final row = Padding(
      // Room for a thumb, where a row can be tapped.
      padding: EdgeInsets.symmetric(horizontal: 16, vertical: leads ? 11 : 5),
      child: Row(
        children: [
          if (mark != null) ...[
            Icon(mark.$1, size: 20, color: mark.$2),
            const SizedBox(width: 12),
          ],
          Expanded(child: Text(line.text)),
          if (leads) ...[
            const SizedBox(width: 8),
            Icon(Icons.chevron_right, size: 20, color: palette.muted),
          ],
        ],
      ),
    );
    if (!leads) return row;
    return InkWell(
      key: Key('lookInto-${place.name}'),
      onTap: () => _lookInto(place, day),
      child: row,
    );
  }

  Widget _onTelegram(EveningMessage message) {
    if (!message.isReady) {
      return Card(
        key: const Key('eveningNotReady'),
        margin: const EdgeInsets.symmetric(horizontal: 16),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Text(
            tr('This is not turned on yet. Suqe support turns it on, once. Until then, read it here.'),
          ),
        ),
      );
    }
    return message.isConnected ? _mine(message) : _offer(message);
  }

  /// What it is, for whoever does not have it.
  Widget _offer(EveningMessage message) {
    final palette = context.palette;
    return Card(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (icon, colour, words) in [
              (
                Icons.nightlight_outlined,
                palette.info,
                tr('One message each evening: all is good, or where to look.'),
              ),
              (
                Icons.public,
                palette.good,
                tr('Read it wherever you are. You need not open Suqe.'),
              ),
              (
                Icons.lock_outline,
                palette.muted,
                tr('It goes through Telegram. It names no customer and no worker.'),
              ),
            ])
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Icon(icon, size: 20, color: colour),
                    const SizedBox(width: 12),
                    Expanded(child: Text(words)),
                  ],
                ),
              ),
            if (!message.isWorking) ...[_quiet(), const SizedBox(height: 10)],
            const SizedBox(height: 4),
            FilledButton.icon(
              key: const Key('connectTelegram'),
              onPressed: _busy ? null : () => _connect(message),
              icon: const Icon(Icons.send_outlined, size: 18),
              label: Text(tr('Connect Telegram')),
            ),
          ],
        ),
      ),
    );
  }

  /// Telegram and Suqe do not hear each other just now.
  Widget _quiet() => WarnNote(
        key: const Key('telegramIsQuiet'),
        text: tr('Telegram does not answer just now. Until it does, read it here.'),
      );

  Widget _mine(EveningMessage message) {
    final palette = context.palette;
    final theme = Theme.of(context);
    final next = message.nextDay;
    return TileGroup(
      dividerIndent: 68,
      children: [
        ListTile(
          key: const Key('eveningGoesTo'),
          leading: IconBadge(
            Icons.send_outlined,
            colour: message.isOn ? palette.good : palette.muted,
          ),
          title: Text(message.chatName ?? tr('Telegram')),
          subtitle: Text(
            !message.isOn
                ? tr('Stopped. It does not come now.')
                : next == null
                    ? sayTime(message.sendAt)
                    : tr('Next: {day}, {time}', {
                        'day': sayDay(next, _today),
                        'time': sayTime(message.sendAt),
                      }),
          ),
        ),
        if (message.wasBlocked)
          Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                WarnNote(
                  key: const Key('eveningBlocked'),
                  text: tr('You blocked it on Telegram, so it cannot come. Connect it again.'),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  key: const Key('connectAgain'),
                  onPressed: _busy ? null : () => _connect(message),
                  child: Text(tr('Connect Telegram')),
                ),
              ],
            ),
          )
        else ...[
          if (!message.isWorking)
            Padding(padding: const EdgeInsets.all(16), child: _quiet()),
          SwitchListTile(
            key: const Key('eveningOn'),
            secondary: IconBadge(Icons.nightlight_outlined, colour: palette.info),
            title: Text(tr('Send it every evening')),
            value: message.isOn,
            onChanged: _busy ? null : _turn,
          ),
        ],
        ListTile(
          key: const Key('eveningTime'),
          leading: IconBadge(Icons.schedule, colour: palette.warn),
          title: Text(tr('When it comes')),
          trailing: Text(sayTime(message.sendAt), style: theme.textTheme.titleSmall),
          onTap: _busy ? null : () => _chooseTime(message),
        ),
        ListTile(
          leading: IconBadge(Icons.translate, colour: theme.colorScheme.primary),
          title: Text(tr('Its language')),
          subtitle: Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Wrap(
              spacing: 8,
              children: [
                for (final language in AppLanguage.values.reversed)
                  ChoiceChip(
                    key: Key('eveningIn-${language.locale.languageCode}'),
                    label: Text(language.name),
                    showCheckmark: false,
                    selected: language == message.language,
                    onSelected: _busy
                        ? null
                        : (picked) {
                            // Tapped again, the chosen one is let go: it stays.
                            if (picked) _change({'language': language.locale.languageCode});
                          },
                  ),
              ],
            ),
          ),
        ),
        ListTile(
          key: const Key('eveningDisconnect'),
          leading: IconBadge(Icons.link_off, colour: palette.bad),
          title: Text(tr('Disconnect Telegram')),
          onTap: _busy ? null : _disconnect,
        ),
      ],
    );
  }

  Widget _others(List<OtherReader> others) {
    return TileGroup(
      dividerIndent: 72,
      children: [
        for (final other in others)
          ListTile(
            key: Key('reader-${other.id}'),
            leading: Monogram(other.name),
            title: Text(other.name),
            subtitle: Facts([
              if (other.chatName != null && other.chatName != other.name) other.chatName!,
              other.isOn ? sayTime(other.sendAt) : tr('Stopped'),
            ]),
            trailing: TextButton(
              key: Key('stop-${other.id}'),
              onPressed: _busy ? null : () => _stopOther(other),
              child: Text(tr('Stop')),
            ),
          ),
      ],
    );
  }
}
