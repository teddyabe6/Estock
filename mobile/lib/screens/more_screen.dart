import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/app_state.dart';
import '../core/bank_messages.dart';
import '../core/calendar.dart';
import '../core/money.dart';
import '../core/server_address.dart';
import '../core/theme.dart';
import '../widgets/common.dart';
import '../widgets/guide_link.dart';
import '../widgets/support_contact.dart';
import '../widgets/voice_tile.dart';
import 'delete_account_screen.dart';
import 'end_of_day_screen.dart';
import 'evening_message_screen.dart';
import 'five_items_screen.dart';
import 'getting_started_screen.dart';
import 'pay_to_screen.dart';
import 'payment_check_screen.dart';
import 'prices_screen.dart' show seesPrices;
import 'product_groups_screen.dart';
import 'sales_history_screen.dart';
import '../l10n/strings.dart';

/// Everything that does not earn a place in the bottom bar (PRD 7).
class MoreScreen extends StatelessWidget {
  const MoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final session = state.session;
    final theme = Theme.of(context);
    final palette = context.palette;
    const violet = Color(0xFF7C3AED);

    final shop = <Widget>[
      ListTile(
        leading: IconBadge(Icons.notifications_none, colour: palette.warn),
        title: Text(tr('Notifications')),
        subtitle: Text(
          state.unreadNotifications > 0
              ? tr('{count} waiting', {'count': state.unreadNotifications})
              : tr('Requests, questions and low-stock warnings'),
        ),
        trailing: state.unreadNotifications > 0
            ? Badge.count(count: state.unreadNotifications)
            : const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).pushNamed('/notifications'),
      ),
      // Hidden rather than greyed out, which is what the web does with a
      // screen a role may not open.
      if (session?.can('sale:view') ?? false)
        ListTile(
          leading: IconBadge(
            Icons.receipt_long_outlined,
            colour: theme.colorScheme.primary,
          ),
          title: Text(tr('Sales')),
          subtitle: Text(tr('Find a sale, its receipt or a refund')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const SalesHistoryScreen()),
          ),
        ),
      // Two minutes a day, for whoever serves: any missing from the shelf?
      if (seesFiveItems(session))
        ListTile(
          key: const Key('moreFiveItems'),
          leading: IconBadge(Icons.looks_5_outlined, colour: palette.good),
          title: Text(tr('Count five items')),
          subtitle: Text(tr('Two minutes a day. The app picks them.')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/stock/five'),
        ),
      if (session?.can('customer:view') ?? false)
        ListTile(
          key: const Key('moreCustomers'),
          leading: IconBadge(Icons.people_outline, colour: palette.info),
          title: Text(tr('Customers')),
          subtitle: Text(tr('Who they are, what they bought, what they owe')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/customers'),
        ),
      // The numbers whoever serves reads out, and the owner writes.
      if (session?.can('credit:view') ?? false)
        ListTile(
          key: const Key('morePayTo'),
          leading: IconBadge(Icons.account_balance_outlined, colour: palette.good),
          title: Text(tr('Where customers pay')),
          subtitle: Text(tr('Your telebirr and bank account numbers')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const PayToScreen()),
          ),
        ),
      if (session?.can('supplier:view') ?? false)
        ListTile(
          key: const Key('moreSuppliers'),
          leading: const IconBadge(Icons.local_shipping_outlined, colour: violet),
          title: Text(tr('Suppliers')),
          subtitle: Text(tr('Who you buy from, and what you owe them')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/suppliers'),
        ),
      // What was bought, each with its number: saving one adds the stock.
      if ((session?.can('purchase:view') ?? false) ||
          (session?.can('purchase:create') ?? false))
        ListTile(
          key: const Key('morePurchases'),
          leading: const IconBadge(Icons.local_shipping_outlined, colour: violet),
          title: Text(tr('Purchases')),
          subtitle: Text(tr('What you bought, each with its number')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/purchases'),
        ),
      // Rent, wages, transport: written down by whoever paid.
      if ((session?.can('expense:view') ?? false) ||
          (session?.can('expense:create') ?? false))
        ListTile(
          key: const Key('moreExpenses'),
          leading: IconBadge(Icons.payments_outlined, colour: palette.warn),
          title: Text(tr('Expenses')),
          subtitle: Text(tr('Rent, wages, transport: where the money goes.')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/expenses'),
        ),
    ];

    bool may(String permission) => session?.can(permission) ?? false;
    // What an owner sets up and checks on: once only on the web, in English.
    final running = <Widget>[
      // The first steps of a new shop, for whoever put the card on Home away.
      if (may('business:manage'))
        ListTile(
          key: const Key('moreGettingStarted'),
          leading: IconBadge(Icons.flag_outlined, colour: palette.good),
          title: Text(tr('Getting started')),
          subtitle: Text(tr('What to do first, step by step')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const GettingStartedScreen()),
          ),
        ),
      if (may('product:manage'))
        ListTile(
          key: const Key('moreGroups'),
          leading: IconBadge(Icons.category_outlined, colour: palette.info),
          title: Text(tr('Kinds of goods')),
          subtitle: Text(tr('Groups for your goods, like drinks or clothes')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const ProductGroupsScreen()),
          ),
        ),
      // What was bought at a new cost, and raising prices.
      if (seesPrices(session))
        ListTile(
          key: const Key('morePrices'),
          leading: IconBadge(Icons.price_change_outlined, colour: palette.warn),
          title: Text(tr('Prices to look at')),
          subtitle: Text(tr('What sells too cheaply, and raising prices')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/prices'),
        ),
      // What should be in the drawer at closing, and counting it.
      if (may('report:sales'))
        ListTile(
          key: const Key('moreEndOfDay'),
          leading: IconBadge(Icons.point_of_sale_outlined, colour: palette.good),
          title: Text(tr('End of day')),
          subtitle: Text(tr("The day's money, and counting the drawer")),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const EndOfDayScreen()),
          ),
        ),
      // How the day went, in one answer; every evening on Telegram.
      if (may('report:sales'))
        ListTile(
          key: const Key('moreEveningMessage'),
          leading: IconBadge(Icons.nightlight_outlined, colour: palette.info),
          title: Text(tr('Evening message')),
          subtitle: Text(tr('All is good, or where to look')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const EveningMessageScreen()),
          ),
        ),
      // Whether transfers really came in, out of the bank's own messages.
      if (may('settings:manage'))
        ListTile(
          key: const Key('morePaymentCheck'),
          leading: IconBadge(Icons.sms_outlined, colour: palette.info),
          title: Text(tr('Payment check')),
          subtitle: Text(tr('See that the money really came in')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).push(
            MaterialPageRoute(builder: (_) => const PaymentCheckScreen()),
          ),
        ),
      if (may('report:sales') || may('report:inventory') || may('report:credit'))
        ListTile(
          key: const Key('moreReports'),
          leading: IconBadge(Icons.bar_chart, colour: theme.colorScheme.primary),
          title: Text(tr('Reports')),
          subtitle: Text(tr('Sales, profit, stock and money owed')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/reports'),
        ),
      // Adding a worker, and a new code for one who forgot their password.
      if (may('user:view'))
        ListTile(
          key: const Key('moreTeam'),
          leading: IconBadge(Icons.badge_outlined, colour: palette.good),
          title: Text(tr('Staff')),
          subtitle: Text(tr('Add a worker, or give a code for a forgotten password')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/team'),
        ),
      if (may('branch:view'))
        ListTile(
          key: const Key('moreBranches'),
          leading: const IconBadge(Icons.storefront_outlined, colour: violet),
          title: Text(tr('Branches')),
          subtitle: Text(tr('Open, rename or close a branch')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/branches'),
        ),
      if (may('pricing:manage'))
        ListTile(
          key: const Key('morePricing'),
          leading: IconBadge(Icons.sell_outlined, colour: palette.warn),
          title: Text(tr('Price rule')),
          subtitle: Text(tr('How much to add to the cost')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/pricing'),
        ),
      if (may('business:view'))
        ListTile(
          key: const Key('moreBusiness'),
          leading: IconBadge(Icons.store_outlined, colour: palette.info),
          title: Text(tr('Shop details')),
          subtitle: Text(tr('Name, phone, TIN and rules')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/business'),
        ),
      if (may('business:view'))
        ListTile(
          key: const Key('moreSubscription'),
          leading: IconBadge(Icons.workspace_premium_outlined, colour: palette.good),
          title: Text(tr('Subscription')),
          subtitle: Text(tr('Your plan, bills and what is owed')),
          trailing: const Icon(Icons.chevron_right),
          onTap: () => Navigator.of(context).pushNamed('/subscription'),
        ),
    ];

    final device = <Widget>[
      ListTile(
        key: const Key('moreLanguage'),
        leading: IconBadge(Icons.translate, colour: theme.colorScheme.primary),
        title: Text(tr('Language')),
        subtitle: Text(state.language.name),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _chooseLanguage(context, state),
      ),
      ListTile(
        key: const Key('moreCalendar'),
        leading: IconBadge(Icons.calendar_month_outlined, colour: palette.info),
        title: Text(tr('Calendar')),
        subtitle: Text(_calendarExample(state.calendar)),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => _chooseCalendar(context, state),
      ),
      // On the phones of a shop whose till waits for the money.
      if (session?.checkedWays.isNotEmpty ?? false) const VoiceTile(),
      ListTile(
        leading: IconBadge(
          state.sync.isOnline ? Icons.cloud_done_outlined : Icons.cloud_off,
          colour: state.sync.hasUnsyncedWork ? palette.warn : palette.good,
        ),
        title: Text(tr('Waiting to sync')),
        subtitle: Text(
          state.sync.hasUnsyncedWork
              ? tr('{waiting} waiting, {attention} need attention', {
                  'waiting': state.sync.pendingCount,
                  'attention': state.sync.rejectedCount,
                })
              : tr('Everything is synced'),
        ),
        trailing: const Icon(Icons.chevron_right),
        onTap: () => Navigator.of(context).pushNamed('/pending'),
      ),
      ListTile(
        leading: IconBadge(Icons.download_outlined, colour: palette.info),
        title: Text(tr('Update offline catalogue')),
        subtitle: Text(
          state.catalogueFetchedAt == null
              ? tr('Never updated')
              : tr('Last updated {when}',
                  {'when': Money.dateTime(state.catalogueFetchedAt)}),
        ),
        onTap: () async {
          final messenger = ScaffoldMessenger.of(context);
          await state.refresh();
          messenger.showSnackBar(
            SnackBar(
              content: Text(
                state.sync.isOnline
                    ? tr('Catalogue updated.')
                    : tr('Still offline — the saved catalogue is unchanged.'),
              ),
            ),
          );
        },
      ),
      // Only in a copy built without a server, where somebody typed one
      // in: when the phone stops reaching it, this is the first thing to
      // check.
      if (state.asksForServer)
        ListTile(
          key: const Key('moreServer'),
          leading: IconBadge(Icons.dns_outlined, colour: palette.muted),
          title: Text(tr('Server')),
          subtitle: Text(
            tr('{server} · sign out to use another',
                {'server': serverLabel(state.server)}),
          ),
        ),
    ];

    // The guide, how to reach Suqe, and the privacy policy and terms: the
    // guide first, because it answers at any hour.
    final about = state.about;
    final help = <Widget>[
      if (about.guideUrl != null)
        ListTile(
          key: const Key('moreGuide'),
          leading: IconBadge(Icons.menu_book_outlined, colour: palette.good),
          title: Text(tr('How to use Suqe')),
          subtitle: Text(tr('Step by step, with pictures')),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => openLink(context, guidePage(about.guideUrl!)),
        ),
      if (about.hasSupport)
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
          child: SupportContact(lead: tr('Call Suqe support:')),
        ),
      if (about.privacyUrl != null)
        ListTile(
          key: const Key('morePrivacy'),
          leading: IconBadge(Icons.privacy_tip_outlined, colour: palette.muted),
          title: Text(tr('Privacy policy')),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => openLink(context, pageInAppLanguage(about.privacyUrl!)),
        ),
      if (about.termsUrl != null)
        ListTile(
          key: const Key('moreTerms'),
          leading: IconBadge(Icons.gavel_outlined, colour: palette.muted),
          title: Text(tr('Terms of use')),
          trailing: const Icon(Icons.open_in_new, size: 18),
          onTap: () => openLink(context, pageInAppLanguage(about.termsUrl!)),
        ),
    ];

    return ListView(
      padding: const EdgeInsets.only(bottom: 24),
      children: [
        // Who is signed in, as a card with their initials: the phone is
        // often shared at a counter, and this says whose it is now.
        if (session != null)
          Card(
            margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                children: [
                  Monogram(session.fullName, size: 48),
                  const SizedBox(width: 14),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(session.fullName, style: theme.textTheme.titleMedium),
                        Text(
                          '${tr(session.role.replaceAll('_', ' '))} · ${session.tenantName}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
        SectionTitle(tr('Your shop')),
        TileGroup(dividerIndent: 70, children: shop),
        if (session?.can('credit:view') ?? false) ...[
          SectionTitle(tr('Credit')),
          TileGroup(
            dividerIndent: 70,
            children: [
              ListTile(
                leading: IconBadge(
                  Icons.account_balance_wallet_outlined,
                  colour: palette.good,
                ),
                title: Text(tr('Receivables')),
                subtitle: Text(tr('What customers owe you')),
                trailing: const Icon(Icons.chevron_right),
                onTap: () => Navigator.of(context).pushNamed('/credit'),
              ),
            ],
          ),
        ],
        if (running.isNotEmpty) ...[
          SectionTitle(tr('Running the shop')),
          TileGroup(dividerIndent: 70, children: running),
        ],
        SectionTitle(tr('This device')),
        TileGroup(dividerIndent: 70, children: device),
        if (help.isNotEmpty) ...[
          SectionTitle(tr('Help')),
          TileGroup(dividerIndent: 70, children: help),
        ],
        const SizedBox(height: 12),
        TileGroup(
          children: [
            ListTile(
              leading: IconBadge(Icons.logout, colour: theme.colorScheme.error),
              title: Text(
                tr('Sign out'),
                style: TextStyle(color: theme.colorScheme.error),
              ),
              subtitle: state.sync.hasUnsyncedWork
                  ? Text(tr('Unsynced work is kept on this device'))
                  : null,
              onTap: () => _confirmSignOut(context, state),
            ),
          ],
        ),
        // Findable, as Google Play asks, and out of the way of a thumb.
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 0),
          child: Center(
            child: TextButton(
              key: const Key('moreDeleteAccount'),
              style: TextButton.styleFrom(foregroundColor: theme.colorScheme.error),
              onPressed: () => Navigator.of(context).push(
                MaterialPageRoute<void>(builder: (_) => const DeleteAccountScreen()),
              ),
              child: Text(tr('Delete your account')),
            ),
          ),
        ),
      ],
    );
  }

  /// English or Amharic, each named in itself so whoever cannot read the
  /// one on screen can still find their own.
  Future<void> _chooseLanguage(BuildContext context, AppState state) async {
    final chosen = await showModalBottomSheet<AppLanguage>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                tr('Choose a language'),
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
            ),
            for (final language in AppLanguage.values)
              RadioListTile<AppLanguage>(
                key: Key('language-${language.locale.languageCode}'),
                value: language,
                groupValue: state.language,
                title: Text(language.name),
                onChanged: (picked) => Navigator.of(sheet).pop(picked),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != state.language) {
      await state.setLanguage(chosen);
    }
  }

  /// Today in [choice], the way it would be shown: what to choose by.
  static String _calendarExample(CalendarChoice choice) {
    final before = chosenCalendar;
    chosenCalendar = choice;
    try {
      final now = DateTime.now();
      return '${Money.date(now)} · ${Money.time(now)}';
    } finally {
      chosenCalendar = before;
    }
  }

  Future<void> _chooseCalendar(BuildContext context, AppState state) async {
    final chosen = await showModalBottomSheet<CalendarChoice>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text(
                tr('Choose a calendar'),
                style: Theme.of(sheet).textTheme.titleMedium,
              ),
            ),
            for (final (choice, label) in [
              (CalendarChoice.ethiopian, tr('Ethiopian')),
              (CalendarChoice.gregorian, tr('Gregorian')),
            ])
              RadioListTile<CalendarChoice>(
                key: Key('calendar-${choice.name}'),
                value: choice,
                groupValue: state.calendar,
                title: Text(label),
                subtitle: Text(_calendarExample(choice)),
                onChanged: (picked) => Navigator.of(sheet).pop(picked),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (chosen != null && chosen != state.calendar) {
      await state.setCalendar(chosen);
    }
  }

  Future<void> _confirmSignOut(BuildContext context, AppState state) async {
    final unsynced = state.sync.hasUnsyncedWork;
    var reads = false;
    if (BankMessages.isHere) {
      try {
        reads = (await BankMessages.state()).isOn;
      } on PlatformException {
        reads = false;
      }
      if (!context.mounted) return;
    }
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(tr('Sign out?')),
        content: Text([
          unsynced
              ? tr('You have work that has not synced yet. It stays on this device and will sync after you sign in again.')
              : tr('You will need a connection to sign back in.'),
          if (reads)
            tr('This phone also stops reading the bank’s messages, and the till no longer sees the money come in.'),
        ].join('\n\n')),
        actions: [
          DialogActions(
            back: OutlinedButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: Text(tr('Cancel')),
            ),
            confirm: FilledButton(
              onPressed: () => Navigator.of(context).pop(true),
              child: Text(tr('Sign out')),
            ),
          ),
        ],
      ),
    );
    if (confirmed ?? false) await state.signOut();
  }
}
