import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../models/debt_page.dart';
import '../models/money_in.dart' show wayOfPaying;
import 'common.dart';
import 'support_contact.dart';

/// Customers who say on their page that they paid, until somebody has looked
/// for the money (docs/debt-page.md).
///
/// Nothing at all when nobody does.
class PaymentClaims extends StatefulWidget {
  const PaymentClaims({
    super.key,
    required this.claims,
    required this.onAnswered,
    this.onOpen,
  });

  final List<PaymentClaim> claims;

  /// One was answered, or somebody else had done so already.
  final Future<void> Function() onAnswered;

  /// Leads to the customer, from the list of everybody's.
  final void Function(PaymentClaim claim)? onOpen;

  @override
  State<PaymentClaims> createState() => _PaymentClaimsState();
}

class _PaymentClaimsState extends State<PaymentClaims> {
  bool _busy = false;

  Future<void> _answer(PaymentClaim claim, {required bool came}) async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    String said;
    try {
      final dynamic answer = await state.api.post(
        '/customers/${claim.customerId}/claims/${claim.id}',
        body: {'came': came},
      );
      final left = Money.parse((answer as Map)['left']) ?? 0;
      said = !came
          ? tr('They see on their page that it was not found.')
          : [
              tr('{amount} taken', {'amount': Money.amount(claim.amount)}),
              left > 0
                  ? tr('{amount} still owing', {'amount': Money.amount(left)})
                  : tr('Owes nothing'),
            ].join(' · ');
    } on ApiException catch (problem) {
      said = problem.isNetworkError ? tr('This needs a connection') : problem.message;
    }
    messenger
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(content: Text(said)));
    if (!mounted) return;
    await widget.onAnswered();
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    if (widget.claims.isEmpty) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final session = AppScope.of(context).session;
    final currency = session?.currency ?? 'ETB';
    final mayAnswer =
        (session?.can('credit:payment') ?? false) && !(session?.readOnly ?? false);
    return Card(
      key: const Key('paymentClaims'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                IconBadge(Icons.mark_chat_read_outlined, colour: context.palette.info, size: 32),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    // Their own screen need not say who.
                    widget.claims.first.customerName == null
                        ? tr('They say they paid')
                        : tr('Customers who say they paid'),
                    style: theme.textTheme.titleSmall?.copyWith(fontWeight: FontWeight.w700),
                  ),
                ),
              ],
            ),
            for (final claim in widget.claims) ...[
              const SizedBox(height: 10),
              if (claim.customerName case final name?)
                InkWell(
                  key: Key('claimOf-${claim.id}'),
                  onTap: widget.onOpen == null ? null : () => widget.onOpen!(claim),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(
                      children: [
                        Expanded(
                          child: Text(
                            customerName(name),
                            style: theme.textTheme.bodyLarge
                                ?.copyWith(fontWeight: FontWeight.w600),
                          ),
                        ),
                        if (widget.onOpen != null) const Icon(Icons.chevron_right, size: 20),
                      ],
                    ),
                  ),
                ),
              Facts([
                Money.format(claim.amount, currency: currency),
                wayOfPaying(claim.method),
                claim.number,
                Money.dateTime(claim.at),
              ]),
              if (mayAnswer) ...[
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton(
                        key: Key('claimCame-${claim.id}'),
                        onPressed: _busy ? null : () => _answer(claim, came: true),
                        child: Text(tr('It came')),
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: OutlinedButton(
                        key: Key('claimNot-${claim.id}'),
                        onPressed: _busy ? null : () => _answer(claim, came: false),
                        child: Text(tr('It did not come'), textAlign: TextAlign.center),
                      ),
                    ),
                  ],
                ),
              ],
              if (claim.receiptUrl != null)
                Align(
                  alignment: Alignment.centerLeft,
                  child: TextButton.icon(
                    key: Key('claimReceipt-${claim.id}'),
                    onPressed: () => openLink(context, Uri.parse(claim.receiptUrl!)),
                    icon: const Icon(Icons.open_in_new, size: 18),
                    label: Text(tr('See the bank’s page')),
                  ),
                ),
            ],
            if (mayAnswer) ...[
              const SizedBox(height: 10),
              Text(
                tr('Look in your account first. “It came” takes it off what they owe.'),
                style: theme.textTheme.bodySmall
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
