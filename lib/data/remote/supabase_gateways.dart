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
  // Connection/resource/serialization SQLSTATE classes are worth retrying;
  // permission, constraint and validation errors are not.
  final transient = !upgradeRequired &&
      (code == null ||
          code.startsWith('08') ||
          code.startsWith('53') ||
          code.startsWith('57') ||
          code.startsWith('40'));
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

  @override
  Future<Object?> call(String rpcName, Map<String, dynamic> params) async {
    try {
      return await client.rpc(rpcName, params: params);
    } on PostgrestException catch (error) {
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }
}

class SupabaseTableGateway implements RemoteTableGateway {
  final SupabaseClient client;

  const SupabaseTableGateway(this.client);

  @override
  Future<List<Map<String, Object?>>> selectAfter({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    try {
      final rows = await client
          .from(table)
          .select()
          .gt('sync_seq', afterSyncSeq)
          .order('sync_seq', ascending: true)
          .limit(limit);
      return rows.map(Map<String, Object?>.from).toList();
    } on PostgrestException catch (error) {
      // Bootstrap fallback for a base schema that predates sync_seq columns:
      // one full pull with synthetic, increasing sequence numbers. Later pulls
      // return nothing (appliers are idempotent upserts).
      if (error.code == '42703') {
        try {
          // Offset paging: the synthetic sequence doubles as the next offset,
          // so a bootstrap pull walks the table once instead of re-reading
          // the same first page forever.
          final offset = afterSyncSeq;
          final rows = await client
              .from(table)
              .select()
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
