import 'dart:convert';

import 'package:drift/drift.dart';

import '../local/phase1_db.dart';
import 'conflict_mapper.dart';

/// Drift-backed Owner review queue for sync conflicts.
class SyncConflictRepository implements SyncConflictSink {
  final Phase1Database db;

  const SyncConflictRepository(this.db);

  @override
  Future<void> record(SyncConflictRecord conflict) async {
    await db.into(db.localSyncConflicts).insertOnConflictUpdate(
          LocalSyncConflictsCompanion(
            id: Value(conflict.id),
            clientTxUuid: Value(conflict.clientTxUuid),
            conflictType: Value(conflict.conflictType),
            branchId: Value(conflict.branchId),
            actorId: Value(conflict.actorId),
            payload: Value(jsonEncode(conflict.payload)),
            status: Value(conflict.status.dbValue),
            resolutionNotes: Value(conflict.resolutionNotes),
            resolvedBy: Value(conflict.resolvedBy),
            createdAt: Value(conflict.createdAt),
            resolvedAt: Value(conflict.resolvedAt),
          ),
        );
  }

  Future<List<SyncConflictRecord>> pending() async {
    final rows = await (db.select(db.localSyncConflicts)
          ..where((t) => t.status.equals(SyncConflictStatus.pending.dbValue))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();
    return rows.map(_fromRow).toList();
  }

  Future<void> saveResolution(ConflictResolutionResult result) async {
    final record = result.record;
    await (db.update(db.localSyncConflicts)
          ..where((t) => t.id.equals(record.id)))
        .write(
      LocalSyncConflictsCompanion(
        status: Value(record.status.dbValue),
        resolutionNotes: Value(record.resolutionNotes),
        resolvedBy: Value(record.resolvedBy),
        resolvedAt: Value(record.resolvedAt),
      ),
    );
  }

  SyncConflictRecord _fromRow(LocalSyncConflict row) {
    Map<String, Object?> payload = const {};
    try {
      final decoded = jsonDecode(row.payload);
      if (decoded is Map) payload = Map<String, Object?>.from(decoded);
    } catch (_) {
      // Keep malformed payloads out of the UI but do not drop the row.
    }
    return SyncConflictRecord(
      id: row.id,
      conflictType: row.conflictType,
      clientTxUuid: row.clientTxUuid,
      branchId: row.branchId,
      actorId: row.actorId,
      payload: payload,
      status: SyncConflictStatus.fromDb(row.status),
      resolutionNotes: row.resolutionNotes,
      resolvedBy: row.resolvedBy,
      createdAt: row.createdAt ?? DateTime.utc(1970),
      resolvedAt: row.resolvedAt,
    );
  }
}
