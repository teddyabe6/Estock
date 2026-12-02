import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../l10n/strings.dart';
import '../widgets/common.dart';

/// What the shop pays Estock, and what its plan allows (PRD 17).
///
/// Read-only: Estock raises the bills and records what was paid, so the
/// shop sees its status, what it owes, its bills and how close it is to
/// its plan's limits — before a new branch is refused, not after.
class SubscriptionScreen extends StatefulWidget {
  const SubscriptionScreen({super.key});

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

class _SubscriptionScreenState extends State<SubscriptionScreen> {
  Map<String, dynamic>? _data;
  bool _loading = true;
  bool _offline = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _load());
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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: Text(tr('Subscription'))),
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

    return ListView(
      padding: const EdgeInsets.only(bottom: 32),
      children: [
        if (_error != null)
          Padding(
            padding: const EdgeInsets.all(20),
            child: Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 0),
          child: Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(tr('Your Estock'), style: theme.textTheme.titleMedium),
                      ),
                      StatusChip(
                        key: const Key('subscriptionStatus'),
                        status: statusTone,
                        label: tr(statusLabel),
                      ),
                    ],
                  ),
                  if (data['message'] != null) ...[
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
                  if (billing['paid_until'] != null) ...[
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
}
