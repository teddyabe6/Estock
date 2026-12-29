import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/debt_page.dart' show LikelyPayer;
import '../models/money_in.dart';
import '../widgets/common.dart';
import '../widgets/day_and_branch.dart';
import 'customers_screen.dart' show CustomerScreen;
import 'payment_check_screen.dart';
import 'sale_detail_screen.dart';

Future<MoneyDay> _dayOf(AppState state, DateTime day, String? branchId) async {
  final dynamic said = await state.api.get('/payment-check/day', query: {
    'day': day.toIso8601String().substring(0, 10),
    if (branchId != null) 'branch_id': branchId,
  });
  return MoneyDay.fromJson(Map<String, dynamic>.from(said as Map));
}

/// Money that came into the owner's account on a day, against that day's
/// sales (docs/payment-check.md).
///
/// Most of it finds its sale by itself.  What is left is what somebody has
/// to look at: money with no sale, and sales whose money nobody saw.
class MoneyInScreen extends StatefulWidget {
  const MoneyInScreen({super.key, this.day, this.branchId});

  /// Today, unless another is asked for.
  final DateTime? day;
  final String? branchId;

  @override
  State<MoneyInScreen> createState() => _MoneyInScreenState();
}

class _MoneyInScreenState extends State<MoneyInScreen> {
  late DateTime _day = widget.day ?? DateTime.now();
  late String? _branchId = widget.branchId;
  MoneyDay? _data;
  bool _offline = false;
  String? _error;

  /// Which question the answer on its way belongs to: a slow one about
  /// another day is not this day's.
  int _asked = 0;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    final asked = ++_asked;
    try {
      final data = await _dayOf(AppScope.of(context), _day, _branchId);
      if (!mounted || asked != _asked) return;
      setState(() {
        _data = data;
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

  /// Another day or branch.  What is on the screen is not its.
  void _turnTo(VoidCallback change) {
    setState(() {
      change();
      _data = null;
      _offline = false;
      _error = null;
    });
    _load();
  }

  void _say(String words, {SnackBarAction? action}) {
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(words), action: action));
  }

  /// Put something right on the server, and offer to put it back.
  Future<void> _do(_Asking what, String done, {_Asking? undo}) async {
    final api = AppScope.of(context).api;
    try {
      await what(api);
      if (!mounted) return;
      _say(
        done,
        action: undo == null
            ? null
            : SnackBarAction(
                label: tr('Undo'),
                onPressed: () {
                  if (mounted) _do(undo, tr('Undone.'));
                },
              ),
      );
    } on ApiException catch (problem) {
      if (!mounted) return;
      _say(problem.isNetworkError ? tr('This needs a connection') : problem.message);
    }
    if (mounted) await _load();
  }

  /// Say so at [path], which takes it back when deleted.
  void _put(String path, String done) =>
      _do((api) => api.put(path), done, undo: (api) => api.delete(path));

  static String _together(MoneyArrival money, BookedPayment payment) =>
      '/payment-check/arrivals/${money.id}/payment/${payment.id}';

  static String _aside(MoneyArrival money) => '/payment-check/arrivals/${money.id}/aside';

  static _Asking _forDebt(MoneyArrival money, String customerId) => (api) => api.post(
        '/payment-check/arrivals/${money.id}/debt',
        body: {'customer_id': customerId},
      );

  void _tie(MoneyArrival money, BookedPayment payment) => _put(
        _together(money, payment),
        tr('Put together: {what}.', {'what': payment.what}),
      );

  void _untie(MoneyArrival money, BookedPayment payment) {
    final whose = payment.customerId;
    _do(
      (api) => api.delete(_together(money, payment)),
      tr('Taken apart.'),
      // A payment written out of this money is gone with it: it is given to
      // the customer again, not put together again.
      undo: payment.fromMoney && whose != null
          ? _forDebt(money, whose)
          : (api) => api.put(_together(money, payment)),
    );
  }

  /// It paid what somebody owes.
  void _giveToDebt(MoneyArrival money, LikelyPayer payer) {
    final state = AppScope.of(context);
    final (day, branchId) = (_day, _branchId);
    _do(
      _forDebt(money, payer.customerId),
      tr('Taken off what {name} owes.', {'name': payer.name}),
      // To put that back, the payment it became has to be found.
      undo: (api) async {
        final now = await _dayOf(state, day, branchId);
        final payment =
            now.arrivals.where((one) => one.money.id == money.id).firstOrNull?.payment;
        if (payment != null) await api.delete(_together(money, payment));
      },
    );
  }

  Future<void> _openSale(String saleId) => _open(SaleDetailScreen(saleId: saleId));

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    // Something may have been undone there.
    if (mounted) await _load();
  }

  /// The way to what a payment was for, for whoever may see it.
  List<_Choice> _wayTo(BookedPayment payment) {
    final session = AppScope.of(context).session;
    final (saleId, whose) = (payment.saleId, payment.customerId);
    if (payment.isDebt && whose != null) {
      return [
        if (session?.can('customer:view') ?? false)
          _Choice(
            icon: Icons.person_outline,
            title: tr('Customer: {name}', {'name': payment.customerName ?? ''}),
            onChosen: () => _open(CustomerScreen(customerId: whose)),
          ),
      ];
    }
    return [
      if (saleId != null && (session?.can('sale:view') ?? false))
        _Choice(
          icon: Icons.receipt_long_outlined,
          title: tr('Open {what}', {'what': payment.what}),
          onChosen: () => _openSale(saleId),
        ),
    ];
  }

  /// Ask what to do with one row; the answer is one of [choices].
  Future<void> _ask({
    required String title,
    String? question,
    String? none,
    required List<_Choice> choices,
    Widget? more,
    List<_Choice> others = const [],
  }) async {
    final chosen = await showModalBottomSheet<VoidCallback>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (context) => _ChoiceSheet(
        title: title,
        question: question,
        none: none,
        choices: choices,
        more: more,
        others: others,
      ),
    );
    if (mounted) chosen?.call();
  }

  /// The nearest first: the same amount before any other, then by time.
  static int Function(T, T) _nearestTo<T>(
    double amount,
    DateTime? at,
    double Function(T) amountOf,
    DateTime? Function(T) atOf,
  ) {
    (bool, Duration) apart(T one) => (
          (amountOf(one) - amount).abs() > 0.004,
          at == null || atOf(one) == null ? Duration.zero : at.difference(atOf(one)!).abs(),
        );
    return (a, b) {
      final (otherA, timeA) = apart(a);
      final (otherB, timeB) = apart(b);
      if (otherA != otherB) return otherA ? 1 : -1;
      return timeA.compareTo(timeB);
    };
  }

  void _tapArrival(DayArrival one) {
    final data = _data!;
    final money = one.money;
    final title = '${Money.format(money.amount, currency: data.currency)} · ${money.payer}';
    final payment = one.payment;
    if (one.state == 'aside') {
      _ask(title: title, choices: [
        _Choice(
          icon: Icons.undo,
          title: tr('It is the shop’s money'),
          onChosen: () => _do(
            (api) => api.delete(_aside(money)),
            tr('Counted with the shop’s money again.'),
            undo: (api) => api.put(_aside(money)),
          ),
        ),
      ]);
      return;
    }
    if (payment != null) {
      _ask(title: title, choices: [
        ..._wayTo(payment),
        _Choice(
          icon: Icons.link_off,
          title: payment.isDebt ? tr('It was not for this debt') : tr('It was not for this sale'),
          onChosen: () => _untie(money, payment),
        ),
      ]);
      return;
    }
    final sales = [...data.payments]..sort(_nearestTo(
        money.amount, money.arrivedAt, (sale) => sale.amount, (sale) => sale.at));
    _ask(
      title: title,
      question: tr('Which sale was it for?'),
      none: tr('No sale of this day is waiting for its money.'),
      choices: [
        for (final sale in sales)
          _Choice(
            icon: Icons.receipt_long_outlined,
            title: '${Money.format(sale.amount, currency: data.currency)} · ${sale.what}',
            facts: _factsOfPayment(sale),
            onChosen: () => _tie(money, sale),
          ),
      ],
      more: !(AppScope.of(context).session?.can('credit:payment') ?? false)
          ? null
          : _WhoOwes(
              arrivalId: money.id,
              currency: data.currency,
              onPicked: (payer) => _giveToDebt(money, payer),
            ),
      others: [
        if (data.mayDecide)
          _Choice(
            icon: Icons.block_outlined,
            title: tr('It is not the shop’s money'),
            onChosen: () => _put(_aside(money), tr('Left out of the shop’s money.')),
          ),
      ],
    );
  }

  void _tapPayment(BookedPayment payment) {
    final data = _data!;
    final free = [
      for (final one in data.arrivals)
        if (one.payment == null && one.state != 'aside') one.money,
    ]..sort(_nearestTo(
        payment.amount, payment.at, (money) => money.amount, (money) => money.arrivedAt));
    _ask(
      title: '${Money.format(payment.amount, currency: data.currency)} · ${payment.what}',
      question: tr('Which money was for it?'),
      none: tr('No money of this day is left without a sale.'),
      choices: [
        for (final money in free)
          _Choice(
            icon: Icons.call_received,
            title: '${Money.format(money.amount, currency: data.currency)} · ${money.payer}',
            facts: _factsOfMoney(money, withPayer: false),
            onChosen: () => _tie(money, payment),
          ),
      ],
      others: [
        if (data.mayDecide)
          _Choice(
            icon: Icons.visibility_outlined,
            title: tr('I saw this money in the account'),
            onChosen: () => _put(
              '/payment-check/payments/${payment.id}/seen',
              tr('Kept: you saw it yourself.'),
            ),
          ),
        ..._wayTo(payment),
      ],
    );
  }

  static List<String> _factsOfMoney(MoneyArrival money, {bool withPayer = true}) => [
        if (withPayer) money.payer,
        money.bank,
        Money.time(money.arrivedAt),
        if (money.reference != null) money.reference!,
      ];

  static List<String> _factsOfPayment(BookedPayment payment) => [
        wayOfPaying(payment.method),
        if (payment.takenBy != null) payment.takenBy!,
        Money.time(payment.at),
        if (payment.reference != null) payment.reference!,
      ];

  @override
  Widget build(BuildContext context) {
    final data = _data;
    return Scaffold(
      appBar: AppBar(title: Text(tr('Money that came in'))),
      body: SafeArea(
        child: RefreshIndicator(
          onRefresh: _load,
          child: ListView(
            padding: const EdgeInsets.only(top: 8, bottom: 32),
            children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16),
                child: DayAndBranch(
                  name: 'moneyIn',
                  day: _day,
                  branchId: _branchId,
                  onDay: (day) => _turnTo(() => _day = day),
                  onBranch: (branch) => _turnTo(() => _branchId = branch),
                ),
              ),
              if (data != null)
                if (data.isOn) ..._figures(data) else _notOn(data)
              else if (_offline)
                NeedsConnection(onRetry: _load)
              else if (_error != null)
                EmptyState(icon: Icons.error_outline, title: _error!)
              else
                const Padding(
                  padding: EdgeInsets.all(48),
                  child: Center(child: CircularProgressIndicator()),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _notOn(MoneyDay data) => Column(
        children: [
          EmptyState(
            icon: Icons.sms_outlined,
            title: tr('No phone reads the bank’s messages yet'),
            message: data.mayDecide
                ? tr('Turn it on, and the money that comes in shows here beside your sales.')
                : tr('The owner of the shop can turn it on.'),
          ),
          if (data.mayDecide)
            FilledButton(
              key: const Key('moneyInSetUp'),
              onPressed: () async {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(builder: (_) => const PaymentCheckScreen()),
                );
                if (mounted) await _load();
              },
              child: Text(tr('Payment check')),
            ),
        ],
      );

  List<Widget> _figures(MoneyDay data) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final alone = [
      for (final one in data.arrivals)
        if (one.state == 'alone' || one.state == 'new') one,
    ];
    final tied = data.arrivals.where((one) => one.state == 'tied').toList();
    final aside = data.arrivals.where((one) => one.state == 'aside').toList();
    final quiet = data.phones.where((phone) => phone.isQuiet).toList();
    String money(double amount) => Money.format(amount, currency: data.currency);

    return [
      for (final phone in quiet)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            tr('{phone} was last heard from {when}. Money may have come in that is not shown here.', {
              'phone': phone.name,
              'when': Money.dateTime(phone.lastSeenAt),
            }),
            key: Key('moneyInQuiet-${phone.name}'),
            style: theme.textTheme.bodyMedium?.copyWith(color: palette.warn),
          ),
        ),
      Card(
        margin: const EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                tr('Came in · {count}', {'count': data.cameIn.count}),
                style: theme.textTheme.labelLarge,
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  money(data.cameIn.total),
                  key: const Key('moneyInTotal'),
                  style: theme.textTheme.headlineSmall?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
              const SizedBox(height: 8),
              for (final (label, sum, colour) in [
                (tr('With a sale'), data.withSale, palette.good),
                (tr('Without a sale'), data.noSale, palette.warn),
                (tr('Sales without money'), data.noMoney, theme.colorScheme.error),
                (tr('Seen by the owner'), data.seenByHand, palette.good),
              ])
                if (sum.count > 0)
                  Padding(
                    padding: const EdgeInsets.symmetric(vertical: 3),
                    child: SumRow(
                      label: '$label · ${sum.count}',
                      amount: money(sum.total),
                      labelStyle: theme.textTheme.bodyMedium,
                      amountStyle: theme.textTheme.bodyMedium?.copyWith(
                        color: colour,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
              if (data.isAllMatched)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Row(
                    key: const Key('moneyInAllRight'),
                    children: [
                      Icon(Icons.check_circle, color: palette.good, size: 20),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          tr('Every payment has its money.'),
                          style: theme.textTheme.titleSmall?.copyWith(color: palette.good),
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
        ),
      ),
      if (data.isEmpty)
        Padding(
          padding: const EdgeInsets.all(24),
          child: Text(
            tr('No money came in on this day, and no sale is waiting for any.'),
            textAlign: TextAlign.center,
            style: theme.textTheme.bodyMedium,
          ),
        ),
      if (alone.isNotEmpty) ...[
        SectionTitle(tr('Money without a sale')),
        TileGroup(
          dividerIndent: 68,
          children: [
            for (final one in alone)
              ListTile(
                key: Key('arrival-${one.money.id}'),
                leading: IconBadge(Icons.call_received, colour: palette.warn),
                title: Text(money(one.money.amount)),
                subtitle: Facts([
                  ..._factsOfMoney(one.money),
                  if (one.state == 'new') tr('just came, still looking'),
                ]),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _tapArrival(one),
              ),
          ],
        ),
      ],
      if (data.payments.isNotEmpty) ...[
        SectionTitle(tr('Sales without money')),
        TileGroup(
          dividerIndent: 68,
          children: [
            for (final payment in data.payments)
              ListTile(
                key: Key('unseen-${payment.id}'),
                leading: IconBadge(
                  Icons.receipt_long_outlined,
                  colour: payment.isNew ? palette.warn : theme.colorScheme.error,
                ),
                title: Text('${money(payment.amount)} · ${payment.what}'),
                subtitle: Facts([
                  ..._factsOfPayment(payment),
                  if (payment.cameIn != null)
                    tr('only {amount} came in', {'amount': money(payment.cameIn!)}),
                  if (payment.isNew) tr('just now, may still come'),
                ]),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => _tapPayment(payment),
              ),
          ],
        ),
      ],
      if (tied.isNotEmpty)
        _folded(
          const Key('moneyInTied'),
          tr('With a sale'),
          tied,
          (one) => [
            one.payment!.what,
            ..._factsOfMoney(one.money),
            if (one.payment!.isDebt && one.payment!.takenBy == null)
              tr('by itself, from the bank’s message'),
            if (one.over != null) tr('{amount} too much', {'amount': money(one.over!)}),
          ],
          Icons.check,
          palette.good,
          money,
        ),
      if (aside.isNotEmpty)
        _folded(
          const Key('moneyInAside'),
          tr('Not the shop’s money'),
          aside,
          (one) => _factsOfMoney(one.money),
          Icons.person_outline,
          palette.muted,
          money,
        ),
    ];
  }

  /// A list nobody has to look at, folded away under its name.
  Widget _folded(
    Key key,
    String title,
    List<DayArrival> all,
    List<String> Function(DayArrival) facts,
    IconData icon,
    Color colour,
    String Function(double) money,
  ) =>
      Card(
        margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
        clipBehavior: Clip.antiAlias,
        child: ExpansionTile(
          key: key,
          shape: const Border(),
          title: Text('$title · ${all.length}'),
          children: [
            for (final one in all)
              ListTile(
                key: Key('arrival-${one.money.id}'),
                leading: IconBadge(icon, colour: colour),
                title: Text(money(one.money.amount)),
                subtitle: Facts(facts(one)),
                onTap: () => _tapArrival(one),
              ),
          ],
        ),
      );
}

/// Something to ask of the server.
typedef _Asking = Future<dynamic> Function(ApiClient api);

class _Choice {
  const _Choice({
    required this.icon,
    required this.title,
    this.facts = const [],
    required this.onChosen,
  });

  final IconData icon;
  final String title;
  final List<String> facts;
  final VoidCallback onChosen;
}

class _ChoiceSheet extends StatelessWidget {
  const _ChoiceSheet({
    required this.title,
    this.question,
    this.none,
    required this.choices,
    this.more,
    required this.others,
  });

  final String title;

  /// What [choices] answer, and what to say when there are none.
  final String? question;
  final String? none;
  final List<_Choice> choices;

  /// Answers that have to be asked for first.
  final Widget? more;

  /// Answers of another kind.
  final List<_Choice> others;

  static Widget tile(BuildContext context, _Choice one) => ListTile(
        leading: Icon(one.icon),
        title: Text(one.title),
        subtitle: one.facts.isEmpty ? null : Facts(one.facts),
        onTap: () => Navigator.of(context).pop(one.onChosen),
      );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(maxHeight: MediaQuery.sizeOf(context).height * 0.75),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 4),
              child: Text(title, style: theme.textTheme.titleMedium),
            ),
            if (question != null)
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 4, 16, 4),
                child: Text(
                  choices.isEmpty && none != null ? none! : question!,
                  style: theme.textTheme.bodyMedium,
                ),
              ),
            for (final one in choices) tile(context, one),
            if (more != null) more!,
            if (others.isNotEmpty) ...[
              if (question != null) const Divider(),
              for (final one in others) tile(context, one),
            ],
          ],
        ),
      ),
    );
  }
}

/// Or it was for a debt: who owes, those the money may be from before the
/// others.
///
/// Nothing at all until the server has answered, and when nobody owes.
class _WhoOwes extends StatefulWidget {
  const _WhoOwes({required this.arrivalId, required this.currency, required this.onPicked});

  final String arrivalId;
  final String currency;
  final void Function(LikelyPayer payer) onPicked;

  @override
  State<_WhoOwes> createState() => _WhoOwesState();
}

class _WhoOwesState extends State<_WhoOwes> {
  List<LikelyPayer> _payers = const [];
  bool _showsAll = false;

  static const _first = 5;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final dynamic said =
          await AppScope.of(context).api.get('/payment-check/arrivals/${widget.arrivalId}/customers');
      if (!mounted) return;
      setState(() => _payers = [
            for (final row in said as List)
              LikelyPayer.fromJson(Map<String, dynamic>.from(row as Map)),
          ]);
    } on ApiException {
      // The sales can still be chosen from.
    }
  }

  @override
  Widget build(BuildContext context) {
    if (_payers.isEmpty) return const SizedBox.shrink();
    final shown = _showsAll ? _payers : _payers.take(_first).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
          child: Text(
            tr('Or was it for a debt? Whose?'),
            style: Theme.of(context).textTheme.bodyMedium,
          ),
        ),
        for (final payer in shown)
          _ChoiceSheet.tile(
            context,
            _Choice(
              icon: Icons.person_outline,
              title: payer.name,
              facts: [
                tr('owes {amount}', {
                  'amount': Money.format(payer.owes, currency: widget.currency),
                }),
                ...payer.why,
              ],
              onChosen: () => widget.onPicked(payer),
            ),
          ),
        if (shown.length < _payers.length)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('everybodyWhoOwes'),
              onPressed: () => setState(() => _showsAll = true),
              child: Text(tr('Everybody who owes')),
            ),
          ),
      ],
    );
  }
}

/// On the end-of-day page: whether the day's transfers really came in.
///
/// Nothing at all with no connection, or for a shop that does not check and
/// has nothing to check.
class MoneyInCard extends StatefulWidget {
  const MoneyInCard({
    super.key,
    required this.day,
    this.branchId,
    required this.hasTransfers,
  });

  final DateTime day;
  final String? branchId;

  /// Something was paid otherwise than in cash that day.
  final bool hasTransfers;

  @override
  State<MoneyInCard> createState() => _MoneyInCardState();
}

class _MoneyInCardState extends State<MoneyInCard> {
  MoneyDay? _data;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  Future<void> _load() async {
    try {
      final data = await _dayOf(AppScope.of(context), widget.day, widget.branchId);
      if (mounted) setState(() => _data = data);
    } on ApiException {
      // The day's figures stand without it.
    }
  }

  Future<void> _open(Widget page) async {
    await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
    // Something may have been put right there.  Only the card asks again: a
    // count half typed on its page must stay as it is.
    if (mounted) await _load();
  }

  @override
  Widget build(BuildContext context) {
    final data = _data;
    if (data == null || (!data.isOn && !(data.mayDecide && widget.hasTransfers))) {
      return const SizedBox.shrink();
    }
    final palette = context.palette;
    final wrong = [
      if (data.noSale.count > 0)
        tr('{amount} came in without a sale', {
          'amount': Money.format(data.noSale.total, currency: data.currency),
        }),
      if (data.noMoney.count > 0)
        tr('{amount} of sales without money', {
          'amount': Money.format(data.noMoney.total, currency: data.currency),
        }),
    ];
    final (icon, colour, words) = wrong.isNotEmpty
        ? (Icons.error_outline, palette.warn, wrong.join('\n'))
        : data.isAllMatched
            ? (Icons.check_circle_outline, palette.good, tr('Every payment has its money.'))
            : data.isEmpty
                ? (
                    Icons.call_received,
                    palette.muted,
                    tr('No money came in on this day, and no sale is waiting for any.'),
                  )
                : (Icons.hourglass_top, palette.info, tr('The last payments are still being looked for.'));
    return Card(
      margin: const EdgeInsets.fromLTRB(16, 16, 16, 0),
      clipBehavior: Clip.antiAlias,
      child: data.isOn
          ? ListTile(
              key: const Key('cashMoneyIn'),
              leading: IconBadge(icon, colour: colour),
              title: Text(tr('Money that came in')),
              subtitle: Text(words),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(MoneyInScreen(day: widget.day, branchId: widget.branchId)),
            )
          : ListTile(
              key: const Key('cashCheckMoney'),
              leading: IconBadge(Icons.sms_outlined, colour: palette.info),
              title: Text(tr('Did this money really come in?')),
              subtitle: Text(tr('Let the bank’s messages on your phone tell you.')),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => _open(const PaymentCheckScreen()),
            ),
    );
  }
}
