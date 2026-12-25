import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/local_stock_cost_ledger.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

class PurchaseLineInput {
  final String productId;
  final String productName;
  final int quantityThousandths;
  final int unitCostPiasters;

  const PurchaseLineInput({
    required this.productId,
    required this.productName,
    required this.quantityThousandths,
    required this.unitCostPiasters,
  });
}

class PurchaseRequest {
  final String purchaseId;
  final String clientTxUuid;
  final String purchaseNumber;
  final String branchId;
  final String employeeId;
  final String? supplierId;
  final String? shiftId;
  final List<PurchaseLineInput> lines;
  final int discountPiasters;
  final int paidPiasters;
  final String paymentMethod;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const PurchaseRequest({
    required this.purchaseId,
    required this.clientTxUuid,
    required this.purchaseNumber,
    required this.branchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.supplierId,
    this.shiftId,
    this.discountPiasters = 0,
    this.paidPiasters = 0,
    this.paymentMethod = 'cash',
    this.isOwnerDevice = false,
  });
}

class PurchaseLineResult {
  final String productId;
  final int quantityThousandths;
  final int netLineTotalPiasters;
  final int netUnitCostPiasters;

  const PurchaseLineResult({
    required this.productId,
    required this.quantityThousandths,
    required this.netLineTotalPiasters,
    required this.netUnitCostPiasters,
  });
}

class PurchaseResult {
  final String purchaseId;
  final String purchaseNumber;
  final int subtotalPiasters;
  final int discountPiasters;
  final int totalPiasters;
  final int paidPiasters;
  final int remainingPiasters;
  final List<PurchaseLineResult> lines;
  final JournalEntrySpec journal;

  const PurchaseResult({
    required this.purchaseId,
    required this.purchaseNumber,
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.totalPiasters,
    required this.paidPiasters,
    required this.remainingPiasters,
    required this.lines,
    required this.journal,
  });
}

/// Received purchase invoice: stock in, cash out, supplier payable, Owner
/// journal mirror and a `sync_purchase` outbox event.
class PurchaseService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PurchaseService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  static int _lineTotal(int qtyThousandths, int unitCost) =>
      (qtyThousandths * unitCost + 500) ~/ 1000;

  Future<PurchaseResult> createPurchase(PurchaseRequest request) async {
    if (request.lines.isEmpty) {
      throw const ValidationFailure('أضف صنفاً واحداً على الأقل.');
    }
    if (request.discountPiasters < 0 || request.paidPiasters < 0) {
      throw const ValidationFailure('المبالغ لا يمكن أن تكون سالبة.');
    }
    final grossTotals = <int>[];
    var subtotal = 0;
    for (final line in request.lines) {
      if (line.quantityThousandths <= 0 || line.unitCostPiasters < 0) {
        throw const ValidationFailure('كمية أو تكلفة غير صحيحة.');
      }
      final total = _lineTotal(line.quantityThousandths, line.unitCostPiasters);
      grossTotals.add(total);
      subtotal += total;
    }
    if (subtotal <= 0) {
      throw const ValidationFailure('إجمالي فاتورة الشراء صفر.');
    }
    final discount = min(request.discountPiasters, subtotal);
    final total = subtotal - discount;
    if (total <= 0) {
      throw const ValidationFailure('إجمالي فاتورة الشراء بعد الخصم صفر.');
    }
    final paid = min(request.paidPiasters, total);
    final remaining = total - paid;

    final allocations = discount > 0
        ? journalEngine.allocatePurchaseDiscount(
            invoiceDiscountPiasters: discount,
            lines: [
              for (final line in request.lines)
                PurchaseLineCostInput(
                  productId: line.productId,
                  qtyThousandths: line.quantityThousandths,
                  grossUnitCostPiasters: line.unitCostPiasters,
                ),
            ],
          )
        : [
            for (var i = 0; i < request.lines.length; i++)
              PurchaseDiscountAllocatedLine(
                productId: request.lines[i].productId,
                netLineTotalPiasters: grossTotals[i],
                netUnitCostPiasters: request.lines[i].unitCostPiasters,
              ),
          ];

    final journal = JournalEntrySpec(
      description: 'فاتورة مشتريات',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: request.branchId,
          debitPiasters: total,
        ),
        if (paid > 0)
          JournalLineSpec(
            accountCode: request.paymentMethod == 'cash'
                ? AccountCodes.cashPhysical
                : AccountCodes.cashElectronic,
            branchId: request.branchId,
            creditPiasters: paid,
          ),
        if (remaining > 0)
          JournalLineSpec(
            accountCode: AccountCodes.accountsPayable,
            branchId: request.branchId,
            creditPiasters: remaining,
            partyType: request.supplierId == null ? null : 'supplier',
            partyId: request.supplierId,
          ),
      ],
    );

    final ledger = LocalStockDeltaLedger(db);
    late String shiftId;
    final entryId = newId();
    final lineResults = <PurchaseLineResult>[];

    await db.transaction(() async {
      if (paid > 0) {
        shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
          branchId: request.branchId,
          employeeId: request.employeeId,
          at: request.clientCreatedAt,
          shiftId: request.shiftId,
        ))
            .id;
      }

      await db.into(db.localPurchases).insert(
            LocalPurchasesCompanion.insert(
              id: request.purchaseId,
              clientTxUuid: Value(request.clientTxUuid),
              purchaseNumber: Value(request.purchaseNumber),
              branchId: Value(request.branchId),
              supplierId: Value(request.supplierId),
              shiftId: Value(paid > 0 ? shiftId : null),
              employeeId: Value(request.employeeId),
              paymentMethod: Value(request.paymentMethod),
              subtotalPiasters: Value(subtotal),
              discountPiasters: Value(discount),
              totalPiasters: Value(total),
              paidPiasters: Value(paid),
              receivedAt: Value(request.clientCreatedAt.toUtc()),
              clientCreatedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      for (var i = 0; i < request.lines.length; i++) {
        final line = request.lines[i];
        final allocation = allocations[i];
        lineResults.add(
          PurchaseLineResult(
            productId: line.productId,
            quantityThousandths: line.quantityThousandths,
            netLineTotalPiasters: allocation.netLineTotalPiasters,
            netUnitCostPiasters: allocation.netUnitCostPiasters,
          ),
        );
        await db.into(db.localPurchaseItems).insert(
              LocalPurchaseItemsCompanion.insert(
                id: newId(),
                purchaseId: request.purchaseId,
                productId: Value(line.productId),
                quantityThousandths: Value(line.quantityThousandths),
                unitCostPiasters: Value(line.unitCostPiasters),
                netUnitCostPiasters:
                    Value(allocation.netUnitCostPiasters),
                lineTotalPiasters:
                    Value(allocation.netLineTotalPiasters),
              ),
            );
        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                branchId: request.branchId,
                productId: line.productId,
                deltaQtyThousandths: line.quantityThousandths,
                movementType: const Value('purchase'),
                referenceId: request.purchaseId,
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await LocalStockCostLedger(db).receive(
          branchId: request.branchId,
          productId: line.productId,
          qtyInThousandths: line.quantityThousandths,
          unitCostPiasters: allocation.netUnitCostPiasters,
        );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: line.productId,
          qtyDeltaThousandths: line.quantityThousandths,
        );
      }

      if (paid > 0) {
        await db.into(db.localCashboxMovements).insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: Value(request.clientTxUuid),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(request.paymentMethod),
                direction: const Value('out'),
                amountPiasters: Value(paid),
                sourceType: const Value('purchase'),
                sourceId: Value(request.purchaseId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }

      if (request.supplierId != null && remaining > 0) {
        await db.customUpdate(
          'update local_suppliers set balance_piasters = balance_piasters + ? where id = ?',
          variables: [
            Variable.withInt(remaining),
            Variable.withString(request.supplierId!),
          ],
          updates: {db.localSuppliers},
        );
      }

      if (request.isOwnerDevice) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('purchase'),
                referenceId: Value(request.purchaseId),
                description: Value(journal.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        for (final line in journal.lines) {
          await db.into(db.localJournalLines).insert(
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

      final localPurchaseItems = await (db.select(db.localPurchaseItems)
            ..where((t) => t.purchaseId.equals(request.purchaseId)))
          .get();
      final itemIdFor = <String, String>{};
      for (final item in localPurchaseItems) {
        itemIdFor['${item.productId}|${item.quantityThousandths}'] = item.id;
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_purchase',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_purchase_id': request.purchaseId,
                'p_purchase_number': request.purchaseNumber,
                'p_branch_id': request.branchId,
                'p_supplier_id': request.supplierId,
                'p_discount_piasters': discount,
                'p_paid_piasters': paid,
                'p_payment_method': request.paymentMethod,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  for (var i = 0; i < request.lines.length; i++)
                    {
                      'id': itemIdFor[
                          '${request.lines[i].productId}|${request.lines[i].quantityThousandths}'],
                      'product_id': request.lines[i].productId,
                      'quantity': request.lines[i].quantityThousandths / 1000,
                      'unit_cost_piasters':
                          request.lines[i].unitCostPiasters,
                      'net_line_total_piasters':
                          allocations[i].netLineTotalPiasters,
                    },
                ],
              }),
              goodsPhysicallyMoved: const Value(true),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PurchaseResult(
      purchaseId: request.purchaseId,
      purchaseNumber: request.purchaseNumber,
      subtotalPiasters: subtotal,
      discountPiasters: discount,
      totalPiasters: total,
      paidPiasters: paid,
      remainingPiasters: remaining,
      lines: lineResults,
      journal: journal,
    );
  }

  Future<List<LocalPurchase>> purchases({String query = '', int limit = 100}) {
    final select = db.select(db.localPurchases)
      ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
      ..limit(limit);
    final trimmed = query.trim();
    if (trimmed.isNotEmpty) {
      select.where((t) => t.purchaseNumber.contains(trimmed));
    }
    return select.get();
  }
}
