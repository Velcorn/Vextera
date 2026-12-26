import 'package:flutter_test/flutter_test.dart';
import 'package:material_color_utilities/material_color_utilities.dart'
    show Hct;
import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/themes.dart';

ColorScheme _scheme(Color seed, Brightness brightness, {bool song = true}) =>
    FluffyThemes.buildColorScheme(brightness, seed: seed, song: song);

Hct _hct(Color color) => Hct.fromInt(color.toARGB32());

Color _bubble(ColorScheme scheme) => scheme.brightness == Brightness.dark
    ? scheme.primaryContainer
    : scheme.primary;

double _contrast(ColorScheme scheme) {
  final text = scheme.brightness == Brightness.dark
      ? scheme.onPrimaryContainer
      : scheme.onPrimary;
  return (text.computeLuminance() + 0.05) /
      (_bubble(scheme).computeLuminance() + 0.05);
}

void main() {
  const red = Color(0xffe00000);
  const yellow = Color(0xffffff00);
  const beige = Color(0xffd8c3a5);

  test('yellow shifts to lighter gold only in dark mode', () {
    final gold = _hct(_scheme(yellow, Brightness.dark).primaryContainer);
    expect(gold.hue, inInclusiveRange(80, 96));
    expect(gold.tone, closeTo(39, 1));
    expect(
      _scheme(yellow, Brightness.light),
      _scheme(yellow, Brightness.light, song: false),
    );
  });

  for (final brightness in Brightness.values) {
    group(brightness.name, () {
      test('red bubbles gain chroma and retain their hue', () {
        final before = _hct(_bubble(_scheme(red, brightness, song: false)));
        final after = _hct(_bubble(_scheme(red, brightness)));
        expect(after.chroma, greaterThan(before.chroma + 15));
        expect(after.hue, closeTo(_hct(red).hue, 4));
      });

      test('beige containers stay muted', () {
        final before = _scheme(beige, brightness, song: false);
        final after = _scheme(beige, brightness);
        expect(
          _hct(after.primaryContainer).chroma,
          lessThan(_hct(before.primaryContainer).chroma),
        );
      });

      test('lime, blue, teal and violet retain the original scheme', () {
        for (final seed in const [
          Color(0xffaeea00),
          Color(0xff1565ff),
          Color(0xff009688),
          Color(0xff6a1bff),
        ]) {
          expect(
            _scheme(seed, brightness),
            _scheme(seed, brightness, song: false),
          );
        }
      });

      test('monochrome skips tuning', () {
        expect(
          FluffyThemes.buildColorScheme(
            brightness,
            seed: red,
            variant: DynamicSchemeVariant.monochrome,
            song: true,
          ),
          ColorScheme.fromSeed(
            seedColor: red,
            brightness: brightness,
            dynamicSchemeVariant: DynamicSchemeVariant.monochrome,
          ),
        );
      });

      test('bubble text maintains at least 4.5:1 contrast', () {
        for (var hue = 0.0; hue < 360; hue += 3) {
          for (final chroma in const <double>[10, 20, 40, 60, 90]) {
            for (final tone in const <double>[20, 50, 80]) {
              final seed = Color(Hct.from(hue, chroma, tone).toInt());
              expect(
                _contrast(_scheme(seed, brightness)),
                greaterThanOrEqualTo(4.5),
                reason: 'HCT ($hue, $chroma, $tone)',
              );
            }
          }
        }
      });
    });
  }
}
