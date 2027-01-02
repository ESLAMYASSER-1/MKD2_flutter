import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../local/phase1_db.dart';

class SyncPushOutcome {
  final String clientTxUuid;
  final String status;
  final String invoiceId;
  final bool stockShortageFlagged;
  final bool requiresOwnerReview;

  const SyncPushOutcome({
    required this.clientTxUuid,
    required this.status,
    required this.invoiceId,
    required this.stockShortageFlagged,
    required this.requiresOwnerReview,
  });
}

/// Minimal Phase 1 Outbox sync service using Supabase RPC (`sync_offline_sale`).
class Phase1SyncService {
  final Phase1Database localDb;
  final SupabaseClient client;

  const Phase1SyncService({
    required this.localDb,
    required this.client,
  });

  /// Pushes pending outbox rows to Supabase idempotently.
  /// If [simulateRetrySameTx] is true, invokes the same RPC twice to verify idempotency.
  Future<List<SyncPushOutcome>> pushPendingSales({
    bool simulateRetrySameTx = false,
  }) async {
    final pending = await (localDb.select(localDb.syncOutbox)
          ..where((t) => t.status.equals('pending'))
          ..orderBy([(t) => OrderingTerm.asc(t.createdAt)]))
        .get();

    final outcomes = <SyncPushOutcome>[];
    for (final row in pending) {
      if (row.eventType != 'sync_offline_sale') continue;
      final params = Map<String, dynamic>.from(jsonDecode(row.payloadJson) as Map);

      try {
        var result = await client.rpc('sync_offline_sale', params: params);
        if (simulateRetrySameTx) {
          result = await client.rpc('sync_offline_sale', params: params);
        }

        final map = Map<String, dynamic>.from(result as Map);
        final status = map['status'] as String;
        final shortage = map['stock_shortage_flagged'] as bool? ?? false;
        final review = map['requires_owner_review'] as bool? ?? false;
        final nextStatus = (shortage || review) ? 'flagged' : 'synced';

        await localDb.transaction(() async {
          await (localDb.update(localDb.syncOutbox)
                ..where((t) => t.id.equals(row.id)))
              .write(
            SyncOutboxCompanion(
              status: Value(nextStatus),
              lastError: const Value(null),
            ),
          );
          await (localDb.update(localDb.localSalesInvoices)
                ..where((t) => t.clientTxUuid.equals(row.clientTxUuid)))
              .write(LocalSalesInvoicesCompanion(syncStatus: Value(nextStatus)));
        });

        outcomes.add(
          SyncPushOutcome(
            clientTxUuid: row.clientTxUuid,
            status: status,
            invoiceId: map['invoice_id'] as String,
            stockShortageFlagged: shortage,
            requiresOwnerReview: review,
          ),
        );
      } catch (e) {
        await (localDb.update(localDb.syncOutbox)
              ..where((t) => t.id.equals(row.id)))
            .write(
          SyncOutboxCompanion(
            retryCount: Value(row.retryCount + 1),
            lastError: Value(e.toString()),
          ),
        );
        // Do not rethrow: a single failing sale must not halt the remaining
        // outbox rows. Continue pushing independents.
      }
    }
    return outcomes;
  }

  /// Pulls incremental sales invoices by monotonic `sync_seq` cursor.
  Future<List<Map<String, dynamic>>> pullInvoicesAfterSeq(int lastSyncSeq) async {
    final rows = await client
        .from('sales_invoices')
        .select('id, client_tx_uuid, invoice_number, branch_id, total_piasters, paid_piasters, sync_seq, server_created_at, stock_shortage_flagged, requires_owner_review')
        .gt('sync_seq', lastSyncSeq)
        .order('sync_seq', ascending: true);
    return List<Map<String, dynamic>>.from(rows);
  }
}
