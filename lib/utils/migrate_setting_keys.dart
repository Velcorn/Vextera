import 'package:shared_preferences/shared_preferences.dart';

Future<void> migrateSettingKeys(SharedPreferences store, String prefix) async {
  const legacy = 'xyz.extera.';
  const next = 'xyz.extera.next.';
  if (prefix == legacy || prefix == next) return;

  for (final key in store.getKeys()) {
    if (!key.startsWith(legacy)) continue;
    final oldPrefix = key.startsWith(next) ? next : legacy;
    final target = prefix + key.substring(oldPrefix.length);
    if (store.containsKey(target)) continue;

    final written = switch (store.get(key)) {
      final bool value => await store.setBool(target, value),
      final int value => await store.setInt(target, value),
      final double value => await store.setDouble(target, value),
      final String value => await store.setString(target, value),
      final List<String> value => await store.setStringList(target, value),
      _ => false,
    };
    if (written) await store.remove(key);
  }
}
