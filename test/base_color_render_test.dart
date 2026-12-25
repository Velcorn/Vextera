import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'dracula_color_test.dart' show pumpStyle;

void main() {
  for (final name in ['dark', 'light', 'song']) {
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
      final boundary = tester.renderObject<RenderRepaintBoundary>(
        find.byType(RepaintBoundary).first,
      );
      await tester.runAsync(() async {
        final image = await boundary.toImage();
        final data = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await Directory('.plans/screens').create(recursive: true);
        await File(
          '.plans/screens/base_color_$name.png',
        ).writeAsBytes(data!.buffer.asUint8List());
      });
    }, skip: !const bool.fromEnvironment('CAPTURE_COLORS'));
  }
}
