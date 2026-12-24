import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:matrix/matrix.dart';

import 'package:extera_next/utils/platform_infos.dart';

/// Switches the Android launcher icon between the activity aliases declared
/// in AndroidManifest.xml.
abstract class LauncherIcon {
  static const _channel = MethodChannel('xyz.extera.next/launcher_icon');

  static final minimal = ValueNotifier<bool>(false);

  @visibleForTesting
  static bool? debugSupported;

  static bool get isSupported => debugSupported ?? PlatformInfos.isAndroid;

  static Future<bool> isMinimal() async {
    if (!isSupported) return false;
    try {
      final icon = await _channel.invokeMethod<String>('get');
      minimal.value = icon == 'minimal';
      return minimal.value;
    } catch (e, s) {
      Logs().w('Unable to read launcher icon', e, s);
      return false;
    }
  }

  static Future<void> setMinimal(bool enabled) async {
    if (!isSupported) return;
    try {
      await _channel.invokeMethod('set', {
        'icon': enabled ? 'minimal' : 'default',
      });
      minimal.value = enabled;
    } catch (e, s) {
      Logs().w('Unable to change launcher icon', e, s);
    }
  }
}
