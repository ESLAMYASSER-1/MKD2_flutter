import 'dart:io';
import 'dart:typed_data';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/core/security/windows_dpapi.dart';
import 'package:shop_manager/data/local/local_database_bootstrap.dart';
import 'package:shop_manager/data/local/local_db_key_file.dart';
import 'package:shop_manager/data/local/local_security_state_store.dart';
import 'package:shop_manager/data/local/phase1_db.dart';

void main() {
  final onWindows = Platform.isWindows;

  group('DPAPI key protection', () {
    test('protect/unprotect round-trips the 256-bit key', () {
      final api = WindowsDpapi();
      final key = Uint8List.fromList(List<int>.generate(32, (i) => i * 7 % 256));
      final blob = api.protect(key);
      expect(blob, isNot(equals(key)));
      expect(api.unprotect(blob), key);
    }, skip: onWindows ? false : 'Windows DPAPI only');
  });

  group('LocalDatabaseBootstrap', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('mkd2_db_bootstrap_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {
        // Best effort on Windows file handles.
      }
    });

    LocalDbKeyFile keyFile([String name = 'local_db_key_dpapi_blob']) =>
        LocalDbKeyFile(file: File(p.join(dir.path, name)));

    LocalDatabaseBootstrap bootstrap([LocalDbKeyFile? key]) =>
        LocalDatabaseBootstrap(dataDirectory: dir, keyFile: key ?? keyFile());

    test('fresh install creates the key file and DB; reopen succeeds', () async {
      final first = await bootstrap().open();
      expect(first.isOpened, isTrue, reason: first.message);
      expect(await keyFile().exists(), isTrue);
      await first.database!.close();

      final second = await bootstrap().open();
      expect(second.isOpened, isTrue, reason: second.message);
      await second.database!.close();
    }, skip: onWindows ? false : 'Windows DPAPI only');

    test('deleting the key blob blocks opening an existing DB', () async {
      final first = await bootstrap().open();
      expect(first.isOpened, isTrue, reason: first.message);
      await first.database!.close();

      await keyFile().delete();
      final blocked = await bootstrap().open();
      expect(blocked.status, LocalDatabaseOpenStatus.blockedMissingKeyBlob);
      expect(blocked.database, isNull);
      expect(blocked.message, contains('key file is missing'));
    }, skip: onWindows ? false : 'Windows DPAPI only');

    test('a different valid key blocks opening (key mismatch)', () async {
      final first = await bootstrap().open();
      expect(first.isOpened, isTrue, reason: first.message);
      await first.database!.close();

      // Replace the blob with a valid DPAPI blob protecting a different key.
      final other = File(p.join(dir.path, 'other_key_blob'));
      await LocalDbKeyFile(file: other).createKey();
      await other.copy(keyFile().file.path);

      final blocked = await bootstrap().open();
      expect(blocked.status, LocalDatabaseOpenStatus.blockedKeyMismatch);
      expect(blocked.database, isNull);
    }, skip: onWindows ? false : 'Windows DPAPI only');

    test('a corrupted key blob blocks opening', () async {
      final first = await bootstrap().open();
      expect(first.isOpened, isTrue, reason: first.message);
      await first.database!.close();

      await keyFile().file.writeAsBytes([1, 2, 3, 4, 5]);
      final blocked = await bootstrap().open();
      expect(blocked.status, LocalDatabaseOpenStatus.blockedKeyMismatch);
    }, skip: onWindows ? false : 'Windows DPAPI only');
  });

  group('DriftSecurityStateStore', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('records and clears the online verification timestamp', () async {
      final store = DriftSecurityStateStore(db);
      final now = DateTime.utc(2026, 12, 21, 12);
      await store.recordOnlineVerification(now);

      final saved = await store.load();
      expect(saved.lastOnlineVerifiedAt!.toUtc(), now);
      expect(saved.lastKnownUtcAt!.toUtc(), now);

      await store.clearOnlineVerification();
      expect((await store.load()).lastOnlineVerifiedAt, isNull);
    });
  });
}
