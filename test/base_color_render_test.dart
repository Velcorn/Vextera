import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dracula_color_test.dart' show holdColor, pumpStyle, styleBoundary;

void main() {
  for (final name in ['dark', 'light', 'song', 'label']) {
    testWidgets('capture $name base color', (tester) async {
      final song = name == 'song';
      final controller = await pumpStyle(
        tester,
        name == 'light' ? Brightness.light : Brightness.dark,
        selected: true,
        song: song,
      );
      if (song) {
        controller.songColors.seed.value = (
          color: Colors.teal,
          variant: DynamicSchemeVariant.vibrant,
        );
        await tester.pumpAndSettle();
        expect(
          tester
              .widget<SwitchListTile>(
                find.widgetWithText(SwitchListTile, 'Colors from current song'),
              )
              .value,
          isTrue,
        );
      }
      final gesture = name == 'label' ? await holdColor(tester, 'Teal') : null;
      final filename = name == 'label' ? 'vextera_label' : 'base_color_$name';
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byKey(styleBoundary),
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await Directory('.plans/screens').create(recursive: true);
        await File(
          '.plans/screens/$filename.png',
        ).writeAsBytes(data!.buffer.asUint8List());
      });
      await gesture?.up();
      await tester.pumpAndSettle();
    }, skip: !const bool.fromEnvironment('CAPTURE_COLORS'));
  }
}
