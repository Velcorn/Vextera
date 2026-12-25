import 'package:flutter/services.dart';
import 'package:flutter/widgets.dart';

import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';
import 'package:image_picker_android/image_picker_android.dart';
import 'package:image_picker_platform_interface/image_picker_platform_interface.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/utils/file_selector.dart';
import 'package:extera_next/utils/platform_infos.dart';
import 'package:extera_next/widgets/app_lock.dart';
import 'package:extera_next/widgets/future_loading_dialog.dart';

const _channel = MethodChannel('xyz.extera.next/gallery_picker');

typedef GalleryApp = ({String package, String label, Uint8List icon});

Future<List<GalleryApp>> listGalleryApps() async {
  final apps = await _channel.invokeListMethod<Map<Object?, Object?>>('list');
  return [
    for (final app in apps!)
      (
        package: app['package'] as String,
        label: app['label'] as String,
        icon: app['icon'] as Uint8List,
      ),
  ];
}

Future<List<XFile>> pickGalleryMedia() async {
  final choice = AppSettings.galleryApp.value;
  if (choice == 'system') return _pickSystemMedia();
  try {
    final files = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'pick',
      {'package': choice == 'auto' ? 'org.fossify.gallery' : choice},
    );
    return [
      for (final file in files!)
        XFile(
          file['path'] as String,
          name: file['name'] as String,
          mimeType: file['mimeType'] as String?,
        ),
    ];
  } on PlatformException catch (error) {
    if (error.code != 'unavailable') rethrow;
  } on MissingPluginException {
    // Older Android builds may lack the gallery channel.
  }

  return _pickSystemMedia();
}

Future<List<XFile>> _pickSystemMedia() {
  final platform = ImagePickerPlatform.instance;
  if (platform is ImagePickerAndroid) platform.useAndroidPhotoPicker = true;
  return ImagePicker().pickMultipleMedia();
}

Future<List<XFile>> selectMedia(BuildContext context) async {
  if (!PlatformInfos.isAndroid) {
    return selectFiles(context, type: FileType.media);
  }

  final result = await AppLock.of(context).pauseWhile(
    showFutureLoadingDialog(context: context, future: pickGalleryMedia),
  );
  return result.result ?? [];
}
