import 'dart:convert';
import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;

import '../../../core/security/backup_crypto.dart';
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
        'restore': 'Owner restore tool: passphrase + latest backup',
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
  final File targetDatabaseFile;
  final int restoredBytes;
  final File? rollbackCopy;

  const RestoreResult({
    required this.targetDatabaseFile,
    required this.restoredBytes,
    this.rollbackCopy,
  });
}

/// Encrypted Owner backup + restore tool.
///
/// The second location is a second directory in the foundation (in production it
/// can be an external/network drive). A backup is the encrypted database bytes
/// plus a JSON manifest; the DPAPI-protected key file is never copied.
class BackupService {
  static const List<int> _sqliteHeader = [
    0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66,
    0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
  ];

  final Directory primaryDirectory;
  final Directory secondLocationDirectory;
  final BackupCrypto crypto;
  final DateTime Function() nowUtc;

  BackupService({
    required this.primaryDirectory,
    required this.secondLocationDirectory,
    this.crypto = const BackupCrypto(),
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<BackupResult> createBackup({
    required File databaseFile,
    required String passphrase,
    bool isMonthly = false,
    int schemaVersion = 4,
    String appVersion = '1.0.0',
  }) async {
    if (!await databaseFile.exists()) {
      throw BackupException('Database file not found: ${databaseFile.path}');
    }
    final plaintext = await databaseFile.readAsBytes();
    final encrypted = crypto.encrypt(plaintext: plaintext, passphrase: passphrase);
    final createdAt = nowUtc().toUtc();
    final fileName = backupFileName(createdAt: createdAt, isMonthly: isMonthly);

    final primaryFile = File(p.join(primaryDirectory.path, fileName));
    final secondFile = File(p.join(secondLocationDirectory.path, fileName));
    await _writeAtomic(primaryFile, encrypted);
    await _writeAtomic(secondFile, encrypted);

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
      File(p.join(primaryDirectory.path, '$fileName${BackupPolicy.manifestExtension}')),
      manifestBytes,
    );
    await _writeAtomic(
      File(p.join(secondLocationDirectory.path, '$fileName${BackupPolicy.manifestExtension}')),
      manifestBytes,
    );

    final deleted = await _applyRetention();
    return BackupResult(
      file: primaryFile,
      secondLocationFile: secondFile,
      manifest: manifest,
      deletedFiles: deleted,
    );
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

    File? rollback;
    if (await targetDatabaseFile.exists()) {
      rollback = File('${targetDatabaseFile.path}.pre_restore');
      await targetDatabaseFile.copy(rollback.path);
    }
    await _writeAtomic(targetDatabaseFile, plaintext);
    return RestoreResult(
      targetDatabaseFile: targetDatabaseFile,
      restoredBytes: plaintext.length,
      rollbackCopy: rollback,
    );
  }

  Future<File?> latestBackup() async {
    final candidates = await _listBackups(primaryDirectory);
    if (candidates.isEmpty) return null;
    return File(candidates.first.path);
  }

  Future<List<String>> _applyRetention() async {
    final existing = await _listBackups(primaryDirectory);
    final plan = planBackupRetention(existing: existing);
    final deleted = <String>[];
    for (final file in plan.delete) {
      for (final directory in [primaryDirectory, secondLocationDirectory]) {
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
