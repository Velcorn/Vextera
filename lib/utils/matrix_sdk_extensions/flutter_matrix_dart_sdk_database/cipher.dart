import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:matrix/matrix.dart';

import 'package:extera_next/config/app_settings.dart';
import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/utils/client_manager.dart';

const _passwordStorageKey = 'database_password';

const _readRetryDelays = [
  Duration(milliseconds: 500),
  Duration(seconds: 1),
  Duration(seconds: 2),
  Duration(seconds: 4),
];

/// Thrown when an encrypted database exists but its key can not be read from
/// the secure storage, e.g. because the keyring is locked or not yet running.
/// The database must not be deleted or re-keyed in this case.
class DatabaseKeyUnavailableException implements Exception {
  final Object? cause;

  const DatabaseKeyUnavailableException([this.cause]);

  @override
  String toString() => 'DatabaseKeyUnavailableException: $cause';
}

/// Set once an encrypted database was found without its key. Generating a new
/// key afterwards could replace a key that is only temporarily invisible.
bool _keyMissingForEncryptedDatabase = false;

/// Serializes cipher access, as every client opens its database in parallel
/// and concurrent read-then-write could otherwise generate different keys.
Future<void> _cipherLock = Future.value();

Future<String?> getDatabaseCipher({
  required bool databaseIsEncrypted,
  required Future<bool> Function(String) isClientDatabaseEncrypted,
}) {
  final result = _cipherLock.then(
    (_) => _getDatabaseCipher(
      databaseIsEncrypted: databaseIsEncrypted,
      isClientDatabaseEncrypted: isClientDatabaseEncrypted,
    ),
  );
  _cipherLock = result.then<void>((_) {}, onError: (_) {});
  return result;
}

Future<String?> _getDatabaseCipher({
  required bool databaseIsEncrypted,
  required Future<bool> Function(String) isClientDatabaseEncrypted,
}) async {
  const secureStorage = FlutterSecureStorage();

  final String? storedPassword;
  try {
    storedPassword = await _readWithRetry(secureStorage);
  } on MissingPluginException catch (e) {
    if (databaseIsEncrypted) {
      _keyMissingForEncryptedDatabase = true;
      throw DatabaseKeyUnavailableException(e);
    }
    Logs().w('Database encryption is not supported on this platform', e);
    _sendNoEncryptionWarning(e);
    return null;
  } catch (e, s) {
    // Never delete or overwrite the stored key here: a locked or not yet
    // started keyring would otherwise make the existing database unreadable.
    if (databaseIsEncrypted) {
      _keyMissingForEncryptedDatabase = true;
      throw DatabaseKeyUnavailableException(e);
    }
    Logs().w('Unable to init database encryption', e, s);
    _sendNoEncryptionWarning(e);
    return null;
  }

  if (storedPassword != null) {
    return storedPassword;
  }

  if (databaseIsEncrypted) {
    _keyMissingForEncryptedDatabase = true;
    throw const DatabaseKeyUnavailableException(
      'Secure storage returned no key for an encrypted database',
    );
  }

  await ensureCanGenerateDatabaseKey(isClientDatabaseEncrypted);

  try {
    final newPassword = _generatePassword();
    await secureStorage.write(key: _passwordStorageKey, value: newPassword);
    final password = await secureStorage.read(key: _passwordStorageKey);
    if (password != newPassword) throw MissingPluginException();
    return password;
  } catch (e, s) {
    Logs().w('Unable to init database encryption', e, s);
    _sendNoEncryptionWarning(e);
    return null;
  }
}

@visibleForTesting
Future<void> ensureCanGenerateDatabaseKey(
  Future<bool> Function(String) isClientDatabaseEncrypted,
) async {
  if (_keyMissingForEncryptedDatabase) {
    throw const DatabaseKeyUnavailableException(
      'Refusing to create a new key while another database misses its key',
    );
  }

  try {
    final names = AppSettings.store.getStringList(
      ClientManager.clientNamespace,
    );
    for (final name in names ?? const <String>[]) {
      if (await isClientDatabaseEncrypted(name)) {
        throw const DatabaseKeyUnavailableException(
          'Another stored client has an encrypted database',
        );
      }
    }
  } on DatabaseKeyUnavailableException {
    rethrow;
  } catch (e) {
    throw DatabaseKeyUnavailableException(e);
  }
}

Future<String?> _readWithRetry(FlutterSecureStorage secureStorage) async {
  for (final delay in _readRetryDelays) {
    try {
      return await secureStorage.read(key: _passwordStorageKey);
    } on MissingPluginException {
      rethrow;
    } on PlatformException catch (e) {
      Logs().w('Unable to read database key, retrying in $delay', e);
      await Future.delayed(delay);
    }
  }
  return await secureStorage.read(key: _passwordStorageKey);
}

String _generatePassword() {
  final rng = Random.secure();
  final list = Uint8List(32);
  list.setAll(0, Iterable.generate(list.length, (i) => rng.nextInt(256)));
  return base64UrlEncode(list);
}

void _sendNoEncryptionWarning(Object exception) async {
  final isStored = AppSettings.noEncryptionWarningShown.value;

  if (isStored == true) return;

  final l10n = await lookupL10n(PlatformDispatcher.instance.locale);
  ClientManager.sendInitNotification(
    l10n.noDatabaseEncryption,
    exception.toString(),
  );

  await AppSettings.noEncryptionWarningShown.setItem(true);
}
