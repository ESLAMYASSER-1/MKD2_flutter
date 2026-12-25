import 'dart:io';
import 'dart:typed_data';

import 'package:path/path.dart' as p;

import '../../core/security/windows_dpapi.dart';
import 'local_db_key_file.dart';
import 'phase1_db.dart';

enum LocalDatabaseOpenStatus {
  opened,
  blockedMissingKeyBlob,
  blockedKeyMismatch,
  blockedUnsupportedPlatform,
}

class LocalDatabaseOpenResult {
  final LocalDatabaseOpenStatus status;
  final Phase1Database? database;
  final String? message;

  const LocalDatabaseOpenResult({
    required this.status,
    this.database,
    this.message,
  });

  bool get isOpened => status == LocalDatabaseOpenStatus.opened;
}

/// Opens the encrypted Drift database using the DPAPI-protected key blob.
///
/// - Fresh install (no DB, no key file): creates the key file and the DB.
/// - Key file deleted/moved while the DB exists: blocks opening (no silent
///   re-key, which would orphan the existing data).
/// - Key mismatch / undecryptable blob: blocks opening.
class LocalDatabaseBootstrap {
  final Directory dataDirectory;
  final LocalDbKeyFile keyFile;
  final String databaseFileName;

  const LocalDatabaseBootstrap({
    required this.dataDirectory,
    required this.keyFile,
    this.databaseFileName = 'mkd2_local.db',
  });

  Future<LocalDatabaseOpenResult> open() async {
    if (!WindowsDpapi.isSupported) {
      return const LocalDatabaseOpenResult(
        status: LocalDatabaseOpenStatus.blockedUnsupportedPlatform,
        message: 'Windows DPAPI is required to open the local database.',
      );
    }

    await dataDirectory.create(recursive: true);
    // Best-effort cleanup of leftover plaintext temp backup/restore files.
    final tmpBackup = Directory(p.join(dataDirectory.path, '.tmp_backup'));
    if (await tmpBackup.exists()) {
      try {
        await tmpBackup.delete(recursive: true);
      } catch (_) {}
    }
    final dbFile = File(p.join(dataDirectory.path, databaseFileName));
    final restoredFile = File('${dbFile.path}.restored');

    if (!await keyFile.exists()) {
      if (await dbFile.exists()) {
        return const LocalDatabaseOpenResult(
          status: LocalDatabaseOpenStatus.blockedMissingKeyBlob,
          message:
              'The local database key file is missing. The local database cannot be opened; '
              'reinstall/sign in and restore from an Owner backup.',
        );
      }
      await keyFile.createKey();
    }

    // A restore never overwrites the live database: it writes the re-encrypted
    // backup next to it (`.restored`), and it is applied here before opening,
    // keeping one rollback copy of the previous database.
    if (await restoredFile.exists()) {
      if (await dbFile.exists()) {
        final rollback = File('${dbFile.path}.pre_restore');
        if (await rollback.exists()) await rollback.delete();
        await dbFile.copy(rollback.path);
        await dbFile.delete();
      }
      await restoredFile.rename(dbFile.path);
    }

    Uint8List key;
    try {
      key = await keyFile.readKey();
    } catch (error) {
      return LocalDatabaseOpenResult(
        status: LocalDatabaseOpenStatus.blockedKeyMismatch,
        message: 'The local database key could not be decrypted: $error',
      );
    }

    final database = Phase1Database.encryptedFile(
      dbFile,
      encryptionKey: encodeLocalDbKey(key),
    );
    try {
      // Forces an actual open + key check before reporting success.
      await database.customSelect('select 1').get();
      // The effective-stock read model filters deltas by branch/product on
      // every cart line; the table has no secondary index otherwise.
      await database.customStatement(
        'CREATE INDEX IF NOT EXISTS idx_local_stock_deltas_branch_product '
        'ON local_stock_deltas (branch_id, product_id);',
      );
      return LocalDatabaseOpenResult(
        status: LocalDatabaseOpenStatus.opened,
        database: database,
      );
    } catch (error) {
      await database.close();
      return LocalDatabaseOpenResult(
        status: LocalDatabaseOpenStatus.blockedKeyMismatch,
        message: 'The local database could not be opened with this key: $error',
      );
    }
  }
}
