import 'dart:async';
import 'dart:typed_data';

import 'package:material_ui/material_ui.dart';
import 'package:flutter/foundation.dart' show compute;
import 'package:flutter/services.dart';
import 'package:material_color_utilities/material_color_utilities.dart';

import 'package:extera_next/utils/platform_infos.dart';

typedef SongSeed = ({Color color, DynamicSchemeVariant variant});

Future<SongSeed?> songSeedFromPixels(Int32List pixels) async {
  if (pixels.isEmpty) return null;
  final result = await QuantizerCelebi().quantize(pixels, 128);
  final argb = Score.score(result.colorToCount, fallbackColorARGB: 0).first;
  return argb == 0
      ? (
          color: const Color(0xff808080),
          variant: DynamicSchemeVariant.monochrome,
        )
      : (color: Color(argb), variant: DynamicSchemeVariant.tonalSpot);
}

Future<SongSeed?> _computeSongSeed(Int32List pixels) =>
    compute(songSeedFromPixels, pixels);

class SongColors with WidgetsBindingObserver {
  static const _methods = MethodChannel('xyz.extera.next/song_colors');
  static const _covers = EventChannel('xyz.extera.next/song_colors/covers');
  static bool get isSupported => PlatformInfos.isAndroid;

  static Future<bool> hasAccess() async {
    try {
      return await _methods.invokeMethod<bool>('hasAccess') ?? false;
    } catch (_) {
      return false;
    }
  }

  static Future<void> openAccessSettings() =>
      _methods.invokeMethod<void>('openAccessSettings');

  SongColors({bool? supported, this.extract = _computeSongSeed})
    : _supported = supported ?? isSupported;

  final bool _supported;
  final Future<SongSeed?> Function(Int32List) extract;
  final seed = ValueNotifier<SongSeed?>(null);
  StreamSubscription<dynamic>? _subscription;
  Timer? _timer;
  int _generation = 0;
  bool _enabled = false;

  Future<void> setEnabled(bool enabled) async {
    if (!_supported || enabled == _enabled) return;
    _enabled = enabled;
    if (enabled) {
      WidgetsBinding.instance.addObserver(this);
      _listen();
    } else {
      WidgetsBinding.instance.removeObserver(this);
      seed.value = null;
      _stop();
    }
  }

  void _listen() {
    _subscription ??= _covers.receiveBroadcastStream().listen(
      (event) => _schedule(event as Int32List?),
      onError: (Object _) => _schedule(null),
    );
  }

  void _schedule(Int32List? pixels) {
    final generation = ++_generation;
    _timer?.cancel();
    _timer = Timer(
      Duration(milliseconds: pixels == null ? 1500 : 500),
      () async {
        final next = pixels == null ? null : await extract(pixels);
        if (generation == _generation) seed.value = next;
      },
    );
  }

  void _stop() {
    _generation++;
    _timer?.cancel();
    unawaited(_subscription?.cancel());
    _subscription = null;
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (!_enabled) return;
    if (state == AppLifecycleState.paused) _stop();
    if (state == AppLifecycleState.resumed) _listen();
  }

  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    seed.dispose();
  }
}
