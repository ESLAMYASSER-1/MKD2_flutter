import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show OrderingTerm, Value;
import 'package:file_selector/file_selector.dart';
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../data/local/phase1_db.dart';
import '../../../data/remote/remote_gateway.dart';
import '../../../data/synchronization/conflict_mapper.dart';
import '../../../data/synchronization/sync_conflict_repository.dart';
import '../../../data/synchronization/sync_engine.dart';

/// Owner-only diagnostics screen: outbox queue, per-table sync cursors,
/// conflicts with resolution actions, and sanitized exportable sync log.
class SyncDiagnosticsPage extends StatefulWidget {
  const SyncDiagnosticsPage({
    super.key,
    required this.db,
    required this.syncEngine,
    required this.onSyncNow,
    this.remoteRpc,
  });

  final Phase1Database db;
  final SyncEngine? syncEngine;
  final Future<void> Function() onSyncNow;
  final RemoteRpcGateway? remoteRpc;

  @override
  State<SyncDiagnosticsPage> createState() => _SyncDiagnosticsPageState();
}

class _SyncDiagnosticsPageState extends State<SyncDiagnosticsPage> {
  bool _loading = true;
  bool _busy = false;
  String? _statusMessage;
  List<SyncOutboxData> _outbox = const [];
  List<SyncCursor> _cursors = const [];
  List<LocalSyncConflict> _conflicts = const [];

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() => _loading = true);
    try {
      final outbox =
          await (widget.db.select(widget.db.syncOutbox)
                ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
                ..limit(200))
              .get();
      final cursors = await (widget.db.select(
        widget.db.syncCursors,
      )..orderBy([(t) => OrderingTerm.asc(t.tableKey)])).get();
      final conflicts =
          await (widget.db.select(widget.db.localSyncConflicts)
                ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
                ..limit(100))
              .get();
      if (!mounted) return;
      setState(() {
        _outbox = outbox;
        _cursors = cursors;
        _conflicts = conflicts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _statusMessage = 'تعذر تحميل بيانات التشخيص: $error';
        _loading = false;
      });
    }
  }

  Future<void> _retryFailed() async {
    final engine = widget.syncEngine;
    if (engine == null) return;
    setState(() => _busy = true);
    try {
      final resetCount = await engine.retryFailedOutbox();
      await widget.onSyncNow();
      await _load();
      if (!mounted) return;
      setState(() {
        _statusMessage =
            'تمت إعادة جدولة $resetCount عملية متعثرة وتشغيل المزامنة.';
      });
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _resolveConflict(
    LocalSyncConflict conflict,
    ConflictResolutionAction action,
  ) async {
    setState(() => _busy = true);
    try {
      Map<String, Object?> decodedPayload = const {};
      try {
        final raw = jsonDecode(conflict.payload);
        if (raw is Map) decodedPayload = Map<String, Object?>.from(raw);
      } catch (_) {}
      final record = SyncConflictRecord(
        id: conflict.id,
        conflictType: conflict.conflictType,
        clientTxUuid: conflict.clientTxUuid,
        branchId: conflict.branchId,
        actorId: conflict.actorId,
        payload: decodedPayload,
        status: SyncConflictStatus.fromDb(conflict.status),
        resolutionNotes: conflict.resolutionNotes,
        resolvedBy: conflict.resolvedBy,
        createdAt: conflict.createdAt ?? DateTime.now().toUtc(),
        resolvedAt: conflict.resolvedAt,
      );
      final resolution = resolveConflict(
        conflict: record,
        action: action,
        nowUtc: DateTime.now().toUtc(),
        notes: 'Resolved from Sync Diagnostics',
        resolvedBy: 'owner',
      );
      final repo = SyncConflictRepository(widget.db);
      await repo.saveResolution(resolution);
      if (action == ConflictResolutionAction.retry &&
          conflict.clientTxUuid != null) {
        // Re-check whether the dependency is still blocked. If so, mark as
        // held_dependency instead of pending so the row doesn't falsely appear
        // ready to push.
        final ownRow = await (widget.db.select(widget.db.syncOutbox)
              ..where((t) => t.clientTxUuid.equals(conflict.clientTxUuid!)))
            .getSingleOrNull();
        final depUuid = ownRow?.dependsOnTxUuid;
        bool depIsBlocked = false;
        if (depUuid != null) {
          final depRow = await (widget.db.select(widget.db.syncOutbox)
                ..where((t) => t.clientTxUuid.equals(depUuid)))
              .getSingleOrNull();
          final blockedStatuses = <String>[
            OutboxDbStatus.rejectedReview,
            OutboxDbStatus.voidedDependency,
            OutboxDbStatus.heldDependency,
            OutboxDbStatus.failed,
          ];
          depIsBlocked = depRow?.status != null &&
              blockedStatuses.contains(depRow!.status);
        }

        final newStatus = depIsBlocked
            ? OutboxDbStatus.heldDependency
            : OutboxDbStatus.pending;
        await (widget.db.update(
          widget.db.syncOutbox,
        )..where((t) => t.clientTxUuid.equals(conflict.clientTxUuid!))).write(
          SyncOutboxCompanion(
            status: Value(newStatus),
            retryCount: Value(0),
            lastError: Value(null),
          ),
        );
      }
      if (widget.remoteRpc != null &&
          (action == ConflictResolutionAction.markResolved ||
              action == ConflictResolutionAction.ignore)) {
        try {
          await widget.remoteRpc!.call('rpc_resolve_sync_conflict', {
            'p_conflict_id': conflict.id,
            'p_status': action == ConflictResolutionAction.ignore
                ? 'dismissed'
                : 'resolved',
            'p_notes': 'Resolved from Sync Diagnostics',
          });
        } catch (_) {
          // Local resolution stays recorded even if offline.
        }
      }
      await _load();
      if (!mounted) return;
      setState(() => _statusMessage = 'تم تنفيذ إجراء المالك على التعارض.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _buildSanitizedLogText() {
    final buf = StringBuffer()
      ..writeln('=== Shop Manager Sync Diagnostics Log ===')
      ..writeln('Generated (UTC): ${DateTime.now().toUtc().toIso8601String()}')
      ..writeln(
        'Last Successful Sync (UTC): '
        '${widget.syncEngine?.lastSuccessfulSyncAt?.toIso8601String() ?? 'never'}',
      )
      ..writeln(
        'Last Sync Error: ${widget.syncEngine?.lastSyncError ?? 'none'}',
      )
      ..writeln()
      ..writeln('--- Outbox Summary ---');

    final counts = <String, int>{};
    for (final row in _outbox) {
      counts.update(row.status, (v) => v + 1, ifAbsent: () => 1);
    }
    for (final entry in counts.entries) {
      buf.writeln('${entry.key}: ${entry.value}');
    }

    buf
      ..writeln()
      ..writeln('--- Non-Synced Outbox Rows ---');
    for (final row in _outbox.where((r) => r.status != OutboxDbStatus.synced)) {
      buf.writeln(
        '${row.createdAt.toIso8601String()} | ${row.eventType} | '
        'tx=${row.clientTxUuid} | status=${row.status} | '
        'retries=${row.retryCount} | dep=${row.dependsOnTxUuid ?? '-'} | '
        'err=${row.lastError ?? '-'}',
      );
    }

    buf
      ..writeln()
      ..writeln('--- Table Cursors ---');
    for (final c in _cursors) {
      buf.writeln('${c.tableKey}: ${c.lastSyncSeq}');
    }

    buf
      ..writeln()
      ..writeln('--- Sync Engine Log ---');
    for (final entry
        in widget.syncEngine?.logEntries ?? const <SyncLogEntry>[]) {
      buf.writeln(entry.formatLine());
    }
    return buf.toString();
  }

  Future<void> _copyLog() async {
    await Clipboard.setData(ClipboardData(text: _buildSanitizedLogText()));
    if (!mounted) return;
    setState(
      () => _statusMessage = 'تم نسخ سجل المزامنة (بدون أي بيانات حساسة).',
    );
  }

  Future<void> _exportLogFile() async {
    final location = await getSaveLocation(
      suggestedName:
          'sync_log_${DateTime.now().toUtc().toIso8601String().replaceAll(':', '-')}.txt',
    );
    if (location == null) return;
    await File(location.path).writeAsString(_buildSanitizedLogText());
    if (!mounted) return;
    setState(
      () => _statusMessage = 'تم تصدير سجل المزامنة إلى ${location.path}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final pendingCount = _outbox
        .where((r) => r.status == OutboxDbStatus.pending)
        .length;
    final failedCount = _outbox
        .where((r) => r.status == OutboxDbStatus.failed)
        .length;
    final heldCount = _outbox
        .where((r) => r.status == OutboxDbStatus.heldDependency)
        .length;
    final rejectedCount = _outbox
        .where((r) => r.status == OutboxDbStatus.rejectedReview)
        .length;
    final activeOutbox = _outbox
        .where((r) => r.status != OutboxDbStatus.synced)
        .toList();

    return Scaffold(
      appBar: AppBar(
        title: const Text('تشخيص المزامنة والتعارضات'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(20),
              children: [
                Container(
                  padding: const EdgeInsets.all(16),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(18),
                    gradient: LinearGradient(
                      begin: AlignmentDirectional.topStart,
                      end: AlignmentDirectional.bottomEnd,
                      colors: [scheme.primary, const Color(0xFF0A5C4B)],
                    ),
                  ),
                  child: Row(
                    children: [
                      Container(
                        width: 44,
                        height: 44,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          borderRadius: BorderRadius.circular(12),
                        ),
                        child: const Icon(
                          Icons.sync_problem_outlined,
                          color: Colors.white,
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'تشخيص المزامنة',
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 2),
                            Text(
                              'معلّق: $pendingCount • فشل: $failedCount • مراجعة: $rejectedCount',
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.85),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
                if (_statusMessage != null) ...[
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(12),
                      child: Text(_statusMessage!),
                    ),
                  ),
                  const SizedBox(height: 12),
                ],
                Card(
                  child: Padding(
                    padding: const EdgeInsets.all(16),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'حالة المزامنة',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                        const SizedBox(height: 8),
                        Text(
                          'آخر مزامنة ناجحة: ${widget.syncEngine?.lastSuccessfulSyncAt?.toLocal().toString() ?? 'لم تكتمل بعد'}',
                        ),
                        Text(
                          'آخر خطأ: ${widget.syncEngine?.lastSyncError ?? 'لا يوجد'}',
                        ),
                        const SizedBox(height: 8),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            Chip(label: Text('قيد الانتظار: $pendingCount')),
                            Chip(label: Text('فشل متكرر: $failedCount')),
                            Chip(label: Text('معلق على اعتماد: $heldCount')),
                            Chip(label: Text('مرفوض للمراجعة: $rejectedCount')),
                          ],
                        ),
                        const SizedBox(height: 12),
                        Wrap(
                          spacing: 12,
                          runSpacing: 8,
                          children: [
                            ElevatedButton.icon(
                              onPressed: _busy
                                  ? null
                                  : () async {
                                      setState(() => _busy = true);
                                      try {
                                        await widget.onSyncNow();
                                        await _load();
                                      } finally {
                                        if (mounted) {
                                          setState(() => _busy = false);
                                        }
                                      }
                                    },
                              icon: const Icon(Icons.sync),
                              label: const Text('مزامنة الآن'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _busy || failedCount == 0
                                  ? null
                                  : _retryFailed,
                              icon: const Icon(Icons.replay),
                              label: const Text('إعادة محاولة الفاشل'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _copyLog,
                              icon: const Icon(Icons.copy),
                              label: const Text('نسخ السجل'),
                            ),
                            OutlinedButton.icon(
                              onPressed: _exportLogFile,
                              icon: const Icon(Icons.download),
                              label: const Text('تصدير السجل'),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                Text(
                  'العمليات غير المكتملة في الصندوق الصادر (${activeOutbox.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (activeOutbox.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('لا توجد عمليات معلقة أو متعثرة.'),
                    ),
                  )
                else
                  for (final row in activeOutbox)
                    Card(
                      child: ListTile(
                        title: Text('${row.eventType} • ${row.status}'),
                        subtitle: Text(
                          'tx: ${row.clientTxUuid}\n'
                          'محاولات: ${row.retryCount} • '
                          'اعتماد: ${row.dependsOnTxUuid ?? '-'}\n'
                          'السبب: ${row.lastError ?? '-'}',
                        ),
                      ),
                    ),
                const SizedBox(height: 16),
                Text(
                  'تعارضات المزامنة (${_conflicts.length})',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                if (_conflicts.isEmpty)
                  const Card(
                    child: Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('لا توجد تعارضات مسجلة.'),
                    ),
                  )
                else
                  for (final c in _conflicts)
                    Card(
                      child: ListTile(
                        title: Text('${c.conflictType} (${c.status})'),
                        subtitle: Text(
                          'tx: ${c.clientTxUuid ?? '-'}\n'
                          '${c.resolutionNotes ?? c.payload}',
                        ),
                        trailing: c.status == 'pending'
                            ? Wrap(
                                spacing: 4,
                                children: [
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _resolveConflict(
                                            c,
                                            ConflictResolutionAction.retry,
                                          ),
                                    child: const Text('إعادة'),
                                  ),
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _resolveConflict(
                                            c,
                                            ConflictResolutionAction
                                                .markResolved,
                                          ),
                                    child: const Text('تم الحل'),
                                  ),
                                  TextButton(
                                    onPressed: _busy
                                        ? null
                                        : () => _resolveConflict(
                                            c,
                                            ConflictResolutionAction.ignore,
                                          ),
                                    child: const Text('تجاهل'),
                                  ),
                                ],
                              )
                            : null,
                      ),
                    ),
                const SizedBox(height: 16),
                Text(
                  'مؤشرات الجداول (sync_cursors)',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
                const SizedBox(height: 8),
                Card(
                  child: Column(
                    children: [
                      for (final cursor in _cursors)
                        ListTile(
                          dense: true,
                          title: Text(cursor.tableKey),
                          trailing: Text('seq ${cursor.lastSyncSeq}'),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
  }
}
