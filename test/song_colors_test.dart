import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:material_color_utilities/material_color_utilities.dart'
    show Contrast, Hct;
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/utils/song_colors.dart';
import 'package:extera_next/widgets/theme_builder.dart';

final red = Int32List.fromList(List.filled(64, 0xffff0000));
final blue = Int32List.fromList(List.filled(64, 0xff0000ff));
const delay = Duration(milliseconds: 500);
const grace = Duration(milliseconds: 1500);
const channel = EventChannel('xyz.extera.next/song_colors/covers');

class Covers extends MockStreamHandler {
  late MockStreamHandlerEventSink sink;
  int listens = 0;
  int cancels = 0;

  @override
  void onListen(Object? arguments, MockStreamHandlerEventSink events) {
    listens++;
    sink = events;
  }

  @override
  void onCancel(Object? arguments) => cancels++;

  Future<void> send(WidgetTester tester, Int32List? pixels) async {
    sink.success(pixels);
    await tester.pump();
  }
}

Future<Covers> start(WidgetTester tester, SongColors colors) async {
  final covers = Covers();
  tester.binding.defaultBinaryMessenger.setMockStreamHandler(channel, covers);
  await colors.setEnabled(true);
  await tester.pump();
  addTearDown(colors.dispose);
  return covers;
}

void main() {
  test(
    'solid red uses tonalSpot, grey is monochrome, empty has no seed',
    () async {
      final seed = (await SongColors().extract(red))!;
      expect(seed.variant, DynamicSchemeVariant.tonalSpot);
      final hue = HSVColor.fromColor(seed.color).hue;
      expect(hue, anyOf(lessThan(5), greaterThan(355)));
      expect(await songSeedFromPixels(Int32List.fromList([0xffbbbbbb])), (
        color: const Color(0xff808080),
        variant: DynamicSchemeVariant.monochrome,
      ));
      expect(await songSeedFromPixels(Int32List(0)), isNull);
    },
  );

  test('saturated covers keep primary container tone and contrast', () async {
    for (final argb in [0xffff0000, 0xff00ff00, 0xff0000ff, 0xffffff00]) {
      final pixels = Int32List.fromList(List.filled(64, argb));
      final seed = (await songSeedFromPixels(pixels))!;
      for (final brightness in Brightness.values) {
        final scheme = ColorScheme.fromSeed(
          seedColor: seed.color,
          dynamicSchemeVariant: seed.variant,
          brightness: brightness,
        );
        final tone = Hct.fromInt(scheme.primaryContainer.toARGB32()).tone;
        final foreground = Hct.fromInt(
          scheme.onPrimaryContainer.toARGB32(),
        ).tone;
        final reason = '${seed.color} in $brightness';
        expect(
          tone,
          closeTo(brightness == Brightness.dark ? 30 : 90, 1.5),
          reason: reason,
        );
        expect(
          Contrast.ratioOfTones(foreground, tone),
          greaterThanOrEqualTo(4.5),
          reason: reason,
        );
      }
    }
  });

  testWidgets('quick skips publish only the final cover', (tester) async {
    final colors = SongColors(supported: true, extract: songSeedFromPixels);
    final covers = await start(tester, colors);
    var changes = 0;
    colors.seed.addListener(() => changes++);
    await covers.send(tester, red);
    await tester.pump(const Duration(milliseconds: 400));
    await covers.send(tester, blue);
    await tester.pump(const Duration(milliseconds: 499));
    expect(changes, 0);
    await tester.pump(const Duration(milliseconds: 1));
    expect(changes, 1);
    expect(colors.seed.value, await songSeedFromPixels(blue));
  });

  testWidgets('late art avoids a reset, closing clears after 1500 ms', (
    tester,
  ) async {
    final colors = SongColors(supported: true, extract: songSeedFromPixels);
    final covers = await start(tester, colors);
    await covers.send(tester, red);
    await tester.pump(delay);
    final changes = <SongSeed?>[];
    colors.seed.addListener(() => changes.add(colors.seed.value));
    await covers.send(tester, null);
    await tester.pump(const Duration(milliseconds: 1499));
    await covers.send(tester, blue);
    await tester.pump(delay);
    expect(changes, [await songSeedFromPixels(blue)]);
    await covers.send(tester, null);
    await tester.pump(const Duration(milliseconds: 1499));
    expect(colors.seed.value, isNotNull);
    await tester.pump(const Duration(milliseconds: 1));
    expect(colors.seed.value, isNull);
  });

  testWidgets('stream errors restore normal colors', (tester) async {
    final colors = SongColors(supported: true, extract: songSeedFromPixels);
    final covers = await start(tester, colors);
    await covers.send(tester, red);
    await tester.pump(delay);
    expect(colors.seed.value, isNotNull);
    covers.sink.error(code: 'revoked');
    await tester.pump();
    await tester.pump(grace);
    expect(colors.seed.value, isNull);
  });

  testWidgets('disable cancels pending art immediately', (tester) async {
    final colors = SongColors(supported: true, extract: songSeedFromPixels);
    final covers = await start(tester, colors);
    await covers.send(tester, red);
    await colors.setEnabled(false);
    await tester.pump();
    await tester.pump(delay);
    expect(colors.seed.value, isNull);
    expect(covers.cancels, 1);
  });

  testWidgets('a newer event and disabling invalidate in-flight results', (
    tester,
  ) async {
    final first = Completer<SongSeed?>();
    final second = Completer<SongSeed?>();
    final queue = [first, second];
    final colors = SongColors(
      supported: true,
      extract: (_) => queue.removeAt(0).future,
    );
    final covers = await start(tester, colors);
    await covers.send(tester, red);
    await tester.pump(delay);
    await covers.send(tester, blue);
    first.complete(await songSeedFromPixels(red));
    await tester.pump(delay);
    expect(queue, isEmpty);
    expect(colors.seed.value, isNull);
    await colors.setEnabled(false);
    await tester.pump();
    second.complete(await songSeedFromPixels(blue));
    await tester.pump();
    expect(colors.seed.value, isNull);
  });

  testWidgets('pause retains seed, resume listens again and sees lost access', (
    tester,
  ) async {
    final colors = SongColors(supported: true, extract: songSeedFromPixels);
    final covers = await start(tester, colors);
    await covers.send(tester, blue);
    await tester.pump(delay);
    colors.didChangeAppLifecycleState(AppLifecycleState.paused);
    await tester.pump();
    expect(covers.cancels, 1);
    expect(colors.seed.value, await songSeedFromPixels(blue));
    colors.didChangeAppLifecycleState(AppLifecycleState.resumed);
    await tester.pump();
    expect(covers.listens, 2);
    await covers.send(tester, null);
    await tester.pump(grace);
    expect(colors.seed.value, isNull);
  });

  testWidgets(
    'song temporarily overrides Dracula and leaves the saved palette intact',
    (tester) async {
      const saved = Color(0xff345678);
      SharedPreferences.setMockInitialValues({
        'xyz.extera.next.colorSchemeSeed': saved.toARGB32(),
        'xyz.extera.next.schemeVariant': DynamicSchemeVariant.vibrant.index,
      });
      await AppSettings.init(loadWebConfigFile: false);
      final key = GlobalKey<ThemeController>();
      SongSeed? shown;
      late bool showDracula;
      late bool songActive;
      await tester.pumpWidget(
        ThemeBuilder(
          key: key,
          builder: (ctx, mode, color, variant, black, emoji, dracula, song) {
            songActive = song;
            showDracula = dracula;
            if (color != null) shown = (color: color, variant: variant);
            return const SizedBox();
          },
        ),
      );
      await tester.pumpAndSettle();
      final controller = key.currentState!;
      final original = (color: saved, variant: DynamicSchemeVariant.vibrant);
      expect(shown, original);
      expect(songActive, isFalse);
      await controller.setDracula(true);
      await tester.pump();
      expect(showDracula, isTrue);
      final song = await songSeedFromPixels(red);
      controller.songColors.seed.value = song;
      await tester.pump();
      expect(shown, song);
      expect(songActive, isTrue);
      expect(controller.primaryColor, saved);
      expect(controller.variant, original.variant);
      expect(showDracula, isFalse);
      controller.songColors.seed.value = null;
      await tester.pump();
      expect(shown, original);
      expect(songActive, isFalse);
      expect(showDracula, isTrue);
      final prefs = await SharedPreferences.getInstance();
      await prefs.setBool(AppSettings.songColors.key, true);
      await controller.setPrimaryColor(Colors.blue);
      expect(controller.dracula, isFalse);
      expect(prefs.getBool(AppSettings.dracula.key), isFalse);
      expect(prefs.getBool(AppSettings.songColors.key), isTrue);
    },
  );
}
