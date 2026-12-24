import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:extera_next/utils/font_fallback.dart';
import 'package:extera_next/utils/launcher_icon.dart';
import 'package:extera_next/utils/song_colors.dart';

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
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
    expect(await LauncherIcon.isMinimal(), isTrue);
    await LauncherIcon.setMinimal(false);
    expect(icon, 'default');
    expect(calls, ['set', 'get', 'set']);
    messenger.setMockMethodCallHandler(
      channel,
      (call) async => throw PlatformException(code: 'failed'),
    );
    expect(await LauncherIcon.isMinimal(), isFalse);
    await LauncherIcon.setMinimal(true);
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
  test('font fallbacks preserve priority and skip empty entries', () {
    expect(FontFallback.of(''), isEmpty);
    expect(FontFallback.of('A,,B,', twemoji: true), [
      'Twemoji Mozilla',
      'A',
      'B',
    ]);
  });
}
