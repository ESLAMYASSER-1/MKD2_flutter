import '../remote/remote_gateway.dart';
import 'sync_transport.dart';

/// Outbox event type -> server RPC name.
///
/// `sync_offline_sale` is the Phase 1 RPC name; every other event follows the
/// documented `rpc_<event>` convention (e.g. `sync_transport_done` ->
/// `rpc_sync_transport_done`).
String defaultRpcNameForEvent(String eventType) =>
    eventType == 'sync_offline_sale' ? 'sync_offline_sale' : 'rpc_$eventType';

/// [SyncTransport] over PostgREST RPC + incremental table selects.
class SupabaseSyncTransport implements SyncTransport {
  final RemoteRpcGateway rpc;
  final RemoteTableGateway tables;
  final String Function(String eventType) rpcNameForEvent;

  const SupabaseSyncTransport({
    required this.rpc,
    required this.tables,
    this.rpcNameForEvent = defaultRpcNameForEvent,
  });

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async {
    try {
      final raw = await rpc.call(rpcNameForEvent(eventType), payload);
      final map = raw is Map
          ? Map<String, dynamic>.from(raw)
          : const <String, dynamic>{};
      final status = (map['status'] as String?)?.toLowerCase();
      if (status == 'upgrade_required') {
        return const PushResult.upgradeRequired();
      }
      if (status != null &&
          (status.contains('reject') ||
              status.contains('conflict') ||
              status == 'error')) {
        return PushResult.rejected(
          conflictType: map['conflict_type'] as String?,
          errorCode: status,
        );
      }
      final seq = map['stock_sync_seq'] ?? map['sync_seq'];
      return PushResult.committed(
        committedServerSyncSeq:
            seq is int ? seq : int.tryParse('${seq ?? ''}'),
      );
    } on RemoteException catch (error) {
      if (error.upgradeRequired) {
        return PushResult.upgradeRequired(errorCode: error.code ?? '426');
      }
      if (error.transient) {
        return PushResult.transientError(error.code ?? error.message);
      }
      // Keep the server's own message: it says *why* the row was rejected
      // (e.g. "Insufficient stock for ...") and is shown in the review list.
      return PushResult.rejected(
        errorCode: error.code == null
            ? error.message
            : '${error.code}: ${error.message}',
      );
    }
  }

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    final rows = await tables.selectAfter(
      table: table,
      afterSyncSeq: afterSyncSeq,
      limit: limit,
    );
    final mapped = <PullRow>[];
    for (final row in rows) {
      final rawSeq = row['sync_seq'];
      final seq = rawSeq is int ? rawSeq : int.tryParse('${rawSeq ?? ''}');
      if (seq == null) {
        throw StateError('Pulled $table row without a numeric sync_seq.');
      }
      mapped.add(PullRow(table: table, syncSeq: seq, data: row));
    }
    mapped.sort((a, b) => a.syncSeq.compareTo(b.syncSeq));
    return PullPage(rows: mapped, hasMore: rows.length == limit);
  }
}
