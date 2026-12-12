import 'package:material_ui/material_ui.dart';

import '../../../core/theme/palette.dart';
import '../../../shared/widgets/ui/ui.dart';

/// Colours and type for the garden screens: warm pastels on a soft green
/// ground, rounded Nunito. A dark set keeps the same feel at night.
class GardenColors {
  const GardenColors._({
    required this.ground,
    required this.bed,
    required this.hill,
    required this.card,
    required this.ink,
    required this.muted,
    required this.leaf,
    required this.accent,
    required this.onAccent,
    required this.sun,
    required this.onSun,
    required this.bloom,
    required this.onBloom,
  });

  /// Page background.
  final Color ground;

  /// The panel the plant sits in.
  final Color bed;
  final Color hill;
  final Color card;
  final Color ink;
  final Color muted;

  /// Text on [bed].
  final Color leaf;
  final Color accent;
  final Color onAccent;
  final Color sun;
  final Color onSun;
  final Color bloom;
  final Color onBloom;

  static const light = GardenColors._(
    ground: Color(0xFFEAF6EE),
    bed: Color(0xFFD3EDDD),
    hill: Color(0xFFB9DEC7),
    card: Color(0xFFFFFFFF),
    ink: Color(0xFF1E3328),
    muted: Color(0xFF4D6B5B),
    leaf: Color(0xFF2F5A43),
    accent: Color(0xFF1F6B45),
    onAccent: Color(0xFFFFFFFF),
    sun: Color(0xFFFFE9A8),
    onSun: Color(0xFF5A4300),
    bloom: Color(0xFFFFDDE7),
    onBloom: Color(0xFF7A1F3F),
  );

  static const dark = GardenColors._(
    ground: Color(0xFF13201A),
    bed: Color(0xFF1D3328),
    hill: Color(0xFF284536),
    card: Color(0xFF1A2A21),
    ink: Color(0xFFE4F1E9),
    muted: Color(0xFFA6C2B2),
    leaf: Color(0xFFBFDCCB),
    accent: Color(0xFF7FD1A3),
    onAccent: Color(0xFF0E2A1B),
    sun: Color(0xFF4A3D12),
    onSun: Color(0xFFFFE9A8),
    bloom: Color(0xFF4A2231),
    onBloom: Color(0xFFFFD3E0),
  );

  static final Map<(AppPalette, Brightness), GardenColors> _byPalette = {};

  /// The colours for the chosen palette, so screens not yet rebuilt follow
  /// it too.
  static GardenColors of(BuildContext context) {
    final b = Theme.of(context).brightness;
    return _byPalette.putIfAbsent((PaletteScope.of(context), b), () => from(PaletteScope.of(context), b));
  }

  static GardenColors from(AppPalette p, Brightness b) {
    final base = b == Brightness.dark ? dark : light;
    final ground = p.ground(b), accent = p.accent(b);
    final isLight = b == Brightness.light;
    return GardenColors._(
      ground: ground,
      bed: Color.lerp(ground, accent, isLight ? .10 : .14)!,
      hill: Color.lerp(ground, accent, isLight ? .20 : .24)!,
      card: p.card(b),
      ink: isLight ? const Color(0xFF1A1C22) : const Color(0xFFEDEFF3),
      muted: isLight ? const Color(0xFF5B6170) : const Color(0xFFA7ACB8),
      leaf: p.accentText(b),
      // These screens write in the accent too, so in dark mode it is the
      // lighter text shade, with dark text when it is filled in.
      accent: isLight ? accent : p.accentText(b),
      onAccent: isLight ? p.onAccent(b) : (contrast(Colors.white, p.accentText(b)) >= 4.5 ? Colors.white : const Color(0xFF111114)),
      sun: base.sun,
      onSun: base.onSun,
      bloom: base.bloom,
      onBloom: base.onBloom,
    );
  }
}

/// A colour per kind of entry, for its icon, label and soft tile: sleep
/// indigo, food amber, exercise green, events pink, tags teal.
enum DayTone {
  sleep(Color(0xFF5B66C9), Color(0xFFE7E9FB), Color(0xFFB7BEF5), Color(0xFF2A2F55)),
  food(Color(0xFFB0661A), Color(0xFFFCEFD9), Color(0xFFF2C58A), Color(0xFF4A3412)),
  move(Color(0xFF2F8A57), Color(0xFFDFF2E6), Color(0xFF8FD6AE), Color(0xFF1D3F2C)),
  gift(Color(0xFFB8436C), Color(0xFFFBE3EC), Color(0xFFF2A9C2), Color(0xFF4A2231)),
  tag(Color(0xFF237984), Color(0xFFDDF1F3), Color(0xFF8ED0D9), Color(0xFF173E43)),
  body(Color(0xFF7552B0), Color(0xFFEFE7FA), Color(0xFFC9B5F2), Color(0xFF33264D)),
  learn(Color(0xFF7A6A10), Color(0xFFF7F0CF), Color(0xFFE3D27A), Color(0xFF3D3711)),
  ride(Color(0xFF4C6475), Color(0xFFE4EBF0), Color(0xFFAFC3D2), Color(0xFF243139));

  const DayTone(this._ink, this._tint, this._darkInk, this._darkTint);

  final Color _ink, _tint, _darkInk, _darkTint;

  Color ink(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? _darkInk : _ink;
  Color tint(BuildContext context) => Theme.of(context).brightness == Brightness.dark ? _darkTint : _tint;
}

/// Nunito at [weight]. The font is variable, so the weight is also set as a
/// font variation, which every platform honours.
TextStyle nunito(double size, FontWeight weight, Color color) => TextStyle(
      fontFamily: 'Nunito',
      fontSize: size,
      fontWeight: weight,
      fontVariations: [FontVariation.weight(weight.value.toDouble())],
      color: color,
      height: 1.25,
    );

/// A titled garden card.
class GardenSection extends StatelessWidget {
  const GardenSection({super.key, required this.title, required this.colors, required this.child, this.subtitle});

  final String title;
  final String? subtitle;
  final GardenColors colors;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return UiPanel(
      padding: const EdgeInsets.fromLTRB(16, 14, 16, 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Semantics(header: true, child: Text(title, style: uiText(16, FontWeight.w700, colors.ink))),
          if (subtitle != null) Padding(padding: const EdgeInsets.only(top: 2), child: Text(subtitle!, style: uiText(13, FontWeight.w400, colors.muted))),
          const SizedBox(height: 12),
          child,
        ],
      ),
    );
  }
}
