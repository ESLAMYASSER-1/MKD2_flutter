import 'dart:convert';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite;

import '../../../core/security/backup_crypto.dart';
import '../../../data/local/phase1_db.dart';
import '../domain/backup_policy.dart';

class BackupException implements Exception {
  final String message;

  const BackupException(this.message);

  @override
  String toString() => 'BackupException: $message';
}

/// Metadata stored next to a backup. It never contains the local database key,
/// the DPAPI blob, or any user secret.
class BackupManifest {
  final String fileName;
  final DateTime createdAt;
  final bool isMonthly;
  final int sizeBytes;
  final String sha256Hex;
  final String algorithm;
  final int pbkdf2Iterations;
  final int schemaVersion;
  final String appVersion;

  const BackupManifest({
    required this.fileName,
    required this.createdAt,
    required this.isMonthly,
    required this.sizeBytes,
    required this.sha256Hex,
    required this.algorithm,
    required this.pbkdf2Iterations,
    required this.schemaVersion,
    required this.appVersion,
  });

  Map<String, Object?> toJson() => {
        'fileName': fileName,
        'createdAt': createdAt.toUtc().toIso8601String(),
        'kind': isMonthly ? 'monthly' : 'daily',
        'sizeBytes': sizeBytes,
        'sha256': sha256Hex,
        'algorithm': algorithm,
        'pbkdf2Iterations': pbkdf2Iterations,
        'schemaVersion': schemaVersion,
        'appVersion': appVersion,
        'contents': 'plaintext SQLite snapshot, encrypted with the recovery passphrase',
        'restore': 'Owner restore tool: passphrase + latest backup, then restart the app',
      };
}

class BackupResult {
  final File file;
  final File secondLocationFile;
  final BackupManifest manifest;
  final List<String> deletedFiles;

  const BackupResult({
    required this.file,
    required this.secondLocationFile,
    required this.manifest,
    required this.deletedFiles,
  });
}

class RestoreResult {
  /// The re-encrypted database waiting to be applied on the next start
  /// (`<database>.restored`). The live database is never overwritten.
  final File targetDatabaseFile;
  final int restoredBytes;

  /// The rollback copy is made by the database bootstrap when it applies the
  /// restored file to the closed database (never while it is open).
  final File? rollbackCopy;

  const RestoreResult({
    required this.targetDatabaseFile,
    required this.restoredBytes,
    this.rollbackCopy,
  });
}

/// Encrypted Owner backup + restore tool.
///
/// A backup is a **consistent plaintext snapshot** of the database (taken with
/// `VACUUM INTO` on the live connection when one is supplied), encrypted with
/// AES-256-GCM under the Owner's recovery passphrase, plus a JSON manifest.
///
/// A restore decrypts the snapshot, verifies it as a SQLite database, and
/// re-encrypts it with this machine's DPAPI-protected local key into
/// `<database>.restored`. `LocalDatabaseBootstrap` applies it on the next start,
/// so an open database is never overwritten. The DPAPI key itself is never part
/// of a backup.
class BackupService {
  static const List<int> _sqliteHeader = [
    0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66,
    0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
  ];

  final Directory primaryDirectory;
  final Directory secondLocationDirectory;
  final BackupCrypto crypto;
  final DateTime Function() nowUtc;

  /// Reads this machine's local database key **as the string passed to
  /// `PRAGMA key`** (the hex form). Required to decrypt a live snapshot and to
  /// re-encrypt a restored one.
  final Future<String> Function()? databaseKeyProvider;

  BackupService({
    required this.primaryDirectory,
    required this.secondLocationDirectory,
    this.crypto = const BackupCrypto(),
    this.databaseKeyProvider,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<BackupResult> createBackup({
    required File databaseFile,
    required String passphrase,
    Phase1Database? liveDatabase,
    Directory? targetDirectory,
    bool isMonthly = false,
    int schemaVersion = 5,
    String appVersion = '1.0.0',
  }) async {
    if (!await databaseFile.exists()) {
      throw BackupException('Database file not found: ${databaseFile.path}');
    }
    final plaintext = liveDatabase == null
        ? await databaseFile.readAsBytes()
        : await _consistentSnapshot(liveDatabase, databaseFile);
    final encrypted = crypto.encrypt(plaintext: plaintext, passphrase: passphrase);
    final createdAt = nowUtc().toUtc();
    final fileName = backupFileName(createdAt: createdAt, isMonthly: isMonthly);

    // A user-chosen destination replaces both managed locations.
    final primary = targetDirectory ?? primaryDirectory;
    final second = targetDirectory ?? secondLocationDirectory;
    final primaryFile = File(p.join(primary.path, fileName));
    final secondFile = File(p.join(second.path, fileName));
    await _writeAtomic(primaryFile, encrypted);
    if (secondFile.path != primaryFile.path) {
      await _writeAtomic(secondFile, encrypted);
    }

    final manifest = BackupManifest(
      fileName: fileName,
      createdAt: createdAt,
      isMonthly: isMonthly,
      sizeBytes: encrypted.length,
      sha256Hex: sha256.convert(encrypted).toString(),
      algorithm: BackupCrypto.algorithm,
      pbkdf2Iterations: BackupCrypto.defaultIterations,
      schemaVersion: schemaVersion,
      appVersion: appVersion,
    );
    final manifestBytes = utf8.encode(
      const JsonEncoder.withIndent('  ').convert(manifest.toJson()),
    );
    await _writeAtomic(
      File(p.join(primary.path, '$fileName${BackupPolicy.manifestExtension}')),
      manifestBytes,
    );
    await _writeAtomic(
      File(p.join(second.path, '$fileName${BackupPolicy.manifestExtension}')),
      manifestBytes,
    );

    final deleted = await _applyRetention(
      primary,
      includeSecondLocation: targetDirectory == null,
    );
    return BackupResult(
      file: primaryFile,
      secondLocationFile: secondFile,
      manifest: manifest,
      deletedFiles: deleted,
    );
  }

  /// A consistent snapshot of the live database.
  ///
  /// Reading the database file while the app is running can capture a torn
  /// page set (a write in flight). `VACUUM INTO` runs through the open
  /// connection, so it waits for any running transaction and writes a complete
  /// copy. The copy keeps the source encryption, so it is decrypted afterwards
  /// (the backup itself is encrypted with the recovery passphrase).
  Future<Uint8List> _consistentSnapshot(
    Phase1Database liveDatabase,
    File databaseFile,
  ) async {
    final key = databaseKeyProvider == null ? null : await databaseKeyProvider!();
    if (key == null) {
      throw const BackupException(
        'A local database key is required to back up a live database.',
      );
    }
    final tempRoot = await Directory(p.join(databaseFile.parent.path, '.tmp_backup'))
        .create(recursive: true);
    final workDir = await tempRoot.createTemp('snapshot_');
    final snapshot = File(p.join(workDir.path, 'snapshot.db'));
    try {
      final escaped = snapshot.path.replaceAll("'", "''");
      await liveDatabase.customStatement("VACUUM INTO '$escaped';");
      final database = sqlite.sqlite3.open(snapshot.path);
      try {
        database.execute("PRAGMA key = '${key.replaceAll("'", "''")}';");
        database.execute("PRAGMA rekey = '';");
      } finally {
        database.close();
      }
      return await snapshot.readAsBytes();
    } finally {
      try {
        await workDir.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup; the snapshot is already in memory.
      }
    }
  }

  Future<RestoreResult> restoreBackup({
    required File backupFile,
    required String passphrase,
    required File targetDatabaseFile,
  }) async {
    if (!await backupFile.exists()) {
      throw BackupException('Backup file not found: ${backupFile.path}');
    }
    final blob = await backupFile.readAsBytes();
    final plaintext = crypto.decrypt(blob: blob, passphrase: passphrase);
    if (plaintext.length < _sqliteHeader.length ||
        !_startsWith(plaintext, _sqliteHeader)) {
      throw const BackupException(
        'Restored data is not a SQLite database file.',
      );
    }

    final tempRoot = await Directory(p.join(targetDatabaseFile.parent.path, '.tmp_backup'))
        .create(recursive: true);
    final tempDir = await tempRoot.createTemp('restore_');
    final temp = File(p.join(tempDir.path, 'restored.db'));
    try {
      await temp.writeAsBytes(plaintext, flush: true);
      _verifySqliteDatabase(temp);

      final restored = File('${targetDatabaseFile.path}.restored');
      final key = databaseKeyProvider == null ? null : await databaseKeyProvider!();
      if (key == null || key.isEmpty) {
        throw const BackupException(
          'لا يمكن استعادة النسخة بدون مفتاح قاعدة البيانات المحلية.',
        );
      }
      await _reEncryptToLocalKey(source: temp, target: restored, key: key);
      return RestoreResult(
        targetDatabaseFile: restored,
        restoredBytes: plaintext.length,
      );
    } finally {
      try {
        await tempDir.delete(recursive: true);
      } on FileSystemException {
        // Best-effort cleanup.
      }
    }
  }

  Future<File?> latestBackup({Directory? directory}) async {
    final dirs = <Directory>[
      ?directory,
      primaryDirectory,
      secondLocationDirectory,
    ];
    final seen = <String>{};
    for (final dir in dirs) {
      final key = p.normalize(dir.path).toLowerCase();
      if (!seen.add(key)) continue;
      final candidates = await _listBackups(dir);
      if (candidates.isEmpty) continue;
      candidates.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      return File(candidates.first.path);
    }
    return null;
  }

  static void _verifySqliteDatabase(File file) {
    sqlite.Database? database;
    try {
      database = sqlite.sqlite3.open(file.path);
      final result = database.select('PRAGMA integrity_check;');
      final value = result.isEmpty ? '' : '${result.first.values.first}';
      if (value != 'ok') {
        throw BackupException(
          'Restored database failed its integrity check: $value',
        );
      }
    } on sqlite.SqliteException catch (error) {
      throw BackupException(
        'Restored data is not a readable SQLite database: $error',
      );
    } finally {
      database?.close();
    }
  }

  /// Re-encrypts the plaintext snapshot with the local database key so it can
  /// replace `mkd2_local.db` (which is opened with that key).
  static Future<void> _reEncryptToLocalKey({
    required File source,
    required File target,
    required String key,
  }) async {
    await _writeAtomic(target, await source.readAsBytes());

    var database = sqlite.sqlite3.open(target.path);
    try {
      database.execute("PRAGMA rekey = '${key.replaceAll("'", "''")}';");
    } finally {
      database.close();
    }

    // The file must now be encrypted and readable only with the local key.
    database = sqlite.sqlite3.open(target.path);
    try {
      database.execute("PRAGMA key = '${key.replaceAll("'", "''")}';");
      database.select('select count(*) from sqlite_master;');
    } on sqlite.SqliteException catch (error) {
      throw BackupException(
        'The restored database could not be re-encrypted for this machine: $error',
      );
    } finally {
      database.close();
    }
  }

  Future<List<String>> _applyRetention(
    Directory primaryDirectory, {
    bool includeSecondLocation = true,
  }) async {
    final existing = await _listBackups(primaryDirectory);
    final plan = planBackupRetention(existing: existing);
    final deleted = <String>[];
    for (final file in plan.delete) {
      for (final directory in [
        primaryDirectory,
        if (includeSecondLocation) secondLocationDirectory,
      ]) {
        final target = File(p.join(directory.path, p.basename(file.path)));
        if (await target.exists()) {
          await target.delete();
          deleted.add(target.path);
        }
        final manifest = File('${target.path}${BackupPolicy.manifestExtension}');
        if (await manifest.exists()) {
          await manifest.delete();
          deleted.add(manifest.path);
        }
      }
    }
    return deleted;
  }

  Future<List<BackupFileInfo>> _listBackups(Directory directory) async {
    if (!await directory.exists()) return const [];
    final entries = await directory.list().toList();
    return entries
        .whereType<File>()
        .map((file) => parseBackupFileName(file.path))
        .whereType<BackupFileInfo>()
        .toList();
  }

  static bool _startsWith(List<int> data, List<int> prefix) {
    if (data.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (data[i] != prefix[i]) return false;
    }
    return true;
  }

  static Future<void> _writeAtomic(File target, List<int> bytes) async {
    await target.parent.create(recursive: true);
    final temp = File('${target.path}.tmp');
    await temp.writeAsBytes(bytes, flush: true);
    if (await target.exists()) await target.delete();
    await temp.rename(target.path);
  }
}
