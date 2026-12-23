import 'dart:convert';

import 'package:drift/drift.dart';

import '../local/local_stock_delta_ledger.dart';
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

/// Live progress of a sync run: [value] is a 0..1 fraction of the whole run
/// (push rows + pull tables), or null for an indeterminate step.
class SyncProgress {
  final String label;
  final double? value;

  const SyncProgress({required this.label, this.value});

  bool get indeterminate => value == null;

  double get fraction => (value ?? 0).clamp(0.0, 1.0);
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

  /// How many applied rows between two progress callbacks (keeps the bar
  /// moving without flooding the UI).
  final int progressEveryRows;
  final DateTime Function() nowUtc;

  SyncEngine({
    required this.db,
    required this.transport,
    required this.appliers,
    this.conflictSink,
    // Larger pages = fewer round trips on the first (bootstrap) pull.
    this.pullBatchSize = 500,
    this.maxPullPagesPerTable = 1000,
    this.progressEveryRows = 10,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  // -------------------------------------------------------------------------
  // Push
  // -------------------------------------------------------------------------
  Future<SyncPushReport> pushPending({
    void Function(int done, int total)? onProgress,
  }) async {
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
    var processed = 0;

    for (final row in rows) {
      processed++;
      onProgress?.call(processed, rows.length);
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
            retryCount: const Value(0),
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
  Future<SyncPullReport> pullTable(
    String table, {
    void Function(int appliedRows)? onRows,
  }) async {
    final applier = appliers[table];
    if (applier == null) {
      throw StateError('No pull applier registered for table "$table".');
    }

    final cursorRow = await (db.select(db.syncCursors)
          ..where((t) => t.tableKey.equals(table)))
        .getSingleOrNull();
    var cursor = cursorRow?.lastSyncSeq ?? 0;
    var appliedRows = 0;
    // Highest server revision actually applied in this run. A poisoned cursor
    // (from an old bug) can be far ahead of the server sequence and make every
    // row look "already known"; deltas must not be confirmed from that.
    var maxAppliedSeq = 0;

    for (var page = 0; page < maxPullPagesPerTable; page++) {
      final appliedBeforePage = appliedRows;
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
          if (row.syncSeq > maxAppliedSeq) maxAppliedSeq = row.syncSeq;
          appliedRows++;
          if (appliedRows % progressEveryRows == 0) {
            onRows?.call(appliedRows);
          }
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

      onRows?.call(appliedRows);
      // A page that applied nothing new would be re-fetched forever (e.g. a
      // server table without sync_seq in bootstrap mode): stop here.
      if (appliedRows == appliedBeforePage) break;
      if (!pageData.hasMore) break;
    }

    // `branch_stock` carries the server quantity that unconfirmed local deltas
    // are added on top of. Only a revision actually applied in this run proves
    // the server quantity reached this device, so a delta is confirmed up to
    // that revision - never from the bare cursor, which an old runaway pull may
    // have pushed far past the real server sequence.
    if (table == 'branch_stock' && maxAppliedSeq > 0) {
      await LocalStockDeltaLedger(db)
          .confirmCommitted(throughSeq: maxAppliedSeq);
    }

    return SyncPullReport(table: table, appliedRows: appliedRows, cursor: cursor);
  }

  /// Clears every pull cursor and the per-row `sync_seq` markers so the next
  /// pull re-reads the whole server mirror.
  ///
  /// Safe because pull appliers are idempotent upserts keyed by document ids;
  /// it repairs cursors left far ahead of the server sequence by the old
  /// bootstrap fallback (which made every later server change invisible).
  Future<void> resetPullState() async {
    await db.transaction(() async {
      await db.delete(db.syncCursors).go();
      final tables = await db
          .customSelect(
            "select name from sqlite_master where type = 'table' "
            "and name not like 'sqlite_%'",
          )
          .get();
      for (final table in tables) {
        final name = table.read<String>('name');
        final columns = await db.customSelect('pragma table_info("$name")').get();
        if (columns.any((c) => c.read<String>('name') == 'sync_seq')) {
          await db.customStatement('update "$name" set sync_seq = 0');
        }
      }
    });
  }

  /// Push first, then pull every requested table in order, reporting one
  /// progress step per pushed row and per pulled table.
  Future<SyncRunReport> runOnce({
    required List<String> tables,
    void Function(SyncProgress progress)? onProgress,
  }) async {
    var pushTotal = 0;
    final push = await pushPending(
      onProgress: (processed, rows) {
        pushTotal = rows;
        final total = rows + tables.length;
        onProgress?.call(
          SyncProgress(
            label: 'رفع البيانات ($processed/$rows)',
            value: total == 0 ? 0 : processed / total,
          ),
        );
      },
    );
    final steps = pushTotal + tables.length;
    final pulls = <SyncPullReport>[];
    for (var i = 0; i < tables.length; i++) {
      final table = tables[i];
      final base = pushTotal + i;
      onProgress?.call(
        SyncProgress(
          label: 'سحب $table',
          value: steps == 0 ? 0 : base / steps,
        ),
      );
      pulls.add(
        await pullTable(
          table,
          onRows: (rows) {
            // Creep inside this table's slice so the bar moves row by row
            // without ever claiming the table is finished early.
            final creep = rows / (rows + pullBatchSize);
            onProgress?.call(
              SyncProgress(
                label: 'سحب $table ($rows صف)',
                value: steps == 0 ? 0 : (base + creep) / steps,
              ),
            );
          },
        ),
      );
    }
    onProgress?.call(
      const SyncProgress(label: 'اكتملت المزامنة', value: 1),
    );
    return SyncRunReport(push: push, pulls: pulls);
  }
}
