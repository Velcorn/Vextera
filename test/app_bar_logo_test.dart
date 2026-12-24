import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/utils/launcher_icon.dart';
import 'package:extera_next/widgets/app_bar_logo.dart';

const _capture = bool.fromEnvironment('VEXTERA_CAPTURE_SCREENSHOTS');
const _key = ValueKey('logo-header');

class _BrandingBundle extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async {
    if (key != 'assets/logo.png' && key != 'assets/logo_transparent.png') {
      return rootBundle.load(key);
    }
    return ByteData.sublistView(
      File(key.replaceFirst('assets/', 'branding/')).readAsBytesSync(),
    );
  }
}

Future<void> _saveScreenshot(WidgetTester tester, String suffix) async {
  final boundary = tester.renderObject<RenderRepaintBoundary>(find.byKey(_key));
  await tester.runAsync(() async {
    final image = await boundary.toImage(
      pixelRatio: tester.view.devicePixelRatio,
    );
    try {
      final data = (await image.toByteData(format: ui.ImageByteFormat.png))!;
      final output = File('.screens/logo_header$suffix.png');
      await output.parent.create(recursive: true);
      await output.writeAsBytes(data.buffer.asUint8List());
    } finally {
      image.dispose();
    }
  });
}

String _assetName(Image image) =>
    ((image.image as ResizeImage).imageProvider as AssetImage).assetName;

void main() {
  tearDown(() => LauncherIcon.minimal.value = false);
  testWidgets('app bar logo uses the app name and scales decoding for DPR', (
    tester,
  ) async {
    tester.view.devicePixelRatio = 2.5;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: AppBarLogo())),
    );
    final finder = find.byType(Image);
    final image = tester.widget<Image>(finder);
    expect(tester.getSize(finder), const Size.square(32));
    expect(image.semanticLabel, AppConfig.applicationName);
    expect(image.filterQuality, FilterQuality.medium);
    final provider = image.image as ResizeImage;
    expect(provider.width, 80);
    expect(_assetName(image), 'assets/logo.png');
    expect(image.color, isNull);
  });

  testWidgets('logo switches live to a tinted minimal icon and back', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(home: Center(child: AppBarLogo())),
    );
    final finder = find.byType(Image);
    LauncherIcon.minimal.value = true;
    await tester.pump();
    final image = tester.widget<Image>(finder);
    expect(_assetName(image), 'assets/logo_transparent.png');
    expect(tester.getSize(finder), const Size.square(32));
    expect(image.fit, BoxFit.contain);
    expect(image.color, Theme.of(tester.element(finder)).colorScheme.onSurface);
    LauncherIcon.minimal.value = false;
    await tester.pump();
    final restored = tester.widget<Image>(finder);
    expect(_assetName(restored), 'assets/logo.png');
    expect(restored.color, isNull);
  });

  if (_capture) {
    for (final (suffix, minimal, theme) in [
      ('', false, ThemeData.dark()),
      ('_minimal', true, ThemeData.dark()),
      ('_minimal_light', true, ThemeData.light()),
    ]) {
      testWidgets('capture logo_header$suffix', (tester) async {
        LauncherIcon.minimal.value = minimal;
        await (FontLoader(
          'MaterialIcons',
        )..addFont(rootBundle.load('fonts/MaterialIcons-Regular.otf'))).load();
        tester.view.devicePixelRatio = 3;
        tester.view.physicalSize = const Size(390, 56) * 3;
        addTearDown(tester.view.reset);
        await tester.pumpWidget(
          MaterialApp(
            debugShowCheckedModeBanner: false,
            theme: theme,
            home: DefaultAssetBundle(
              bundle: _BrandingBundle(),
              child: const RepaintBoundary(
                key: _key,
                child: Material(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: 16),
                    child: Row(
                      children: [AppBarLogo(), Spacer(), Icon(Icons.search)],
                    ),
                  ),
                ),
              ),
            ),
          ),
        );
        final logo = find.byType(Image);
        await tester.runAsync(
          () => precacheImage(
            tester.widget<Image>(logo).image,
            tester.element(logo),
          ),
        );
        await tester.pumpAndSettle();
        await _saveScreenshot(tester, suffix);
      });
    }
  }
}
