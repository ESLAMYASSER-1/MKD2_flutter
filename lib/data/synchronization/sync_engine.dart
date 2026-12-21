import 'dart:convert';

import 'package:drift/drift.dart';

import '../local/phase1_db.dart';
import 'conflict_mapper.dart';
import 'sync_transport.dart';

/// Applies one pulled server row to the local Drift database.
typedef PullRowApplier = Future<void> Function(Map<String, Object?> row);

/// Outbox status strings stored in `sync_outbox.status` (Part 2 §3.4).
abstract final class OutboxDbStatus {
  static const pending = 'pending';
  static const synced = 'synced';
  static const rejectedReview = 'rejected_review';
  static const heldDependency = 'held_dependency';
  static const voidedDependency = 'voided_dependency';
}

class SyncPushReport {
  final int pushed;
  final int held;
  final int rejected;
  final int transientErrors;
  final bool upgradeRequired;

  const SyncPushReport({
    required this.pushed,
    required this.held,
    required this.rejected,
    required this.transientErrors,
    this.upgradeRequired = false,
  });
}

class SyncPullReport {
  final String table;
  final int appliedRows;
  final int cursor;

  const SyncPullReport({
    required this.table,
    required this.appliedRows,
    required this.cursor,
  });
}

class SyncRunReport {
  final SyncPushReport push;
  final List<SyncPullReport> pulls;

  const SyncRunReport({required this.push, required this.pulls});
}

/// Outbox push + incremental pull worker.
///
/// Push preserves dependency order: an entry whose dependency was rejected is
/// held (`held_dependency`) and never pushed; transient errors stay `pending`
/// with an incremented retry count. Pull applies rows in ascending `sync_seq`
/// inside a transaction and advances the per-table cursor only when every row
/// was applied, so a crash re-pulls idempotently.
class SyncEngine {
  final Phase1Database db;
  final SyncTransport transport;
  final Map<String, PullRowApplier> appliers;
  final SyncConflictSink? conflictSink;
  final int pullBatchSize;
  final int maxPullPagesPerTable;
  final DateTime Function() nowUtc;

  SyncEngine({
    required this.db,
    required this.transport,
    required this.appliers,
    this.conflictSink,
    this.pullBatchSize = 200,
    this.maxPullPagesPerTable = 1000,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  // -------------------------------------------------------------------------
  // Push
  // -------------------------------------------------------------------------
  Future<SyncPushReport> pushPending() async {
    final rows = await (db.select(db.syncOutbox)
          ..where((t) => t.status.isIn(
                [OutboxDbStatus.pending, OutboxDbStatus.heldDependency],
              ))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    final blocked = <String>{
      for (final row in rows)
        if (row.status == OutboxDbStatus.rejectedReview ||
            row.status == OutboxDbStatus.heldDependency ||
            row.status == OutboxDbStatus.voidedDependency)
          row.clientTxUuid,
    };

    var pushed = 0;
    var held = 0;
    var rejected = 0;
    var transientErrors = 0;
    var upgradeRequired = false;

    for (final row in rows) {
      if (row.status == OutboxDbStatus.heldDependency &&
          (row.dependsOnTxUuid == null || blocked.contains(row.dependsOnTxUuid))) {
        blocked.add(row.clientTxUuid);
        held++;
        continue;
      }
      if (row.dependsOnTxUuid != null && blocked.contains(row.dependsOnTxUuid)) {
        await _updateOutbox(
          row.id,
          const SyncOutboxCompanion(
            status: Value(OutboxDbStatus.heldDependency),
          ),
        );
        blocked.add(row.clientTxUuid);
        held++;
        continue;
      }

      final payload =
          Map<String, dynamic>.from(jsonDecode(row.payloadJson) as Map);
      final result = await transport.push(
        eventType: row.eventType,
        payload: payload,
      );

      if (result.upgradeRequired) {
        // 426: keep the row pending/intact and stop pushing this run.
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            lastError: Value(result.errorCode ?? '426_upgrade_required'),
          ),
        );
        upgradeRequired = true;
        break;
      }
      if (result.committed) {
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            status: const Value(OutboxDbStatus.synced),
            committedServerSyncSeq: Value(result.committedServerSyncSeq),
            syncedAppliedInPull: const Value(false),
            lastError: const Value(null),
          ),
        );
        pushed++;
      } else if (result.transient) {
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            retryCount: Value(row.retryCount + 1),
            lastError: Value(result.errorCode ?? 'transient_error'),
          ),
        );
        transientErrors++;
      } else {
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            status: const Value(OutboxDbStatus.rejectedReview),
            lastError: Value(result.conflictType ?? result.errorCode ?? 'server_rejected'),
          ),
        );
        blocked.add(row.clientTxUuid);
        rejected++;
        final conflict = conflictFromPushResult(
          id: 'conflict-${row.id}',
          clientTxUuid: row.clientTxUuid,
          result: result,
          createdAt: nowUtc(),
          branchId: payload['p_branch_id'] as String?,
          payload: {'event_type': row.eventType},
        );
        if (conflict != null) {
          await conflictSink?.record(conflict);
        }
      }
    }

    return SyncPushReport(
      pushed: pushed,
      held: held,
      rejected: rejected,
      transientErrors: transientErrors,
      upgradeRequired: upgradeRequired,
    );
  }

  Future<void> _updateOutbox(String id, SyncOutboxCompanion companion) async {
    await (db.update(db.syncOutbox)..where((t) => t.id.equals(id)))
        .write(companion);
  }

  // -------------------------------------------------------------------------
  // Pull
  // -------------------------------------------------------------------------
  Future<SyncPullReport> pullTable(String table) async {
    final applier = appliers[table];
    if (applier == null) {
      throw StateError('No pull applier registered for table "$table".');
    }

    final cursorRow = await (db.select(db.syncCursors)
          ..where((t) => t.tableKey.equals(table)))
        .getSingleOrNull();
    var cursor = cursorRow?.lastSyncSeq ?? 0;
    var appliedRows = 0;

    for (var page = 0; page < maxPullPagesPerTable; page++) {
      final pageData = await transport.pull(
        table: table,
        afterSyncSeq: cursor,
        limit: pullBatchSize,
      );
      if (pageData.rows.isEmpty) break;

      final rows = [...pageData.rows]
        ..sort((a, b) => a.syncSeq.compareTo(b.syncSeq));

      await db.transaction(() async {
        var txCursor = cursor;
        for (final row in rows) {
          if (row.syncSeq <= txCursor) continue;
          await applier(row.data);
          txCursor = row.syncSeq;
        }
        cursor = txCursor;
        await db.into(db.syncCursors).insertOnConflictUpdate(
              SyncCursorsCompanion.insert(
                tableKey: table,
                lastSyncSeq: Value(cursor),
                lastSyncedAt: Value(nowUtc()),
              ),
            );
      });

      appliedRows += rows.length;
      if (!pageData.hasMore) break;
    }

    return SyncPullReport(table: table, appliedRows: appliedRows, cursor: cursor);
  }

  /// Push first, then pull every requested table in order.
  Future<SyncRunReport> runOnce({required List<String> tables}) async {
    final push = await pushPending();
    final pulls = <SyncPullReport>[];
    for (final table in tables) {
      pulls.add(await pullTable(table));
    }
    return SyncRunReport(push: push, pulls: pulls);
  }
}
