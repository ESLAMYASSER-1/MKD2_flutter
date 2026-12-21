/// Transport-neutral remote gateways.
///
/// The Supabase implementation lives in `supabase_gateways.dart`; tests use
/// fakes, so the sync/auth logic never depends on a live network.
library;

class RemoteException implements Exception {
  final String message;
  final String? code;
  final bool transient;
  final bool upgradeRequired;

  const RemoteException(
    this.message, {
    this.code,
    required this.transient,
    this.upgradeRequired = false,
  });

  factory RemoteException.transient(String message, {String? code}) =>
      RemoteException(message, code: code, transient: true);

  factory RemoteException.permanent(
    String message, {
    String? code,
    bool upgradeRequired = false,
  }) =>
      RemoteException(
        message,
        code: code,
        transient: false,
        upgradeRequired: upgradeRequired,
      );

  @override
  String toString() => 'RemoteException($code): $message';
}

/// Calls PostgreSQL RPCs (PostgREST `/rpc/<name>`).
abstract interface class RemoteRpcGateway {
  Future<Object?> call(String rpcName, Map<String, dynamic> params);
}

/// Incremental table pull by `sync_seq`.
abstract interface class RemoteTableGateway {
  Future<List<Map<String, Object?>>> selectAfter({
    required String table,
    required int afterSyncSeq,
    required int limit,
  });
}
