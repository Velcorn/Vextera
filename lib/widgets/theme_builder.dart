import 'package:collection/collection.dart';
import 'package:dynamic_color/dynamic_color.dart';
import 'package:material_ui/material_ui.dart';
import 'package:provider/provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/utils/color_value.dart';
import 'package:extera_next/utils/song_colors.dart';

class ThemeBuilder extends StatefulWidget {
  final Widget Function(
    BuildContext context,
    ThemeMode themeMode,
    Color? primaryColor,
    DynamicSchemeVariant schemeVariant,
    bool pureBlack,
    bool twemoji,
    bool dracula,
    bool song,
  )
  builder;

  final String themeModeSettingsKey;
  final String primaryColorSettingsKey;
  final String pureBlackSettingsKey;
  final String twemojiSettingsKey;
  final String schemeVariantSettingsKey;
  final String draculaSettingsKey;

  const ThemeBuilder({
    required this.builder,
    this.themeModeSettingsKey = 'xyz.extera.next.themeMode',
    this.primaryColorSettingsKey = 'xyz.extera.next.colorSchemeSeed',
    this.pureBlackSettingsKey = 'xyz.extera.next.pureBlack',
    this.twemojiSettingsKey = 'xyz.extera.next.twemojiFont',
    this.schemeVariantSettingsKey = 'xyz.extera.next.schemeVariant',
    this.draculaSettingsKey = 'xyz.extera.next.dracula',
    super.key,
  });

  @override
  State<ThemeBuilder> createState() => ThemeController();
}

class ThemeController extends State<ThemeBuilder> {
  final songColors = SongColors();

  Future<void> setSongColors(bool enabled) async {
    await songColors.setEnabled(enabled);
    await AppSettings.songColors.setItem(enabled);
  }

  @override
  void dispose() {
    songColors.dispose();
    super.dispose();
  }

  SharedPreferences? _sharedPreferences;
  ThemeMode? _themeMode;
  Color? _primaryColor;
  bool? _pureBlack;
  bool? _twemoji;
  bool? _dracula;
  DynamicSchemeVariant? _variant;

  ThemeMode get themeMode => _themeMode ?? ThemeMode.system;

  Color? get primaryColor => _primaryColor;

  bool get pureBlack => _pureBlack ?? false;

  bool get twemoji => _twemoji ?? false;

  bool get dracula => _dracula ?? false;

  DynamicSchemeVariant get variant =>
      _variant ?? DynamicSchemeVariant.tonalSpot;

  static ThemeController of(BuildContext context) =>
      Provider.of<ThemeController>(context, listen: false);

  void _loadData(_) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();

    if (!mounted) return;
    await songColors.setEnabled(
      preferences.getBool(AppSettings.songColors.key) ?? false,
    );
    if (!mounted) return;
    final rawThemeMode = preferences.getString(widget.themeModeSettingsKey);
    final rawColor = preferences.getInt(widget.primaryColorSettingsKey);
    final rawPureBlack = preferences.getBool(widget.pureBlackSettingsKey);
    final rawTwemoji = preferences.getBool(widget.twemojiSettingsKey);
    final rawDracula = preferences.getBool(widget.draculaSettingsKey);
    final rawVariant =
        preferences.getInt(widget.schemeVariantSettingsKey) ??
        DynamicSchemeVariant.values.indexOf(.tonalSpot);

    setState(() {
      _themeMode = ThemeMode.values.singleWhereOrNull(
        (value) => value.name == rawThemeMode,
      );
      _primaryColor = rawColor == null ? null : Color(rawColor);
      _pureBlack = rawPureBlack;
      _twemoji = rawTwemoji;
      _dracula = rawDracula;
      _variant = .values[rawVariant];
    });
  }

  Future<void> setThemeMode(ThemeMode newThemeMode) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();
    await preferences.setString(widget.themeModeSettingsKey, newThemeMode.name);
    setState(() {
      _themeMode = newThemeMode;
    });
  }

  Future<void> setPrimaryColor(Color? newPrimaryColor) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();
    if (newPrimaryColor == null) {
      await preferences.remove(widget.primaryColorSettingsKey);
    } else {
      await preferences.setInt(
        widget.primaryColorSettingsKey,
        newPrimaryColor.hexValue,
      );
    }
    await preferences.setBool(widget.draculaSettingsKey, false);
    setState(() {
      _dracula = false;
      _primaryColor = newPrimaryColor;
    });
  }

  Future<void> setSchemeVariant(DynamicSchemeVariant? newVariant) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();
    if (newVariant == null) {
      await preferences.remove(widget.schemeVariantSettingsKey);
    } else {
      await preferences.setInt(
        widget.schemeVariantSettingsKey,
        DynamicSchemeVariant.values.indexOf(newVariant),
      );
    }
    setState(() {
      _variant = newVariant;
    });
  }

  Future<void> setPureBlack(bool newPureBlack) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();
    await preferences.setBool(widget.pureBlackSettingsKey, newPureBlack);
    setState(() {
      _pureBlack = newPureBlack;
    });
  }

  Future<void> setDracula(bool newDracula) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();
    await preferences.setBool(widget.draculaSettingsKey, newDracula);
    setState(() {
      _dracula = newDracula;
    });
  }

  Future<void> setTwemoji(bool newTwemoji) async {
    final preferences = _sharedPreferences ??=
        await SharedPreferences.getInstance();
    await preferences.setBool(widget.twemojiSettingsKey, newTwemoji);
    setState(() {
      _twemoji = newTwemoji;
    });
  }

  @override
  void initState() {
    WidgetsBinding.instance.addPostFrameCallback(_loadData);
    super.initState();
  }

  @override
  Widget build(BuildContext context) {
    return Provider(
      create: (_) => this,
      child: DynamicColorBuilder(
        builder: (light, _) => ValueListenableBuilder<SongSeed?>(
          valueListenable: songColors.seed,
          builder: (context, song, _) => widget.builder(
            context,
            themeMode,
            song?.color ?? primaryColor ?? light?.primary,
            song?.variant ?? variant,
            pureBlack,
            twemoji,
            song == null && dracula,
            song != null,
          ),
        ),
      ),
    );
  }
}
