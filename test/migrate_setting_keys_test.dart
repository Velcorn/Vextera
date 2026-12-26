import 'package:flutter_test/flutter_test.dart';

import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/utils/migrate_setting_keys.dart';

void main() {
  const old = 'xyz.extera';
  const prefix = 'de.devfin.vextera.';
  const values = <String, Object>{
    'enabled': true,
    'count': 3,
    'scale': 1.5,
    'name': 'Alice',
    'items': <String>['one', 'two'],
  };

  test('moves both prefixes once and preserves preference types', () async {
    SharedPreferences.setMockInitialValues({
      for (final entry in values.entries) '$old.${entry.key}': entry.value,
      '$old.next.themeMode': 'dark',
      'other': false,
    });
    final store = await SharedPreferences.getInstance();
    for (var run = 0; run < 2; run++) {
      await migrateSettingKeys(store, prefix);
      expect(store.getKeys(), {
        for (final key in values.keys) '$prefix$key',
        '${prefix}themeMode',
        'other',
      });
      for (final entry in values.entries) {
        expect(store.get('$prefix${entry.key}'), entry.value);
      }
      expect(store.getString('${prefix}themeMode'), 'dark');
      expect(store.getBool('other'), isFalse);
    }
  });

  test('keeps both values when the destination exists', () async {
    SharedPreferences.setMockInitialValues({'$old.a': 1, '${prefix}a': 2});
    final store = await SharedPreferences.getInstance();
    await migrateSettingKeys(store, prefix);
    expect(store.getInt('${prefix}a'), 2);
    expect(store.getInt('$old.a'), 1);
  });

  test('leaves unbranded preferences alone', () async {
    SharedPreferences.setMockInitialValues({'$old.next.a': 1});
    final store = await SharedPreferences.getInstance();
    await migrateSettingKeys(store, '$old.');
    expect(store.getKeys(), {'$old.next.a'});
  });
}
