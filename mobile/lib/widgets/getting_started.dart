import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import '../screens/customer_form_screen.dart';
import 'common.dart';
import 'guide_link.dart';

/// One of the first jobs of a new shop, and in one plain sentence why it
/// is worth doing.
class StartStep {
  const StartStep({
    required this.key,
    required this.title,
    required this.why,
    required this.button,
    required this.icon,
    required this.permission,
    this.optional = false,
  });

  /// The server's name for it, in the home screen's setup checklist.
  final String key;
  final String title;
  final String why;
  final String button;
  final IconData icon;

  /// What somebody must be allowed to do to be shown it: a worker who may
  /// not add products is not told to.
  final String permission;

  /// A step not every shop needs — somebody who works alone has nobody to
  /// add — and so one that can be put aside.
  final bool optional;
}

/// The steps, in the order a new shop is best set up: what it sells, who
/// it sells to, a first sale, then the people and details around them.
/// Built when shown, so they are in the language of the moment.
List<StartStep> startSteps() => [
      StartStep(
        key: 'first_product',
        title: tr('Add the goods you sell'),
        why: tr('Then you can sell them and see how many are left.'),
        button: tr('Add a product'),
        icon: Icons.inventory_2_outlined,
        permission: 'product:manage',
      ),
      StartStep(
        key: 'first_customer',
        title: tr('Add your customers'),
        why: tr('Save the people who buy on credit, to know who owes you.'),
        button: tr('Add a customer'),
        icon: Icons.people_outline,
        permission: 'customer:manage',
      ),
      StartStep(
        key: 'first_sale',
        title: tr('Make your first sale'),
        why: tr('Each sale takes goods off your stock and counts the money.'),
        button: tr('Start selling'),
        icon: Icons.receipt_long_outlined,
        permission: 'sale:create',
      ),
      StartStep(
        key: 'invite_staff',
        title: tr('Add your workers'),
        why: tr('Each worker signs in on their own phone. You see who sold what.'),
        button: tr('Add a worker'),
        icon: Icons.badge_outlined,
        permission: 'user:manage',
        optional: true,
      ),
      StartStep(
        key: 'business_profile',
        title: tr('Add your shop\'s phone and address'),
        why: tr('They go on your receipts, so customers can find you.'),
        button: tr('Add them'),
        icon: Icons.store_outlined,
        permission: 'business:manage',
        optional: true,
      ),
    ];

/// Which steps are done: the server's word from the setup checklist, and
/// what the phone already knows — a product or a customer just added
/// counts at once, before the server is asked again.
Set<String> stepsDone(AppState state, List<dynamic>? setup) {
  final done = <String>{
    for (final step in setup ?? const <dynamic>[])
      if (step is Map && step['done'] == true) step['key'] as String,
  };
  if (state.products.isNotEmpty) done.add('first_product');
  if (state.customers.any((customer) => !customer.isWalkIn)) {
    done.add('first_customer');
  }
  return done;
}

/// The steps this person can take, in order.
List<StartStep> stepsFor(AppState state) => [
      for (final step in startSteps())
        if (state.session?.can(step.permission) ?? false) step,
    ];

/// Go and do a step: the screen where it is done.
Future<void> startStep(BuildContext context, StartStep step) async {
  final navigator = Navigator.of(context);
  final state = AppScope.of(context);
  switch (step.key) {
    case 'first_product':
      await navigator.pushNamed('/products/new');
    case 'first_customer':
      await navigator.push<void>(
        MaterialPageRoute(builder: (_) => const CustomerFormScreen()),
      );
    case 'first_sale':
      state.showTab('Sales');
    case 'invite_staff':
      await navigator.pushNamed('/team');
    case 'business_profile':
      await navigator.pushNamed('/business');
  }
}

/// Is there anything left to show?  Nothing for somebody with no step to
/// take, nor once every step is done or put aside.
bool guideHasWork(AppState state, List<dynamic>? setup) {
  final done = stepsDone(state, setup);
  return stepsFor(state)
      .any((step) => !done.contains(step.key) && !state.guideSkipped.contains(step.key));
}

/// What to do next in a new shop, on Home: the next step large, with why
/// it matters and a button to do it, and the rest below, ticked as they
/// get done.
class GettingStartedCard extends StatelessWidget {
  const GettingStartedCard({super.key, required this.setup, this.onHome = true});

  /// The dashboard's setup checklist; null while it is not known.
  final List<dynamic>? setup;

  /// On Home it can be put away, and goes once all is done; on its own
  /// screen it stays.
  final bool onHome;

  @override
  Widget build(BuildContext context) {
    final state = AppScope.of(context);
    final theme = Theme.of(context);
    final palette = context.palette;
    final steps = stepsFor(state);
    if (steps.isEmpty) return const SizedBox.shrink();

    final done = stepsDone(state, setup);
    final skipped = state.guideSkipped;
    bool finished(StartStep step) =>
        done.contains(step.key) || skipped.contains(step.key);
    final count = steps.where(finished).length;
    final next = steps.where((step) => !finished(step)).firstOrNull;

    return Card(
      key: const Key('gettingStarted'),
      margin: const EdgeInsets.fromLTRB(16, 12, 16, 4),
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(18, 14, 8, 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(Icons.flag_outlined, color: theme.colorScheme.primary),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    tr('Getting started'),
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                Text(
                  tr('{done} of {total} done', {'done': count, 'total': steps.length}),
                  key: const Key('guideProgress'),
                  style: theme.textTheme.labelMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
                if (onHome)
                  IconButton(
                    key: const Key('hideGuide'),
                    tooltip: tr('Hide'),
                    visualDensity: VisualDensity.compact,
                    icon: const Icon(Icons.close, size: 20),
                    onPressed: () => _hide(context, state),
                  )
                else
                  const SizedBox(width: 10),
              ],
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(0, 8, 10, 4),
              child: ClipRRect(
                borderRadius: BorderRadius.circular(4),
                child: LinearProgressIndicator(
                  value: count / steps.length,
                  minHeight: 6,
                  color: palette.good,
                  backgroundColor: theme.colorScheme.surfaceContainerHighest,
                ),
              ),
            ),
            if (next == null)
              _allDone(context, state)
            else
              _next(context, state, next),
            const SizedBox(height: 4),
            for (final step in steps)
              if (step != next) _row(context, step, done, skipped),
            // Each step in full, with pictures, for whoever is stuck on one.
            const Align(
              alignment: AlignmentDirectional.centerStart,
              child: GuideLink(key: Key('gettingStartedGuide')),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _hide(BuildContext context, AppState state) async {
    final messenger = ScaffoldMessenger.of(context);
    await state.hideGuide(true);
    messenger.showSnackBar(SnackBar(
      content: Text(tr('Hidden. Find it again in More.')),
    ));
  }

  /// The step to do now: what, why, and a button to do it.
  Widget _next(BuildContext context, AppState state, StartStep step) {
    final theme = Theme.of(context);
    return Container(
      key: Key('guideNext-${step.key}'),
      margin: const EdgeInsets.fromLTRB(0, 10, 10, 6),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
      decoration: BoxDecoration(
        color: theme.colorScheme.primaryContainer.withValues(alpha: 0.45),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            tr('NEXT'),
            style: theme.textTheme.labelSmall?.copyWith(
              color: theme.colorScheme.primary,
              letterSpacing: 0.8,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 6),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              IconBadge(step.icon),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(step.title, style: theme.textTheme.titleSmall),
                    const SizedBox(height: 2),
                    Text(
                      step.why,
                      style: theme.textTheme.bodyMedium?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 10),
          Wrap(
            spacing: 8,
            runSpacing: 4,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              FilledButton.icon(
                key: Key('guideDo-${step.key}'),
                onPressed: () => startStep(context, step),
                icon: const Icon(Icons.arrow_forward, size: 18),
                label: Text(step.button),
              ),
              if (step.optional)
                TextButton(
                  key: Key('guideSkip-${step.key}'),
                  onPressed: () => state.skipGuideStep(step.key),
                  child: Text(step.key == 'invite_staff'
                      ? tr('I work alone')
                      : tr('Not now')),
                ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _allDone(BuildContext context, AppState state) {
    final theme = Theme.of(context);
    return Padding(
      key: const Key('guideAllDone'),
      padding: const EdgeInsets.fromLTRB(0, 10, 10, 6),
      child: Row(
        children: [
          IconBadge(Icons.celebration_outlined, colour: context.palette.good),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(tr('Your shop is ready'), style: theme.textTheme.titleSmall),
                Text(
                  tr('Every step is done. Well done!'),
                  style: theme.textTheme.bodyMedium?.copyWith(
                    color: theme.colorScheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          if (onHome)
            TextButton(
              key: const Key('closeGuide'),
              onPressed: () => state.hideGuide(true),
              child: Text(tr('Close')),
            ),
        ],
      ),
    );
  }

  /// A step that is not the next one: ticked when done, and open to do
  /// again or out of order.
  Widget _row(
    BuildContext context,
    StartStep step,
    Set<String> done,
    Set<String> skipped,
  ) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final isDone = done.contains(step.key);
    final isSkipped = !isDone && skipped.contains(step.key);
    return InkWell(
      key: Key('guideRow-${step.key}'),
      borderRadius: BorderRadius.circular(10),
      onTap: () => startStep(context, step),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 8, 10, 8),
        child: Row(
          children: [
            Icon(
              isDone
                  ? Icons.check_circle
                  : isSkipped
                      ? Icons.remove_circle_outline
                      : Icons.radio_button_unchecked,
              size: 22,
              color: isDone ? palette.good : theme.colorScheme.outline,
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Text(
                step.title,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: isDone || isSkipped
                      ? theme.colorScheme.onSurfaceVariant
                      : theme.colorScheme.onSurface,
                ),
              ),
            ),
            if (isSkipped)
              Text(
                tr('Skipped'),
                style: theme.textTheme.labelSmall?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
          ],
        ),
      ),
    );
  }
}

/// The first thing a new shop sees: it is open, what it was given to start
/// with, and the one thing to do next.
Future<void> showWelcome(BuildContext context) {
  final state = AppScope.of(context);
  final kinds = state.groups.map((group) => group.name).take(3).toList();
  final walkIn = state.walkInCustomer;
  final mayAddProducts = state.session?.can('product:manage') ?? false;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      Widget given(IconData icon, String text) => Padding(
            padding: const EdgeInsets.only(bottom: 10),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                IconBadge(icon, size: 34),
                const SizedBox(width: 12),
                Expanded(child: Text(text, style: theme.textTheme.bodyLarge)),
              ],
            ),
          );
      return SafeArea(
        child: SingleChildScrollView(
          key: const Key('welcomeSheet'),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Icon(Icons.storefront, size: 44, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              Text(
                tr('Your shop is open!'),
                textAlign: TextAlign.center,
                style: theme.textTheme.headlineSmall,
              ),
              const SizedBox(height: 16),
              Text(tr('We made a few things to start with:'),
                  style: theme.textTheme.titleSmall),
              const SizedBox(height: 10),
              if (kinds.isNotEmpty)
                given(
                  Icons.category_outlined,
                  tr('{count} kinds of goods, like {examples}. Change them any time.', {
                    'count': state.groups.length,
                    // ፣ between Amharic words, as a comma between English ones.
                    'examples': kinds.join(
                        currentLanguage == AppLanguage.am ? '፣ ' : ', '),
                  }),
                ),
              if (walkIn != null)
                given(
                  Icons.directions_walk,
                  tr('{name}, for people who buy and go.',
                      {'name': customerName(walkIn.name)}),
                ),
              const SizedBox(height: 6),
              Text(
                mayAddProducts
                    ? tr('Next, add the goods you sell. The list on Home shows each step.')
                    : tr('The list on Home shows what to do next.'),
                style: theme.textTheme.bodyLarge,
              ),
              const SizedBox(height: 18),
              if (mayAddProducts)
                FilledButton.icon(
                  key: const Key('welcomeAddProduct'),
                  onPressed: () {
                    Navigator.of(sheet).pop();
                    Navigator.of(context).pushNamed('/products/new');
                  },
                  icon: const Icon(Icons.add),
                  label: Text(tr('Add a product')),
                ),
              TextButton(
                key: const Key('welcomeLater'),
                onPressed: () => Navigator.of(sheet).pop(),
                child: Text(tr('Later')),
              ),
            ],
          ),
        ),
      );
    },
  );
}

extension _FirstOrNull<T> on Iterable<T> {
  T? get firstOrNull => isEmpty ? null : first;
}
