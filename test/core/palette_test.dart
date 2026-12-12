import 'package:daily_rhythm/core/theme/palette.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  for (final p in AppPalette.values) {
    for (final b in Brightness.values) {
      test('${p.label} ${b.name} is readable', () {
        final c = p.colors(b);
        expect(contrast(p.onAccent(b), p.accent(b)), greaterThanOrEqualTo(4.5), reason: 'text on buttons');
        expect(contrast(p.accent(b), p.ground(b)), greaterThanOrEqualTo(3), reason: 'buttons stand out');
        expect(contrast(p.accentText(b), p.card(b)), greaterThanOrEqualTo(4.5), reason: 'accent text');
        expect(contrast(c.foreground, c.background), greaterThanOrEqualTo(7), reason: 'body text');
        expect(contrast(c.mutedForeground, c.card), greaterThanOrEqualTo(4.5), reason: 'secondary text');
      });
    }
  }

  test('Ocean is the default, and an unknown name falls back to it', () {
    expect(AppPalette.fallback, AppPalette.ocean);
    expect(AppPalette.byName('nope'), AppPalette.ocean);
    expect(AppPalette.byName('teal'), AppPalette.teal);
  });
}
