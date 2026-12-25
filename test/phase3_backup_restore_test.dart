import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/core/security/backup_crypto.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';
import 'package:shop_manager/features/settings/data/backup_service.dart';
import 'package:shop_manager/features/settings/domain/backup_policy.dart';
import 'package:sqlite3/sqlite3.dart' as sqlite;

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
          databaseKeyProvider: () async => 'test-key',
        );

    Future<File> dbFile() async {
      final file = File(p.join(dir.path, 'mkd2_local.db'));
      final database = sqlite.sqlite3.open(file.path);
      database.execute('create table t (id integer primary key, v text)');
      database.execute("insert into t (v) values ('one')");
      database.close();
      return file;
    }

    test('writes encrypted copies to both locations with a key-free manifest', () async {
      final db = await dbFile();
      final result = await service().createBackup(
        databaseFile: db,
        passphrase: 'passphrase',
        schemaVersion: 5,
      );
      expect(await result.file.exists(), isTrue);
      expect(await result.secondLocationFile.exists(), isTrue);
      expect(await result.file.readAsBytes(), isNot(equals(await db.readAsBytes())));

      final manifest =
          await File('${result.file.path}.json').readAsString();
      expect(manifest, contains('AES-256-GCM'));
      expect(manifest, contains('"schemaVersion": 5'));
      expect(manifest.toLowerCase(), isNot(contains('dpapi')));
      expect(manifest.toLowerCase(), isNot(contains('local_db_key')));
    });

    test('a chosen target directory replaces the managed locations', () async {
      final db = await dbFile();
      final chosen = Directory(p.join(dir.path, 'chosen'));
      final result = await service().createBackup(
        databaseFile: db,
        passphrase: 'passphrase',
        targetDirectory: chosen,
      );
      expect(result.file.path, startsWith(chosen.path));
      expect(await result.file.exists(), isTrue);
      expect(await result.secondLocationFile.exists(), isTrue);
      expect(await File('${result.file.path}.json').exists(), isTrue);
      expect(await Directory(p.join(dir.path, 'b1')).exists(), isFalse);
      expect(await Directory(p.join(dir.path, 'b2')).exists(), isFalse);
    });

    test('restore writes the decrypted database next to the target', () async {
      final db = await dbFile();
      final original = await db.readAsBytes();
      final svc = service();
      final backup = await svc.createBackup(
        databaseFile: db,
        passphrase: 'passphrase',
      );
      final live = sqlite.sqlite3.open(db.path);
      live.execute("insert into t (v) values ('two')");
      live.close();

      final restored = await svc.restoreBackup(
        backupFile: backup.file,
        passphrase: 'passphrase',
        targetDatabaseFile: db,
      );
      expect(restored.targetDatabaseFile.path, '${db.path}.restored');
      expect(await restored.targetDatabaseFile.exists(), isTrue);
      expect(restored.restoredBytes, original.length);
      expect(await db.readAsBytes(), isNot(equals(original)),
          reason: 'the live database is never overwritten by a restore');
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
    test('the chosen backup folder is remembered across controllers', () async {
      final dir = Directory.systemTemp.createTempSync('mkd2_backup_choice_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final dbFile = File(p.join(dir.path, 'mkd2_local.db'));
      final live = sqlite.sqlite3.open(dbFile.path);
      live.execute('create table t (id integer)');
      live.close();
      final chosen = Directory(p.join(dir.path, 'chosen'));

      FoundationController makeController() => FoundationController(
            backupService: BackupService(
              primaryDirectory: Directory(p.join(dir.path, 'b1')),
              secondLocationDirectory: Directory(p.join(dir.path, 'b2')),
            ),
            localDatabaseFile: dbFile,
          );

      final first = makeController();
      await first.selectBackupDirectory(chosen);
      await first.createBackup('passphrase');
      expect(
        await File(p.join(dir.path, 'backup_directory.txt')).readAsString(),
        chosen.path,
      );

      // A new controller (next app start) resolves the saved folder itself.
      final second = makeController();
      await second.createBackup('passphrase');
      final backups = await chosen
          .list()
          .where((entry) => entry.path.endsWith('.mkdb'))
          .toList();
      expect(backups, isNotEmpty);
    });

    test('backup then restore latest updates the summary', () async {
      final dir = Directory.systemTemp.createTempSync('mkd2_backup_ctrl_');
      addTearDown(() => dir.deleteSync(recursive: true));
      final db = File(p.join(dir.path, 'mkd2_local.db'));
      final database = sqlite.sqlite3.open(db.path);
      database.execute('create table t (id integer primary key)');
      database.close();

      final controller = FoundationController(
        backupService: BackupService(
          primaryDirectory: Directory(p.join(dir.path, 'b1')),
          secondLocationDirectory: Directory(p.join(dir.path, 'b2')),
          databaseKeyProvider: () async => 'test-key',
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
