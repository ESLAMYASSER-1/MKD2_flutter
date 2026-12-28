import '../../../data/local/phase1_db.dart';
import '../../reports/application/period_report_service.dart';

/// Aggregated data for the main dashboard: today's branch performance plus
/// the sync/backup state that needs attention on the home screen.
class DashboardSummary {
  const DashboardSummary({
    required this.today,
    required this.pendingSyncCount,
    required this.heldSyncCount,
    required this.failedSyncCount,
    required this.lastSyncAt,
    required this.lastBackupAt,
  });

  /// Today's branch report (sales, returns, cash, credit, ...).
  final PeriodReport today;

  /// Outbox rows waiting to be pushed.
  final int pendingSyncCount;

  /// Outbox rows held because of an unresolved dependency.
  final int heldSyncCount;

  /// Rejected rows or rows that failed with an error and need review.
  final int failedSyncCount;

  /// Latest successful pull timestamp across sync cursors.
  final DateTime? lastSyncAt;

  /// Last successful encrypted backup timestamp (Owner).
  final DateTime? lastBackupAt;

  bool get hasSyncFailures => failedSyncCount > 0;

  int get awaitingSyncCount => pendingSyncCount + heldSyncCount;
}

/// Loads the dashboard summary from the local mirror.
class DashboardSummaryService {
  const DashboardSummaryService(this.db);

  final Phase1Database db;

  Future<DashboardSummary> load({
    required String branchId,
    DateTime? now,
  }) async {
    final at = now ?? DateTime.now();
    final today = await PeriodReportService(db)
        .build(branchId: branchId, from: at, to: at);

    final outbox = await db.select(db.syncOutbox).get();
    final failed = outbox
        .where(
          (row) =>
              row.status == 'rejected_review' ||
              ((row.status == 'pending' || row.status == 'held_dependency') &&
                  row.lastError != null &&
                  row.lastError!.isNotEmpty),
        )
        .length;
    final pending = outbox.where((row) => row.status == 'pending').length;
    final held = outbox.where((row) => row.status == 'held_dependency').length;

    final cursors = await db.select(db.syncCursors).get();
    DateTime? lastSyncAt;
    for (final cursor in cursors) {
      final syncedAt = cursor.lastSyncedAt;
      if (syncedAt != null &&
          (lastSyncAt == null || syncedAt.isAfter(lastSyncAt))) {
        lastSyncAt = syncedAt;
      }
    }

    final security = await (db.select(
      db.localSecurityStates,
    )..where((t) => t.id.equals('singleton'))).getSingleOrNull();

    return DashboardSummary(
      today: today,
      pendingSyncCount: pending,
      heldSyncCount: held,
      failedSyncCount: failed,
      lastSyncAt: lastSyncAt,
      lastBackupAt: security?.lastBackupAt,
    );
  }
}
