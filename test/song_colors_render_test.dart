import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/utils/song_colors.dart';

import 'dracula_color_test.dart' show loadStyleFonts;

const _covers = [
  ('Neon', 0xff00e5ff, 0xffff00aa),
  ('Dark', 0xff1a0f2e, 0xff5a1010),
  ('Pastel', 0xfff4c2d7, 0xffbfe3e0),
  ('Grey', 0xff202020, 0xffd0d0d0),
];

Future<SongSeed> _seed(int main, int second) async {
  final pixels = Int32List(128 * 128);
  final split = (pixels.length * 0.7).round();
  pixels.fillRange(0, split, main);
  pixels.fillRange(split, pixels.length, second);
  return (await songSeedFromPixels(pixels))!;
}

Widget _bubble(String text, Color background, Color foreground) {
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
    decoration: BoxDecoration(
      color: background,
      borderRadius: BorderRadius.circular(16),
    ),
    child: Text(text, style: TextStyle(color: foreground)),
  );
}

Widget _chat(BuildContext context, Brightness brightness, SongSeed seed) {
  final theme = FluffyThemes.buildTheme(
    context,
    brightness,
    seed.color,
    seed.variant,
  );
  final scheme = theme.colorScheme;
  return Theme(
    data: theme,
    child: Material(
      color: scheme.surface,
      child: Padding(
        padding: const EdgeInsets.all(14),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            _bubble(
              'What are you listening to?',
              scheme.surfaceContainerHigh,
              scheme.onSurface,
            ),
            Align(
              alignment: Alignment.centerRight,
              child: _bubble(
                'My new playlist.\nI’ll send you a link.',
                theme.bubbleColor,
                theme.onBubbleColor,
              ),
            ),
            Text('View playlist', style: TextStyle(color: scheme.primary)),
            FilledButton(onPressed: () {}, child: const Text('Play')),
          ],
        ),
      ),
    ),
  );
}

Widget _row(
  BuildContext context,
  Brightness brightness,
  int index,
  SongSeed seed,
) {
  final (name, main, second) = _covers[index];
  final before = seed.variant == DynamicSchemeVariant.monochrome
      ? seed
      : (color: seed.color, variant: DynamicSchemeVariant.content);
  return Row(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      SizedBox(
        width: 168,
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            SizedBox.square(
              dimension: 128,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(flex: 7, child: ColoredBox(color: Color(main))),
                  Expanded(flex: 3, child: ColoredBox(color: Color(second))),
                ],
              ),
            ),
            const SizedBox(height: 8),
            Text(name),
          ],
        ),
      ),
      Expanded(child: _chat(context, brightness, before)),
      Expanded(child: _chat(context, brightness, seed)),
    ],
  );
}

void main() {
  for (final brightness in Brightness.values) {
    testWidgets('capture calm song colors ${brightness.name}', (tester) async {
      tester.view.physicalSize = const Size(888, 1008);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.reset);
      SharedPreferences.setMockInitialValues({});
      await AppSettings.init(loadWebConfigFile: false);
      final seeds = (await tester.runAsync(() async {
        await loadStyleFonts();
        return Future.wait([
          for (final cover in _covers) _seed(cover.$2, cover.$3),
        ]);
      }))!;
      final key = GlobalKey();
      await tester.pumpWidget(
        MaterialApp(
          debugShowCheckedModeBanner: false,
          theme: ThemeData(brightness: brightness, fontFamily: 'Roboto'),
          home: RepaintBoundary(
            key: key,
            child: Material(
              child: Builder(
                builder: (context) => Column(
                  children: [
                    const SizedBox(
                      height: 48,
                      child: Row(
                        children: [
                          SizedBox(
                            width: 168,
                            child: Center(child: Text('Cover')),
                          ),
                          Expanded(child: Center(child: Text('Before'))),
                          Expanded(child: Center(child: Text('After'))),
                        ],
                      ),
                    ),
                    for (var i = 0; i < seeds.length; i++)
                      Expanded(child: _row(context, brightness, i, seeds[i])),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(key),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await Directory('.plans/screens').create(recursive: true);
        await File(
          '.plans/screens/calm_song_colors_${brightness.name}.png',
        ).writeAsBytes(data!.buffer.asUint8List());
      });
    }, skip: !const bool.fromEnvironment('CAPTURE_COLORS'));
  }
}
