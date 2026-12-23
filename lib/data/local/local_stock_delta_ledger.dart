import 'package:drift/drift.dart';

import 'phase1_db.dart';

/// Read model: server quantity plus unconfirmed local deltas.
class EffectiveLocalStock {
  final int serverQuantityThousandths;
  final int serverReservedThousandths;
  final int unconfirmedQtyDeltaThousandths;
  final int unconfirmedReservedDeltaThousandths;

  const EffectiveLocalStock({
    required this.serverQuantityThousandths,
    required this.serverReservedThousandths,
    required this.unconfirmedQtyDeltaThousandths,
    required this.unconfirmedReservedDeltaThousandths,
  });

  int get effectiveQuantityThousandths =>
      serverQuantityThousandths + unconfirmedQtyDeltaThousandths;

  int get effectiveReservedThousandths =>
      serverReservedThousandths + unconfirmedReservedDeltaThousandths;

  int get effectiveSellableThousandths =>
      effectiveQuantityThousandths - effectiveReservedThousandths;
}

/// Effective local stock rule (Part 1 §1.1): local sellable stock is never
/// overwritten blindly by a pull. Unconfirmed deltas are added on top of the
/// server quantity until the transaction is confirmed by an incremental pull.
class LocalStockDeltaLedger {
  final Phase1Database db;

  const LocalStockDeltaLedger(this.db);

  Future<void> applyDelta({
    required String txUuid,
    required String branchId,
    required String productId,
    int qtyDeltaThousandths = 0,
    int reservedDeltaThousandths = 0,
  }) async {
    final existing = await (db.select(db.localStockDeltas)
          ..where((t) =>
              t.txUuid.equals(txUuid) &
              t.branchId.equals(branchId) &
              t.productId.equals(productId)))
        .getSingleOrNull();
    await db.into(db.localStockDeltas).insertOnConflictUpdate(
          LocalStockDeltasCompanion.insert(
            txUuid: txUuid,
            branchId: branchId,
            productId: productId,
            qtyDeltaThousandths:
                Value((existing?.qtyDeltaThousandths ?? 0) + qtyDeltaThousandths),
            reservedDeltaThousandths: Value(
                (existing?.reservedDeltaThousandths ?? 0) +
                    reservedDeltaThousandths),
            confirmed: Value(existing?.confirmed ?? false),
          ),
        );
  }

  Future<EffectiveLocalStock> effectiveStock({
    required int serverQuantityThousandths,
    required int serverReservedThousandths,
    required String branchId,
    required String productId,
  }) async {
    final rows = await (db.select(db.localStockDeltas)
          ..where((t) =>
              t.branchId.equals(branchId) &
              t.productId.equals(productId) &
              t.confirmed.equals(false)))
        .get();
    return EffectiveLocalStock(
      serverQuantityThousandths: serverQuantityThousandths,
      serverReservedThousandths: serverReservedThousandths,
      unconfirmedQtyDeltaThousandths:
          rows.fold(0, (sum, r) => sum + r.qtyDeltaThousandths),
      unconfirmedReservedDeltaThousandths:
          rows.fold(0, (sum, r) => sum + r.reservedDeltaThousandths),
    );
  }

  /// Called when incremental pull reaches the transaction's committed server
  /// sync_seq: only then are its deltas confirmed.
  Future<void> confirmTransaction(String txUuid) async {
    await (db.update(db.localStockDeltas)
          ..where((t) => t.txUuid.equals(txUuid)))
        .write(const LocalStockDeltasCompanion(confirmed: Value(true)));
  }

  /// Confirms every still-unconfirmed delta whose outbox transaction the
  /// server committed at or below [throughSeq] (the pull cursor).
  ///
  /// Without this the same local operation is counted twice forever: once as
  /// an unconfirmed delta on top of the server quantity and once inside the
  /// pulled server quantity. Rejected/held transactions are deliberately left
  /// unconfirmed for Owner reconciliation.
  Future<int> confirmCommitted({required int throughSeq}) async {
    final pendingTx = await (db.selectOnly(db.localStockDeltas, distinct: true)
          ..addColumns([db.localStockDeltas.txUuid])
          ..where(db.localStockDeltas.confirmed.equals(false)))
        .map((row) => row.read(db.localStockDeltas.txUuid)!)
        .get();
    if (pendingTx.isEmpty) return 0;

    final committed = await (db.select(db.syncOutbox)
          ..where((t) =>
              t.clientTxUuid.isIn(pendingTx) &
              t.status.equals('synced') &
              t.committedServerSyncSeq.isNotNull() &
              t.committedServerSyncSeq.isSmallerOrEqualValue(throughSeq)))
        .get();
    if (committed.isEmpty) return 0;

    await db.transaction(() async {
      for (final row in committed) {
        await (db.update(db.localStockDeltas)
              ..where((t) => t.txUuid.equals(row.clientTxUuid)))
            .write(const LocalStockDeltasCompanion(confirmed: Value(true)));
      }
    });
    return committed.length;
  }
}
