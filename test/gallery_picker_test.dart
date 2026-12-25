import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/settings_chat/gallery_app_tile.dart';
import 'package:extera_next/utils/gallery_picker.dart';

class _Backup extends ImagePickerPlatform {
  int calls = 0;

  @override
  Future<List<XFile>> getMedia({required MediaOptions options}) async {
    calls++;
    expect(options.allowMultiple, isTrue);
    return [XFile('/backup.jpg')];
  }
}

void main() {
  final messenger =
      TestWidgetsFlutterBinding.ensureInitialized().defaultBinaryMessenger;
  const channel = MethodChannel('xyz.extera.next/gallery_picker');
  final original = ImagePickerPlatform.instance;
  late _Backup backup;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    await AppSettings.init(loadWebConfigFile: false);
    await AppSettings.store.remove(AppSettings.galleryApp.key);
    backup = _Backup();
    ImagePickerPlatform.instance = backup;
  });

  tearDown(() {
    messenger.setMockMethodCallHandler(channel, null);
    ImagePickerPlatform.instance = original;
  });

  test('maps gallery files in order', () async {
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pick');
      expect(call.arguments, {'package': 'org.fossify.gallery'});
      return [
        {'path': '/a.jpg', 'name': 'a.jpg', 'mimeType': 'image/jpeg'},
        {'path': '/b.mp4', 'name': 'b.mp4', 'mimeType': 'video/mp4'},
      ];
    });
    final files = await pickGalleryMedia();
    expect(files.map((file) => file.path), ['/a.jpg', '/b.mp4']);
    expect(files.first.name, 'a.jpg');
    expect(files.last.mimeType, 'video/mp4');
    expect(backup.calls, 0);
  });

  test('system skips the gallery channel', () async {
    await AppSettings.galleryApp.setItem('system');
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => fail('Unexpected gallery call'),
    );
    expect((await pickGalleryMedia()).single.path, '/backup.jpg');
    expect(backup.calls, 1);
  });

  test('selected package receives the pick request', () async {
    await AppSettings.galleryApp.setItem('example.gallery');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'pick');
      expect(call.arguments, {'package': 'example.gallery'});
      return [];
    });
    expect(await pickGalleryMedia(), isEmpty);
    expect(backup.calls, 0);
  });

  testWidgets('dialog lists apps and saves the selected package', (
    tester,
  ) async {
    await AppSettings.galleryApp.setItem('missing.gallery');
    messenger.setMockMethodCallHandler(channel, (call) async {
      expect(call.method, 'list');
      return [
        for (final label in ['Albums', 'Photos'])
          {
            'package': 'example.${label.toLowerCase()}',
            'label': label,
            'icon': base64Decode(
              'iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII=',
            ),
          },
      ];
    });
    await tester.pumpWidget(
      const MaterialApp(
        localizationsDelegates: L10n.localizationsDelegates,
        supportedLocales: L10n.supportedLocales,
        locale: Locale('en'),
        home: Scaffold(body: GalleryAppTile()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('missing.gallery'), findsOneWidget);
    await tester.tap(find.text('Gallery app'));
    await tester.pumpAndSettle();
    expect(find.text('Automatic'), findsOneWidget);
    expect(find.text('Android photo picker'), findsOneWidget);
    expect(find.text('Albums'), findsOneWidget);
    expect(find.byType(Image), findsNWidgets(2));
    await tester.tap(find.text('Photos'));
    await tester.pumpAndSettle();
    expect(AppSettings.galleryApp.value, 'example.photos');
    expect(find.byType(SimpleDialog), findsNothing);
    expect(find.text('Photos'), findsOneWidget);
  });

  test('uninstalled gallery uses backup', () async {
    await AppSettings.galleryApp.setItem('missing.gallery');
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'unavailable'),
    );
    expect((await pickGalleryMedia()).single.path, '/backup.jpg');
    expect(backup.calls, 1);
  });

  test('missing channel uses backup', () async {
    expect((await pickGalleryMedia()).single.path, '/backup.jpg');
    expect(backup.calls, 1);
  });

  test('cancel skips backup', () async {
    messenger.setMockMethodCallHandler(channel, (_) async => []);
    expect(await pickGalleryMedia(), isEmpty);
    expect(backup.calls, 0);
  });

  test('copy errors propagate without backup', () async {
    messenger.setMockMethodCallHandler(
      channel,
      (_) async => throw PlatformException(code: 'copy_failed'),
    );
    await expectLater(
      pickGalleryMedia(),
      throwsA(
        isA<PlatformException>().having((e) => e.code, 'code', 'copy_failed'),
      ),
    );
    expect(backup.calls, 0);
  });
}
