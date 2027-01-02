import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import '../../products/domain/product_filter.dart';

/// One product's stock in a branch: server values plus unconfirmed local
/// deltas (the effective quantity used by the POS).
class StockRow {
  final LocalProduct product;
  final int serverQuantityThousandths;
  final int serverReservedThousandths;
  final int unconfirmedQtyDeltaThousandths;
  final int unconfirmedReservedDeltaThousandths;
  final int wacPiasters;

  const StockRow({
    required this.product,
    required this.serverQuantityThousandths,
    required this.serverReservedThousandths,
    required this.unconfirmedQtyDeltaThousandths,
    required this.unconfirmedReservedDeltaThousandths,
    this.wacPiasters = 0,
  });

  int get effectiveQuantityThousandths =>
      serverQuantityThousandths + unconfirmedQtyDeltaThousandths;

  int get effectiveReservedThousandths =>
      serverReservedThousandths + unconfirmedReservedDeltaThousandths;

  int get sellableThousandths =>
      effectiveQuantityThousandths - effectiveReservedThousandths;

  bool get belowMinStock =>
      product.minStockThousandths > 0 &&
      sellableThousandths < product.minStockThousandths;
}

class PosInventoryAdjustmentResult {
  final String adjustmentId;
  final int expectedQtyThousandths;
  final int countedQtyThousandths;
  final int deltaQtyThousandths;
  final JournalEntrySpec? journal;

  const PosInventoryAdjustmentResult({
    required this.adjustmentId,
    required this.expectedQtyThousandths,
    required this.countedQtyThousandths,
    required this.deltaQtyThousandths,
    this.journal,
  });
}

/// Branch stock read model and counted adjustments.
class InventoryService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  InventoryService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  Future<List<StockRow>> stock(
    String branchId, {
    String query = '',
    ProductFilter filter = const ProductFilter(),
    int? limit,
    bool includeCosts = false,
  }) async {
    final select = db.select(db.localProducts)
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    if (limit != null) select.limit(limit);
    final table = db.localProducts;
    Expression<bool>? predicate;
    void add(Expression<bool> expression) {
      predicate = predicate == null ? expression : predicate! & expression;
    }

    final trimmed = query.trim();
    if (trimmed.isNotEmpty) {
      add(table.name.contains(trimmed) | table.code.contains(trimmed));
    }
    if (filter.brand != null) add(table.brand.equals(filter.brand!));
    if (filter.category != null) add(table.category.equals(filter.category!));
    if (filter.model != null) add(table.model.equals(filter.model!));
    if (filter.supplierId != null) {
      final productIds = await (db.select(db.localProductCosts)
            ..where((t) => t.defaultSupplierId.equals(filter.supplierId!)))
          .get()
          .then((rows) => rows.map((row) => row.productId).toList());
      if (productIds.isEmpty) return const [];
      add(table.id.isIn(productIds));
    }
    if (predicate != null) {
      select.where((_) => predicate!);
    }
    final products = await select.get();
    final stocks = await (db.select(db.localBranchStock)
          ..where((t) => t.branchId.equals(branchId)))
        .get();
    final stockByProduct = {
      for (final row in stocks) row.productId: row,
    };
    final deltas = await (db.select(db.localStockDeltas)
          ..where((t) =>
              t.branchId.equals(branchId) & t.confirmed.equals(false)))
        .get();
    final qtyByProduct = <String, int>{};
    final reservedByProduct = <String, int>{};
    for (final delta in deltas) {
      qtyByProduct.update(
        delta.productId,
        (value) => value + delta.qtyDeltaThousandths,
        ifAbsent: () => delta.qtyDeltaThousandths,
      );
      reservedByProduct.update(
        delta.productId,
        (value) => value + delta.reservedDeltaThousandths,
        ifAbsent: () => delta.reservedDeltaThousandths,
      );
    }
    final costs = includeCosts
        ? {
            for (final row in await (db.select(db.localBranchStockCosts)
                  ..where((t) => t.branchId.equals(branchId)))
                .get())
              row.productId: row.wacPiasters,
          }
        : const <String, int>{};
    return [
      for (final product in products)
        StockRow(
          product: product,
          serverQuantityThousandths:
              stockByProduct[product.id]?.serverQuantityThousandths ?? 0,
          serverReservedThousandths:
              stockByProduct[product.id]?.serverReservedQtyThousandths ?? 0,
          unconfirmedQtyDeltaThousandths: qtyByProduct[product.id] ?? 0,
          unconfirmedReservedDeltaThousandths:
              reservedByProduct[product.id] ?? 0,
          wacPiasters: costs[product.id] ?? 0,
        ),
    ];
  }

  /// Records a counted quantity. The difference against the effective stock
  /// becomes a stock movement + local delta, an adjustment document and an
  /// outbox event; the Owner device also mirrors the difference journal.
  Future<PosInventoryAdjustmentResult> adjust({
    required String branchId,
    required String employeeId,
    required String productId,
    required int countedQtyThousandths,
    required String reason,
    required DateTime clientCreatedAt,
    required bool isOwnerDevice,
    required bool canInventoryOps,
    int unitCostPiasters = 0,
  }) async {
    if (!canInventoryOps) {
      throw const PermissionFailure(
        'تسوية المخزون تتطلب صلاحية إدارة المخزون.',
      );
    }
    if (countedQtyThousandths < 0) {
      throw const ValidationFailure('الكمية المجرودة لا يمكن أن تكون سالبة.');
    }
    final trimmedReason = reason.trim();
    if (trimmedReason.isEmpty) {
      throw const ValidationFailure('سبب التسوية مطلوب.');
    }
    final adjustmentId = newId();
    final itemId = newId();
    final entryId = newId();
    final clientTxUuid = newId();
    final docNumber = 'ADJ-${clientCreatedAt.millisecondsSinceEpoch}';
    late int expected;
    late int delta;
    JournalEntrySpec? journal;

    await db.transaction(() async {
      final product = await (db.select(db.localProducts)
            ..where((t) => t.id.equals(productId)))
          .getSingleOrNull();
      if (product == null) {
        throw const ValidationFailure('المنتج غير موجود.');
      }
      final server = await (db.select(db.localBranchStock)
            ..where((t) =>
                t.branchId.equals(branchId) & t.productId.equals(productId)))
          .getSingleOrNull();
      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: server?.serverQuantityThousandths ?? 0,
        serverReservedThousandths: server?.serverReservedQtyThousandths ?? 0,
        branchId: branchId,
        productId: productId,
      );
      expected = effective.effectiveQuantityThousandths;
      delta = countedQtyThousandths - expected;
      if (delta == 0) {
        throw const ValidationFailure('الكمية مطابقة للمخزون؛ لا حاجة لتسوية.');
      }

      // Without a cost there is nothing to post to the ledger.
      journal = unitCostPiasters > 0
          ? journalEngine.buildInventoryDifferenceEntry(
              branchId: branchId,
              deltaQtyThousandths: delta,
              unitCostPiasters: unitCostPiasters,
              reasonLabel: 'تسوية جرد: $trimmedReason',
            )
          : null;

      await db.into(db.localInventoryAdjustments).insert(
            LocalInventoryAdjustmentsCompanion.insert(
              id: adjustmentId,
              clientTxUuid: Value(clientTxUuid),
              docNumber: Value(docNumber),
              branchId: Value(branchId),
              notes: Value(trimmedReason),
              createdBy: Value(employeeId),
              clientCreatedAt: Value(clientCreatedAt.toUtc()),
            ),
          );
      await db.into(db.localInventoryAdjustmentItems).insert(
            LocalInventoryAdjustmentItemsCompanion.insert(
              id: itemId,
              adjustmentId: adjustmentId,
              productId: Value(productId),
              expectedQtyThousandths: Value(expected),
              countedQtyThousandths: Value(countedQtyThousandths),
              deltaQtyThousandths: Value(delta),
              reason: Value(trimmedReason),
            ),
          );
      if (unitCostPiasters > 0) {
        await db.into(db.localInventoryAdjustmentItemCosts).insert(
              LocalInventoryAdjustmentItemCostsCompanion.insert(
                adjustmentItemId: itemId,
                unitCostPiasters: Value(unitCostPiasters),
              ),
            );
      }
      await db.into(db.localStockMovements).insert(
            LocalStockMovementsCompanion.insert(
              id: newId(),
              clientTxUuid: clientTxUuid,
              documentLineId: Value(itemId),
              branchId: branchId,
              productId: productId,
              deltaQtyThousandths: delta,
              movementType: const Value('inventory_adjustment'),
              referenceId: adjustmentId,
              createdAt: clientCreatedAt.toUtc(),
            ),
          );
      await LocalStockDeltaLedger(db).applyDelta(
        txUuid: clientTxUuid,
        branchId: branchId,
        productId: productId,
        qtyDeltaThousandths: delta,
      );

      final journalEntry = journal;
      if (isOwnerDevice && journalEntry != null) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(branchId),
                referenceType: const Value('inventory_adjustment'),
                referenceId: Value(adjustmentId),
                description: Value(journalEntry.description),
                createdBy: Value(employeeId),
                createdAt: Value(clientCreatedAt.toUtc()),
              ),
            );
        for (final line in journalEntry.lines) {
          await db.into(db.localJournalLines).insert(
                LocalJournalLinesCompanion.insert(
                  id: newId(),
                  entryId: entryId,
                  accountCode: line.accountCode,
                  debitPiasters: Value(line.debitPiasters),
                  creditPiasters: Value(line.creditPiasters),
                ),
              );
        }
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: clientTxUuid,
              eventType: 'sync_inventory_adjustment',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': clientTxUuid,
                'p_adjustment_id': adjustmentId,
                'p_doc_number': docNumber,
                'p_branch_id': branchId,
                'p_client_created_at':
                    clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  {
                    'product_id': productId,
                    'expected_qty': expected / 1000,
                    'counted_qty': countedQtyThousandths / 1000,
                    'delta_qty': delta / 1000,
                    'reason': trimmedReason,
                  },
                ],
              }),
              createdAt: clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosInventoryAdjustmentResult(
      adjustmentId: adjustmentId,
      expectedQtyThousandths: expected,
      countedQtyThousandths: countedQtyThousandths,
      deltaQtyThousandths: delta,
      journal: journal,
    );
  }
}
