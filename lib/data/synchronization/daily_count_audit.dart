import 'package:drift/drift.dart';

import '../../domain/phase2_rules.dart' show findDailyRecordCountMismatches;
import '../local/phase1_db.dart';

/// Server-side row counts per table (normally from `rpc_daily_sync_audit`).
abstract interface class RemoteRecordCountGateway {
  Future<Map<String, int>> countByTable();
}

class DailyCountAuditReport {
  /// table -> (local, server)
  final Map<String, (int local, int server)> mismatches;
  final DateTime auditedAt;

  const DailyCountAuditReport({
    required this.mismatches,
    required this.auditedAt,
  });

  bool get alertOwner => mismatches.isNotEmpty;
}

/// Compares local and server row counts and records the audit time in
/// `sync_cursors`. Mismatches alert the Owner; nothing is deleted.
class DailyCountAuditor {
  static const String auditCursorKey = '__daily_count_audit__';

  final Phase1Database db;
  final RemoteRecordCountGateway remote;
  final DateTime Function() nowUtc;

  DailyCountAuditor({
    required this.db,
    required this.remote,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<DailyCountAuditReport> run({
    required Map<String, int> localCounts,
  }) async {
    final serverCounts = await remote.countByTable();
    final mismatches = findDailyRecordCountMismatches(
      localCounts: localCounts,
      serverCounts: serverCounts,
    );
    final auditedAt = nowUtc().toUtc();
    await db.into(db.syncCursors).insertOnConflictUpdate(
          SyncCursorsCompanion.insert(
            tableKey: auditCursorKey,
            lastDailyCountAuditAt: Value(auditedAt),
          ),
        );
    return DailyCountAuditReport(
      mismatches: mismatches,
      auditedAt: auditedAt,
    );
  }

  /// Counts local rows for a trusted table-name map (`label -> sql table name`).
  Future<Map<String, int>> countLocalRows(Map<String, String> tableToSqlName) async {
    final counts = <String, int>{};
    for (final entry in tableToSqlName.entries) {
      final row = await db
          .customSelect('select count(*) as c from ${entry.value}')
          .getSingle();
      counts[entry.key] = row.read<int>('c');
    }
    return counts;
  }
}
