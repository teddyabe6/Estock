import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../core/theme.dart';

/// The bottom bar: a rounded bar in the brand's teal, floating just above
/// the bottom of the screen, with a white pill that glides to whichever tab
/// is open. The same teal as the card at the top of the home screen, so
/// every screen sits between the two.
///
/// Every tab keeps its word as well as its icon. Icons alone are tidier,
/// but somebody new to a phone app reads "Stock" faster than they decode a
/// box, and the bar is how they find their way around everything else.
class EstockNavBar extends StatelessWidget {
  const EstockNavBar({
    super.key,
    required this.destinations,
    required this.selectedIndex,
    required this.onDestinationSelected,
  });

  final List<EstockNavDestination> destinations;
  final int selectedIndex;
  final ValueChanged<int> onDestinationSelected;

  static const _height = 66.0;
  static const _radius = 26.0;

  /// How far the pill sits inside the bar's edge.
  static const _inset = 6.0;

  /// A glide with a small overshoot, so the pill settles rather than stops.
  static const _glide = Cubic(0.34, 1.3, 0.64, 1);

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    final dark = theme.brightness == Brightness.dark;
    final gradient = LinearGradient(
      begin: Alignment.topLeft,
      end: Alignment.bottomRight,
      colors: [palette.heroStart, palette.heroEnd],
    );

    // A glow of the brand's own colour rather than a grey shadow.
    final bar = BoxDecoration(
      gradient: gradient,
      borderRadius: BorderRadius.circular(_radius),
      boxShadow: [
        BoxShadow(
          color: palette.heroEnd.withValues(alpha: dark ? 0.55 : 0.35),
          blurRadius: 22,
          offset: const Offset(0, 10),
        ),
      ],
    );

    final pill = BoxDecoration(
      color: dark ? Colors.white.withValues(alpha: 0.2) : Colors.white,
      borderRadius: BorderRadius.circular(_radius - _inset),
      boxShadow: dark
          ? null
          : [
              BoxShadow(
                color: Colors.black.withValues(alpha: 0.14),
                blurRadius: 10,
                offset: const Offset(0, 3),
              ),
            ],
    );

    // The open tab in the brand's colour on the white pill; the rest in a
    // soft white that still reads against the teal.
    final on = dark ? Colors.white : palette.heroStart;
    final off = Colors.white.withValues(alpha: 0.8);
    final splash = Colors.white.withValues(alpha: 0.12);

    return SafeArea(
      top: false,
      // Clear of the phone's own gesture bar, and never flush with the edge.
      minimum: const EdgeInsets.only(bottom: 8),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 4, 14, 0),
        child: Container(
          height: _height,
          decoration: bar,
          child: LayoutBuilder(
            builder: (context, constraints) {
              final width = constraints.maxWidth / destinations.length;
              return Stack(
                children: [
                  AnimatedPositioned(
                    duration: const Duration(milliseconds: 420),
                    curve: _glide,
                    left: width * selectedIndex + _inset,
                    top: _inset,
                    bottom: _inset,
                    width: width - _inset * 2,
                    child: DecoratedBox(decoration: pill),
                  ),
                  Row(
                    children: [
                      for (var i = 0; i < destinations.length; i++)
                        Expanded(
                          child: _DestinationState(
                            selected: i == selectedIndex,
                            on: on,
                            off: off,
                            splash: splash,
                            onTap: () {
                              if (i != selectedIndex) {
                                HapticFeedback.selectionClick();
                              }
                              onDestinationSelected(i);
                            },
                            child: destinations[i],
                          ),
                        ),
                    ],
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}

/// One tab: its icon (filled while it is open), its word, and how many
/// things wait there, if any.
class EstockNavDestination extends StatelessWidget {
  const EstockNavDestination({
    super.key,
    required this.icon,
    required this.selectedIcon,
    required this.label,
    this.waiting = 0,
  });

  final IconData icon;
  final IconData selectedIcon;
  final String label;

  /// Shown as a red count on the icon.
  final int waiting;

  @override
  Widget build(BuildContext context) {
    final state = _DestinationState.of(context);
    final selected = state.selected;
    final colour = selected ? state.on : state.off;

    Widget glyph = AnimatedSwitcher(
      duration: const Duration(milliseconds: 220),
      transitionBuilder: (child, animation) => FadeTransition(
        opacity: animation,
        child: ScaleTransition(
          scale: Tween<double>(begin: 0.75, end: 1).animate(animation),
          child: child,
        ),
      ),
      child: Icon(
        selected ? selectedIcon : icon,
        key: ValueKey(selected),
        size: 24,
        color: colour,
      ),
    );
    if (waiting > 0) glyph = Badge.count(count: waiting, child: glyph);

    return Semantics(
      button: true,
      selected: selected,
      child: InkResponse(
        onTap: state.onTap,
        containedInkWell: true,
        highlightShape: BoxShape.rectangle,
        borderRadius: BorderRadius.circular(20),
        highlightColor: Colors.transparent,
        splashColor: state.splash,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            glyph,
            const SizedBox(height: 3),
            AnimatedDefaultTextStyle(
              duration: const Duration(milliseconds: 220),
              style: Theme.of(context).textTheme.labelSmall!.copyWith(
                    fontSize: EstockTheme.sized(11.5),
                    letterSpacing: 0,
                    fontWeight: selected ? FontWeight.w700 : FontWeight.w500,
                    color: colour,
                  ),
              child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis),
            ),
          ],
        ),
      ),
    );
  }
}

/// Whether the tab below it is the open one, its colours, and what tapping
/// it does.
class _DestinationState extends InheritedWidget {
  const _DestinationState({
    required this.selected,
    required this.on,
    required this.off,
    required this.splash,
    required this.onTap,
    required super.child,
  });

  final bool selected;
  final Color on;
  final Color off;
  final Color splash;
  final VoidCallback onTap;

  static _DestinationState of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<_DestinationState>()!;

  @override
  bool updateShouldNotify(_DestinationState old) =>
      selected != old.selected ||
      on != old.on ||
      off != old.off ||
      splash != old.splash ||
      onTap != old.onTap;
}
