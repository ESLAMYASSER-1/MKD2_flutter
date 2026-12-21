import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/synchronization/foundation_pull_appliers.dart';
import 'package:shop_manager/data/synchronization/sync_engine.dart';
import 'package:shop_manager/data/synchronization/sync_transport.dart';
import 'package:shop_manager/features/authentication/domain/app_session.dart';
import 'package:shop_manager/features/authentication/domain/offline_session_policy.dart';
import 'package:shop_manager/features/authentication/domain/permission_set.dart';

class FakeSyncTransport implements SyncTransport {
  final List<String> pushedEvents = [];
  final Map<String, List<PullRow>> tableRows = {};
  final PushResult Function(String eventType, Map<String, dynamic> payload)?
      pushResultFor;
  int pullCalls = 0;

  FakeSyncTransport({this.pushResultFor});

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async {
    pushedEvents.add(eventType);
    return pushResultFor?.call(eventType, payload) ??
        const PushResult.committed(committedServerSyncSeq: 1);
  }

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    pullCalls++;
    final all = [...(tableRows[table] ?? const <PullRow>[])]
      ..sort((a, b) => a.syncSeq.compareTo(b.syncSeq));
    final remaining = all.where((r) => r.syncSeq > afterSyncSeq).toList();
    final page = remaining.take(limit).toList();
    return PullPage(rows: page, hasMore: remaining.length > page.length);
  }
}

PermissionSet employeePermissions() => PermissionSet.fromFlags(
      isOwner: false,
      flags: const {
        'can_payout': true,
        'can_expense': true,
        'can_purchase': false,
      },
    );

AppSession employeeSession({
  bool online = false,
  DateTime? lastOnline,
  DateTime? lastKnown,
  Duration elapsed = Duration.zero,
  Duration unverified = Duration.zero,
}) =>
    AppSession(
      userId: 'u1',
      displayName: 'Employee',
      branchId: 'B1',
      permissions: employeePermissions(),
      isOnline: online,
      lastOnlineVerifiedAtUtc: lastOnline,
      lastKnownUtcAt: lastKnown,
      monotonicElapsed: elapsed,
      unverifiedAppUsage: unverified,
    );

void main() {
  group('Phase 3 foundation: permissions', () {
    test('flag set per permission and owner bypass', () {
      final employee = employeePermissions();
      expect(employee.can(PermissionFlag.canPayout), isTrue);
      expect(employee.can(PermissionFlag.canExpense), isTrue);
      expect(employee.can(PermissionFlag.canPurchase), isFalse);
      expect(employee.can(PermissionFlag.canTransferCashbox), isFalse);

      final owner = PermissionSet.fromFlags(isOwner: true, flags: const {});
      for (final flag in PermissionFlag.values) {
        expect(owner.can(flag), isTrue, reason: flag.dbColumn);
      }
    });

    test('C8: marking transport done is not gated by the flag', () {
      final employee = employeePermissions();
      expect(employee.can(PermissionFlag.canMarkTransportDone), isFalse);
      expect(employee.canMarkTransportDone(), isTrue);
    });
  });

  group('Phase 3 foundation: 72h offline session', () {
    final verifiedAt = DateTime.utc(2026, 12, 1, 10);

    test('online session is always allowed', () {
      final decision = evaluateOfflineSession(
        session: employeeSession(online: true, lastOnline: verifiedAt),
        osNowUtc: verifiedAt.add(const Duration(days: 30)),
      );
      expect(decision.allowed, isTrue);
      expect(decision.expired, isFalse);
    });

    test('offline within 72h is allowed; beyond 72h is expired', () {
      final within = evaluateOfflineSession(
        session: employeeSession(lastOnline: verifiedAt),
        osNowUtc: verifiedAt.add(const Duration(hours: 71)),
      );
      expect(within.allowed, isTrue);
      expect(within.expired, isFalse);

      final beyond = evaluateOfflineSession(
        session: employeeSession(lastOnline: verifiedAt),
        osNowUtc: verifiedAt.add(const Duration(hours: 73)),
      );
      expect(beyond.allowed, isFalse);
      expect(beyond.expired, isTrue);
      expect(beyond.internetRequired, isTrue);
    });

    test('rolling the OS clock back cannot bypass the limit (protected clock)', () {
      final decision = evaluateOfflineSession(
        session: employeeSession(
          lastOnline: verifiedAt,
          lastKnown: verifiedAt.add(const Duration(hours: 70)),
          elapsed: const Duration(hours: 10),
        ),
        // Raw OS clock claims only 1 hour passed.
        osNowUtc: verifiedAt.add(const Duration(hours: 1)),
      );
      expect(decision.clockRollbackWarning, isTrue);
      expect(decision.protectedNowUtc,
          verifiedAt.add(const Duration(hours: 80)));
      expect(decision.allowed, isFalse);
      expect(decision.expired, isTrue);
    });

    test('24h cumulative unverified usage requires internet', () {
      final decision = evaluateOfflineSession(
        session: employeeSession(
          lastOnline: verifiedAt,
          unverified: const Duration(hours: 24),
        ),
        osNowUtc: verifiedAt.add(const Duration(hours: 1)),
      );
      expect(decision.internetRequired, isTrue);
      expect(decision.allowed, isFalse);
    });
  });

  group('Phase 3 foundation: local stock deltas', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('unconfirmed deltas are added to server stock; confirmation clears them', () async {
      final ledger = LocalStockDeltaLedger(db);
      await ledger.applyDelta(
        txUuid: 'tx1',
        branchId: 'B1',
        productId: 'p1',
        qtyDeltaThousandths: -2,
        reservedDeltaThousandths: 1,
      );
      final before = await ledger.effectiveStock(
        serverQuantityThousandths: 10,
        serverReservedThousandths: 3,
        branchId: 'B1',
        productId: 'p1',
      );
      expect(before.effectiveQuantityThousandths, 8);
      expect(before.effectiveReservedThousandths, 4);
      expect(before.effectiveSellableThousandths, 4);

      await ledger.confirmTransaction('tx1');
      final after = await ledger.effectiveStock(
        serverQuantityThousandths: 10,
        serverReservedThousandths: 3,
        branchId: 'B1',
        productId: 'p1',
      );
      expect(after.unconfirmedQtyDeltaThousandths, 0);
      expect(after.effectiveQuantityThousandths, 10);
    });
  });

  group('Phase 3 foundation: sync engine', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    Future<void> insertOutbox({
      required String id,
      required String txUuid,
      String? dependsOn,
      String eventType = 'sync_document',
      int minute = 0,
    }) async {
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: id,
              clientTxUuid: txUuid,
              dependsOnTxUuid: Value(dependsOn),
              eventType: eventType,
              payloadJson: jsonEncode({'tx': txUuid}),
              createdAt: DateTime.utc(2026, 12, 21, 10, minute),
            ),
          );
    }

    Future<Map<String, String>> outboxStatuses() async {
      final rows = await db.select(db.syncOutbox).get();
      return {for (final r in rows) r.clientTxUuid: r.status};
    }

    test('push commits entries and holds dependents of a rejected entry', () async {
      await insertOutbox(id: 'o1', txUuid: 'txA', minute: 0);
      await insertOutbox(id: 'o2', txUuid: 'txB', dependsOn: 'txA', minute: 1);
      await insertOutbox(id: 'o3', txUuid: 'txC', minute: 2);

      final transport = FakeSyncTransport(
        pushResultFor: (eventType, payload) => payload['tx'] == 'txA'
            ? const PushResult.rejected(conflictType: 'rejected_operation')
            : const PushResult.committed(committedServerSyncSeq: 5),
      );
      final engine = SyncEngine(db: db, transport: transport, appliers: const {});

      final report = await engine.pushPending();
      expect(report.pushed, 1); // txC
      expect(report.rejected, 1); // txA
      expect(report.held, 1); // txB
      expect(transport.pushedEvents.length, 2); // txB never pushed
      expect(await outboxStatuses(), {
        'txA': OutboxDbStatus.rejectedReview,
        'txB': OutboxDbStatus.heldDependency,
        'txC': OutboxDbStatus.synced,
      });
    });

    test('transient error keeps the entry pending with a retry count', () async {
      await insertOutbox(id: 'o1', txUuid: 'txA');
      final transport = FakeSyncTransport(
        pushResultFor: (_, _) => const PushResult.transientError('timeout'),
      );
      final engine = SyncEngine(db: db, transport: transport, appliers: const {});

      final report = await engine.pushPending();
      expect(report.transientErrors, 1);
      final row = await db.select(db.syncOutbox).getSingle();
      expect(row.status, OutboxDbStatus.pending);
      expect(row.retryCount, 1);
      expect(row.lastError, 'timeout');
    });

    test('pull applies rows in order, advances the cursor, and is idempotent', () async {
      final transport = FakeSyncTransport();
      final applied = <String>[];
      transport.tableRows['sales_invoices'] = [
        const PullRow(table: 'sales_invoices', syncSeq: 2, data: {'id': 'i2'}),
        const PullRow(table: 'sales_invoices', syncSeq: 1, data: {'id': 'i1'}),
        const PullRow(table: 'sales_invoices', syncSeq: 3, data: {'id': 'i3'}),
      ];
      final engine = SyncEngine(
        db: db,
        transport: transport,
        pullBatchSize: 2,
        appliers: {
          'sales_invoices': (row) async => applied.add(row['id'] as String),
        },
      );

      final first = await engine.pullTable('sales_invoices');
      expect(applied, ['i1', 'i2', 'i3']);
      expect(first.cursor, 3);

      final second = await engine.pullTable('sales_invoices');
      expect(second.appliedRows, 0);
      expect(applied, ['i1', 'i2', 'i3']);
      final cursor = await db.select(db.syncCursors).getSingle();
      expect(cursor.lastSyncSeq, 3);
    });

    test('a failing applier does not advance the cursor', () async {
      final transport = FakeSyncTransport();
      transport.tableRows['sales_invoices'] = [
        const PullRow(table: 'sales_invoices', syncSeq: 1, data: {'id': 'i1'}),
        const PullRow(table: 'sales_invoices', syncSeq: 2, data: {'id': 'bad'}),
      ];
      final engine = SyncEngine(
        db: db,
        transport: transport,
        appliers: {
          'sales_invoices': (row) async {
            if (row['id'] == 'bad') throw StateError('apply failed');
            await db.into(db.localProducts).insert(
                  LocalProductsCompanion.insert(
                    id: row['id'] as String,
                    code: 'C-${row['id']}',
                    name: 'Pulled',
                    sellingPricePiasters: 1,
                  ),
                );
          },
        },
      );

      await expectLater(engine.pullTable('sales_invoices'), throwsStateError);
      // The whole page transaction rolled back: no applied row and no cursor.
      expect(await db.select(db.localProducts).get(), isEmpty);
      expect(await db.select(db.syncCursors).get(), isEmpty);
    });

    test('runOnce pushes then pulls every requested table', () async {      await insertOutbox(id: 'o1', txUuid: 'txA');
      final transport = FakeSyncTransport();
      transport.tableRows['branches'] = [
        const PullRow(table: 'branches', syncSeq: 1, data: {'id': 'B1'}),
      ];
      transport.tableRows['products'] = [
        const PullRow(table: 'products', syncSeq: 1, data: {'id': 'P1'}),
      ];
      final pulled = <String>[];
      final engine = SyncEngine(
        db: db,
        transport: transport,
        appliers: {
          'branches': (row) async => pulled.add('B:${row['id']}'),
          'products': (row) async => pulled.add('P:${row['id']}'),
        },
      );

      final report = await engine.runOnce(tables: ['branches', 'products']);
      expect(report.push.pushed, 1);
      expect(report.pulls.length, 2);
      expect(pulled, ['B:B1', 'P:P1']);
    });

    test('foundation sales_invoice applier upserts the pulled row', () async {
      final applier = foundationPullAppliers(db)['sales_invoices']!;
      await applier({
        'id': 'i1',
        'client_tx_uuid': 'tx1',
        'invoice_number': 'INV-1',
        'branch_id': 'B1',
        'total_piasters': 1000,
        'paid_piasters': 400,
        'client_created_at': '2026-12-21T10:00:00Z',
      });
      final row = await db.select(db.localSalesInvoices).getSingle();
      expect(row.invoiceNumber, 'INV-1');
      expect(row.branchId, 'B1');
      expect(row.syncStatus, 'synced');
      expect(row.clientCreatedAt.toUtc(), DateTime.utc(2026, 12, 21, 10));
    });
  });
}
