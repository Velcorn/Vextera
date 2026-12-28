import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/utils/font_fallback.dart';
import 'package:extera_next/utils/launcher_icon.dart';
import 'package:extera_next/utils/song_colors.dart';
import 'package:extera_next/widgets/fluffy_chat_app.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  tearDown(() => LauncherIcon.minimal.value = false);
  testWidgets('launcher reads and switches aliases only on supported devices', (
    tester,
  ) async {
    const channel = MethodChannel('xyz.extera.next/launcher_icon');
    addTearDown(() => LauncherIcon.debugSupported = null);
    final calls = <String>[];
    var icon = 'default';
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      if (call.method == 'set') icon = call.arguments['icon'] as String;
      return call.method == 'get' ? icon : null;
    });
    LauncherIcon.debugSupported = false;
    await LauncherIcon.setMinimal(true);
    expect(await LauncherIcon.isMinimal(), isFalse);
    expect(calls, isEmpty);
    LauncherIcon.debugSupported = true;
    await LauncherIcon.setMinimal(true);
    expect(LauncherIcon.minimal.value, isTrue);
    LauncherIcon.minimal.value = false;
    expect(await LauncherIcon.isMinimal(), isTrue);
    expect(LauncherIcon.minimal.value, isTrue);
    await LauncherIcon.setMinimal(false);
    expect(LauncherIcon.minimal.value, isFalse);
    expect(icon, 'default');
    expect(calls, ['set', 'get', 'set']);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'failed'),
    );
    LauncherIcon.minimal.value = true;
    expect(await LauncherIcon.isMinimal(), isFalse);
    expect(LauncherIcon.minimal.value, isTrue);
    await LauncherIcon.setMinimal(false);
    expect(LauncherIcon.minimal.value, isTrue);
  });
  testWidgets('song access fails closed and opens native settings', (
    tester,
  ) async {
    const channel = MethodChannel('xyz.extera.next/song_colors');
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'failed'),
    );
    expect(await SongColors.hasAccess(), isFalse);
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return call.method == 'hasAccess' ? true : null;
    });
    expect(await SongColors.hasAccess(), isTrue);
    await SongColors.openAccessSettings();
    expect(calls, ['hasAccess', 'openAccessSettings']);
  });
  test('system font is only requested on android', () async {
    const channel = MethodChannel('android_system_font');
    addTearDown(() => messenger.setMockMethodCallHandler(channel, null));
    final calls = <String>[];
    messenger.setMockMethodCallHandler(channel, (call) async {
      calls.add(call.method);
      return null;
    });
    SharedPreferences.setMockInitialValues({});
    final app = FluffyChatApp(
      clients: const [],
      store: await SharedPreferences.getInstance(),
    );
    await (app.createState() as dynamic).initPlatformState();
    expect(calls, isEmpty);
  });
  test('font fallbacks preserve priority and skip empty entries', () {
    expect(FontFallback.of(''), isEmpty);
    expect(FontFallback.of('A,,B,', twemoji: true), [
      'Twemoji Mozilla',
      'A',
      'B',
    ]);
  });
}
