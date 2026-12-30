import 'package:flutter/material.dart';

import '../core/app_state.dart';
import '../core/theme.dart';
import '../l10n/strings.dart';
import 'guide_link.dart';
import 'support_contact.dart';

/// A labelled figure, used across the home and credit screens.
class StatTile extends StatelessWidget {
  const StatTile({
    super.key,
    required this.label,
    required this.value,
    this.note,
    this.tone,
    this.icon,
    this.accent,
    this.onTap,
  });

  final String label;
  final String value;
  final String? note;

  /// Colour for the figure itself: red for an overdue amount, say.
  final Color? tone;

  /// A picture of what the figure is, in a badge of [accent] (or [tone]).
  final IconData? icon;
  final Color? accent;

  /// Where the figure leads.  A number somebody cannot open is a number
  /// they have to go and find again by hand.
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.all(5),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              if (icon != null) ...[
                IconBadge(
                  icon!,
                  colour: accent ?? tone ?? theme.colorScheme.primary,
                  size: 34,
                ),
                const SizedBox(height: 12),
              ],
              Text(
                label.toUpperCase(),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall,
              ),
              const SizedBox(height: 4),
              // Long amounts shrink to fit rather than break onto two lines.
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  value,
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontSize: 21,
                    color: tone,
                    fontFeatures: EstockTheme.figures,
                  ),
                ),
              ),
              if (note != null) ...[
                const SizedBox(height: 2),
                Text(note!, style: theme.textTheme.bodySmall),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class StatusChip extends StatelessWidget {
  const StatusChip({super.key, required this.status, this.label});

  final String status;
  final String? label;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final colour = EstockTheme.statusColour(status, scheme);
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
      decoration: BoxDecoration(
        color: colour.withValues(alpha: dark ? 0.2 : 0.12),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label ?? tr(status.replaceAll('_', ' ')),
        style: Theme.of(context).textTheme.labelSmall?.copyWith(
              color: colour,
              fontWeight: FontWeight.w700,
              letterSpacing: 0.2,
            ),
      ),
    );
  }
}

/// "Total ........ 2,160.00 ብር".
///
/// The words keep their room and a big figure shrinks to fit, rather than
/// running off the side of the screen on a phone set to big text.
class SumRow extends StatelessWidget {
  const SumRow({
    super.key,
    required this.label,
    required this.amount,
    this.labelStyle,
    this.amountStyle,
  });

  final String label;
  final String amount;
  final TextStyle? labelStyle;
  final TextStyle? amountStyle;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Text(label, style: labelStyle),
        const SizedBox(width: 12),
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Text(amount, style: amountStyle),
          ),
        ),
      ],
    );
  }
}

class EmptyState extends StatelessWidget {
  const EmptyState({super.key, required this.title, this.message, this.icon});

  final String title;
  final String? message;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final palette = context.palette;
    // In a short space — a list searched with the keyboard up — the message
    // scrolls rather than running off the bottom of the screen.
    return LayoutBuilder(
      builder: (context, constraints) => SingleChildScrollView(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            minWidth: constraints.maxWidth.isFinite ? constraints.maxWidth : 0,
            minHeight:
                constraints.maxHeight.isFinite ? constraints.maxHeight : 0,
          ),
          child: _message(theme, palette),
        ),
      ),
    );
  }

  Widget _message(ThemeData theme, EstockPalette palette) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(32),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            if (icon != null)
              Container(
                width: 76,
                height: 76,
                decoration: BoxDecoration(
                  color: palette.brandTint,
                  shape: BoxShape.circle,
                ),
                child: Icon(icon, size: 36, color: palette.brandStrong),
              ),
            const SizedBox(height: 16),
            Text(
              title,
              style: theme.textTheme.titleMedium?.copyWith(
                fontSize: 17,
                fontWeight: FontWeight.w700,
              ),
              textAlign: TextAlign.center,
            ),
            if (message != null) ...[
              const SizedBox(height: 6),
              Text(
                message!,
                textAlign: TextAlign.center,
                style: theme.textTheme.bodyMedium
                    ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

/// Ideas somebody new to a shop's books may not know yet (PRD 16).
enum HelpTopic {
  creditLimit,
  writeOff,
  paymentSlip,
  priceOffer,
  productGroups,
  walkIn,
}

/// A topic's title, and two or three short sentences about it — each a
/// literal, so the Amharic is checked like every other string.
(String, List<String>) helpFor(HelpTopic topic) => switch (topic) {
      HelpTopic.creditLimit => (
          tr('The most they may owe'),
          [
            tr('This is the most a customer may owe you.'),
            tr('When a sale goes past it, your rule decides.'),
            tr('It can warn you, ask a manager, or stop the sale.'),
          ],
        ),
      HelpTopic.writeOff => (
          tr('Taking goods off as a loss'),
          [
            tr('Use this for goods that broke, spoiled or went missing.'),
            tr('They come out of stock as a loss.'),
            tr('Write the reason, so the loss can be checked later.'),
          ],
        ),
      HelpTopic.paymentSlip => (
          tr('Proof of payment'),
          [
            tr('The customer sends a photo of their bank or Telebirr receipt.'),
            tr('First check the money arrived in your account.'),
            tr('Then accept it, and the order can be sold.'),
          ],
        ),
      HelpTopic.priceOffer => (
          tr('Prices for the customer'),
          [
            tr('You send the customer the price of what they asked for.'),
            tr('It is not a sale yet, and stock does not move.'),
            tr('When they pay or agree, turn it into a sale.'),
          ],
        ),
      HelpTopic.productGroups => (
          tr('Kinds of goods'),
          [
            tr('A kind groups your goods, like drinks or clothes.'),
            tr('Then the stock list can show one kind at a time.'),
            tr('Rename them, remove them, or add your own.'),
          ],
        ),
      HelpTopic.walkIn => (
          tr('The walk-in customer'),
          [
            tr('It stands for people who buy and go.'),
            tr('When you choose nobody at the till, the sale goes here.'),
            tr('It cannot buy on credit: credit needs a name and phone.'),
          ],
        ),
    };

/// Where the guide says more about each idea: the last word of the topic's
/// address.  `npm run check:guide` in web/ fails on one that is not there.
const guideTopics = <HelpTopic, String>{
  HelpTopic.creditLimit: 'customers',
  HelpTopic.writeOff: 'count-stock',
  HelpTopic.paymentSlip: 'orders',
  HelpTopic.priceOffer: 'proforma',
  HelpTopic.productGroups: 'add-goods',
  HelpTopic.walkIn: 'sell',
};

Future<void> showHelp(BuildContext context, HelpTopic topic) {
  final (title, sentences) = helpFor(topic);
  final guide = AppScope.maybeOf(context)?.about.guideUrl;
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    // As tall as its words: held to half the screen, the buttons under them
    // are out of sight on a small phone with big text.
    isScrollControlled: true,
    useSafeArea: true,
    builder: (sheet) {
      final theme = Theme.of(sheet);
      return SafeArea(
        child: SingleChildScrollView(
          key: Key('help-${topic.name}'),
          padding: const EdgeInsets.fromLTRB(24, 0, 24, 24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(title, style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              for (final sentence in sentences) ...[
                Text(sentence, style: theme.textTheme.bodyLarge),
                const SizedBox(height: 8),
              ],
              const SizedBox(height: 8),
              FilledButton(
                onPressed: () => Navigator.of(sheet).pop(),
                child: Text(tr('Got it')),
              ),
              if (guide != null)
                TextButton(
                  key: const Key('helpMore'),
                  onPressed: () =>
                      openLink(sheet, guidePage(guide, guideTopics[topic])),
                  child: Text(tr('Read more in the guide')),
                ),
            ],
          ),
        ),
      );
    },
  );
}

/// "What is this?" beside an idea that needs explaining: words rather than
/// a bare question mark, so it is seen and understood as an offer of help.
class HelpLink extends StatelessWidget {
  const HelpLink(this.topic, {super.key});

  final HelpTopic topic;

  @override
  Widget build(BuildContext context) {
    return TextButton.icon(
      key: Key('helpLink-${topic.name}'),
      onPressed: () => showHelp(context, topic),
      icon: const Icon(Icons.help_outline, size: 20),
      label: Text(tr('What is this?')),
    );
  }
}

/// The same help, as an icon, where there is only room for one: an app
/// bar, or beside a heading.
class HelpButton extends StatelessWidget {
  const HelpButton(this.topic, {super.key});

  final HelpTopic topic;

  @override
  Widget build(BuildContext context) {
    return IconButton(
      key: Key('helpButton-${topic.name}'),
      tooltip: tr('What is this?'),
      onPressed: () => showHelp(context, topic),
      icon: const Icon(Icons.help_outline),
    );
  }
}

/// A screen that could not load for want of a connection, with a button
/// to try again — a screen with nothing to pull down cannot be refreshed
/// by pulling.
class NeedsConnection extends StatelessWidget {
  const NeedsConnection({super.key, required this.onRetry});

  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          EmptyState(
            icon: Icons.cloud_off,
            title: tr('This needs a connection'),
            message: tr('Connect to the internet, then try again.'),
          ),
          OutlinedButton.icon(
            key: const Key('tryAgain'),
            onPressed: onRetry,
            icon: const Icon(Icons.refresh),
            label: Text(tr('Try again')),
          ),
        ],
      ),
    );
  }
}

/// The two answers to a dialog's question, side by side.
///
/// Material stacks a dialog's actions when they will not fit on one line, and
/// the app's filled buttons ask for the full width, so they never fit: the
/// confirming action ends up a full-width slab with the way out tucked above
/// it. Equal halves is both the shape intended and the better thumb target.
class DialogActions extends StatelessWidget {
  const DialogActions({super.key, required this.back, required this.confirm});

  final Widget back;
  final Widget confirm;

  @override
  Widget build(BuildContext context) {
    // Half a dialog on a small phone is narrow: the room goes to the word,
    // so that a long one, like እስማማለሁ, is not cut in two.
    const padding = WidgetStatePropertyAll<EdgeInsetsGeometry>(
      EdgeInsets.symmetric(horizontal: 8),
    );
    final theme = Theme.of(context);
    return Theme(
      data: theme.copyWith(
        filledButtonTheme: FilledButtonThemeData(
          style: theme.filledButtonTheme.style?.copyWith(padding: padding),
        ),
        outlinedButtonTheme: OutlinedButtonThemeData(
          style: theme.outlinedButtonTheme.style?.copyWith(padding: padding),
        ),
      ),
      child: Row(
        children: [
          Expanded(child: back),
          const SizedBox(width: 8),
          Expanded(child: confirm),
        ],
      ),
    );
  }
}

/// Ask for a line of text before doing something — a reason, a note.
///
/// The dialog owns its own field, and so its own controller: disposing one
/// the moment `showDialog` returns throws, because the dialog is still on
/// screen animating away and rebuilding the field as it goes.
class ReasonDialog extends StatefulWidget {
  const ReasonDialog({
    super.key,
    required this.title,
    required this.confirm,
    this.body,
    this.label,
    this.hint,
    this.initial,
    this.minLength = 0,
  });

  final String title;

  /// The word on the button that does the thing.
  final String confirm;

  /// What doing it means, said before the field.
  final String? body;
  final String? label;
  final String? hint;

  /// What was said before, to change.
  final String? initial;

  /// How much has to be typed before the thing can be done. Zero where the
  /// note is optional, so "no note" and "never mind" stay different answers.
  final int minLength;

  @override
  State<ReasonDialog> createState() => _ReasonDialogState();
}

class _ReasonDialogState extends State<ReasonDialog> {
  late final _text = TextEditingController(text: widget.initial);

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      scrollable: true,
      title: Text(widget.title),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (widget.body != null) ...[
            Text(widget.body!),
            const SizedBox(height: 12),
          ],
          TextField(
            controller: _text,
            autofocus: true,
            decoration: InputDecoration(
              labelText: widget.label,
              hintText: widget.hint,
            ),
            onChanged: (_) => setState(() {}),
          ),
        ],
      ),
      actions: [
        DialogActions(
          back: OutlinedButton(
            onPressed: () => Navigator.of(context).pop(),
            child: Text(tr('Back')),
          ),
          confirm: FilledButton(
            onPressed: _text.text.trim().length < widget.minLength
                ? null
                : () => Navigator.of(context).pop(_text.text.trim()),
            child: Text(widget.confirm),
          ),
        ),
      ],
    );
  }
}

/// Show a [ReasonDialog]. Null means they backed out, which is not the same
/// as leaving an optional note empty.
Future<String?> askForReason(
  BuildContext context, {
  required String title,
  required String confirm,
  String? body,
  String? label,
  String? hint,
  String? initial,
  int minLength = 0,
}) {
  return showDialog<String>(
    context: context,
    builder: (_) => ReasonDialog(
      title: title,
      confirm: confirm,
      body: body,
      label: label,
      hint: hint,
      initial: initial,
      minLength: minLength,
    ),
  );
}

/// "1 item", "3 items" — a count with the word that goes with it.
///
/// Never "3 item(s)": that is a form asking the reader to finish the
/// sentence, and it reads as a machine on a screen meant to read as a shop.
///
/// In Amharic a number is followed by the noun as it is — ሶስት ዕቃ, not a
/// plural — so there the word is only translated.
String countOf(int number, String one, [String? many]) {
  if (currentLanguage == AppLanguage.am) return '$number ${tr(one)}';
  // tr() leaves the English word, without any |context after it.
  final word = tr(one);
  return '$number ${number == 1 ? word : (many ?? '${word}s')}';
}

/// What a row says under its name, fact by fact:
/// "2 items · 29,350.00 ETB · 12 Dec, 10:26".
///
/// Written as one run of words, a row too narrow for all of it broke
/// wherever a space fell: a sum on one line and its "ብር" on the next, a
/// date cut between the day and the month.  Here each fact is a piece of
/// its own.  A line ends after the dot between two of them, and a fact is
/// only broken inside when it is wider than the whole row by itself.
class Facts extends StatelessWidget {
  const Facts(this.parts, {super.key, this.style});

  /// The facts, in the order they are read.  An empty one is left out.
  final List<String> parts;
  final TextStyle? style;

  @override
  Widget build(BuildContext context) {
    final said = parts.where((part) => part.isNotEmpty).toList();
    return Semantics(
      // Read aloud as the one line it looks like.
      label: said.join(' · '),
      child: ExcludeSemantics(
        child: Wrap(
          children: [
            for (var i = 0; i < said.length; i++)
              Text(i < said.length - 1 ? '${said[i]} · ' : said[i],
                  style: style),
          ],
        ),
      ),
    );
  }
}

/// A word about something that is not as it should be, and what to do.
class WarnNote extends StatelessWidget {
  const WarnNote({
    super.key,
    required this.text,
    this.icon = Icons.info_outline,
    this.action,
  });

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
              children: [
                Text(text),
                if (action case final action?)
                  // Its words begin where those above it do.
                  TextButtonTheme(
                    data: TextButtonThemeData(
                      style: Theme.of(context).textButtonTheme.style?.copyWith(
                            padding: const WidgetStatePropertyAll(
                                EdgeInsets.symmetric(vertical: 8)),
                            alignment: AlignmentDirectional.centerStart,
                          ),
                    ),
                    child: action,
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}

/// Section heading inside a scrolling screen.
class SectionTitle extends StatelessWidget {
  const SectionTitle(this.text, {super.key, this.trailing});

  final String text;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 22, trailing == null ? 20 : 8, 6),
      child: Row(
        children: [
          Expanded(
            child: Text(
              text,
              style: Theme.of(context)
                  .textTheme
                  .titleMedium
                  ?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (trailing != null) trailing!,
        ],
      ),
    );
  }
}

/// An icon in a rounded square of its own colour: what a row or a figure is
/// about, seen before it is read.
class IconBadge extends StatelessWidget {
  const IconBadge(this.icon, {super.key, this.colour, this.size = 38});

  final IconData icon;
  final Color? colour;
  final double size;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final tint = colour ?? scheme.primary;
    final dark = scheme.brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: tint.withValues(alpha: dark ? 0.22 : 0.12),
        borderRadius: BorderRadius.circular(size * 0.32),
      ),
      child: Icon(icon, size: size * 0.55, color: tint),
    );
  }
}

/// Somebody's or something's initials in a coloured circle, so a long list
/// of names has faces to find rather than only lines of text to read. The
/// colour comes from the name, so the same customer is always the same
/// colour.
class Monogram extends StatelessWidget {
  const Monogram(this.name, {super.key, this.size = 40});

  final String name;
  final double size;

  static const _colours = [
    Color(0xFF0F766E), // teal
    Color(0xFF4F46E5), // indigo
    Color(0xFFB45309), // amber
    Color(0xFFBE185D), // rose
    Color(0xFF0369A1), // sky
    Color(0xFF7C3AED), // violet
    Color(0xFF15803D), // green
    Color(0xFFC2410C), // orange
  ];

  /// The first letter of the first two words — "Selam Construction PLC" is
  /// SC — and a single letter for one word. Ethiopic names keep their first
  /// character whole.
  static String initials(String name) {
    // Words, not sizes: "Berbere 1kg" is B, not B1.
    final words = name
        .trim()
        .split(RegExp(r'\s+'))
        .where((word) => RegExp(r'^\p{L}', unicode: true).hasMatch(word))
        .toList();
    if (words.isEmpty) {
      final text = name.trim();
      return text.isEmpty ? '?' : String.fromCharCode(text.runes.first);
    }
    String first(String word) => String.fromCharCode(word.runes.first);
    final letters = words.length == 1
        ? first(words.first)
        : first(words[0]) + first(words[1]);
    return letters.toUpperCase();
  }

  @override
  Widget build(BuildContext context) {
    final hash = name.codeUnits.fold<int>(0, (a, c) => (a * 31 + c) & 0x7fffffff);
    final colour = _colours[hash % _colours.length];
    final dark = Theme.of(context).brightness == Brightness.dark;
    return Container(
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: colour.withValues(alpha: dark ? 0.28 : 0.13),
        shape: BoxShape.circle,
      ),
      child: Text(
        initials(name),
        style: TextStyle(
          fontSize: size * 0.36,
          fontWeight: FontWeight.w700,
          color: dark ? Color.lerp(colour, Colors.white, 0.45) : colour,
        ),
      ),
    );
  }
}

/// Rows that belong together, on one card, with a hairline between them.
class TileGroup extends StatelessWidget {
  const TileGroup({
    super.key,
    required this.children,
    this.margin,
    this.dividerIndent = 16,
  });

  final List<Widget> children;
  final EdgeInsetsGeometry? margin;

  /// Where the hairline starts: under the text rather than the icon, for
  /// rows that have one.
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    return Card(
      margin: margin ?? const EdgeInsets.symmetric(horizontal: 16, vertical: 4),
      clipBehavior: Clip.antiAlias,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          for (var i = 0; i < children.length; i++) ...[
            children[i],
            if (i < children.length - 1)
              Divider(height: 1, indent: dividerIndent),
          ],
        ],
      ),
    );
  }
}

/// One row of a long list drawn as rounded white groups on the page: the
/// first of a group rounds its top corners, the last its bottom ones, and a
/// hairline separates the rest. For lists built a row at a time, where a
/// [TileGroup] around them all is not possible.
class GroupedRow extends StatelessWidget {
  const GroupedRow({
    super.key,
    required this.child,
    this.first = false,
    this.last = false,
    this.dividerIndent = 16,
  });

  final Widget child;
  final bool first;
  final bool last;
  final double dividerIndent;

  @override
  Widget build(BuildContext context) {
    const radius = Radius.circular(18);
    final theme = Theme.of(context);
    final dark = theme.brightness == Brightness.dark;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, first ? 4 : 0, 16, last ? 10 : 0),
      child: Material(
        color: theme.cardTheme.color ?? theme.colorScheme.surface,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(
            top: first ? radius : Radius.zero,
            bottom: last ? radius : Radius.zero,
          ),
          side: dark
              ? BorderSide(color: context.palette.line)
              : BorderSide.none,
        ),
        clipBehavior: Clip.antiAlias,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            child,
            if (!last) Divider(height: 1, indent: dividerIndent),
          ],
        ),
      ),
    );
  }
}

