import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/palette.dart';

/// The building blocks of the redesigned screens: Inter text, white cards
/// on the page colour, section headings, coloured icon tiles and status
/// badges. Colours come from the theme, never fixed here, so every palette
/// and dark mode just work.

/// Inter, the redesign's typeface, which Forui bundles.
TextStyle uiText(double size, FontWeight weight, Color color, {double height = 1.3}) => TextStyle(
      fontFamily: 'packages/forui/Inter',
      fontSize: size,
      fontWeight: weight,
      color: color,
      height: height,
    );

/// How something is going, as a colour that reads on a card in any theme.
enum Status {
  good,
  okay,
  low;

  /// Okay is amber, unless the accent is warm itself (Coral, Amber), where
  /// it turns yellow so the two don't look alike.
  Color color(BuildContext context) {
    final dark = context.theme.colors.brightness == Brightness.dark;
    final warm = switch (PaletteScope.of(context)) {
      AppPalette.coral || AppPalette.amber => true,
      _ => false,
    };
    return switch (this) {
      Status.good => dark ? const Color(0xFF4ADE80) : const Color(0xFF15803D),
      Status.okay when warm => dark ? const Color(0xFFFACC15) : const Color(0xFF854D0E),
      Status.okay => dark ? const Color(0xFFFBBF24) : const Color(0xFFB45309),
      Status.low => dark ? const Color(0xFFF87171) : const Color(0xFFDC2626),
    };
  }
}

/// A heading above a group of cards, with an optional action on the right.
class UiSectionLabel extends StatelessWidget {
  const UiSectionLabel(this.text, {super.key, this.action, this.onAction});

  final String text;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    return Padding(
      padding: const EdgeInsets.fromLTRB(4, 24, 0, 8),
      child: Row(
        children: [
          Expanded(child: Semantics(header: true, child: Text(text, style: uiText(16, FontWeight.w700, c.foreground)))),
          if (action != null)
            TextButton(
              onPressed: onAction,
              style: TextButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 8)),
              child: Text(action!, style: uiText(14, FontWeight.w600, PaletteScope.of(context).accentText(c.brightness))),
            ),
        ],
      ),
    );
  }
}

/// A card: the theme's card colour, a hairline border and rounded corners.
class UiPanel extends StatelessWidget {
  const UiPanel({super.key, required this.child, this.padding = const EdgeInsets.all(16)});

  final Widget child;
  final EdgeInsetsGeometry padding;

  @override
  Widget build(BuildContext context) {
    final c = context.theme.colors;
    return Container(
      padding: padding,
      decoration: BoxDecoration(
        color: c.card,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: c.border),
      ),
      child: child,
    );
  }
}

/// A rounded square with an icon in it, in a soft tint of [color].
class UiIconTile extends StatelessWidget {
  const UiIconTile(this.icon, {super.key, required this.color, this.tint, this.size = 36, this.semanticLabel});

  final IconData icon;
  final Color color;

  /// The square's colour; a soft tint of [color] when null.
  final Color? tint;
  final double size;
  final String? semanticLabel;

  @override
  Widget build(BuildContext context) => Container(
        width: size,
        height: size,
        decoration: BoxDecoration(
          color: tint ?? color.withValues(alpha: .14),
          borderRadius: BorderRadius.circular(size * .3),
        ),
        child: Icon(icon, size: size * .5, color: color, semanticLabel: semanticLabel),
      );
}

/// A small pill with a word in it: Good, Okay, So far.
class UiBadge extends StatelessWidget {
  const UiBadge(this.text, {super.key, required this.color});

  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: color.withValues(alpha: .14), borderRadius: BorderRadius.circular(99)),
        child: Text(text, style: uiText(12, FontWeight.w600, color)),
      );
}
