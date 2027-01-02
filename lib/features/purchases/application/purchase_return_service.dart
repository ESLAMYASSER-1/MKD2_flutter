import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

class PurchaseReturnLineInput {
  final String purchaseItemId;
  final int quantityThousandths;

  const PurchaseReturnLineInput({
    required this.purchaseItemId,
    required this.quantityThousandths,
  });
}

class PurchaseReturnRequest {
  final String returnId;
  final String clientTxUuid;
  final String returnNumber;
  final String originalPurchaseId;
  final String branchId;
  final String employeeId;
  final List<PurchaseReturnLineInput> lines;

  /// Refund out of the drawer instead of reducing the supplier payable.
  final bool refundCash;
  final String reason;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;
  final String? shiftId;

  const PurchaseReturnRequest({
    required this.returnId,
    required this.clientTxUuid,
    required this.returnNumber,
    required this.originalPurchaseId,
    required this.branchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.refundCash = false,
    this.reason = '',
    this.isOwnerDevice = false,
    this.shiftId,
  });
}

class PurchaseReturnLineResult {
  final String purchaseItemId;
  final String productId;
  final int quantityThousandths;
  final int unitCostPiasters;
  final int lineTotalPiasters;

  const PurchaseReturnLineResult({
    required this.purchaseItemId,
    required this.productId,
    required this.quantityThousandths,
    required this.unitCostPiasters,
    required this.lineTotalPiasters,
  });
}

class PurchaseReturnResult {
  final String returnId;
  final String returnNumber;
  final int totalPiasters;
  final int inventoryCreditedPiasters;
  final int variancePiasters;
  final String? shiftId;
  final List<PurchaseReturnLineResult> lines;
  final JournalEntrySpec journal;

  const PurchaseReturnResult({
    required this.returnId,
    required this.returnNumber,
    required this.totalPiasters,
    required this.inventoryCreditedPiasters,
    required this.variancePiasters,
    required this.shiftId,
    required this.lines,
    required this.journal,
  });
}

/// Received-purchase return: goods leave stock, the supplier payable is
/// reduced (or cash is refunded from the open shift), the Owner journal is
/// mirrored and a `sync_purchase_return` outbox event is queued.
class PurchaseReturnService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PurchaseReturnService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  Future<PurchaseReturnResult> createReturn(
    PurchaseReturnRequest request,
  ) async {
    if (request.lines.isEmpty) {
      throw const ValidationFailure('أضف صنفاً واحداً على الأقل للمرتجع.');
    }
    final ledger = LocalStockDeltaLedger(db);
    final lineResults = <PurchaseReturnLineResult>[];
    var total = 0;
    var inventoryCredited = 0;
    var variance = 0;
    String? shiftId;
    late JournalEntrySpec journal;

    await db.transaction(() async {
      final purchase = await (db.select(
        db.localPurchases,
      )..where((t) => t.id.equals(request.originalPurchaseId))).getSingleOrNull();
      if (purchase == null) {
        throw const ValidationFailure('فاتورة الشراء غير موجودة.');
      }
      if (purchase.status == 'reversed') {
        throw const ValidationFailure('لا يمكن إرجاع فاتورة ملغاة.');
      }
      final supplierId = purchase.supplierId;
      if (!request.refundCash && supplierId == null) {
        throw const ValidationFailure(
          'فاتورة الشراء بدون مورد: اختر استرداداً نقدياً.',
        );
      }

      final purchaseItems = await (db.select(
        db.localPurchaseItems,
      )..where((t) => t.purchaseId.equals(request.originalPurchaseId))).get();
      final itemsById = {for (final item in purchaseItems) item.id: item};

      final seen = <String, int>{};
      final seenByItemId = <String, int>{};
      final prepared = <(LocalPurchaseItem, int)>[];
      for (final line in request.lines) {
        if (line.quantityThousandths <= 0) {
          throw const ValidationFailure('الكمية يجب أن تكون أكبر من صفر.');
        }
        final item = itemsById[line.purchaseItemId];
        if (item == null) {
          throw const ValidationFailure('بند الشراء غير موجود في الفاتورة.');
        }
        final alreadyQueuedForItem = seenByItemId[item.id] ?? 0;
        final remaining =
            item.quantityThousandths - item.returnedQtyThousandths - alreadyQueuedForItem;
        if (line.quantityThousandths > remaining) {
          throw ValidationFailure(
            'الكمية المرتجعة أكبر من المتاح (${remaining / 1000}).',
          );
        }
        seenByItemId[item.id] = alreadyQueuedForItem + line.quantityThousandths;
        final productId = item.productId;
        if (productId != null) {
          seen[productId] = (seen[productId] ?? 0) + line.quantityThousandths;
        }
        prepared.add((item, line.quantityThousandths));
      }

      // Stock guard: never return more than the branch can hand back.
      for (final entry in seen.entries) {
        final stock =
            await (db.select(db.localBranchStock)..where(
                  (t) =>
                      t.branchId.equals(request.branchId) &
                      t.productId.equals(entry.key),
                ))
                .getSingleOrNull();
        final effective = await ledger.effectiveStock(
          serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
          serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
          branchId: request.branchId,
          productId: entry.key,
        );
        if (effective.effectiveSellableThousandths < entry.value) {
          final product = await (db.select(
            db.localProducts,
          )..where((t) => t.id.equals(entry.key))).getSingleOrNull();
          throw ValidationFailure(
            'المخزون غير كافٍ لمرتجع ${product?.name ?? entry.key}: متاح '
            '${effective.effectiveSellableThousandths / 1000}.',
          );
        }
      }

      final journalLines = <JournalLineSpec>[];
      final workingStates = <String, BranchInventoryState>{};
      final reservedByProduct = <String, int>{};

      for (final (item, quantity) in prepared) {
        final productId = item.productId ?? '';
        final unitCost = item.netUnitCostPiasters > 0
            ? item.netUnitCostPiasters
            : item.unitCostPiasters;
        final lineTotal = roundHalfUpThousandths(quantity, unitCost);
        total += lineTotal;

        if (productId.isEmpty) {
          lineResults.add(
            PurchaseReturnLineResult(
              purchaseItemId: item.id,
              productId: productId,
              quantityThousandths: quantity,
              unitCostPiasters: unitCost,
              lineTotalPiasters: lineTotal,
            ),
          );
          continue;
        }

        var state = workingStates[productId];
        int reserved;
        if (state == null) {
          final stock =
              await (db.select(db.localBranchStock)..where(
                    (t) =>
                        t.branchId.equals(request.branchId) &
                        t.productId.equals(productId),
                  ))
                  .getSingleOrNull();
          final effective = await ledger.effectiveStock(
            serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
            serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
            branchId: request.branchId,
            productId: productId,
          );
          final cost =
              await (db.select(db.localBranchStockCosts)..where(
                    (t) =>
                        t.branchId.equals(request.branchId) &
                        t.productId.equals(productId),
                  ))
                  .getSingleOrNull();
          state = BranchInventoryState(
            quantityThousandths: effective.effectiveQuantityThousandths,
            wacPiasters: cost?.wacPiasters ?? unitCost,
          );
          reserved = effective.effectiveReservedThousandths;
          reservedByProduct[productId] = reserved;
        } else {
          reserved = reservedByProduct[productId] ?? 0;
        }

        final entryResult = journalEngine.buildPurchaseReturn(
          branchId: request.branchId,
          branchState: state,
          returnedQtyThousandths: quantity,
          originalPurchasePricePiasters: unitCost,
          reservedQtyThousandths: reserved,
          reduceAccountsPayable: !request.refundCash,
        );
        workingStates[productId] = entryResult.updatedState;
        journalLines.addAll(entryResult.entry.lines);
        inventoryCredited += entryResult.inventoryCreditedPiasters;
        variance += entryResult.variance5102SignedPiasters;

        lineResults.add(
          PurchaseReturnLineResult(
            purchaseItemId: item.id,
            productId: productId,
            quantityThousandths: quantity,
            unitCostPiasters: unitCost,
            lineTotalPiasters: lineTotal,
          ),
        );
      }

      journal = JournalEntrySpec(
        description: 'مرتجع مشتريات',
        lines: journalLines,
      );

      if (request.refundCash) {
        final shift = await LocalCashboxShiftResolver(db, newId: newId)
            .resolveOrOpen(
              branchId: request.branchId,
              employeeId: request.employeeId,
              at: request.clientCreatedAt,
              shiftId: request.shiftId,
            );
        shiftId = shift.id;
      }

      await db
          .into(db.localPurchaseReturns)
          .insert(
            LocalPurchaseReturnsCompanion.insert(
              id: request.returnId,
              clientTxUuid: Value(request.clientTxUuid),
              returnNumber: Value(request.returnNumber),
              originalPurchaseId: Value(request.originalPurchaseId),
              branchId: Value(request.branchId),
              supplierId: Value(supplierId),
              shiftId: Value(shiftId),
              paymentMethod: Value(request.refundCash ? 'cash' : null),
              reason: Value(request.reason.isEmpty ? null : request.reason),
              totalPiasters: Value(total),
              createdBy: Value(request.employeeId),
            ),
          );

      final returnedByItemId = <String, int>{};
      for (final line in lineResults) {
        await db
            .into(db.localPurchaseReturnItems)
            .insert(
              LocalPurchaseReturnItemsCompanion.insert(
                id: newId(),
                returnId: request.returnId,
                originalPurchaseItemId: Value(line.purchaseItemId),
                productId: Value(line.productId),
                quantityThousandths: Value(line.quantityThousandths),
                unitCostPiasters: Value(line.unitCostPiasters),
                lineTotalPiasters: Value(line.lineTotalPiasters),
              ),
            );
        final item = itemsById[line.purchaseItemId]!;
        final updatedReturnedQty =
            (returnedByItemId[item.id] ?? item.returnedQtyThousandths) +
            line.quantityThousandths;
        returnedByItemId[item.id] = updatedReturnedQty;
        await (db.update(
          db.localPurchaseItems,
        )..where((t) => t.id.equals(item.id))).write(
          LocalPurchaseItemsCompanion(
            returnedQtyThousandths: Value(updatedReturnedQty),
          ),
        );
        if (line.productId.isEmpty) continue;
        await db
            .into(db.localStockMovements)
            .insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                branchId: request.branchId,
                productId: line.productId,
                deltaQtyThousandths: -line.quantityThousandths,
                movementType: const Value('purchase_return'),
                referenceId: request.returnId,
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: line.productId,
          qtyDeltaThousandths: -line.quantityThousandths,
        );
      }

      if (request.refundCash && shiftId != null) {
        await db
            .into(db.localCashboxMovements)
            .insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: Value(request.clientTxUuid),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: const Value('cash'),
                direction: const Value('in'),
                amountPiasters: Value(total),
                sourceType: const Value('purchase_return'),
                sourceId: Value(request.returnId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      } else if (!request.refundCash && supplierId != null) {
        final supplier = await (db.select(
          db.localSuppliers,
        )..where((t) => t.id.equals(supplierId))).getSingleOrNull();
        if (supplier != null) {
          await db.customUpdate(
            'update local_suppliers set balance_piasters = balance_piasters - ? where id = ?',
            variables: [
              Variable.withInt(total),
              Variable.withString(supplierId),
            ],
            updates: {db.localSuppliers},
          );
          await (db.update(
            db.localSuppliers,
          )..where((t) => t.id.equals(supplierId))).write(
            LocalSuppliersCompanion(
              lastActivityAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );
        }
      }

      if (request.isOwnerDevice && journal.lines.isNotEmpty) {
        final entryId = newId();
        await db
            .into(db.localJournalEntries)
            .insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('purchase_return'),
                referenceId: Value(request.returnId),
                description: Value(journal.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        for (final line in journal.lines) {
          await db
              .into(db.localJournalLines)
              .insert(
                LocalJournalLinesCompanion.insert(
                  id: newId(),
                  entryId: entryId,
                  accountCode: line.accountCode,
                  debitPiasters: Value(line.debitPiasters),
                  creditPiasters: Value(line.creditPiasters),
                  partyType: Value(line.partyType),
                  partyId: Value(line.partyId),
                ),
              );
        }
      }

      await db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_purchase_return',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_return_id': request.returnId,
                'p_return_number': request.returnNumber,
                'p_original_purchase_id': request.originalPurchaseId,
                'p_branch_id': request.branchId,
                'p_supplier_id': supplierId,
                'p_shift_id': shiftId,
                'p_refund_cash': request.refundCash,
                'p_reason': request.reason.isEmpty ? null : request.reason,
                'p_client_created_at': request.clientCreatedAt
                    .toUtc()
                    .toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  for (final line in lineResults)
                    {
                      'purchase_item_id': line.purchaseItemId,
                      'product_id': line.productId,
                      'quantity': line.quantityThousandths / 1000,
                      'unit_cost_piasters': line.unitCostPiasters,
                      'line_total_piasters': line.lineTotalPiasters,
                    },
                ],
              }),
              goodsPhysicallyMoved: const Value(true),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PurchaseReturnResult(
      returnId: request.returnId,
      returnNumber: request.returnNumber,
      totalPiasters: total,
      inventoryCreditedPiasters: inventoryCredited,
      variancePiasters: variance,
      shiftId: shiftId,
      lines: lineResults,
      journal: journal,
    );
  }

  Future<List<LocalPurchaseReturn>> returns(
    String branchId, {
    int limit = 100,
  }) {
    return (db.select(db.localPurchaseReturns)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.id)])
          ..limit(limit))
        .get();
  }
}
