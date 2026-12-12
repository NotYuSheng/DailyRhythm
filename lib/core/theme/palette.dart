import 'package:forui/forui.dart';
import 'package:material_ui/material_ui.dart';

/// The colour themes the user can pick. Each is just an accent and a page
/// colour for light mode; everything else, dark mode included, is worked
/// out from those two, so adding a theme is one line.
enum AppPalette {
  ocean('Ocean', Color(0xFF2563EB), Color(0xFFF3F6FB)),
  indigo('Indigo', Color(0xFF4F46E5), Color(0xFFF6F6F9)),
  teal('Teal', Color(0xFF0F8B8D), Color(0xFFF2F7F6)),
  coral('Coral', Color(0xFFE8604C), Color(0xFFFBF6F2)),
  plum('Plum', Color(0xFF9333EA), Color(0xFFF8F5FC)),
  forest('Forest', Color(0xFF2F7D4F), Color(0xFFF5F5EF)),
  amber('Amber', Color(0xFFD97706), Color(0xFFFBF8F1)),
  ink('Ink', Color(0xFF18181B), Color(0xFFF4F4F5));

  const AppPalette(this.label, this.seed, this.page);

  static const fallback = ocean;

  final String label;

  /// The accent in light mode.
  final Color seed;

  /// The page colour in light mode.
  final Color page;

  /// Ink is black and white: its accent flips to near white in dark mode.
  bool get mono => this == ink;

  static const _night = Color(0xFF0C0C0F);
  static const _dark = Color(0xFF111114);

  /// Buttons, the selected tab, the chosen rating. In dark mode it is
  /// lightened only as far as it needs to stand out from the page.
  Color accent(Brightness b) {
    if (b == Brightness.light) return seed;
    if (mono) return const Color(0xFFF4F4F5);
    final g = ground(b);
    var c = seed;
    for (var t = .05; contrast(c, g) < 3 && t <= 1; t += .05) {
      c = Color.lerp(seed, Colors.white, t)!;
    }
    return c;
  }

  /// Text and icons on [accent]: white when it reads clearly, else near
  /// black.
  Color onAccent(Brightness b) => contrast(Colors.white, accent(b)) >= 4.5 ? Colors.white : _dark;

  /// The page behind the cards; in dark mode near black with a hint of the
  /// accent.
  Color ground(Brightness b) => b == Brightness.light ? page : Color.lerp(_night, seed, mono ? 0 : .07)!;

  Color card(Brightness b) => b == Brightness.light ? Colors.white : Color.lerp(ground(b), Colors.white, .06)!;

  /// The accent for small text and links: darkened in light mode or
  /// lightened in dark mode until it reads clearly on a card.
  Color accentText(Brightness b) {
    final towards = b == Brightness.light ? Colors.black : Colors.white;
    final on = card(b);
    var c = accent(b);
    for (var t = .05; contrast(c, on) < 4.5 && t <= 1; t += .05) {
      c = Color.lerp(accent(b), towards, t)!;
    }
    return c;
  }

  /// Forui's colours for this palette.
  FColors colors(Brightness b) {
    final base = b == Brightness.light ? FColors.neutralLight : FColors.neutralDark;
    final g = ground(b);
    return base.copyWith(
      primary: accent(b),
      primaryForeground: onAccent(b),
      background: g,
      card: card(b),
      secondary: b == Brightness.light ? null : Color.lerp(g, Colors.white, .11),
      muted: b == Brightness.light ? null : Color.lerp(g, Colors.white, .11),
    );
  }

  FThemeData forui(Brightness b) => FThemeData(touch: true, colors: colors(b));

  static AppPalette byName(String? name) =>
      AppPalette.values.firstWhere((p) => p.name == name, orElse: () => fallback);
}

/// The WCAG contrast ratio between two colours, from 1 to 21.
double contrast(Color a, Color b) {
  final la = a.computeLuminance(), lb = b.computeLuminance();
  final hi = la > lb ? la : lb, lo = la > lb ? lb : la;
  return (hi + .05) / (lo + .05);
}

/// Makes the chosen palette available below it, for widgets that colour
/// themselves rather than read the Material theme.
class PaletteScope extends InheritedWidget {
  const PaletteScope({super.key, required this.palette, required super.child});

  final AppPalette palette;

  /// The palette in effect, or the default when none is set (in tests).
  static AppPalette of(BuildContext context) =>
      context.dependOnInheritedWidgetOfExactType<PaletteScope>()?.palette ?? AppPalette.fallback;

  @override
  bool updateShouldNotify(PaletteScope oldWidget) => palette != oldWidget.palette;
}
