import 'dart:async';
import 'dart:io';

import 'package:supabase_flutter/supabase_flutter.dart';

import 'remote_gateway.dart';

RemoteException mapPostgrestException(PostgrestException error) {
  final code = error.code;
  // Connection/resource/serialization SQLSTATE classes are worth retrying;
  // permission, constraint and validation errors are not.
  final transient = code == null ||
      code.startsWith('08') ||
      code.startsWith('53') ||
      code.startsWith('57') ||
      code.startsWith('40');
  return RemoteException(
    error.message,
    code: code,
    transient: transient,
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
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }
}
