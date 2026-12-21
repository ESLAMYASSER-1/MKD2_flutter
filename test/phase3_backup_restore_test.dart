import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/core/security/backup_crypto.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';
import 'package:shop_manager/features/settings/data/backup_service.dart';
import 'package:shop_manager/features/settings/domain/backup_policy.dart';

const _sqliteHeader = [
  0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66,
  0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
];

void main() {
  group('Backup crypto (AES-256-GCM)', () {
    const passphrase = 'correct horse battery staple';
    final plaintext = Uint8List.fromList(List<int>.generate(500, (i) => i % 256));

    Uint8List encrypted() => const BackupCrypto().encrypt(
          plaintext: plaintext,
          passphrase: passphrase,
          iterations: 10000,
          random: Random(1),
        );

    test('round-trips', () {
      final blob = encrypted();
      expect(blob, isNot(equals(plaintext)));
      expect(
        const BackupCrypto().decrypt(blob: blob, passphrase: passphrase),
        plaintext,
      );
    });

    test('wrong passphrase fails', () {
      expect(
        () => const BackupCrypto()
            .decrypt(blob: encrypted(), passphrase: 'wrong'),
        throwsA(isA<BackupDecryptionException>()),
      );
    });

    test('tampered ciphertext fails', () {
      final blob = encrypted();
      blob[blob.length - 1] ^= 0xff;
      expect(
        () => const BackupCrypto().decrypt(blob: blob, passphrase: passphrase),
        throwsA(isA<BackupDecryptionException>()),
      );
    });

    test('tampered header fails (authenticated as AAD)', () {
      final blob = encrypted();
      blob[20] ^= 0xff;
      expect(
        () => const BackupCrypto().decrypt(blob: blob, passphrase: passphrase),
        throwsA(isA<BackupDecryptionException>()),
      );
    });

    test('empty passphrase is rejected', () {
      expect(
        () => const BackupCrypto()
            .encrypt(plaintext: plaintext, passphrase: ''),
        throwsArgumentError,
      );
    });
  });

  group('Backup retention', () {
    test('keeps the newest 30 daily + 12 monthly', () {
      final existing = [
        for (var i = 0; i < 40; i++)
          BackupFileInfo(
            path: 'daily_$i',
            createdAt: DateTime.utc(2026, 1, 1).add(Duration(days: i)),
            isMonthly: false,
          ),
        for (var i = 0; i < 20; i++)
          BackupFileInfo(
            path: 'monthly_$i',
            createdAt: DateTime.utc(2025, 1, 1).add(Duration(days: i * 30)),
            isMonthly: true,
          ),
      ];
      final plan = planBackupRetention(existing: existing);
      expect(plan.keep.where((f) => !f.isMonthly).length, 30);
      expect(plan.keep.where((f) => f.isMonthly).length, 12);
      expect(plan.delete.length, 10 + 8);
    });

    test('parses backup file names and ignores unrelated files', () {
      final info = parseBackupFileName(r'C:\backups\daily_20261221T101500Z.mkdb');
      expect(info!.createdAt, DateTime.utc(2026, 12, 21, 10, 15));
      expect(info.isMonthly, isFalse);
      expect(
        parseBackupFileName('monthly_20261221T101500Z.mkdb')!.isMonthly,
        isTrue,
      );
      expect(parseBackupFileName('random.txt'), isNull);
    });
  });

  group('Backup service', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('mkd2_backup_'));
    tearDown(() => dir.deleteSync(recursive: true));

    BackupService service() => BackupService(
          primaryDirectory: Directory(p.join(dir.path, 'b1')),
          secondLocationDirectory: Directory(p.join(dir.path, 'b2')),
          nowUtc: () => DateTime.utc(2026, 12, 21, 10, 15),
        );

    Future<File> dbFile() async {
      final file = File(p.join(dir.path, 'mkd2_local.db'));
      await file.writeAsBytes([..._sqliteHeader, 1, 2, 3, 4]);
      return file;
    }

    test('writes encrypted copies to both locations with a key-free manifest', () async {
      final db = await dbFile();
      final result = await service().createBackup(
        databaseFile: db,
        passphrase: 'passphrase',
        schemaVersion: 4,
      );
      expect(await result.file.exists(), isTrue);
      expect(await result.secondLocationFile.exists(), isTrue);
      expect(await result.file.readAsBytes(), isNot(equals(await db.readAsBytes())));

      final manifest =
          await File('${result.file.path}.json').readAsString();
      expect(manifest, contains('AES-256-GCM'));
      expect(manifest, contains('"schemaVersion": 4'));
      expect(manifest.toLowerCase(), isNot(contains('dpapi')));
      expect(manifest.toLowerCase(), isNot(contains('local_db_key')));
    });

    test('restores exact bytes and keeps a rollback copy', () async {
      final db = await dbFile();
      final original = await db.readAsBytes();
      final svc = service();
      final backup = await svc.createBackup(
        databaseFile: db,
        passphrase: 'passphrase',
      );
      await db.writeAsBytes([...original, 9, 9]);

      final restored = await svc.restoreBackup(
        backupFile: backup.file,
        passphrase: 'passphrase',
        targetDatabaseFile: db,
      );
      expect(await db.readAsBytes(), original);
      expect(restored.rollbackCopy, isNotNull);
      expect(await restored.rollbackCopy!.exists(), isTrue);
    });

    test('wrong passphrase does not overwrite the target', () async {
      final db = await dbFile();
      final svc = service();
      final backup = await svc.createBackup(
        databaseFile: db,
        passphrase: 'passphrase',
      );
      final before = await db.readAsBytes();
      await expectLater(
        svc.restoreBackup(
          backupFile: backup.file,
          passphrase: 'wrong',
          targetDatabaseFile: db,
        ),
        throwsA(isA<BackupDecryptionException>()),
      );
      expect(await db.readAsBytes(), before);
    });

    test('a non-SQLite payload is rejected after decryption', () async {
      final notDb = File(p.join(dir.path, 'notdb.bin'));
      await notDb.writeAsBytes([1, 2, 3, 4]);
      final svc = service();
      final encrypted = const BackupCrypto()
          .encrypt(plaintext: Uint8List.fromList([1, 2, 3, 4]), passphrase: 'x');
      final backupFile = File(p.join(dir.path, 'daily_20261221T101500Z.mkdb'));
      await backupFile.writeAsBytes(encrypted);
      await expectLater(
        svc.restoreBackup(
          backupFile: backupFile,
          passphrase: 'x',
          targetDatabaseFile: notDb,
        ),
        throwsA(isA<BackupException>()),
      );
    });
  });

  group('Foundation controller backup/restore', () {
    test('backup then restore latest updates the summary', () async {
      final dir = Directory.systemTemp.createTempSync('mkd2_backup_ctrl_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = File(p.join(dir.path, 'mkd2_local.db'));
      await db.writeAsBytes([..._sqliteHeader, 1, 2, 3]);

      final controller = FoundationController(
        backupService: BackupService(
          primaryDirectory: Directory(p.join(dir.path, 'b1')),
          secondLocationDirectory: Directory(p.join(dir.path, 'b2')),
        ),
        localDatabaseFile: db,
      );
      expect(controller.canBackup, isTrue);

      await controller.createBackup('passphrase');
      expect(controller.error, isNull);
      expect(controller.backupSummary, contains('تم إنشاء النسخة'));

      await controller.restoreLatestBackup('passphrase');
      expect(controller.error, isNull);
      expect(controller.backupSummary, contains('تمت الاستعادة'));
    });
  });
}
