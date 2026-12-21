/// Transport abstraction for the sync engine.
///
/// The production implementation talks to Supabase RPCs/PostgREST; tests use
/// an in-memory fake. The engine never imports Supabase directly.
library;

/// Outcome of pushing one outbox event.
class PushResult {
  final bool committed;
  final bool transient;
  final bool upgradeRequired;
  final int? committedServerSyncSeq;
  final String? conflictType;
  final String? errorCode;

  const PushResult.committed({this.committedServerSyncSeq})
      : committed = true,
        transient = false,
        upgradeRequired = false,
        conflictType = null,
        errorCode = null;

  const PushResult.transientError([this.errorCode])
      : committed = false,
        transient = true,
        upgradeRequired = false,
        committedServerSyncSeq = null,
        conflictType = null;

  const PushResult.rejected({this.conflictType, this.errorCode})
      : committed = false,
        transient = false,
        upgradeRequired = false,
        committedServerSyncSeq = null;

  /// Server answered 426: keep the outbox row intact and prompt for an update.
  const PushResult.upgradeRequired({this.errorCode = '426'})
      : committed = false,
        transient = false,
        upgradeRequired = true,
        committedServerSyncSeq = null,
        conflictType = null;
}

/// One incrementally pulled server row.
class PullRow {
  final String table;
  final int syncSeq;
  final Map<String, Object?> data;

  const PullRow({
    required this.table,
    required this.syncSeq,
    required this.data,
  });
}

/// One page of pulled rows, ordered by ascending [PullRow.syncSeq].
class PullPage {
  final List<PullRow> rows;
  final bool hasMore;

  const PullPage({required this.rows, this.hasMore = false});
}

/// Push/pull contract used by [SyncEngine].
abstract interface class SyncTransport {
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  });

  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  });
}
