import 'package:flutter_test/flutter_test.dart';

import 'package:matrix/matrix.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/utils/client_manager.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/builder.dart';
import 'package:extera_next/utils/matrix_sdk_extensions/flutter_matrix_dart_sdk_database/cipher.dart';

class _Client extends Fake implements Client {
  @override
  final String clientName;
  _Client(this.clientName);

  @override
  bool isLogged() => false;
}

Future<Client> _create(String name, SharedPreferences store) async {
  if (name == 'busy') throw const DatabaseBusyException('locked');
  return _Client(name);
}

void main() {
  test('only stored encrypted accounts block key generation', () async {
    SharedPreferences.setMockInitialValues({
      ClientManager.clientNamespace: ['new', 'encrypted'],
    });
    final store = await AppSettings.init();
    await expectLater(
      ensureCanGenerateDatabaseKey((name) async => name == 'encrypted'),
      throwsA(isA<DatabaseKeyUnavailableException>()),
    );
    await store.setStringList(ClientManager.clientNamespace, ['new']);
    await ensureCanGenerateDatabaseKey((name) async => name == 'encrypted');
  });

  test(
    'background opens keep uninitialized and busy accounts stored',
    () async {
      const names = ['one', 'busy', 'two'];
      SharedPreferences.setMockInitialValues({
        ClientManager.clientNamespace: names,
      });
      final store = await SharedPreferences.getInstance();
      final clients = await ClientManager.getClients(
        store: store,
        initialize: false,
        clientFactory: _create,
      );
      expect(clients.map((client) => client.clientName), ['one', 'two']);
      expect(store.getStringList(ClientManager.clientNamespace), names);
    },
  );

  test('a busy database alone fails without removing the account', () async {
    SharedPreferences.setMockInitialValues({
      ClientManager.clientNamespace: ['busy'],
    });
    final store = await SharedPreferences.getInstance();
    await expectLater(
      ClientManager.getClients(
        store: store,
        initialize: false,
        clientFactory: _create,
      ),
      throwsA(isA<DatabaseKeyUnavailableException>()),
    );
    expect(store.getStringList(ClientManager.clientNamespace), ['busy']);
  });
}
