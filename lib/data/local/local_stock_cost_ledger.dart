import 'package:drift/drift.dart';

import 'local_stock_delta_ledger.dart';
import 'phase1_db.dart';

/// Maintains the local WAC (weighted average cost) mirror in
/// `local_branch_stock_costs`. This is a best-effort local mirror: the server
/// remains authoritative, but local journals/reports need a non-zero cost before
/// the next pull.
class LocalStockCostLedger {
  final Phase1Database db;

  const LocalStockCostLedger(this.db);

  static int _roundHalfUp(int numerator, int denominator) {
    if (denominator == 0) return 0;
    if (numerator >= 0) return (numerator + (denominator ~/ 2)) ~/ denominator;
    return -((-numerator + (denominator ~/ 2)) ~/ denominator);
  }

  Future<({int qtyThousandths, int wacPiasters})> _state({
    required String branchId,
    required String productId,
  }) async {
    final stock = await (db.select(db.localBranchStock)
          ..where(
            (t) => t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    final cost = await (db.select(db.localBranchStockCosts)
          ..where(
            (t) => t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    final effective = await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
      serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
      branchId: branchId,
      productId: productId,
    );
    return (
      qtyThousandths: effective.effectiveQuantityThousandths,
      wacPiasters: cost?.wacPiasters ?? 0,
    );
  }

  Future<void> _write({
    required String branchId,
    required String productId,
    required int wacPiasters,
  }) async {
    await db.into(db.localBranchStockCosts).insertOnConflictUpdate(
          LocalBranchStockCostsCompanion.insert(
            branchId: branchId,
            productId: productId,
            wacPiasters: Value(wacPiasters),
            updatedAt: Value(DateTime.now().toUtc()),
          ),
        );
  }

  /// Receive stock (purchase/opening/return-in/transfer-in). Recomputes WAC.
  Future<int> receive({
    required String branchId,
    required String productId,
    required int qtyInThousandths,
    required int unitCostPiasters,
  }) async {
    if (qtyInThousandths <= 0) {
      return (await _state(branchId: branchId, productId: productId)).wacPiasters;
    }
    final state = await _state(branchId: branchId, productId: productId);
    final oldQty = state.qtyThousandths;
    final oldWac = state.wacPiasters;
    final oldValue = _roundHalfUp(oldQty * oldWac, 1000);
    final inValue = _roundHalfUp(qtyInThousandths * unitCostPiasters, 1000);
    final newQty = oldQty + qtyInThousandths;
    final newWac = newQty > 0
        ? _roundHalfUp((oldValue + inValue) * 1000, newQty)
        : unitCostPiasters;
    await _write(branchId: branchId, productId: productId, wacPiasters: newWac);
    return newWac;
  }

  /// Set WAC directly when there is no existing cost (e.g. opening balance).
  Future<void> setIfMissing({
    required String branchId,
    required String productId,
    required int wacPiasters,
  }) async {
    if (wacPiasters <= 0) return;
    final cost = await (db.select(db.localBranchStockCosts)
          ..where(
            (t) => t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    if (cost != null && cost.wacPiasters > 0) return;
    await _write(branchId: branchId, productId: productId, wacPiasters: wacPiasters);
  }
}
