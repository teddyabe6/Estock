import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';
import 'business_screen.dart' show PickedPicture;

/// What the shop pays Suqe, and choosing a plan and paying for it (PRD 17).
///
/// When a trial or a paid month ends the shop goes view-only, and the banner
/// on every screen opens this one.  The owner chooses one of the plans Suqe
/// offers, pays into one of Suqe's accounts, and sends a photo of the slip.
/// The screen then says the payment is being checked; once Suqe finds the
/// money the shop can sell again, and if it cannot, the reason is shown here
/// with the plans, to send again.  Below that: what the plan allows, and the
/// bills.
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

  /// Where a slip's photo comes from: the camera, or the phone's photos —
  /// kept large enough that the numbers on it can still be read.  Tests put
  /// a picture here instead.
  static Future<PickedPicture?> Function(ImageSource source) pickSlip = _pick;

  static Future<PickedPicture?> _pick(ImageSource source) async {
    final picked = await ImagePicker().pickImage(
      source: source,
      maxWidth: 1600,
      maxHeight: 1600,
      imageQuality: 85,
    );
    if (picked == null) return null;
    return PickedPicture(await picked.readAsBytes(), picked.name);
  }

  @override
  State<SubscriptionScreen> createState() => _SubscriptionScreenState();
}

const _statuses = {
  'trial': ('On trial', 'warning'),
  'active': ('Active', 'ok'),
  'restricted': ('View only', 'critical'),
  'suspended': ('Stopped', 'critical'),
};

const _billStatuses = {
  'paid': ('Paid|bill', 'paid'),
  'part_paid': ('Part paid', 'partially_paid'),
  'open': ('Not paid yet', 'warning'),
  'overdue': ('Late|bill', 'overdue'),
  'void': ('Cancelled|bill', 'neutral'),
};

const _limitNames = {
  'branches': 'Branches',
  'users': 'Staff',
  'products': 'Products',
};

/// "1 year", "6 months": how long one payment lasts.
String _lengthName(int months) => months == 1
    ? tr('1 month')
    : months == 12
        ? tr('1 year')
        : tr('{count} months', {'count': '$months'});

/// "/ month", "/ year": what a price pays for, after it.
String _perLength(int months) => months == 1
    ? tr('/ month')
    : months == 12
        ? tr('/ year')
        : tr('/ {count} months', {'count': '$months'});

/// The plan as a slip names it: with its length when longer than a month.
String _planAndLength(Object? name, int months) =>
    months > 1 ? '${name ?? ''}, ${_lengthName(months)}' : '${name ?? ''}';

/// Each length a plan can be paid for, as the server lists them; by the
/// month at its price from a server that does not list them yet.
List<Map<String, dynamic>> _lengthsOf(Map<String, dynamic> plan) {
  final listed = (plan['lengths'] as List<dynamic>? ?? const [])
      .map((row) => Map<String, dynamic>.from(row as Map))
      .toList();
  return listed.isNotEmpty
      ? listed
      : [
          {'months': 1, 'price': plan['price'], 'saving': null},
        ];
}

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _offline = false;
  String? _error;

  /// The plan the owner tapped, waiting for the slip.
  String? _chosen;

  /// How long to pay for; null for what the shop paid for last time.
  int? _months;
  PickedPicture? _slip;
  final _reference = TextEditingController();
  bool _sending = false;
  String? _sendError;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
  }

  @override
  void dispose() {
    _reference.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final api = AppScope.of(context).api;
    try {
      final data = Map<String, dynamic>.from(await api.get('/subscription') as Map);
      if (!mounted) return;
      setState(() {
        _data = data;
        _loading = false;
        _offline = false;
        _error = null;
      });
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _offline = exception.isNetworkError;
        _error = exception.isNetworkError ? null : exception.message;
      });
    }
  }

  Future<void> _pickSlip(ImageSource source) async {
    final picked = await SubscriptionScreen.pickSlip(source);
    if (picked == null || !mounted) return;
    setState(() {
      _slip = picked;
      _sendError = null;
    });
  }

  Future<void> _send(Map<String, dynamic> plan, int months) async {
    final slip = _slip;
    if (slip == null) return;
    final state = AppScope.of(context);
    setState(() {
      _sending = true;
      _sendError = null;
    });
    try {
      await state.api.upload(
        '/subscription/slips',
        bytes: slip.bytes,
        filename: slip.name,
        fields: {
          'plan_id': plan['id'] as String,
          'months': '$months',
          if (_reference.text.trim().isNotEmpty) 'reference': _reference.text.trim(),
        },
      );
      if (!mounted) return;
      setState(() {
        _chosen = null;
        _slip = null;
        _reference.clear();
      });
      // The banner on every screen says it is being checked from now on.
      await Future.wait([_load(), state.refresh()]);
    } on ApiException catch (exception) {
      if (!mounted) return;
      setState(() => _sendError = exception.message);
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Your Suqe plan'))),
      body: SafeArea(
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _offline
                ? NeedsConnection(onRetry: () {
                    setState(() => _loading = true);
                    _load();
                  })
                : RefreshIndicator(onRefresh: _load, child: _body(context)),
      ),
    );
  }

  Widget _body(BuildContext context) {
    final theme = Theme.of(context);
    final data = _data ?? const {};
    final billing = Map<String, dynamic>.from((data['billing'] as Map?) ?? const {});
    final currency = billing['currency'] as String? ?? 'ETB';
    final (statusLabel, statusTone) =
        _statuses[data['tenant_status']] ?? ('${data['tenant_status'] ?? ''}', 'neutral');
    final days = (data['days_remaining'] as num?)?.toInt();
    final owed = Money.parse(billing['balance_due']) ?? 0;
    final bills = (billing['invoices'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        // A bill being drawn up is not the shop's to see until it is sent.
        .where((row) => row['issued_at'] != null)
        .toList();
    final limits = (data['limits'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final plans = (data['plans'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final payment = data['payment'] == null
        ? null
        : Map<String, dynamic>.from(data['payment'] as Map);
    final waiting = payment?['status'] == 'submitted';
    final turnedDown = payment?['status'] == 'rejected';
    final canPay = data['can_pay'] == true;
    final chosen = plans.where((plan) => plan['id'] == _chosen).firstOrNull;
    // Every length some plan is offered for; a month always.
    final lengths = {
      for (final plan in plans)
        for (final length in _lengthsOf(plan)) (length['months'] as num).toInt(),
    }.toList()
      ..sort();
    final lastPaid = (billing['period_months'] as num?)?.toInt() ?? 1;
    final months = _months ?? (lengths.contains(lastPaid) ? lastPaid : 1);

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(0, 12, 0, 0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(tr('Your Suqe plan'), style: theme.textTheme.titleMedium),
                      ),
                      StatusChip(
                        key: const Key('subscriptionStatus'),
                        status: statusTone,
                        label: tr(statusLabel),
                      ),
                    ],
                  ),
                  // Said once: the cards below say it for a slip.
                  if (data['message'] != null && !waiting && !turnedDown) ...[
                    const SizedBox(height: 10),
                    Text(data['message'] as String),
                  ],
                  if (data['tenant_status'] == 'trial' && data['trial_ends_on'] != null) ...[
                    const SizedBox(height: 10),
                    Text(tr('The trial ends {date}', {'date': Money.date(data['trial_ends_on'])})),
                    if (days != null && days >= 0)
                      Text(countOf(days, 'day left', 'days left'),
                          style: theme.textTheme.bodySmall),
                  ],
                  if (billing['paid_until'] != null && data['tenant_status'] != 'trial') ...[
                    const SizedBox(height: 10),
                    Text(tr('Paid until {date}', {'date': Money.date(billing['paid_until'])})),
                  ],
                  if (owed > 0) ...[
                    const SizedBox(height: 10),
                    Text(
                      tr('To pay: {amount}', {'amount': Money.format(owed, currency: currency)}),
                      key: const Key('subscriptionOwed'),
                      style: theme.textTheme.titleMedium
                          ?.copyWith(color: theme.colorScheme.error),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
        if (waiting && payment != null) _UnderReview(payment: payment),
        if (turnedDown && payment != null) _TurnedDown(payment: payment),
        if (!waiting) ...[
          SectionTitle(tr('Choose a plan')),
          if (lengths.length > 1)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 6),
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final each in lengths)
                    ChoiceChip(
                      key: Key('length-$each'),
                      label: Text(_lengthName(each)),
                      selected: each == months,
                      onSelected: (_) => setState(() {
                        _months = each;
                        _chosen = null;
                      }),
                    ),
                ],
              ),
            ),
          if (plans.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20),
              child: Text(tr('Suqe will add them soon. Ask Suqe support meanwhile.')),
            ),
          for (final plan in plans)
            _PlanCard(
              plan: plan,
              months: months,
              limits: limits,
              chosen: plan['id'] == _chosen,
              canPay: canPay,
              onChoose: () => setState(() {
                _chosen = plan['id'] as String;
                _sendError = null;
              }),
            ),
          if (!canPay && plans.isNotEmpty)
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 6, 20, 0),
              child: Text(tr("Only the shop's owner can pay for the plan."),
                  style: theme.textTheme.bodySmall),
            ),
          if (chosen != null && canPay) _payCard(context, chosen, months, data),
        ],
        if (limits.isNotEmpty) ...[
          SectionTitle(tr('What your plan allows')),
          TileGroup(children: [
            for (final limit in limits)
              ListTile(
                dense: true,
                title: Text(tr(_limitNames[limit['name']] ?? '${limit['name']}')),
                trailing: Text(limit['allowed'] == null
                    ? tr('{used} · no limit', {'used': limit['used']})
                    : tr('{used} of {allowed}',
                        {'used': limit['used'], 'allowed': limit['allowed']})),
              ),
          ]),
        ],
        if (bills.isNotEmpty) ...[
          SectionTitle(tr('Bills')),
          TileGroup(children: [
            for (final bill in bills)
              ListTile(
                key: Key('bill-${bill['number']}'),
                title: Text(Money.format(bill['amount'], currency: currency)),
                subtitle: Text(
                    '${Money.date(bill['period_start'])} – ${Money.date(bill['period_end'])}'),
                trailing: Builder(builder: (_) {
                  final (label, tone) = _billStatuses[bill['status']] ??
                      ('${bill['status']}', 'neutral');
                  return StatusChip(status: tone, label: tr(label));
                }),
              ),
          ]),
        ],
      ],
    );
  }

  /// Where to send the money, then the slip.
  Widget _payCard(
      BuildContext context, Map<String, dynamic> plan, int months, Map<String, dynamic> data) {
    final theme = Theme.of(context);
    final payTo = Map<String, dynamic>.from((data['pay_to'] as Map?) ?? const {});
    final accounts = (payTo['accounts'] as List<dynamic>? ?? const [])
        .map((row) => Map<String, dynamic>.from(row as Map))
        .toList();
    final length = _lengthsOf(plan).where((each) => each['months'] == months).firstOrNull;
    final amount = Money.format(length?['price'] ?? plan['price'],
        currency: plan['currency'] as String? ?? 'ETB');
    return Card(
      key: const Key('payCard'),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              tr('Pay {amount} for {plan}',
                  {'amount': amount, 'plan': _planAndLength(plan['name'], months)}),
              style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
            const SizedBox(height: 12),
            _Step(
              number: 1,
              title: tr('Send the money to one of these'),
              child: accounts.isEmpty
                  ? Text(tr('Suqe has not said where to pay yet. Ask Suqe support.'))
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        for (final account in accounts) _Account(account: account),
                        if (payTo['note'] != null)
                          Text(payTo['note'] as String, style: theme.textTheme.bodySmall),
                      ],
                    ),
            ),
            const SizedBox(height: 14),
            _Step(
              number: 2,
              title: tr('Send us the slip'),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(tr('A photo of the bank slip, or a screenshot from telebirr or the bank app.'),
                      style: theme.textTheme.bodySmall),
                  const SizedBox(height: 8),
                  if (_slip != null) ...[
                    ClipRRect(
                      borderRadius: BorderRadius.circular(10),
                      child: Image.memory(
                        Uint8List.fromList(_slip!.bytes),
                        key: const Key('slipPreview'),
                        height: 160,
                        fit: BoxFit.cover,
                        errorBuilder: (_, __, ___) => Text(_slip!.name),
                      ),
                    ),
                    const SizedBox(height: 8),
                  ],
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      OutlinedButton.icon(
                        key: const Key('slipCamera'),
                        onPressed: _sending ? null : () => _pickSlip(ImageSource.camera),
                        icon: const Icon(Icons.photo_camera_outlined),
                        label: Text(tr('Take a photo')),
                      ),
                      OutlinedButton.icon(
                        key: const Key('slipPhotos'),
                        onPressed: _sending ? null : () => _pickSlip(ImageSource.gallery),
                        icon: const Icon(Icons.photo_library_outlined),
                        label: Text(tr('From your photos')),
                      ),
                    ],
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    key: const Key('slipReference'),
                    controller: _reference,
                    textInputAction: TextInputAction.done,
                    decoration: InputDecoration(
                      labelText: tr('Transaction number'),
                      helperText: tr('optional, from the slip'),
                    ),
                  ),
                ],
              ),
            ),
            if (_sendError != null) ...[
              const SizedBox(height: 10),
              Text(_sendError!, style: TextStyle(color: theme.colorScheme.error)),
            ],
            const SizedBox(height: 14),
            FilledButton(
              key: const Key('sendSlip'),
              onPressed: _slip == null || _sending ? null : () => _send(plan, months),
              child: Text(_sending ? tr('Sending…') : tr('Send the slip')),
            ),
          ],
        ),
      ),
    );
  }
}

/// Sent, and waiting for Suqe to find the money.
class _UnderReview extends StatelessWidget {
  const _UnderReview({required this.payment});

  final Map<String, dynamic> payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final amount = Money.format(payment['amount'], currency: payment['currency'] as String? ?? 'ETB');
    return Card(
      key: const Key('paymentUnderReview'),
      color: context.palette.brandTint,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Icon(Icons.hourglass_top_rounded, color: context.palette.brandStrong),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(tr('Payment under review'),
                      style: theme.textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700)),
                  const SizedBox(height: 4),
                  Text(tr('We are checking your slip for {plan}: {amount}.', {
                    'plan': _planAndLength(
                        payment['plan_name'], (payment['months'] as num?)?.toInt() ?? 1),
                    'amount': amount,
                  })),
                  const SizedBox(height: 4),
                  Text(tr('It usually takes less than a day. We will tell you when it is done.'),
                      style: theme.textTheme.bodySmall),
                  if (payment['submitted_at'] != null) ...[
                    const SizedBox(height: 4),
                    Text(
                      [
                        tr('Sent {date}', {'date': Money.date(payment['submitted_at'])}),
                        if (payment['reference'] != null) payment['reference'] as String,
                      ].join(' · '),
                      style: theme.textTheme.bodySmall,
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Suqe could not find the money: why, in its words, and what to do.
class _TurnedDown extends StatelessWidget {
  const _TurnedDown({required this.payment});

  final Map<String, dynamic> payment;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      key: const Key('paymentRejected'),
      color: theme.colorScheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr('We could not confirm your payment.'),
                style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w700, color: theme.colorScheme.onErrorContainer)),
            if (payment['review_note'] != null) ...[
              const SizedBox(height: 4),
              Text(payment['review_note'] as String,
                  style: TextStyle(color: theme.colorScheme.onErrorContainer)),
            ],
            const SizedBox(height: 4),
            Text(tr('Choose your plan below and send the slip again.'),
                style: TextStyle(color: theme.colorScheme.onErrorContainer)),
          ],
        ),
      ),
    );
  }
}

/// One plan as a card: its price, what it includes, and the button.
class _PlanCard extends StatelessWidget {
  const _PlanCard({
    required this.plan,
    required this.months,
    required this.limits,
    required this.chosen,
    required this.canPay,
    required this.onChoose,
  });

  final Map<String, dynamic> plan;

  /// The length chosen above the cards: the price shown is for that long.
  final int months;
  final List<Map<String, dynamic>> limits;
  final bool chosen;
  final bool canPay;
  final VoidCallback onChoose;

  int? _most(String key) => (plan[key] as num?)?.toInt();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final featured = plan['is_featured'] == true;
    final currency = plan['currency'] as String? ?? 'ETB';
    // The price for the length chosen above the cards, where it is offered.
    final length = _lengthsOf(plan).where((each) => each['months'] == months).firstOrNull;
    final branches = _most('max_branches');
    final users = _most('max_users');
    final products = _most('max_products');
    // What this shop already has beyond the plan: it keeps it, but should know.
    final over = {'branches': branches, 'users': users, 'products': products}.entries.any((entry) {
      final used = (limits.where((limit) => limit['name'] == entry.key).firstOrNull?['used'] as num?) ?? 0;
      return entry.value != null && used > entry.value!;
    });
    String upTo(int most, String one, String many) =>
        most == 1 ? tr(one) : tr(many, {'count': '$most'});
    final points = [
      ...(plan['features'] as List<dynamic>? ?? const []).map((point) => '$point'),
      if (branches != null) upTo(branches, 'Up to 1 branch', 'Up to {count} branches'),
      if (users != null) upTo(users, 'Up to 1 staff account', 'Up to {count} staff accounts'),
      if (products != null) upTo(products, 'Up to 1 product', 'Up to {count} products'),
    ];
    return Card(
      key: Key('plan-${plan['code']}'),
      color: chosen ? context.palette.brandTint : null,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(18),
        side: featured
            ? BorderSide(color: theme.colorScheme.primary, width: 1.5)
            : BorderSide.none,
      ),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (featured || plan['is_current'] == true)
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Wrap(spacing: 6, runSpacing: 6, children: [
                  if (featured) StatusChip(status: 'ok', label: tr('Most chosen')),
                  if (plan['is_current'] == true) StatusChip(status: 'neutral', label: tr('Your plan')),
                ]),
              ),
            Text('${plan['name']}',
                style: theme.textTheme.titleLarge?.copyWith(fontWeight: FontWeight.w700)),
            const SizedBox(height: 2),
            Text.rich(
              TextSpan(children: [
                TextSpan(
                  text: Money.format(length?['price'] ?? plan['price'], currency: currency),
                  style: theme.textTheme.titleLarge?.copyWith(
                      color: context.palette.brandStrong, fontWeight: FontWeight.w800),
                ),
                TextSpan(
                    text: ' ${length != null ? _perLength(months) : tr('/ month')}',
                    style: theme.textTheme.bodySmall),
              ]),
            ),
            if (length == null)
              Text(tr('Paid by the month only'), style: theme.textTheme.bodySmall)
            else if (length['saving'] != null)
              Text(
                tr('You save {amount}', {'amount': Money.format(length['saving'], currency: currency)}),
                key: Key('saving-${plan['code']}'),
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: context.palette.good, fontWeight: FontWeight.w700),
              ),
            if (plan['description'] != null) ...[
              const SizedBox(height: 4),
              Text('${plan['description']}', style: theme.textTheme.bodySmall),
            ],
            if (points.isNotEmpty) ...[
              const SizedBox(height: 8),
              for (final point in points)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(Icons.check_circle_outline, size: 18, color: context.palette.good),
                      const SizedBox(width: 8),
                      Expanded(child: Text(point)),
                    ],
                  ),
                ),
            ],
            if (over) ...[
              const SizedBox(height: 8),
              Text(
                tr('You have more than this plan allows. You keep everything, but cannot add more.'),
                style: theme.textTheme.bodySmall?.copyWith(color: context.palette.warn),
              ),
            ],
            if (canPay && length != null) ...[
              const SizedBox(height: 12),
              SizedBox(
                width: double.infinity,
                child: chosen
                    ? FilledButton.icon(
                        onPressed: null,
                        icon: const Icon(Icons.check),
                        label: Text(tr('Chosen')),
                      )
                    : OutlinedButton(
                        key: Key('choose-${plan['code']}'),
                        onPressed: onChoose,
                        child: Text(tr('Choose this plan')),
                      ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// A numbered step of paying.
class _Step extends StatelessWidget {
  const _Step({required this.number, required this.title, required this.child});

  final int number;
  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CircleAvatar(
          radius: 13,
          backgroundColor: theme.colorScheme.primary,
          child: Text('$number',
              style: TextStyle(color: theme.colorScheme.onPrimary, fontWeight: FontWeight.w700)),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
              const SizedBox(height: 6),
              child,
            ],
          ),
        ),
      ],
    );
  }
}

/// One account to pay into, its number large enough to read into a bank app.
class _Account extends StatelessWidget {
  const _Account({required this.account});

  final Map<String, dynamic> account;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final number = '${account['account_number'] ?? ''}';
    return Container(
      margin: const EdgeInsets.only(bottom: 8),
      padding: const EdgeInsets.fromLTRB(12, 10, 4, 10),
      decoration: BoxDecoration(
        color: context.palette.canvas,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: context.palette.line),
      ),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('${account['bank'] ?? ''}',
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700)),
                if ('${account['account_name'] ?? ''}'.isNotEmpty)
                  Text('${account['account_name']}', style: theme.textTheme.bodySmall),
                Text(number,
                    style: theme.textTheme.titleMedium?.copyWith(
                        fontFeatures: const [FontFeature.tabularFigures()], letterSpacing: 0.5)),
              ],
            ),
          ),
          if (number.isNotEmpty)
            TextButton(
              onPressed: () async {
                await Clipboard.setData(ClipboardData(text: number));
                if (!context.mounted) return;
                ScaffoldMessenger.of(context)
                  ..hideCurrentSnackBar()
                  ..showSnackBar(SnackBar(content: Text(tr('Copied'))));
              },
              child: Text(tr('Copy')),
            ),
        ],
      ),
    );
  }
}
