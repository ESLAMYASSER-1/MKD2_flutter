import 'dart:async';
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
  static const inFlight = 'in_flight';
  static const synced = 'synced';
  static const rejectedReview = 'rejected_review';
  static const heldDependency = 'held_dependency';
  static const voidedDependency = 'voided_dependency';
  static const failed = 'failed';
}

class SyncLogEntry {
  final DateTime timestampUtc;
  final String level;
  final String message;

  const SyncLogEntry({
    required this.timestampUtc,
    required this.level,
    required this.message,
  });

  String formatLine() =>
      '[${timestampUtc.toIso8601String()}] [$level] $message';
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

  /// Non-null when this table failed to pull; the cursor is left untouched so
  /// the next run retries the same page.
  final String? error;

  const SyncPullReport({
    required this.table,
    required this.appliedRows,
    required this.cursor,
    this.error,
  });
}

class SyncRunReport {
  final SyncPushReport push;
  final List<SyncPullReport> pulls;

  const SyncRunReport({required this.push, required this.pulls});
}

/// A queued sync request waiting for the active run to complete.
class _QueuedRun {
  final List<String> tables;
  final void Function(SyncProgress progress)? onProgress;
  final Completer<SyncRunReport> completer;

  _QueuedRun({
    required this.tables,
    this.onProgress,
    required this.completer,
  });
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
  final int maxTransientRetries;

  /// How many applied rows between two progress callbacks (keeps the bar
  /// moving without flooding the UI).
  final int progressEveryRows;
  final DateTime Function() nowUtc;

  DateTime? _lastSuccessfulSyncAt;
  String? _lastSyncError;
  Future<SyncRunReport>? _activeRun;
  final List<_QueuedRun> _pendingRuns = <_QueuedRun>[];
  final List<SyncLogEntry> _logEntries = <SyncLogEntry>[];

  DateTime? get lastSuccessfulSyncAt => _lastSuccessfulSyncAt;
  String? get lastSyncError => _lastSyncError;
  List<SyncLogEntry> get logEntries => List.unmodifiable(_logEntries);

  void _log(String level, String message) {
    final sanitized = message
        .replaceAll(
          RegExp(r'Bearer\s+\S+', caseSensitive: false),
          'Bearer [redacted]',
        )
        .replaceAll(
          RegExp(r'eyJ[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+\.[A-Za-z0-9_\-]+'),
          '[jwt]',
        );
    _logEntries.add(
      SyncLogEntry(
        timestampUtc: nowUtc().toUtc(),
        level: level,
        message: sanitized,
      ),
    );
    if (_logEntries.length > 200) {
      _logEntries.removeRange(0, _logEntries.length - 200);
    }
  }

  /// Resets retry-exhausted (`failed`) outbox entries back to `pending` so the
  /// Owner can trigger an explicit retry from Sync Diagnostics.
  Future<int> retryFailedOutbox() async {
    final count = await (db.update(db.syncOutbox)
          ..where((t) => t.status.equals(OutboxDbStatus.failed)))
        .write(
      const SyncOutboxCompanion(
        status: Value(OutboxDbStatus.pending),
        retryCount: Value(0),
        lastError: Value(null),
      ),
    );
    if (count > 0) {
      _log('INFO', 'Owner reset $count failed outbox rows to pending');
    }
    return count;
  }

  /// Resets `voided_dependency` outbox entries back to `pending` so they can be
  /// retried once the Owner has re-instated the rejected dependency. Dependent
  /// rows remain blocked until their own dependency clears during the next push.
  Future<int> unvoidOutbox() async {
    final count = await (db.update(db.syncOutbox)
          ..where((t) => t.status.equals(OutboxDbStatus.voidedDependency)))
        .write(
      const SyncOutboxCompanion(
        status: Value(OutboxDbStatus.pending),
        retryCount: Value(0),
        lastError: Value(null),
      ),
    );
    if (count > 0) {
      _log('INFO', 'Owner un-voided $count outbox rows to pending');
    }
    return count;
  }

  SyncEngine({
    required this.db,
    required this.transport,
    required this.appliers,
    this.conflictSink,
    // Larger pages = fewer round trips on the first (bootstrap) pull.
    this.pullBatchSize = 500,
    this.maxPullPagesPerTable = 1000,
    this.maxTransientRetries = 5,
    this.progressEveryRows = 10,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  // -------------------------------------------------------------------------
  // Push
  // -------------------------------------------------------------------------
  Future<SyncPushReport> pushPending({
    void Function(int done, int total)? onProgress,
  }) async {
    // Recover rows left in `in_flight` by an unexpected app close/crash so they
    // are safely retried (server RPCs are idempotent by client_tx_uuid).
    // Rows exhausted beyond maxTransientRetries are moved to `failed` instead
    // of endlessly retrying.
    await (db.update(db.syncOutbox)
          ..where((t) => t.status.equals(OutboxDbStatus.inFlight)
              & t.retryCount.isSmallerThanValue(maxTransientRetries)))
        .write(const SyncOutboxCompanion(status: Value(OutboxDbStatus.pending)));
    await (db.update(db.syncOutbox)
          ..where((t) => t.status.equals(OutboxDbStatus.inFlight)
              & t.retryCount.isBiggerOrEqualValue(maxTransientRetries)))
        .write(
      const SyncOutboxCompanion(
        status: Value(OutboxDbStatus.failed),
        lastError: Value('max_transient_retries_exhausted'),
      ),
    );

    final rows = await (db.select(db.syncOutbox)
          ..where((t) => t.status.isIn(
                [OutboxDbStatus.pending, OutboxDbStatus.heldDependency],
              ))
          ..orderBy([
            (t) => OrderingTerm.asc(t.createdAt),
            (t) => OrderingTerm.asc(t.id),
          ]))
        .get();

    // Persisted rejected/voided/held/failed transactions may not be in [rows]
    // (they are not pending), but anything depending on them must stay blocked
    // across runs, not just during the run that failed or rejected them.
    final blockedRows = await (db.select(db.syncOutbox)
          ..where((t) => t.status.isIn([
                OutboxDbStatus.rejectedReview,
                OutboxDbStatus.voidedDependency,
                OutboxDbStatus.heldDependency,
                OutboxDbStatus.failed,
              ])))
        .get();
    final blocked = {for (final row in blockedRows) row.clientTxUuid};

    // Compute transitive closure: a row whose dependency chain leads to a
    // rejected/failed/held ancestor is blocked too, regardless of processing
    // order. Iterate until no new rows are added.
    var closureChanged = true;
    while (closureChanged) {
      closureChanged = false;
      for (final row in rows) {
        if (row.dependsOnTxUuid != null &&
            !blocked.contains(row.clientTxUuid) &&
            blocked.contains(row.dependsOnTxUuid)) {
          blocked.add(row.clientTxUuid);
          closureChanged = true;
        }
      }
    }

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

      await _updateOutbox(
        row.id,
        const SyncOutboxCompanion(status: Value(OutboxDbStatus.inFlight)),
      );

      final payload =
          Map<String, dynamic>.from(jsonDecode(row.payloadJson) as Map);
      late final PushResult result;
      try {
        result = await transport.push(
          eventType: row.eventType,
          payload: payload,
        );
      } catch (error) {
        result = PushResult.transientError(error.toString());
      }

      if (result.upgradeRequired) {
        // 426: stop pushing immediately and keep the row pending/intact so
        // the client does not send incompatible events before upgrading.
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            status: const Value(OutboxDbStatus.pending),
            lastError: Value(result.errorCode ?? '426_upgrade_required'),
          ),
        );
        _lastSyncError = result.errorCode ?? '426_upgrade_required';
        _log('WARN', 'Push: upgrade required (426) for ${row.eventType}; stopping push');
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
        // A held row can commit once its own dependency clears; dependents
        // waiting on it in this same pass must become pushable again.
        blocked.remove(row.clientTxUuid);
        pushed++;
      } else if (result.transient) {
        final nextRetry = row.retryCount + 1;
        final exhausted = nextRetry >= maxTransientRetries;
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            status: Value(
              exhausted ? OutboxDbStatus.failed : OutboxDbStatus.pending,
            ),
            retryCount: Value(nextRetry),
            lastError: Value(result.errorCode ?? 'transient_error'),
          ),
        );
        _lastSyncError = result.errorCode ?? 'transient_error';
        _log(
          exhausted ? 'ERROR' : 'WARN',
          'Transient error pushing ${row.eventType} (${row.clientTxUuid}): '
          'attempt $nextRetry/$maxTransientRetries -> ${result.errorCode}',
        );
        // Still not committed in this run: dependents must not race ahead.
        blocked.add(row.clientTxUuid);
        transientErrors++;
      } else {
        await _updateOutbox(
          row.id,
          SyncOutboxCompanion(
            status: const Value(OutboxDbStatus.rejectedReview),
            lastError: Value(result.conflictType ?? result.errorCode ?? 'server_rejected'),
          ),
        );
        _lastSyncError = result.conflictType ?? result.errorCode ?? 'server_rejected';
        _log(
          'ERROR',
          'Server rejected ${row.eventType} (${row.clientTxUuid}): '
          '${result.conflictType ?? result.errorCode}',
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
    var reachedTip = false;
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
      if (pageData.rows.isEmpty) {
        reachedTip = true;
        break;
      }

      final rows = [...pageData.rows]
        ..sort((a, b) => a.syncSeq.compareTo(b.syncSeq));

      await db.transaction(() async {
        // A cursor is inclusive: the next page starts after the last applied
        // row. Rows sharing that seq within the same page must all be applied,
        // so compare against the page baseline rather than the row cursor.
        final pageStartCursor = cursor;
        var txCursor = pageStartCursor;
        for (final row in rows) {
          if (row.syncSeq <= pageStartCursor) continue;
          await applier(row.data);
          if (row.syncSeq > txCursor) txCursor = row.syncSeq;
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
      if (!pageData.hasMore) {
        reachedTip = true;
        break;
      }
    }

    // `branch_stock` carries the server quantity that unconfirmed local deltas
    // are added on top of. Only a revision actually applied in this run proves
    // the server quantity reached this device, so a delta is confirmed up to
    // that revision - never from the bare cursor, which an old runaway pull may
    // have pushed far past the real server sequence.
    //
    // Note: when a server RPC updates `branch_stock` (seq N) and then inserts
    // `journal_lines` (seq N+k), the RPC's `sync_seq` can be slightly higher
    // than `maxAppliedSeq` even though `branch_stock` already contains the
    // committed change. Once `branch_stock` has been pulled to the tip
    // (`reachedTip && maxAppliedSeq > 0`), all already-`synced` outbox deltas
    // are reflected in `local_branch_stock` and can be confirmed safely.
    if (table == 'branch_stock' && maxAppliedSeq > 0) {
      final ledger = LocalStockDeltaLedger(db);
      await ledger.confirmCommitted(throughSeq: maxAppliedSeq);
      if (reachedTip) {
        final pendingDeltas = await (db.selectOnly(
          db.localStockDeltas,
          distinct: true,
        )
              ..addColumns([db.localStockDeltas.txUuid])
              ..where(db.localStockDeltas.confirmed.equals(false)))
            .map((r) => r.read(db.localStockDeltas.txUuid)!)
            .get();
        if (pendingDeltas.isNotEmpty) {
          final syncedRows = await (db.select(db.syncOutbox)
                ..where(
                  (t) =>
                      t.clientTxUuid.isIn(pendingDeltas) &
                      t.status.equals(OutboxDbStatus.synced),
                ))
              .get();
          for (final row in syncedRows) {
            await ledger.confirmTransaction(row.clientTxUuid);
          }
        }
      }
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
      // Preserve __doc_seq__: the offline document-number counter lives here
      // and must not be reset by a full resync, or document numbers collide.
      await (db.delete(db.syncCursors)
            ..where((t) => t.tableKey.isNotIn(['__doc_seq__'])))
        .go();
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
  /// progress step per pushed row and per pulled table. Uses a single-flight
  /// mutex so concurrent callers (startup, timer, reconnect, manual button)
  /// share the active run instead of racing.
  Future<SyncRunReport> runOnce({
    required List<String> tables,
    void Function(SyncProgress progress)? onProgress,
  }) {
    final active = _activeRun;
    if (active != null) {
      // Queue this request to run after the active run completes, so no
      // caller's tables are silently dropped.
      final completer = Completer<SyncRunReport>();
      _pendingRuns.add(_QueuedRun(
        tables: tables,
        onProgress: onProgress,
        completer: completer,
      ));
      return completer.future;
    }
    final run = _runOnceImpl(tables: tables, onProgress: onProgress);
    _activeRun = run;
    return run.whenComplete(() {
      if (identical(_activeRun, run)) {
        _activeRun = null;
      }
      _processPendingRuns();
    });
  }

  /// Starts the next queued sync run, if any, using the union of all queued
  /// table lists so no table is dropped.
  void _processPendingRuns() {
    if (_activeRun != null || _pendingRuns.isEmpty) return;
    final queued = List<_QueuedRun>.from(_pendingRuns);
    _pendingRuns.clear();
    final mergedTables = <String>{};
    final progressCallbacks = <void Function(SyncProgress)?>[];
    for (final q in queued) {
      mergedTables.addAll(q.tables);
      if (q.onProgress != null) progressCallbacks.add(q.onProgress);
    }
    final merged = mergedTables.toList();
    void mergedProgress(SyncProgress p) {
      for (final cb in progressCallbacks) {
        cb?.call(p);
      }
    }
    final run = _runOnceImpl(tables: merged, onProgress: mergedProgress);
    _activeRun = run;
    run.then((report) {
      if (identical(_activeRun, run)) {
        _activeRun = null;
      }
      for (final q in queued) {
        if (!q.completer.isCompleted) {
          q.completer.complete(report);
        }
      }
      _processPendingRuns();
    }).catchError((error) {
      if (identical(_activeRun, run)) {
        _activeRun = null;
      }
      for (final q in queued) {
        if (!q.completer.isCompleted) {
          q.completer.completeError(error);
        }
      }
      _processPendingRuns();
    });
  }

  Future<SyncRunReport> _runOnceImpl({
    required List<String> tables,
    void Function(SyncProgress progress)? onProgress,
  }) async {
    _log('INFO', 'Sync run started (${tables.length} tables)');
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
    if (push.upgradeRequired) {
      onProgress?.call(
        const SyncProgress(label: 'يلزم تحديث التطبيق', value: 1),
      );
      return SyncRunReport(push: push, pulls: const []);
    }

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
      try {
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
      } catch (error) {
        // Keep pulling remaining tables; surface this failure in the report so
        // the UI does not silently treat it as an empty successful pull.
        _lastSyncError = '$table: $error';
        _log('ERROR', 'Pull failed on $table: $error');
        pulls.add(
          SyncPullReport(
            table: table,
            appliedRows: 0,
            cursor: -1,
            error: error.toString(),
          ),
        );
      }
    }
    // Note: local_stock_deltas are confirmed exclusively inside pullTable('branch_stock')
    // using branch_stock's own maxAppliedSeq once server stock quantities arrive.
    // Never confirm stock deltas from another table's cursor.

    final hadFailures =
        push.transientErrors > 0 || pulls.any((r) => r.error != null);
    if (!hadFailures) {
      _lastSuccessfulSyncAt = nowUtc().toUtc();
      if (push.rejected == 0) {
        _lastSyncError = null;
      }
    }
    _log(
      hadFailures ? 'WARN' : 'INFO',
      'Sync run finished: pushed=${push.pushed}, rejected=${push.rejected}, '
      'transient=${push.transientErrors}, pulledRows=${pulls.fold<int>(0, (s, r) => s + r.appliedRows)}',
    );
    // Prevent unbounded outbox growth; keep recent synced rows for diagnostics.
    try {
      await cleanupSyncedOutbox();
    } catch (e) {
      _log('WARN', 'Outbox cleanup failed: $e');
    }
    onProgress?.call(
      const SyncProgress(label: 'اكتملت المزامنة', value: 1),
    );
    return SyncRunReport(push: push, pulls: pulls);
  }

  Future<void> cleanupSyncedOutbox({int keepLatest = 500}) async {
    final synced = await (db.select(db.syncOutbox)
          ..where((t) => t.status.equals(OutboxDbStatus.synced))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
        .get();
    if (synced.length <= keepLatest) return;
    final toDelete = synced.skip(keepLatest).map((r) => r.id).toList();
    await (db.delete(db.syncOutbox)..where((t) => t.id.isIn(toDelete))).go();
  }
}
