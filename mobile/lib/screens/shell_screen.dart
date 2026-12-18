import 'dart:async';

import 'package:flutter/material.dart';

import '../core/api_client.dart';
import '../core/app_state.dart';
import '../core/money.dart';
import '../core/theme.dart';
import '../widgets/nav_bar.dart';
import '../widgets/offline_banner.dart';
import 'home_screen.dart';
import 'more_screen.dart';
import 'sale_screen.dart';
import 'shop_screen.dart';
import 'stock_screen.dart';
import '../l10n/strings.dart';

/// One tab of the bottom bar.
class _Tab {
  const _Tab({
    required this.label,
    required this.title,
    required this.icon,
    required this.selectedIcon,
    required this.screen,
    this.permission,
    this.ownsTitle = false,
    this.waiting,
    this.actions,
  });

  /// What the bar calls it.
  final String label;

  /// What the heading above the screen calls it, which is not always the
  /// same: the Sales tab opens the till, and "New sale" is what that is.
  final String title;

  /// The outline icon at rest, and the filled one for the tab you are on —
  /// with the pill behind it, where you are reads at a glance.
  final IconData icon;
  final IconData selectedIcon;

  final Widget screen;

  /// What the signed-in user must be allowed to do for the tab to be there.
  /// Null means everyone gets it.
  final String? permission;

  /// Set where the screen draws its own heading and the shell should not add
  /// one above it.
  final bool ownsTitle;

  /// How many things behind this tab are waiting on whoever holds the
  /// phone, for the count the bar carries. A notice nobody can see is a sale
  /// lost — and so is an order, or a van at the door, that only shows once
  /// the right tab happens to be opened.
  final int Function(AppState state)? waiting;

  /// What this tab puts in the app bar, where a screen has work to offer
  /// beyond what its body shows.
  final List<Widget> Function(BuildContext context, AppState state)? actions;
}

int _transfersWaiting(AppState state) => state.transfersNeedingMe;
int _ordersWaiting(AppState state) => state.shopNeedsYou;
int _noticesWaiting(AppState state) => state.unreadNotifications;

/// The five the web shows on a phone, in the same order and with the same
/// icons: Home, Sales, Stock, Shop, More (PRD 7).
///
/// Home and More carry no permission, so there is always a bar and always a
/// way to the rest of the app, however little a role is allowed to do.
const _tabs = <_Tab>[
  _Tab(
    label: 'Home',
    title: 'Home',
    icon: Icons.home_outlined,
    selectedIcon: Icons.home_rounded,
    screen: HomeScreen(),
    ownsTitle: true,
  ),
  _Tab(
    label: 'Sales',
    title: 'New sale',
    icon: Icons.receipt_long_outlined,
    selectedIcon: Icons.receipt_long,
    screen: SaleScreen(),
    // The web's Sales tab opens a list of sales, so it asks for sale:view.
    // This one opens the till, which is a sale being made; the list is an
    // action on it.
    permission: 'sale:create',
    actions: salesTabActions,
  ),
  _Tab(
    label: 'Stock',
    title: 'Stock',
    icon: Icons.inventory_2_outlined,
    selectedIcon: Icons.inventory_2,
    screen: StockScreen(),
    permission: 'stock:view',
    waiting: _transfersWaiting,
    actions: stockTabActions,
  ),
  _Tab(
    label: 'Shop',
    title: 'Shop',
    icon: Icons.storefront_outlined,
    selectedIcon: Icons.storefront,
    screen: ShopScreen(),
    permission: 'shop:view',
    waiting: _ordersWaiting,
  ),
  _Tab(
    label: 'More',
    title: 'More',
    icon: Icons.more_horiz,
    selectedIcon: Icons.more_horiz,
    screen: MoreScreen(),
    waiting: _noticesWaiting,
  ),
];

/// The signed-in frame.
///
/// Primary navigation is deliberately short and hides what the signed-in user
/// may not use — the same rule the web follows, because a tab that opens a
/// screen the server will refuse is worse than no tab at all. The offline
/// banner sits above them, so the state of unsynced work is visible from
/// every screen.
class ShellScreen extends StatefulWidget {
  const ShellScreen({super.key});

  @override
  State<ShellScreen> createState() => _ShellScreenState();
}

class _ShellScreenState extends State<ShellScreen>
    with WidgetsBindingObserver {
  /// An index into the tabs on screen, not into [_tabs]: which of those are
  /// shown depends on the role.
  int _index = 0;
  AppState? _state;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    final state = AppScope.of(context);
    if (!identical(state, _state)) {
      _state?.tabRequests.removeListener(_showRequestedTab);
      _state = state..tabRequests.addListener(_showRequestedTab);
    }
  }

  @override
  void dispose() {
    _state?.tabRequests.removeListener(_showRequestedTab);
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  /// Go to the tab a screen asked for, closing whatever was opened on top
  /// of the tabs on the way.
  void _showRequestedTab() {
    final label = _state?.tabRequests.value;
    final session = _state?.session;
    if (label == null || !mounted) return;
    final tabs = _tabs
        .where((tab) =>
            tab.permission == null || (session?.can(tab.permission!) ?? false))
        .toList();
    final index = tabs.indexWhere((tab) => tab.label == label);
    if (index < 0) return;
    Navigator.of(context).popUntil((route) => route.isFirst);
    setState(() => _index = index);
  }

  /// Coming back to the app is the moment its counts matter most, and the
  /// moment they are most likely to be hours old.
  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state != AppLifecycleState.resumed || !mounted) return;
    unawaited(AppScope.of(context).refreshIfStale());
  }

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final session = state.session;
    final readOnly = session?.readOnly ?? false;

    final tabs = _tabs
        .where((tab) =>
            tab.permission == null || (session?.can(tab.permission!) ?? false))
        .toList();
    // A session refresh can take a tab away while the app is open, so the
    // index is clamped rather than trusted.
    final index = _index.clamp(0, tabs.length - 1);
    final current = tabs[index];

    return Scaffold(
      appBar: current.ownsTitle
          ? null
          : AppBar(
              title: Text(tr(current.title)),
              actions: [
                ...?current.actions?.call(context, state),
                if (state.sync.isSyncing)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Center(
                      child: SizedBox(
                        height: 18,
                        width: 18,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
              ],
            ),
      body: SafeArea(
        child: Column(
          children: [
            const OfflineBanner(),
            if (session?.deletionDueOn != null)
              _DeletionBanner(
                due: session!.deletionDueOn!,
                owner: session.isOwner,
              ),
            if (readOnly || session?.subscriptionMessage != null)
              _PlanBanner(
                readOnly: readOnly,
                underReview: session?.paymentUnderReview ?? false,
                message: session?.subscriptionMessage ??
                    tr('This account is read-only. Your data is safe — subscribe to record new transactions.'),
              ),
            Expanded(
              child: IndexedStack(
                index: index,
                children: [for (final tab in tabs) tab.screen],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: EstockNavBar(
        selectedIndex: index,
        onDestinationSelected: (next) => setState(() => _index = next),
        destinations: [
          for (final tab in tabs)
            EstockNavDestination(
              icon: tab.icon,
              selectedIcon: tab.selectedIcon,
              label: tr(tab.label),
              waiting: tab.waiting?.call(state) ?? 0,
            ),
        ],
      ),
    );
  }

}

/// The shop's only owner deleted their account: every screen says on which
/// day the shop goes, and the owner can still keep it.
class _DeletionBanner extends StatefulWidget {
  const _DeletionBanner({required this.due, required this.owner});

  final DateTime due;
  final bool owner;

  @override
  State<_DeletionBanner> createState() => _DeletionBannerState();
}

class _DeletionBannerState extends State<_DeletionBanner> {
  bool _busy = false;

  Future<void> _keep() async {
    final state = AppScope.of(context);
    final messenger = ScaffoldMessenger.of(context);
    setState(() => _busy = true);
    try {
      await state.api.post('/auth/account/deletion/cancel');
      await state.refresh();
      messenger.showSnackBar(SnackBar(
        content: Text(tr('The shop will not be deleted. Open the online shop again from Shop.')),
      ));
    } on ApiException catch (exception) {
      messenger.showSnackBar(SnackBar(
        content: Text(exception.isNetworkError
            ? tr('Keeping the shop needs a connection.')
            : exception.message),
      ));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final ink = scheme.onErrorContainer;
    return Material(
      key: const Key('deletionBanner'),
      color: scheme.errorContainer,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 6, 8, 6),
        child: Row(
          children: [
            Expanded(
              child: Text(
                tr('This shop will be deleted on {date}.',
                    {'date': Money.date(widget.due)}),
                style: TextStyle(color: ink, fontSize: EstockTheme.sized(12)),
              ),
            ),
            if (widget.owner)
              TextButton(
                key: const Key('keepShop'),
                style: TextButton.styleFrom(foregroundColor: ink),
                onPressed: _busy ? null : _keep,
                child: Text(
                  tr('Keep the shop'),
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// What has happened to the shop's plan, on every screen, and the way to it:
/// read-only, a slip being checked, or a trial in its last week.  A tap
/// opens the plan screen, where the owner chooses a plan and sends the slip.
class _PlanBanner extends StatelessWidget {
  const _PlanBanner({
    required this.readOnly,
    required this.underReview,
    required this.message,
  });

  final bool readOnly;
  final bool underReview;
  final String message;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final background =
        readOnly ? scheme.errorContainer : context.palette.brandTint;
    final ink = readOnly ? scheme.onErrorContainer : context.palette.brandStrong;
    final action = underReview
        ? tr('See your plan')
        : readOnly
            ? tr('Choose a plan')
            : tr('See the plans');
    return Material(
      color: background,
      child: InkWell(
        key: const Key('planBanner'),
        onTap: () => Navigator.of(context).pushNamed('/subscription'),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 12, 10),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  message,
                  style: TextStyle(color: ink, fontSize: EstockTheme.sized(12)),
                ),
              ),
              const SizedBox(width: 10),
              Text(
                action,
                style: TextStyle(
                  color: ink,
                  fontSize: EstockTheme.sized(12),
                  fontWeight: FontWeight.w700,
                ),
              ),
              Icon(Icons.chevron_right, size: 18, color: ink),
            ],
          ),
        ),
      ),
    );
  }
}
