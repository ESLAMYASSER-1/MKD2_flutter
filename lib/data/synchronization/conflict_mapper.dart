import '../../domain/phase2_rules.dart' show SyncConflictTypes;
import 'sync_transport.dart';

enum SyncConflictStatus {
  pending('pending'),
  resolved('resolved'),
  ignored('ignored');

  final String dbValue;

  const SyncConflictStatus(this.dbValue);

  static SyncConflictStatus fromDb(String? value) {
    for (final status in values) {
      if (status.dbValue == value) return status;
    }
    return pending;
  }
}

/// One Owner-review conflict row (`sync_conflicts` / `local_sync_conflicts`).
class SyncConflictRecord {
  final String id;
  final String conflictType;
  final String? clientTxUuid;
  final String? branchId;
  final String? actorId;
  final Map<String, Object?> payload;
  final SyncConflictStatus status;
  final String? resolutionNotes;
  final String? resolvedBy;
  final DateTime createdAt;
  final DateTime? resolvedAt;

  const SyncConflictRecord({
    required this.id,
    required this.conflictType,
    required this.createdAt,
    this.clientTxUuid,
    this.branchId,
    this.actorId,
    this.payload = const {},
    this.status = SyncConflictStatus.pending,
    this.resolutionNotes,
    this.resolvedBy,
    this.resolvedAt,
  });

  SyncConflictRecord withResolution({
    required SyncConflictStatus status,
    String? notes,
    String? resolvedBy,
    DateTime? resolvedAt,
  }) =>
      SyncConflictRecord(
        id: id,
        conflictType: conflictType,
        clientTxUuid: clientTxUuid,
        branchId: branchId,
        actorId: actorId,
        payload: payload,
        status: status,
        resolutionNotes: notes ?? resolutionNotes,
        resolvedBy: resolvedBy ?? this.resolvedBy,
        createdAt: createdAt,
        resolvedAt: resolvedAt ?? this.resolvedAt,
      );
}

/// Sink used by the sync engine to persist conflicts.
abstract interface class SyncConflictSink {
  Future<void> record(SyncConflictRecord conflict);
}

/// Maps a rejected push onto an Owner-review conflict. Committed, transient and
/// 426 upgrade responses produce no conflict.
SyncConflictRecord? conflictFromPushResult({
  required String id,
  required String clientTxUuid,
  required PushResult result,
  required DateTime createdAt,
  String? branchId,
  String? actorId,
  Map<String, Object?> payload = const {},
}) {
  if (result.committed || result.transient || result.upgradeRequired) {
    return null;
  }
  return SyncConflictRecord(
    id: id,
    conflictType: result.conflictType ?? SyncConflictTypes.rejectedOperation,
    clientTxUuid: clientTxUuid,
    branchId: branchId,
    actorId: actorId,
    payload: {
      ...payload,
      if (result.errorCode != null) 'error_code': result.errorCode,
    },
    createdAt: createdAt,
  );
}

/// Parses a `sync_conflicts` row pulled from the server or read locally.
SyncConflictRecord? syncConflictFromRow(Map<String, Object?> row) {
  final id = row['id'] as String?;
  final type = row['conflict_type'] as String?;
  if (id == null || type == null) return null;
  final payloadRaw = row['payload'];
  Map<String, Object?> payload = const {};
  if (payloadRaw is Map) {
    payload = Map<String, Object?>.from(payloadRaw);
  }
  final createdAtRaw = row['created_at'];
  return SyncConflictRecord(
    id: id,
    conflictType: type,
    clientTxUuid: row['client_tx_uuid'] as String?,
    branchId: row['branch_id'] as String?,
    actorId: row['actor_id'] as String?,
    payload: payload,
    status: SyncConflictStatus.fromDb(row['status'] as String?),
    resolutionNotes: row['resolution_notes'] as String?,
    resolvedBy: row['resolved_by'] as String?,
    createdAt: createdAtRaw is DateTime
        ? createdAtRaw
        : DateTime.tryParse('${createdAtRaw ?? ''}') ?? DateTime.utc(1970),
    resolvedAt: row['resolved_at'] is DateTime
        ? row['resolved_at'] as DateTime
        : DateTime.tryParse('${row['resolved_at'] ?? ''}'),
  );
}

enum ConflictResolutionAction { retry, voidDependency, markResolved, ignore }

class ConflictResolutionResult {
  final SyncConflictRecord record;
  final String? outboxAction;

  const ConflictResolutionResult({required this.record, this.outboxAction});
}

/// Applies an Owner decision. `retry` re-queues the outbox entry, `voidDependency`
/// voids held dependents, the others only close the review row.
ConflictResolutionResult resolveConflict({
  required SyncConflictRecord conflict,
  required ConflictResolutionAction action,
  required DateTime nowUtc,
  String? notes,
  String? resolvedBy,
}) {
  switch (action) {
    case ConflictResolutionAction.retry:
      return ConflictResolutionResult(
        record: conflict.withResolution(
          status: SyncConflictStatus.resolved,
          notes: notes,
          resolvedBy: resolvedBy,
          resolvedAt: nowUtc,
        ),
        outboxAction: 'retry_pending',
      );
    case ConflictResolutionAction.voidDependency:
      return ConflictResolutionResult(
        record: conflict.withResolution(
          status: SyncConflictStatus.resolved,
          notes: notes,
          resolvedBy: resolvedBy,
          resolvedAt: nowUtc,
        ),
        outboxAction: 'void_dependency',
      );
    case ConflictResolutionAction.markResolved:
      return ConflictResolutionResult(
        record: conflict.withResolution(
          status: SyncConflictStatus.resolved,
          notes: notes,
          resolvedBy: resolvedBy,
          resolvedAt: nowUtc,
        ),
      );
    case ConflictResolutionAction.ignore:
      return ConflictResolutionResult(
        record: conflict.withResolution(
          status: SyncConflictStatus.ignored,
          notes: notes,
          resolvedBy: resolvedBy,
          resolvedAt: nowUtc,
        ),
      );
  }
}
