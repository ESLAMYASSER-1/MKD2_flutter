import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'remote_gateway.dart';

RemoteException mapPostgrestException(PostgrestException error) {
  final code = error.code;
  final message = error.message.toLowerCase();
  final upgradeRequired = code == '426' ||
      message.contains('426') ||
      message.contains('upgrade required');
  // Connection/resource/serialization SQLSTATE classes + JWT expiry + HTTP
  // gateway/rate-limit status codes are worth retrying; permission, constraint
  // and validation errors are not.
  final transient = !upgradeRequired &&
      (code == null ||
          code.startsWith('08') ||
          code.startsWith('53') ||
          code.startsWith('57') ||
          code.startsWith('40') ||
          code == 'PGRST301' ||
          code == 'PGRST303' ||
          code == '401' ||
          code == '408' ||
          code == '429' ||
          code == '500' ||
          code == '502' ||
          code == '503' ||
          code == '504' ||
          message.contains('jwt expired'));
  return RemoteException(
    error.message,
    code: code,
    transient: transient,
    upgradeRequired: upgradeRequired,
  );
}

RemoteException mapTransportException(Object error) {
  if (error is SocketException) {
    return RemoteException.transient(error.message);
  }
  if (error is TimeoutException) {
    return RemoteException.transient('Request timed out');
  }
  return RemoteException.transient(error.toString());
}

class SupabaseRpcGateway implements RemoteRpcGateway {
  final SupabaseClient client;

  const SupabaseRpcGateway(this.client);

  bool _isJwtExpired(PostgrestException error) {
    final code = error.code;
    final msg = error.message.toLowerCase();
    return code == 'PGRST301' ||
        code == 'PGRST303' ||
        code == '401' ||
        msg.contains('jwt expired');
  }

  @override
  Future<Object?> call(String rpcName, Map<String, dynamic> params) async {
    try {
      return await client.rpc(rpcName, params: params);
    } on PostgrestException catch (error) {
      if (_isJwtExpired(error)) {
        try {
          await client.auth.refreshSession();
          return await client.rpc(rpcName, params: params);
        } on PostgrestException catch (retryError) {
          throw mapPostgrestException(retryError);
        } catch (retryError) {
          throw mapTransportException(retryError);
        }
      }
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }
}

/// Explicit non-cost projections for tables whose cost columns are revoked from
/// `authenticated` so employee pulls never fail or leak cost fields.
const Map<String, String> _safeSelectColumnsByTable = {
  'branch_stock': 'branch_id,product_id,quantity,reserved_qty,updated_at,sync_seq',
  'sales_invoice_items':
      'id,invoice_id,product_id,quantity,unit_price_piasters,line_total_piasters,'
      'parent_set_product_id,allocated_set_price_piasters,source_branch_id,'
      'delivered_qty,cancelled_qty,returned_qty,manual_price_override,'
      'list_unit_price_piasters,discount_piasters,warranty_months,'
      'warranty_start_date,warranty_end_date,updated_at,sync_seq,'
      'discount_percent_basis_points,allocated_invoice_discount_piasters,'
      'effective_discount_percent_basis_points',
};

class SupabaseTableGateway implements RemoteTableGateway {
  final SupabaseClient client;

  const SupabaseTableGateway(this.client);

  bool _isJwtExpired(PostgrestException error) {
    final code = error.code;
    final msg = error.message.toLowerCase();
    return code == 'PGRST301' ||
        code == 'PGRST303' ||
        code == '401' ||
        msg.contains('jwt expired');
  }

  Future<List<Map<String, Object?>>> _queryAfter({
    required String table,
    required String selectColumns,
    required int afterSyncSeq,
    required int limit,
  }) async {
    final rows = await client
        .from(table)
        .select(selectColumns)
        .gt('sync_seq', afterSyncSeq)
        .order('sync_seq', ascending: true)
        .limit(limit);
    return rows.map(Map<String, Object?>.from).toList();
  }

  @override
  Future<List<Map<String, Object?>>> selectAfter({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    final selectColumns = _safeSelectColumnsByTable[table] ?? '*';
    try {
      return await _queryAfter(
        table: table,
        selectColumns: selectColumns,
        afterSyncSeq: afterSyncSeq,
        limit: limit,
      );
    } on PostgrestException catch (error) {
      if (_isJwtExpired(error)) {
        try {
          await client.auth.refreshSession();
          return await _queryAfter(
            table: table,
            selectColumns: selectColumns,
            afterSyncSeq: afterSyncSeq,
            limit: limit,
          );
        } on PostgrestException catch (retryError) {
          throw mapPostgrestException(retryError);
        } catch (retryError) {
          throw mapTransportException(retryError);
        }
      }
      // Bootstrap fallback for a base schema that predates sync_seq columns:
      // one full pull with synthetic, increasing sequence numbers. Later pulls
      // return nothing (appliers are idempotent upserts).
      if (error.code == '42703') {
        try {
          final offset = afterSyncSeq;
          final rows = await client
              .from(table)
              .select(selectColumns)
              .range(offset, offset + limit - 1);
          return [
            for (var i = 0; i < rows.length; i++)
              {
                ...Map<String, Object?>.from(rows[i]),
                'sync_seq': offset + i + 1,
              },
          ];
        } on PostgrestException catch (fallbackError) {
          throw mapPostgrestException(fallbackError);
        }
      }
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }
}
