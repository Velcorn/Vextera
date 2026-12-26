import 'dart:math' as math;

import 'package:material_color_utilities/material_color_utilities.dart';
import 'package:material_ui/material_ui.dart';

double _ramp(double x, double a, double b) =>
    ((x - a) / (b - a)).clamp(0.0, 1.0);

double _band(double h, double a, double b, double c, double d) =>
    math.min(_ramp(h, a, b), 1.0 - _ramp(h, c, d));

typedef SongColorTuning = ({double hue, double chroma, double lift});

SongColorTuning tuneSongColor(Hct seed, Brightness brightness) {
  final h = seed.hue > 330 ? seed.hue - 360 : seed.hue;
  final dark = brightness == Brightness.dark;
  final vivid = _ramp(seed.chroma, 30, 48);

  // Boost reds to avoid brown and shift dark yellows to gold to avoid olive.
  final boost =
      vivid * (dark ? _band(h, -5, 12, 114, 124) : _band(h, -5, 12, 35, 55));
  final gold = dark ? vivid * _band(h, 80, 95, 114, 124) : 0.0;
  final lift = dark ? 9 * vivid * _band(h, 35, 55, 114, 124) : 0.0;

  // Keep the original strength of muted earthy covers.
  final muted = _band(h, 25, 45, 115, 135);
  final base = 36 + (seed.chroma.clamp(16.0, 36.0) - 36) * muted;
  return (
    hue: (h + (88 - h) * gold) % 360,
    chroma: base + 20 * boost,
    lift: lift,
  );
}

extension SongPalette on SongColorTuning {
  Color seedColor(Hct seed) =>
      Color(Hct.from(hue, seed.chroma, seed.tone).toInt());

  Color _tone(double tone) => Color(Hct.from(hue, chroma, tone).toInt());

  ColorScheme applyTo(ColorScheme scheme) {
    final dark = scheme.brightness == Brightness.dark;
    return scheme.copyWith(
      primary: _tone(dark ? 80 : 40),
      primaryContainer: _tone(dark ? 30 + lift : 90),
      onPrimaryContainer: dark ? _tone(90) : null,
    );
  }
}
