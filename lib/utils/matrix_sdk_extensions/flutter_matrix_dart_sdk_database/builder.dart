// SPDX-FileCopyrightText: 2019-Present Christian Kußowski
// SPDX-FileCopyrightText: 2019-Present Contributors to FluffyChat
//
// SPDX-License-Identifier: AGPL-3.0-or-later

import 'dart:io';

import 'package:flutter/foundation.dart';

import 'package:matrix/matrix.dart';
import 'package:path/path.dart';
import 'package:path_provider/path_provider.dart';
import 'package:sqflite_common/utils/utils.dart' as sqflite_utils;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:universal_html/html.dart' as html;

import 'package:extera_next/generated/l10n/l10n.dart';
import 'package:extera_next/pages/chat_details/shared_media/shared_media_index.dart';
import 'package:extera_next/utils/client_manager.dart';
import 'package:extera_next/utils/platform_infos.dart';

import 'cipher.dart';

class DatabaseBusyException implements Exception {
  final Object cause;
  const DatabaseBusyException(this.cause);

  @override
  String toString() => 'DatabaseBusyException: $cause';
}

Future<DatabaseApi> flutterMatrixSdkDatabaseBuilder(String clientName) async {
  try {
    return await _constructDatabaseWithRetry(clientName);
  } on DatabaseBusyException {
    rethrow;
  } on DatabaseKeyUnavailableException catch (e, s) {
    // Keep the database file: it is intact and can be opened again as soon as
    // the keyring is unlocked.
    Logs().wtf('Database key unavailable, keeping database file', e, s);
    rethrow;
  } catch (e, s) {
    Logs().wtf('Unable to construct database!', e, s);

    try {
      // Send error notification:
      final l10n = await lookupL10n(PlatformDispatcher.instance.locale);
      ClientManager.sendInitNotification(l10n.initAppError, e.toString());
    } catch (e, s) {
      Logs().e('Unable to send error notification', e, s);
    }

    // Move the database aside instead of deleting it, so that it can still be
    // recovered, e.g. when it failed to open because of a wrong key.
    if (!kIsWeb) await _moveDatabaseAside(await _getDatabasePath(clientName));

    // Try again
    return await _constructDatabaseWithRetry(clientName);
  }
}

Future<DatabaseApi> _constructDatabaseWithRetry(String clientName) async {
  const delays = [
    Duration(milliseconds: 100),
    Duration(milliseconds: 300),
    Duration(milliseconds: 500),
    Duration(seconds: 1),
    Duration(seconds: 2),
    Duration(seconds: 5),
  ];

  Object? lastError;
  StackTrace? lastStackTrace;

  for (final delay in delays) {
    try {
      return await _constructDatabase(clientName);
    } catch (e, s) {
      if (!_isDatabaseBusy(e)) {
        Error.throwWithStackTrace(e, s);
      }
      lastError = e;
      lastStackTrace = s;
      await Future.delayed(delay);
    }
  }

  Error.throwWithStackTrace(DatabaseBusyException(lastError!), lastStackTrace!);
}

Future<void> _ensureIncrementalAutoVacuum(Database database) async {
  const incrementalAutoVacuum = 2;

  final currentMode = sqflite_utils.firstIntValue(
    await database.rawQuery('PRAGMA auto_vacuum'),
  );

  if (currentMode != incrementalAutoVacuum) {
    Logs().i('Switching database to incremental auto_vacuum...');
    await database.execute('PRAGMA auto_vacuum = $incrementalAutoVacuum');
    await database.execute('VACUUM');
  } else {
    await database.execute('PRAGMA incremental_vacuum');
  }
}

Future<MatrixSdkDatabase> _constructDatabase(String clientName) async {
  if (kIsWeb) {
    html.window.navigator.storage?.persist();
    return await MatrixSdkDatabase.init(clientName);
  }

  Directory? fileStorageLocation;
  try {
    final temporaryDirectory = PlatformInfos.isLinux
        ? await getApplicationCacheDirectory()
        : await getTemporaryDirectory();
    fileStorageLocation = await Directory(
      join(temporaryDirectory.path, 'fluffychat_download_cache'),
    ).create(recursive: true);
  } on MissingPlatformDirectoryException catch (_) {
    Logs().w(
      'No temporary directory for file cache available on this platform.',
    );
  }

  final path = await _getDatabasePath(clientName);

  // import the SQLite / SQLCipher shared objects / dynamic libraries
  final factory = createDatabaseFactoryFfi();

  // required for [getDatabasesPath]
  databaseFactory = factory;

  // migrate from potential previous SQLite database path to current one
  await _migrateLegacyLocation(path, clientName);

  final cipher = await getDatabaseCipher(
    databaseIsEncrypted: await _isEncryptedDatabaseFile(path),
    isClientDatabaseEncrypted: _isClientDatabaseEncrypted,
  );

  // in case we got a cipher, we use the encryption helper
  // to manage SQLite encryption
  final helper = cipher == null
      ? null
      : SQfLiteEncryptionHelper(factory: factory, path: path, cipher: cipher);

  // check whether the DB is already encrypted and otherwise do so
  await helper?.ensureDatabaseFileEncrypted();

  final database = await factory.openDatabase(
    path,
    options: OpenDatabaseOptions(
      version: 1,
      // most important : apply encryption when opening the DB
      onConfigure: (db) async {
        await helper?.applyPragmaKey(db);

        await db.execute('PRAGMA busy_timeout = 10000');
      },
    ),
  );

  Logs().i('Database file size', await File(database.path).length());

  final pageCount = sqflite_utils.firstIntValue(
    await database.rawQuery('PRAGMA page_count'),
  );
  final freePages = sqflite_utils.firstIntValue(
    await database.rawQuery('PRAGMA freelist_count'),
  );
  final pageSize = sqflite_utils.firstIntValue(
    await database.rawQuery('PRAGMA page_size'),
  );
  Logs().i(
    'DB pages: $pageCount total, $freePages free (~${(freePages ?? 0) * (pageSize ?? 0)} bytes wasted)',
  );

  final tables = await database.rawQuery(
    "SELECT name FROM sqlite_master WHERE type='table' AND name NOT LIKE 'sqlite_%'",
  );
  for (final t in tables) {
    final name = t['name'] as String;
    final c = sqflite_utils.firstIntValue(
      await database.rawQuery('SELECT COUNT(*) FROM "$name"'),
    );
    Logs().i('Table $name: $c rows');
  }

  await _ensureIncrementalAutoVacuum(database);

  final matrixDatabase = _VexteraDatabase(
    clientName,
    database,
    fileStorageLocation?.uri,
  );
  await matrixDatabase.open();
  return matrixDatabase;
}

class _VexteraDatabase extends MatrixSdkDatabase {
  _VexteraDatabase(super.name, Database database, Uri? fileStorageLocation)
    : super.buildWithoutOpen(
        database: database,
        maxFileSize: 1000 * 1000 * 10,
        fileStorageLocation: fileStorageLocation,
        deleteFilesAfterDuration: const Duration(days: 30),
      );

  @override
  Future<void> clear() async {
    await SharedMediaIndex.clearDatabase(database!);
    await super.clear();
  }
}

Future<String> _getDatabasePath(String clientName) async {
  final databaseDirectory = PlatformInfos.isIOS || PlatformInfos.isMacOS
      ? await getLibraryDirectory()
      : await getApplicationSupportDirectory();

  return join(databaseDirectory.path, '$clientName.sqlite');
}

Future<String> _legacyDatabasePath(String clientName) async {
  final oldPath = PlatformInfos.isDesktop
      ? (await getApplicationSupportDirectory()).path
      : await getDatabasesPath();

  return join(oldPath, clientName);
}

Future<void> _migrateLegacyLocation(
  String sqlFilePath,
  String clientName,
) async {
  final oldFilePath = await _legacyDatabasePath(clientName);
  if (oldFilePath == sqlFilePath) return;

  final maybeOldFile = File(oldFilePath);
  if (await maybeOldFile.exists()) {
    Logs().i(
      'Migrate legacy location for database from "$oldFilePath" to "$sqlFilePath"',
    );
    await maybeOldFile.copy(sqlFilePath);
    await maybeOldFile.delete();
  }
}

Future<void> _moveDatabaseAside(String path) async {
  final suffix = '.broken-${DateTime.now().millisecondsSinceEpoch}';
  for (final file in [File(path), File('$path-wal'), File('$path-shm')]) {
    if (!await file.exists()) continue;
    final target = '${file.path}$suffix';
    Logs().w('Moving unreadable database file to $target');
    await file.rename(target);
  }
}

Future<bool> _isClientDatabaseEncrypted(String name) async {
  final path = await _getDatabasePath(name);
  if (await _isEncryptedDatabaseFile(path)) return true;
  return _isEncryptedDatabaseFile(await _legacyDatabasePath(name));
}

/// Plain SQLite files start with this header, SQLCipher files look random.
const _sqliteHeader = 'SQLite format 3\u0000';

Future<bool> _isEncryptedDatabaseFile(String path) async {
  final file = File(path);
  if (!await file.exists()) return false;
  if (await file.length() < _sqliteHeader.length) return false;

  final raf = await file.open();
  try {
    final header = await raf.read(_sqliteHeader.length);
    return String.fromCharCodes(header) != _sqliteHeader;
  } finally {
    await raf.close();
  }
}

bool _isDatabaseBusy(Object error) {
  final text = error.toString().toLowerCase();

  return text.contains('database table is locked') ||
      text.contains('database schema is locked') ||
      text.contains('database is locked') ||
      text.contains('database is busy') ||
      text.contains('sqlite_busy') ||
      text.contains('sqlite_locked');
}
