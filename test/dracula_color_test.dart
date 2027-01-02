import 'dart:io';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:matrix/matrix.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_config.dart';
import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/config/dracula_theme.dart';
import 'package:extera_next/config/themes.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/generated/l10n/l10n_en.dart';
import 'package:extera_next/pages/settings_style/color_label.dart';
import 'package:extera_next/pages/settings_style/settings_style.dart';
import 'package:extera_next/widgets/matrix.dart';
import 'package:extera_next/widgets/segmented_button/segmented_button.dart';
import 'package:extera_next/widgets/theme_builder.dart';

class _Database extends Fake implements DatabaseApi {
  @override
  Future<User?> getUser(String userId, Room room) async =>
      User(UserId(userId), room: room, displayName: 'Ana', membership: 'join');
  @override
  Future<CachedPresence?> getPresence(String userId) async =>
      CachedPresence(PresenceType.offline, null, null, false, UserId(userId));
}

class _Client extends Client {
  _Client() : super('colors', database: _Database());
  @override
  UserId get userID => UserId('@ana:example.org');
  @override
  Future<Profile> fetchOwnProfile({
    bool getFromRooms = true,
    bool cache = true,
  }) async => Profile(userId: UserId(userID), displayName: 'Ana');
}

class _Matrix extends Fake implements MatrixState {
  @override
  final client = _Client();
  @override
  String toString({DiagnosticLevel minLevel = DiagnosticLevel.info}) => 'test';
}

class _AndroidStyle extends SettingsStyle {
  const _AndroidStyle();
  @override
  SettingsStyleController createState() => _AndroidStyleController();
}

class _AndroidStyleController extends SettingsStyleController {
  @override
  bool get showSongColors => true;
}

Future<void> loadStyleFonts() async {
  final path =
      '${Platform.environment['FLUTTER_ROOT']}/bin/cache/artifacts/material_fonts';
  for (final family in ['Roboto', 'MaterialIcons']) {
    final file = File(
      '$path/$family-Regular.${family == 'Roboto' ? 'ttf' : 'otf'}',
    );
    await (FontLoader(family)..addFont(
          file.readAsBytes().then((bytes) => ByteData.sublistView(bytes)),
        ))
        .load();
  }
}

const styleBoundary = ValueKey('style boundary');

Future<ThemeController> pumpStyle(
  WidgetTester tester,
  Brightness brightness, {
  bool selected = false,
  bool song = false,
}) async {
  await tester.runAsync(loadStyleFonts);
  tester.view.physicalSize = const Size(412, 915);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  SharedPreferences.setMockInitialValues({
    'xyz.extera.next.themeMode': brightness.name,
    AppSettings.dracula.key: selected,
    AppSettings.songColors.key: song,
  });
  await AppSettings.init(loadWebConfigFile: false);
  await AppSettings.songColors.setItem(song);
  final key = GlobalKey<ThemeController>();
  await tester.pumpWidget(
    RepaintBoundary(
      key: styleBoundary,
      child: Provider<MatrixState>.value(
        value: _Matrix(),
        child: ThemeBuilder(
          key: key,
          builder: (ctx, mode, color, variant, black, emoji, dracula, song) =>
              MaterialApp(
                debugShowCheckedModeBanner: false,
                theme: FluffyThemes.buildTheme(
                  ctx,
                  brightness,
                  color,
                  variant,
                  black,
                  emoji,
                  dracula,
                  song,
                ),
                locale: const Locale('en'),
                localizationsDelegates: L10n.localizationsDelegates,
                supportedLocales: L10n.supportedLocales,
                home: _AndroidStyle(),
              ),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
  return key.currentState!;
}

Color? _segmentBackground(WidgetTester tester, String label) {
  final segment = tester.widget<AnimatedContainer>(
    find.widgetWithText(AnimatedContainer, label),
  );
  return (segment.decoration! as BoxDecoration).color;
}

Future<void> _checkSegments(
  WidgetTester tester,
  ColorScheme scheme,
  Color selected,
) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: ThemeData(colorScheme: scheme),
      home: Scaffold(
        body: ExpressiveSegmentedButton<int>(
          segments: const [
            ExpressiveButtonSegment(value: 0, label: Text('First')),
            ExpressiveButtonSegment(value: 1, label: Text('Second')),
          ],
          selected: 0,
          onSelectionChanged: (_) {},
        ),
      ),
    ),
  );
  expect(_segmentBackground(tester, 'First'), selected);
  expect(_segmentBackground(tester, 'Second'), scheme.surfaceContainerHighest);
  expect(selected, isNot(scheme.surfaceContainerHighest));
}

Future<TestGesture> holdColor(WidgetTester tester, String name) async {
  final ball = find.byTooltip(name);
  await tester.ensureVisible(ball);
  await tester.pumpAndSettle();
  final gesture = await tester.startGesture(tester.getCenter(ball));
  await tester.pump(const Duration(milliseconds: 600));
  await tester.pumpAndSettle();
  expect(find.text(name), findsOneWidget);
  return gesture;
}

void main() {
  test('all color choices have distinct names', () {
    final l10n = L10nEn();
    final colors = [null, AppConfig.chatColor, ...Colors.primaries];
    final names = colors.map((color) => colorName(l10n, color));
    expect(names, everyElement(isNot(startsWith('#'))));
    expect(names.toSet(), hasLength(colors.length));
  });

  for (final name in ['Teal', 'Dracula', 'Vextera purple']) {
    testWidgets('long press centers the $name label', (tester) async {
      await pumpStyle(tester, Brightness.dark);
      final gesture = await holdColor(tester, name);
      final center = tester.getCenter(find.byTooltip(name));
      final label = find.text(name);
      final textCenter = tester.getCenter(label);
      if (name == 'Vextera purple') {
        expect(textCenter.dy, closeTo(center.dy, 1));
        final pill = tester.getRect(
          find.ancestor(of: label, matching: find.byType(DecoratedBox)).first,
        );
        final screen = tester.getRect(find.byKey(styleBoundary));
        expect(pill.left, greaterThanOrEqualTo(screen.left));
        expect(pill.right, lessThanOrEqualTo(screen.right));
      } else {
        expect((textCenter - center).distance, lessThanOrEqualTo(1));
      }
      await gesture.up();
      await tester.pump();
      expect(label, findsOneWidget);
    });
  }

  for (final pureBlack in [false, true]) {
    testWidgets(
      'dark Dracula selects primaryContainer (pureBlack=$pureBlack)',
      (tester) async {
        final scheme = draculaColorScheme(
          brightness: Brightness.dark,
          pureBlack: pureBlack,
        );
        await _checkSegments(tester, scheme, scheme.primaryContainer);
      },
    );
  }
  testWidgets('seed colors select secondaryContainer', (tester) async {
    final scheme = ColorScheme.fromSeed(
      seedColor: Colors.blue,
      brightness: Brightness.dark,
    );
    await _checkSegments(tester, scheme, scheme.secondaryContainer);
  });

  test('Alucard ignores pure black and dark Dracula supports it', () {
    final light = draculaColorScheme(
      brightness: Brightness.light,
      pureBlack: true,
    );
    expect(light.primary, const Color(0xff644ac9));
    expect(light.surface, const Color(0xfffffbeb));
    expect(draculaColorScheme(pureBlack: true).surface, Colors.black);
  });
  testWidgets(
    'Dracula and normal colors are mutually exclusive in light mode',
    (tester) async {
      final controller = await pumpStyle(tester, Brightness.light);
      final circle = find.byTooltip('Dracula');
      final grid = tester.widget<GridView>(find.byType(GridView));
      final item = tester.widget<IndexedSemantics>(
        find
            .ancestor(of: circle, matching: find.byType(IndexedSemantics))
            .first,
      );
      expect(item.index, grid.semanticChildCount! - 1);
      final check = find.descendant(
        of: circle,
        matching: find.byIcon(Icons.check),
      );
      expect(check, findsNothing);
      await tester.tap(circle);
      await tester.pumpAndSettle();
      expect(controller.dracula, isTrue);
      expect(check, findsOneWidget);
      expect(
        Theme.of(tester.element(circle)).colorScheme.primary,
        const Color(0xff644ac9),
      );
      expect(
        find.descendant(
          of: find.byType(GridView),
          matching: find.byIcon(Icons.check),
        ),
        findsOneWidget,
      );
      final palette = find.widgetWithText(
        ListTile,
        L10n.of(tester.element(circle)).colorPalette,
      );
      expect(tester.widget<ListTile>(palette).enabled, isFalse);
      await tester.tap(
        find
            .descendant(
              of: find.byType(GridView),
              matching: find.byType(InkWell),
            )
            .first,
      );
      await tester.pumpAndSettle();
      expect(controller.dracula, isFalse);
      expect(check, findsNothing);
      expect(tester.widget<ListTile>(palette).enabled, isTrue);
    },
  );
}
