import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import '../../../domain/phase2_rules.dart'
    show ReturnValidationStatus, evaluateSalesReturnPolicy;

class ReturnValidationException implements Exception {
  final String messageAr;

  const ReturnValidationException(this.messageAr);

  @override
  String toString() => 'ReturnValidationException: $messageAr';
}

class PosReturnLineInput {
  final String invoiceItemId;
  final String productId;
  final String productName;
  final int quantityThousandths;

  const PosReturnLineInput({
    required this.invoiceItemId,
    required this.productId,
    required this.productName,
    required this.quantityThousandths,
  });
}

class PosReturnRequest {
  final String returnId;
  final String clientTxUuid;
  final String returnNumber;
  final String originalInvoiceId;
  final String branchId;
  final String employeeId;
  final List<PosReturnLineInput> lines;
  final String refundPaymentMethod;
  final String? reason;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;
  final bool isOnline;

  const PosReturnRequest({
    required this.returnId,
    required this.clientTxUuid,
    required this.returnNumber,
    required this.originalInvoiceId,
    required this.branchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.refundPaymentMethod = 'cash',
    this.reason,
    this.isOwnerDevice = false,
    this.isOnline = false,
  });
}

class PosReturnLineResult {
  final String invoiceItemId;
  final String productId;
  final int quantityThousandths;
  final int refundPiasters;

  const PosReturnLineResult({
    required this.invoiceItemId,
    required this.productId,
    required this.quantityThousandths,
    required this.refundPiasters,
  });
}

class PosReturnResult {
  final String returnId;
  final String returnNumber;
  final List<PosReturnLineResult> lines;
  final int totalReturnPiasters;
  final int cashRefundPiasters;
  final int debtReducedPiasters;
  final bool flaggedOver14Days;
  final JournalEntrySpec journal;

  const PosReturnResult({
    required this.returnId,
    required this.returnNumber,
    required this.lines,
    required this.totalReturnPiasters,
    required this.cashRefundPiasters,
    required this.debtReducedPiasters,
    required this.flaggedOver14Days,
    required this.journal,
  });
}

/// Offline-capable sales return on the POS PC.
///
/// Physical goods come back into stock (`+qty` movement and local delta), the
/// customer gets a cash refund for what was already paid and/or their remaining
/// debt is reduced. The 14-day window only flags the return; impossible
/// quantities and cross-branch returns made offline are rejected.
class PosReturnService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PosReturnService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  static int _lineRefund(int soldQty, int lineNet, int returnQty) =>
      soldQty <= 0 ? 0 : ((lineNet * returnQty) + (soldQty ~/ 2)) ~/ soldQty;

  Future<PosReturnResult> createReturn(PosReturnRequest request) async {
    if (request.lines.isEmpty) {
      throw const ReturnValidationException('اختر صنفاً واحداً على الأقل.');
    }
    final invoice = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals(request.originalInvoiceId)))
        .getSingleOrNull();
    if (invoice == null) {
      throw const ReturnValidationException('الفاتورة الأصلية غير موجودة.');
    }

    final lineResults = <PosReturnLineResult>[];
    final returnItems = <LocalSalesInvoiceItem>[];
    final quantities = <int>[];
    var totalReturn = 0;
    var costOfReturned = 0;
    var flaggedOver14Days = false;

    for (final line in request.lines) {
      if (line.quantityThousandths <= 0) {
        throw const ReturnValidationException('كمية الاسترجاع يجب أن تكون أكبر من صفر.');
      }
      final item = await (db.select(db.localSalesInvoiceItems)
            ..where((t) =>
                t.id.equals(line.invoiceItemId) &
                t.invoiceId.equals(request.originalInvoiceId)))
          .getSingleOrNull();
      if (item == null) {
        throw const ReturnValidationException('بند الفاتورة غير موجود.');
      }
      final sold = item.qtyThousandths;
      final alreadyReturned = item.returnedQtyThousandths;
      final policy = evaluateSalesReturnPolicy(
        invoiceCreatedAtUtc: invoice.clientCreatedAt,
        returnMadeAtUtc: request.clientCreatedAt,
        soldQtyThousandths: sold,
        alreadyReturnedQtyThousandths: alreadyReturned,
        requestedReturnQtyThousandths: line.quantityThousandths,
        invoiceBranchId: invoice.branchId,
        returnBranchId: request.branchId,
        isOnline: request.isOnline,
      );
      if (policy == ReturnValidationStatus.rejectedImpossibleQty) {
        throw ReturnValidationException(
          'الكمية المطلوب استرجاعها غير ممكنة للصنف ${line.productName}.',
        );
      }
      if (policy == ReturnValidationStatus.rejectedCrossBranchOffline) {
        throw const ReturnValidationException(
          'استرجاع فاتورة من فرع آخر يتطلب الاتصال بالإنترنت.',
        );
      }
      if (policy == ReturnValidationStatus.acceptedFlaggedOver14Days) {
        flaggedOver14Days = true;
      }
      final refund = _lineRefund(
        sold,
        item.lineTotalPiasters,
        line.quantityThousandths,
      );
      totalReturn += refund;
      quantities.add(line.quantityThousandths);
      returnItems.add(item);
      lineResults.add(
        PosReturnLineResult(
          invoiceItemId: item.id,
          productId: item.productId,
          quantityThousandths: line.quantityThousandths,
          refundPiasters: refund,
        ),
      );

      final cost = await (db.select(db.localSalesInvoiceItemCosts)
            ..where((t) => t.invoiceItemId.equals(item.id)))
          .getSingleOrNull();
      if (cost != null && sold > 0) {
        costOfReturned += _lineRefund(
          sold,
          cost.costPiastersAtSale,
          line.quantityThousandths,
        );
      }
    }

    final journal = journalEngine.buildSalesReturn(
      receivingBranchId: request.branchId,
      goodsReturnPiasters: totalReturn,
      originalSaleCostTotalPiasters: costOfReturned,
      returnedQtyThousandths: quantities.fold(0, (sum, qty) => sum + qty),
      didPlumberInstall: false,
      commissionForReturnedGoodsPiasters: 0,
      plumberCurrentBalancePiasters: 0,
      isDeliveryPending: false,
      deliveryFeePiasters: 0,
      invoiceTotalPaidPiasters: invoice.paidPiasters,
      invoiceRemainingDebtPiasters: invoice.remainingPiasters,
      refundPaymentMethod: request.refundPaymentMethod,
    );

    final ledger = LocalStockDeltaLedger(db);
    final shiftId = newId();
    final entryId = newId();
    final cashRefund = journal.cashRefundPiasters;
    final debtReduced = journal.debtReducedPiasters;

    await db.transaction(() async {
      await db.into(db.localCashboxShifts).insert(
            LocalCashboxShiftsCompanion.insert(
              id: shiftId,
              branchId: Value(request.branchId),
              openedBy: Value(request.employeeId),
              openedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      await db.into(db.localSalesReturns).insert(
            LocalSalesReturnsCompanion.insert(
              id: request.returnId,
              clientTxUuid: Value(request.clientTxUuid),
              returnNumber: Value(request.returnNumber),
              originalInvoiceId: Value(request.originalInvoiceId),
              receivingBranchId: Value(request.branchId),
              shiftId: Value(shiftId),
              employeeId: Value(request.employeeId),
              reason: Value(request.reason),
              refundPaymentMethod: Value(request.refundPaymentMethod),
              totalReturnPiasters: Value(totalReturn),
              debtReducedPiasters: Value(debtReduced),
              cashRefundPiasters: Value(cashRefund),
              clientCreatedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      for (var i = 0; i < returnItems.length; i++) {
        final item = returnItems[i];
        final line = lineResults[i];
        final returnItemId = newId();
        final unitRefund =
            item.qtyThousandths <= 0 ? 0 : item.lineTotalPiasters * 1000 ~/ item.qtyThousandths;
        await db.into(db.localSalesReturnItems).insert(
              LocalSalesReturnItemsCompanion.insert(
                id: returnItemId,
                returnId: request.returnId,
                originalItemId: Value(item.id),
                productId: Value(item.productId),
                quantityThousandths: Value(line.quantityThousandths),
                unitRefundPiasters: Value(unitRefund),
                netUnitRefundPiasters: Value(unitRefund),
              ),
            );
        await (db.update(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(item.id)))
            .write(
          LocalSalesInvoiceItemsCompanion(
            returnedQtyThousandths: Value(
              item.returnedQtyThousandths + line.quantityThousandths,
            ),
          ),
        );

        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                documentLineId: Value(item.id),
                branchId: request.branchId,
                productId: item.productId,
                deltaQtyThousandths: line.quantityThousandths,
                movementType: const Value('sales_return'),
                referenceId: request.returnId,
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: item.productId,
          qtyDeltaThousandths: line.quantityThousandths,
        );
      }

      if (cashRefund > 0) {
        await db.into(db.localCashboxMovements).insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: Value(request.clientTxUuid),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(request.refundPaymentMethod),
                direction: const Value('out'),
                amountPiasters: Value(cashRefund),
                sourceType: const Value('sales_return'),
                sourceId: Value(request.returnId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }

      if (debtReduced > 0) {
        await (db.update(db.localSalesInvoices)
              ..where((t) => t.id.equals(request.originalInvoiceId)))
            .write(
          LocalSalesInvoicesCompanion(
            remainingPiasters: Value(
              max(0, invoice.remainingPiasters - debtReduced),
            ),
          ),
        );
      }

      if (request.isOwnerDevice) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('sales_return'),
                referenceId: Value(request.returnId),
                description: Value(journal.entry.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        for (final line in journal.entry.lines) {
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

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_sale_return',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_return_number': request.returnNumber,
                'p_original_invoice_id': request.originalInvoiceId,
                'p_branch_id': request.branchId,
                'p_refund_payment_method': request.refundPaymentMethod,
                'p_reason': request.reason,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  for (final line in lineResults)
                    {
                      'original_item_id': line.invoiceItemId,
                      'product_id': line.productId,
                      'quantity': line.quantityThousandths / 1000,
                    },
                ],
              }),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosReturnResult(
      returnId: request.returnId,
      returnNumber: request.returnNumber,
      lines: lineResults,
      totalReturnPiasters: totalReturn,
      cashRefundPiasters: cashRefund,
      debtReducedPiasters: debtReduced,
      flaggedOver14Days: flaggedOver14Days,
      journal: journal.entry,
    );
  }
}
