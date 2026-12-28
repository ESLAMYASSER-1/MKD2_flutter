import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/dashboard/application/dashboard_summary_service.dart';

void main() {
  late Phase1Database db;
  final now = DateTime.utc(2026, 12, 28, 12);

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<void> addInvoice({
    required String id,
    required String branchId,
    required DateTime at,
    required int total,
    int paid = 0,
    int remaining = 0,
    String saleType = 'standard',
    String status = 'posted',
  }) async {
    await db
        .into(db.localSalesInvoices)
        .insert(
          LocalSalesInvoicesCompanion.insert(
            id: id,
            clientTxUuid: 'tx-$id',
            invoiceNumber: 'INV-$id',
            branchId: branchId,
            totalPiasters: total,
            paidPiasters: paid,
            remainingPiasters: Value(remaining),
            saleType: Value(saleType),
            status: Value(status),
            clientCreatedAt: at,
          ),
        );
  }

  test('empty database has a zeroed summary', () async {
    final summary = await DashboardSummaryService(db)
        .load(branchId: 'B1', now: now);

    expect(summary.today.salesCount, 0);
    expect(summary.today.salesTotalPiasters, 0);
    expect(summary.today.returnsCount, 0);
    expect(summary.today.netCashPiasters, 0);
    expect(summary.pendingSyncCount, 0);
    expect(summary.heldSyncCount, 0);
    expect(summary.failedSyncCount, 0);
    expect(summary.awaitingSyncCount, 0);
    expect(summary.lastSyncAt, isNull);
    expect(summary.lastBackupAt, isNull);
    expect(summary.hasSyncFailures, isFalse);
  });

  test(
    'aggregates today for the selected branch and exposes sync state',
    () async {
      final earlierSync = DateTime.utc(2026, 12, 28, 8);
      final latestSync = DateTime.utc(2026, 12, 28, 9, 30);
      final lastBackup = DateTime.utc(2026, 12, 27, 22);

      // Today's posted invoice for this branch.
      await addInvoice(
        id: 'I1',
        branchId: 'B1',
        at: DateTime.utc(2026, 12, 28, 9),
        total: 125000,
        paid: 100000,
        remaining: 25000,
      );
      // Another branch, another day, reversed invoice and a deposit reservation
      // must not be counted as today's sales.
      await addInvoice(
        id: 'I2',
        branchId: 'B2',
        at: DateTime.utc(2026, 12, 28, 9),
        total: 50000,
        paid: 50000,
      );
      await addInvoice(
        id: 'I3',
        branchId: 'B1',
        at: DateTime.utc(2026, 12, 27, 9),
        total: 80000,
        paid: 80000,
      );
      await addInvoice(
        id: 'I4',
        branchId: 'B1',
        at: DateTime.utc(2026, 12, 28, 10),
        total: 40000,
        paid: 40000,
        status: 'reversed',
      );
      await addInvoice(
        id: 'I5',
        branchId: 'B1',
        at: DateTime.utc(2026, 12, 28, 11),
        total: 30000,
        paid: 30000,
        saleType: 'deposit_reservation',
      );

      await db
          .into(db.localSalesReturns)
          .insert(
            LocalSalesReturnsCompanion.insert(
              id: 'R1',
              receivingBranchId: const Value('B1'),
              totalReturnPiasters: const Value(15000),
              clientCreatedAt: Value(DateTime.utc(2026, 12, 28, 10)),
            ),
          );
      await db
          .into(db.localSalesReturns)
          .insert(
            LocalSalesReturnsCompanion.insert(
              id: 'R2',
              receivingBranchId: const Value('B2'),
              totalReturnPiasters: const Value(7000),
              clientCreatedAt: Value(DateTime.utc(2026, 12, 28, 10)),
            ),
          );

      await db
          .into(db.localCashboxMovements)
          .insert(
            LocalCashboxMovementsCompanion.insert(
              id: 'M1',
              branchId: const Value('B1'),
              direction: const Value('in'),
              amountPiasters: const Value(100000),
              paymentMethod: const Value('cash'),
              createdAt: Value(DateTime.utc(2026, 12, 28, 9)),
            ),
          );
      await db
          .into(db.localCashboxMovements)
          .insert(
            LocalCashboxMovementsCompanion.insert(
              id: 'M2',
              branchId: const Value('B1'),
              direction: const Value('out'),
              amountPiasters: const Value(20000),
              paymentMethod: const Value('cash'),
              createdAt: Value(DateTime.utc(2026, 12, 28, 9)),
            ),
          );

      // Outbox: one clean pending, one failed pending, one held, one rejected,
      // and one synced row with a stale error that must be ignored.
      Future<void> addOutbox({
        required String id,
        required String status,
        String? lastError,
      }) async {
        await db
            .into(db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: id,
                clientTxUuid: 'tx-$id',
                eventType: 'sync_sale',
                payloadJson: '{}',
                status: Value(status),
                lastError: Value(lastError),
                createdAt: now,
              ),
            );
      }

      await addOutbox(id: 'O1', status: 'pending');
      await addOutbox(id: 'O2', status: 'pending', lastError: 'timeout');
      await addOutbox(id: 'O3', status: 'held_dependency');
      await addOutbox(id: 'O4', status: 'rejected_review');
      await addOutbox(id: 'O5', status: 'synced', lastError: 'old failure');

      await db
          .into(db.syncCursors)
          .insert(
            SyncCursorsCompanion.insert(
              tableKey: 'sales_invoices',
              lastSyncedAt: Value(earlierSync),
            ),
          );
      await db
          .into(db.syncCursors)
          .insert(
            SyncCursorsCompanion.insert(
              tableKey: 'branch_stock',
              lastSyncedAt: Value(latestSync),
            ),
          );
      await db
          .into(db.syncCursors)
          .insert(
            SyncCursorsCompanion.insert(
              tableKey: 'products',
              lastSyncSeq: const Value(3),
            ),
          );
      await db
          .into(db.localSecurityStates)
          .insert(
            LocalSecurityStatesCompanion.insert(
              lastBackupAt: Value(lastBackup),
            ),
          );

      final summary = await DashboardSummaryService(db)
          .load(branchId: 'B1', now: now);

      expect(summary.today.salesCount, 1);
      expect(summary.today.salesTotalPiasters, 125000);
      expect(summary.today.salesRemainingPiasters, 25000);
      expect(summary.today.returnsCount, 1);
      expect(summary.today.returnsTotalPiasters, 15000);
      expect(summary.today.cashInPiasters, 100000);
      expect(summary.today.cashOutPiasters, 20000);
      expect(summary.today.netCashPiasters, 80000);

      expect(summary.pendingSyncCount, 2);
      expect(summary.heldSyncCount, 1);
      expect(summary.failedSyncCount, 2);
      expect(summary.awaitingSyncCount, 3);
      expect(summary.hasSyncFailures, isTrue);
      expect(summary.lastSyncAt!.toUtc(), latestSync);
      expect(summary.lastBackupAt!.toUtc(), lastBackup);
    },
  );
}
