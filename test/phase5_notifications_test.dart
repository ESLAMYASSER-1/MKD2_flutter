import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/constants/app_limits.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/notifications/application/notification_service.dart';

void main() {
  late Phase1Database db;
  final now = DateTime.utc(2026, 12, 22, 12);

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    await db.into(db.localSecurityStates).insert(
          LocalSecurityStatesCompanion.insert(
            lastBackupAt: Value(now.subtract(const Duration(hours: 2))),
          ),
        );
  });

  tearDown(() => db.close());

  Future<List<AppAlert>> build({
    bool ownerView = true,
    int databaseSizeBytes = 0,
  }) =>
      NotificationService(db).build(
        branchId: 'B1',
        ownerView: ownerView,
        databaseSizeBytes: databaseSizeBytes,
        now: now,
      );

  test('a healthy database has no alerts', () async {
    expect(await build(), isEmpty);
  });

  test('low and negative stock are reported', () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'صنف منخفض',
            sellingPricePiasters: 1000,
            minStockThousandths: const Value(5000),
          ),
        );
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'صنف سالب',
            sellingPricePiasters: 1000,
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(1000),
          ),
        );
    await db.into(db.localStockDeltas).insert(
          LocalStockDeltasCompanion.insert(
            txUuid: 'TX-1',
            branchId: 'B1',
            productId: 'P2',
            qtyDeltaThousandths: const Value(-2000),
          ),
        );

    final alerts = await build();
    expect(alerts, hasLength(2));
    expect(alerts.first.kind, AppAlertKind.negativeStock);
    expect(alerts.first.severity, AppAlertSeverity.critical);
    expect(alerts.first.detailAr, contains('صنف سالب'));
    expect(alerts.last.kind, AppAlertKind.lowStock);
    expect(alerts.last.detailAr, contains('صنف منخفض'));
  });

  test('failed sync is critical and hides the pending info', () async {
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: 'O1',
            clientTxUuid: 'TX-1',
            eventType: 'sync_sale',
            payloadJson: '{}',
            createdAt: now,
          ),
        );
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: 'O2',
            clientTxUuid: 'TX-2',
            eventType: 'sync_payment',
            payloadJson: '{}',
            retryCount: const Value(2),
            lastError: const Value('timeout'),
            createdAt: now,
          ),
        );

    final alerts = await build();
    expect(alerts, hasLength(1));
    expect(alerts.single.kind, AppAlertKind.failedSync);
    expect(alerts.single.detailAr, contains('timeout'));
  });

  test('a synced row with a stale error does not alert', () async {
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: 'O1',
            clientTxUuid: 'TX-1',
            eventType: 'sync_sale',
            payloadJson: '{}',
            status: const Value('synced'),
            retryCount: const Value(3),
            lastError: const Value('timeout'),
            createdAt: now,
          ),
        );

    expect(await build(), isEmpty);
  });

  test('a rejected row alerts for review', () async {
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: 'O1',
            clientTxUuid: 'TX-1',
            eventType: 'sync_sale',
            payloadJson: '{}',
            status: const Value('rejected_review'),
            createdAt: now,
          ),
        );

    final alerts = await build();
    expect(alerts.single.kind, AppAlertKind.failedSync);
  });

  test('pending sync alone is an info alert', () async {
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: 'O1',
            clientTxUuid: 'TX-1',
            eventType: 'sync_sale',
            payloadJson: '{}',
            createdAt: now,
          ),
        );
    final alerts = await build();
    expect(alerts.single.kind, AppAlertKind.pendingSync);
    expect(alerts.single.severity, AppAlertSeverity.info);
  });

  test('database size warns at 70% and is critical at the limit', () async {
    final warning = await build(
      databaseSizeBytes: (AppLimits.dbLimitBytes * 80) ~/ 100,
    );
    expect(warning.single.kind, AppAlertKind.databaseSize);
    expect(warning.single.severity, AppAlertSeverity.warning);

    final critical = await build(
      databaseSizeBytes: AppLimits.dbLimitBytes,
    );
    expect(critical.single.severity, AppAlertSeverity.critical);
  });

  test('overdue installments are summed for this branch only', () async {
    await db.into(db.localInstallmentSchedules).insert(
          LocalInstallmentSchedulesCompanion.insert(
            id: 'I1',
            branchId: const Value('B1'),
            dueDate: Value(now.subtract(const Duration(days: 1))),
            amountPiasters: const Value(10000),
            paidPiasters: const Value(2000),
          ),
        );
    await db.into(db.localInstallmentSchedules).insert(
          LocalInstallmentSchedulesCompanion.insert(
            id: 'I2',
            branchId: const Value('B1'),
            dueDate: Value(now.add(const Duration(days: 3))),
            amountPiasters: const Value(5000),
          ),
        );
    await db.into(db.localInstallmentSchedules).insert(
          LocalInstallmentSchedulesCompanion.insert(
            id: 'I3',
            branchId: const Value('B2'),
            dueDate: Value(now.subtract(const Duration(days: 2))),
            amountPiasters: const Value(7000),
          ),
        );

    final alerts = await build();
    expect(alerts.single.kind, AppAlertKind.overdueInstallments);
    expect(alerts.single.detailAr, contains('80.00'));
    expect(alerts.single.count, 1);
  });

  test('an overdue backup is an Owner-only alert', () async {
    await (db.update(db.localSecurityStates)
          ..where((t) => t.id.equals('singleton')))
        .write(
      LocalSecurityStatesCompanion(
        lastBackupAt: Value(now.subtract(const Duration(days: 3))),
      ),
    );

    final ownerAlerts = await build(ownerView: true);
    expect(ownerAlerts.single.kind, AppAlertKind.overdueBackup);

    final employeeAlerts = await build(ownerView: false);
    expect(employeeAlerts, isEmpty);
  });
}
