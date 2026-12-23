import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/core/security/backup_crypto.dart';
import 'package:shop_manager/data/local/local_cashbox_shift_resolver.dart';
import 'package:shop_manager/data/local/local_database_bootstrap.dart';
import 'package:shop_manager/data/local/local_db_key_file.dart';
import 'package:shop_manager/data/local/local_profile_cache.dart';
import 'package:shop_manager/data/local/local_security_state_store.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/remote/remote_gateway.dart';
import 'package:shop_manager/data/synchronization/sync_engine.dart';
import 'package:shop_manager/data/synchronization/sync_transport.dart';
import 'package:shop_manager/features/authentication/data/auth_gateway.dart';
import 'package:shop_manager/features/authentication/data/auth_repository.dart';
import 'package:shop_manager/features/authentication/domain/pin_credential.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';
import 'package:shop_manager/features/sales/application/pos_credit_payment_service.dart';
import 'package:shop_manager/features/sales/application/pos_invoice_cancel_service.dart';
import 'package:shop_manager/features/sales/application/pos_return_service.dart';
import 'package:shop_manager/features/settings/data/backup_service.dart';

const _sqliteHeader = [
  0x53, 0x51, 0x4c, 0x69, 0x74, 0x65, 0x20, 0x66,
  0x6f, 0x72, 0x6d, 0x61, 0x74, 0x20, 0x33, 0x00,
];

class _PullTransport implements SyncTransport {
  final Map<String, List<PullRow>> pages;

  const _PullTransport(this.pages);

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async =>
      const PushResult.committed();

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    final rows = (pages[table] ?? const <PullRow>[])
        .where((row) => row.syncSeq > afterSyncSeq)
        .take(limit)
        .toList();
    return PullPage(rows: rows);
  }
}

class _FakeAuthGateway implements AuthGateway {
  bool offline = false;
  AuthUserSnapshot? user;

  @override
  Future<AuthUserSnapshot?> currentUser() async {
    if (offline) throw RemoteException.transient('offline');
    return user;
  }

  @override
  Future<AuthUserSnapshot> signIn({
    required String email,
    required String password,
  }) async =>
      user!;

  @override
  Future<void> signOut() async {}
}

AuthUserSnapshot _snapshot({String role = 'owner'}) => AuthUserSnapshot(
      id: 'U1',
      email: 'u1@shop.test',
      displayName: 'المستخدم',
      role: role,
      branchId: 'B1',
      flags: const {'can_purchase': true},
      pinCredential: PinCredential.create('1234', random: Random(1)),
    );

void main() {
  group('Wave 0: stock deltas', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('a committed transaction stops counting once the pull reaches it',
        () async {
      final ledger = LocalStockDeltaLedger(db);
      await ledger.applyDelta(
        txUuid: 'TX-1',
        branchId: 'B1',
        productId: 'P1',
        qtyDeltaThousandths: -1000,
      );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: 'O1',
              clientTxUuid: 'TX-1',
              eventType: 'sync_sale',
              payloadJson: '{}',
              status: const Value('synced'),
              committedServerSyncSeq: const Value(5),
              createdAt: DateTime.utc(2026, 12, 24),
            ),
          );

      Future<int> effective() async => (await ledger.effectiveStock(
            serverQuantityThousandths: 10000,
            serverReservedThousandths: 0,
            branchId: 'B1',
            productId: 'P1',
          ))
              .effectiveSellableThousandths;

      expect(await effective(), 9000);
      expect(await ledger.confirmCommitted(throughSeq: 4), 0);
      expect(await effective(), 9000, reason: 'not pulled yet');
      expect(await ledger.confirmCommitted(throughSeq: 5), 1);
      expect(await effective(), 10000);
    });

    test('the sync engine confirms deltas after the branch_stock pull',
        () async {
      final ledger = LocalStockDeltaLedger(db);
      await ledger.applyDelta(
        txUuid: 'TX-1',
        branchId: 'B1',
        productId: 'P1',
        qtyDeltaThousandths: -1000,
      );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: 'O1',
              clientTxUuid: 'TX-1',
              eventType: 'sync_sale',
              payloadJson: '{}',
              status: const Value('synced'),
              committedServerSyncSeq: const Value(5),
              createdAt: DateTime.utc(2026, 12, 24),
            ),
          );

      final engine = SyncEngine(
        db: db,
        transport: const _PullTransport({
          'branch_stock': [
            PullRow(table: 'branch_stock', syncSeq: 6, data: {}),
          ],
        }),
        appliers: {'branch_stock': (row) async {}},
      );
      await engine.pullTable('branch_stock');

      final delta = await db.select(db.localStockDeltas).getSingle();
      expect(delta.confirmed, isTrue);
    });

    test('a pull that applies nothing never confirms deltas (poisoned cursor)',
        () async {
      final ledger = LocalStockDeltaLedger(db);
      await ledger.applyDelta(
        txUuid: 'TX-1',
        branchId: 'B1',
        productId: 'P1',
        qtyDeltaThousandths: -1000,
      );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: 'O1',
              clientTxUuid: 'TX-1',
              eventType: 'sync_sale',
              payloadJson: '{}',
              status: const Value('synced'),
              committedServerSyncSeq: const Value(5),
              createdAt: DateTime.utc(2026, 12, 24),
            ),
          );
      // An old runaway pull left the cursor far ahead of the server sequence.
      await db.into(db.syncCursors).insert(
            SyncCursorsCompanion.insert(
              tableKey: 'branch_stock',
              lastSyncSeq: const Value(999999),
            ),
          );

      final engine = SyncEngine(
        db: db,
        transport: const _PullTransport({}),
        appliers: {'branch_stock': (row) async {}},
      );
      await engine.pullTable('branch_stock');

      final delta = await db.select(db.localStockDeltas).getSingle();
      expect(delta.confirmed, isFalse,
          reason: 'nothing proved the server quantity reached this device');
    });

    test('resetPullState clears the cursors and the row seq markers', () async {
      await db.into(db.syncCursors).insert(
            SyncCursorsCompanion.insert(
              tableKey: 'branch_stock',
              lastSyncSeq: const Value(999999),
            ),
          );
      await db.into(db.localBranchStock).insert(
            LocalBranchStockCompanion.insert(
              branchId: 'B1',
              productId: 'P1',
              syncSeq: const Value(999999),
            ),
          );

      await SyncEngine(
        db: db,
        transport: const _PullTransport({}),
        appliers: const {},
      ).resetPullState();

      expect(await db.select(db.syncCursors).get(), isEmpty);
      expect((await db.select(db.localBranchStock).getSingle()).syncSeq, 0);
    });

    test('rejected outbox rows can be re-queued for a retry', () async {
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: 'O1',
              clientTxUuid: 'TX-1',
              eventType: 'sync_sale',
              payloadJson: '{}',
              status: const Value('rejected_review'),
              lastError: const Value('P0001: boom'),
              createdAt: DateTime.utc(2026, 12, 24),
            ),
          );
      final controller = FoundationController(localDatabase: db);

      expect(await controller.requeueRejected(), 1);

      final row = await db.select(db.syncOutbox).getSingle();
      expect(row.status, 'pending');
      expect(row.lastError, isNull);
      expect(row.retryCount, 0);
    });
  });

  group('Wave 0: backup and restore', () {
    late Directory dir;

    setUp(() => dir = Directory.systemTemp.createTempSync('mkd2_wave0_backup_'));
    tearDown(() {
      try {
        dir.deleteSync(recursive: true);
      } catch (_) {
        // Best effort on Windows file handles.
      }
    });

    BackupService service({Future<String> Function()? keyProvider}) =>
        BackupService(
          primaryDirectory: Directory(p.join(dir.path, 'b1')),
          secondLocationDirectory: Directory(p.join(dir.path, 'b2')),
          databaseKeyProvider: keyProvider,
          nowUtc: () => DateTime.utc(2026, 12, 24, 10, 15),
        );

    test('the live encrypted database is backed up as a consistent plaintext '
        'snapshot', () async {
      final dbFile = File(p.join(dir.path, 'mkd2_local.db'));
      final db = Phase1Database.encryptedFile(dbFile, encryptionKey: 'test-key');
      addTearDown(db.close);
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P1',
              code: 'C-1',
              name: 'منتج',
              sellingPricePiasters: 1000,
            ),
          );

      final result = await service(keyProvider: () async => 'test-key')
          .createBackup(
        databaseFile: dbFile,
        liveDatabase: db,
        passphrase: 'passphrase',
      );
      final plaintext = const BackupCrypto().decrypt(
        blob: await result.file.readAsBytes(),
        passphrase: 'passphrase',
      );
      expect(plaintext.sublist(0, 16), equals(_sqliteHeader),
          reason: 'VACUUM INTO must produce a plaintext SQLite snapshot');
    });

    test('restore re-encrypts with the local key into .restored', () async {
      final dbFile = File(p.join(dir.path, 'mkd2_local.db'));
      final db = Phase1Database.encryptedFile(dbFile, encryptionKey: 'test-key');
      addTearDown(db.close);
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P1',
              code: 'C-1',
              name: 'منتج',
              sellingPricePiasters: 1000,
            ),
          );
      final backup = await service(keyProvider: () async => 'test-key')
          .createBackup(
        databaseFile: dbFile,
        liveDatabase: db,
        passphrase: 'passphrase',
      );

      final key = List.generate(
        32,
        (i) => ((i * 7) % 256).toRadixString(16).padLeft(2, '0'),
      ).join();
      final restored = await service(keyProvider: () async => key)
          .restoreBackup(
        backupFile: backup.file,
        passphrase: 'passphrase',
        targetDatabaseFile: dbFile,
      );

      expect(restored.targetDatabaseFile.path, '${dbFile.path}.restored');
      expect(await dbFile.exists(), isTrue, reason: 'live DB untouched');

      final restoredDb = Phase1Database.encryptedFile(
        restored.targetDatabaseFile,
        encryptionKey: key,
      );
      final products = await restoredDb.select(restoredDb.localProducts).get();
      expect(products.single.id, 'P1');
      await restoredDb.close();

      final wrongKey = Phase1Database.encryptedFile(
        restored.targetDatabaseFile,
        encryptionKey: 'wrong-key',
      );
      await expectLater(
        wrongKey.select(wrongKey.localProducts).get(),
        throwsA(anything),
      );
      await wrongKey.close();
    });

    final onWindows = Platform.isWindows;
    test('the bootstrap applies .restored on the next open and keeps a '
        'rollback copy', () async {
      final dataDir = Directory(p.join(dir.path, 'appdata'));
      final keyFile = LocalDbKeyFile(file: File(p.join(dataDir.path, 'key')));
      final bootstrap =
          LocalDatabaseBootstrap(dataDirectory: dataDir, keyFile: keyFile);
      final first = await bootstrap.open();
      expect(first.isOpened, isTrue, reason: first.message);
      final dbFile = File(p.join(dataDir.path, 'mkd2_local.db'));
      final key = await keyFile.readKey();
      await first.database!.into(first.database!.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P1',
              code: 'C-1',
              name: 'منتج',
              sellingPricePiasters: 1000,
            ),
          );
      final backup = await service(keyProvider: () async => encodeLocalDbKey(key))
          .createBackup(
        databaseFile: dbFile,
        liveDatabase: first.database,
        passphrase: 'passphrase',
      );
      await first.database!.into(first.database!.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P2',
              code: 'C-2',
              name: 'منتج آخر',
              sellingPricePiasters: 2000,
            ),
          );
      await first.database!.close();

      await service(keyProvider: () async => encodeLocalDbKey(key)).restoreBackup(
        backupFile: backup.file,
        passphrase: 'passphrase',
        targetDatabaseFile: dbFile,
      );

      final second = await bootstrap.open();
      expect(second.isOpened, isTrue, reason: second.message);
      final products =
          await second.database!.select(second.database!.localProducts).get();
      expect(products.map((row) => row.id), ['P1']);
      expect(await File('${dbFile.path}.pre_restore').exists(), isTrue);
      await second.database!.close();
    }, skip: onWindows ? false : 'Windows DPAPI only');
  });

  group('Wave 0: document and shift ids', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('an implicitly opened POS shift is queued with its local id',
        () async {
      var counter = 0;
      final resolver =
          LocalCashboxShiftResolver(db, newId: () => 'id-${++counter}');
      final shift = await resolver.resolveOrOpen(
        branchId: 'B1',
        employeeId: 'E1',
        at: DateTime.utc(2026, 12, 24, 10),
      );

      final outbox = await db.select(db.syncOutbox).getSingle();
      expect(outbox.eventType, 'sync_shift_open_close');
      final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
      expect(payload['p_action'], 'open');
      expect(payload['p_shift_id'], shift.id);
    });
  });

  group('Wave 0: refunds and balances', () {
    late Phase1Database db;

    setUp(() async {
      db = Phase1Database(NativeDatabase.memory());
      await db.into(db.localCustomers).insert(
            LocalCustomersCompanion.insert(
              id: 'C1',
              name: const Value('عميل'),
              balancePiasters: const Value(500),
            ),
          );
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: 'INV-1',
              clientTxUuid: 'TX-INV',
              invoiceNumber: 'INV-1',
              branchId: 'B1',
              customerId: const Value('C1'),
              subtotalPiasters: const Value(1000),
              discountPiasters: const Value(100),
              totalPiasters: 900,
              paidPiasters: 400,
              clientCreatedAt: DateTime.utc(2026, 12, 1),
            ),
          );
      await db.into(db.localSalesInvoiceItems).insert(
            LocalSalesInvoiceItemsCompanion.insert(
              id: 'ITEM-1',
              invoiceId: 'INV-1',
              productId: 'P1',
              qtyThousandths: 1000,
              unitPricePiasters: 1000,
              lineTotalPiasters: 1000,
            ),
          );
    });

    tearDown(() => db.close());

    PosReturnRequest returnRequest() => PosReturnRequest(
          returnId: 'RET-1',
          clientTxUuid: 'TX-RET',
          returnNumber: 'RET-1',
          originalInvoiceId: 'INV-1',
          branchId: 'B1',
          employeeId: 'E1',
          lines: const [
            PosReturnLineInput(
              invoiceItemId: 'ITEM-1',
              productId: 'P1',
              productName: 'صنف',
              quantityThousandths: 1000,
            ),
          ],
          clientCreatedAt: DateTime.utc(2026, 12, 10),
          isOwnerDevice: true,
          isOnline: true,
        );

    test('a return refunds the net value and reduces the customer balance',
        () async {
      final result = await PosReturnService(db: db).createReturn(returnRequest());

      expect(result.totalReturnPiasters, 900,
          reason: '1000 goods with a 100 invoice discount');
      expect(result.debtReducedPiasters, 500);
      expect(result.cashRefundPiasters, 400);
      expect(result.journal.isBalanced, isTrue);

      final customer = await db.select(db.localCustomers).getSingle();
      expect(customer.balancePiasters, 0);
    });

    test('a second return never refunds more than the settled remainder',
        () async {
      await db.into(db.localSalesReturns).insert(
            LocalSalesReturnsCompanion.insert(
              id: 'RET-0',
              originalInvoiceId: const Value('INV-1'),
              receivingBranchId: const Value('B1'),
              status: const Value('posted'),
              totalReturnPiasters: const Value(400),
              cashRefundPiasters: const Value(400),
              clientCreatedAt: Value(DateTime.utc(2026, 12, 5)),
            ),
          );

      final result = await PosReturnService(db: db).createReturn(returnRequest());

      expect(result.totalReturnPiasters, 500,
          reason: 'open 500 + (settled 400 - refunded 400)');
      expect(result.cashRefundPiasters, 0);
      expect(result.debtReducedPiasters, 500);
      expect(result.journal.isBalanced, isTrue);
    });

    test('cancelling a sale refunds its cash only and restores consumed credit',
        () async {
      await (db.update(db.localSalesInvoices)
            ..where((t) => t.id.equals('INV-1')))
          .write(const LocalSalesInvoicesCompanion(
        paidPiasters: Value(700),
        remainingPiasters: Value(200),
      ));
      await (db.update(db.localCustomers)
            ..where((t) => t.id.equals('C1')))
          .write(const LocalCustomersCompanion(balancePiasters: Value(200)));
      await db.into(db.localCashboxMovements).insert(
            LocalCashboxMovementsCompanion.insert(
              id: 'CM-1',
              sourceType: const Value('sale'),
              sourceId: const Value('INV-1'),
              direction: const Value('in'),
              amountPiasters: const Value(400),
              createdAt: Value(DateTime.utc(2026, 12, 1)),
            ),
          );

      final result = await PosInvoiceCancelService(db: db).cancel(
        PosInvoiceCancelRequest(
          invoiceId: 'INV-1',
          reversalInvoiceId: 'REV-1',
          clientTxUuid: 'TX-CAN',
          branchId: 'B1',
          employeeId: 'E1',
          clientCreatedAt: DateTime.utc(2026, 12, 10),
          canCancelInvoice: true,
        ),
      );

      expect(result.cashRefundPiasters, 400);
      expect(result.customerBalanceReducedPiasters, 500);
      final customer = await db.select(db.localCustomers).getSingle();
      expect(customer.balancePiasters, -300,
          reason: 'the 300 consumed credit comes back');
      final reversal = await (db.select(db.localSalesInvoices)
            ..where((t) => t.id.equals('REV-1')))
          .getSingle();
      expect(reversal.paidPiasters, -400);
      expect(reversal.remainingPiasters, -500);
    });

    test('a payment reduces the balance by the whole amount paid', () async {
      var counter = 0;
      final result = await PosCreditPaymentService(
        db: db,
        newId: () => 'id-${++counter}',
      ).pay(
        PosCreditPaymentRequest(
          paymentId: 'PAY-1',
          clientTxUuid: 'TX-PAY',
          receiptNumber: 'R-1',
          customerId: 'C1',
          branchId: 'B1',
          employeeId: 'E1',
          amountPiasters: 800,
          clientCreatedAt: DateTime.utc(2026, 12, 10),
        ),
      );
      expect(result.allocatedPiasters, 500);
      expect(result.unallocatedPiasters, 300);
      expect(result.customerBalanceAfterPiasters, -300);
    });
  });

  group('Wave 0: offline restart', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('the profile cache round-trips and never clears a local PIN',
        () async {
      final cache = LocalProfileCache(db);
      await cache.write(_snapshot());
      final read = await cache.read('U1');
      expect(read, isNotNull);
      expect(read!.pinCredential!.verify('1234'), isTrue);
      expect(read.flags['can_purchase'], isTrue);

      await cache.write(AuthUserSnapshot(
        id: 'U1',
        email: 'u1@shop.test',
        displayName: 'المستخدم',
        role: 'owner',
        branchId: 'B1',
        flags: const {},
      ));
      final after = await cache.read('U1');
      expect(after!.pinCredential, isNotNull, reason: 'server snapshot has no PIN');
    });

    test('restore falls back to the cached profile when offline', () async {
      final gateway = _FakeAuthGateway()..offline = true;
      final repository = AuthRepository(
        gateway: gateway,
        security: InMemorySecurityStateStore(
          SecurityStateSnapshot(
            lastOnlineVerifiedAt: DateTime.utc(2026, 12, 24),
            lastKnownUtcAt: DateTime.utc(2026, 12, 24),
          ),
        ),
        cachedProfile: () async => _snapshot(),
      );

      final session = await repository.restore();
      expect(session, isNotNull);
      expect(session!.isOnline, isFalse);
      expect(session.isOwner, isTrue);
      expect(session.pinCredential, isNotNull);
    });

    test('restore loads the server profile when it is reachable', () async {
      final gateway = _FakeAuthGateway()..user = _snapshot(role: 'employee');
      final repository = AuthRepository(
        gateway: gateway,
        security: InMemorySecurityStateStore(),
      );
      final session = await repository.restore();
      expect(session!.isOnline, isFalse,
          reason: 'connectivity is not tracked after restore');
      expect(session.isOwner, isFalse);
    });
  });
}
