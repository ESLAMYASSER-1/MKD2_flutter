import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/local_stock_cost_ledger.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import '../../../domain/phase2_rules.dart'
    show ReturnValidationStatus, evaluateSalesReturnPolicy;
import 'invoice_balance_ledger.dart';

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
/// customer gets a cash refund for what was actually paid and/or their
/// remaining debt is reduced. Refunds use the net (invoice-discount
/// allocated) line value and are capped by the invoice's open debt plus what
/// is still settled, so a discounted invoice can never refund more than was
/// ever paid. The 14-day window only flags the return; impossible quantities
/// and cross-branch returns made offline are rejected.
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

  Future<int> _cashRefundedForInvoice(String invoiceId) async {
    final rows = await (db.select(db.localSalesReturns)
          ..where((t) =>
              t.originalInvoiceId.equals(invoiceId) &
              t.status.equals('posted')))
        .get();
    return rows.fold<int>(0, (sum, row) => sum + row.cashRefundPiasters);
  }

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
    if (invoice.status != 'posted') {
      throw const ReturnValidationException(
        'لا يمكن الاسترجاع من فاتورة ملغاة أو غير مرحّلة.',
      );
    }
    if (invoice.saleType != 'standard') {
      throw const ReturnValidationException(
        'استرجاع فواتير الحجز يتم من شاشة الحجوزات.',
      );
    }

    final invoiceItems = await (db.select(db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(request.originalInvoiceId)))
        .get();
    final itemsById = {for (final item in invoiceItems) item.id: item};
    final goodsSubtotal =
        invoiceItems.fold<int>(0, (sum, item) => sum + item.lineTotalPiasters);
    final netGoodsTotal = max(0, invoice.subtotalPiasters - invoice.discountPiasters);

    final returnItems = <LocalSalesInvoiceItem>[];
    final rawRefunds = <int>[];
    var rawTotal = 0;
    var costOfReturned = 0;
    var flaggedOver14Days = false;

    // First pass: validate all lines and compute gross lines.
    final grossLines = <int>[];
    var totalGrossLines = 0;
    for (final line in request.lines) {
      if (line.quantityThousandths <= 0) {
        throw const ReturnValidationException(
          'كمية الاسترجاع يجب أن تكون أكبر من صفر.',
        );
      }
      final item = itemsById[line.invoiceItemId];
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
      final grossLine = _lineRefund(
        sold,
        item.lineTotalPiasters,
        line.quantityThousandths,
      );
      grossLines.add(grossLine);
      totalGrossLines += grossLine;
    }

    // Expected proportional total (truncated). The last allocation absorbs the
    // rounding remainder so the sum of all refunds equals this exactly.
    final expectedTotal = goodsSubtotal > 0
        ? (totalGrossLines * netGoodsTotal) ~/ goodsSubtotal
        : totalGrossLines;

    // Second pass: allocate discount-proportional refunds.
    // All but the last line use truncation; the last absorbs the remainder.
    var allocatedSoFar = 0;
    for (var i = 0; i < request.lines.length; i++) {
      final line = request.lines[i];
      final item = itemsById[line.invoiceItemId]!;
      final grossLine = grossLines[i];
      final isLast = i == request.lines.length - 1;

      // Allocate the invoice-level discount to the returned goods so a return
      // is worth exactly what the customer paid for it, not more.
      final refund = goodsSubtotal > 0
          ? (isLast
              ? expectedTotal - allocatedSoFar
              : (grossLine * netGoodsTotal) ~/ goodsSubtotal)
          : grossLine;
      allocatedSoFar += refund;
      rawTotal += refund;
      rawRefunds.add(refund);
      returnItems.add(item);

      final sold = item.qtyThousandths;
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

    if (rawTotal <= 0) {
      throw const ReturnValidationException('قيمة المرتجع صفر.');
    }

    // The original invoice stays immutable: the return document is the link,
    // and the settled/open amounts are derived from the receipts and returns.
    final alreadyRefunded = await _cashRefundedForInvoice(invoice.id);
    final openBefore = await openAmountOf(db, invoice);
    final saleCashRows = await (db.select(db.localCashboxMovements)
          ..where(
            (t) =>
                t.sourceId.equals(invoice.id) &
                t.sourceType.equals('sale') &
                t.direction.equals('in'),
          ))
        .get();
    var cashTaken =
        saleCashRows.fold<int>(0, (sum, row) => sum + row.amountPiasters);
    final allocations = await (db.select(db.localPaymentAllocations)
          ..where((t) => t.invoiceId.equals(invoice.id)))
        .get();
    // Real cash/electronic collected after sale (allocated), not credit-applied.
    cashTaken += allocations.fold<int>(0, (sum, row) => sum + row.amountPiasters);
    if (saleCashRows.isEmpty && allocations.isEmpty && invoice.paidPiasters > 0) {
      // Legacy/manual records without movement rows: keep old behavior.
      cashTaken = invoice.paidPiasters;
    }
    final cashAvailable = max<int>(0, cashTaken - alreadyRefunded);
    // Do not refund customer credit as cash; only cash actually taken + open debt.
    final maxReturnable = openBefore + cashAvailable;
    if (maxReturnable <= 0) {
      throw const ReturnValidationException(
        'لا يمكن إرجاع قيمة أكبر من المستحق/المدفوع نقدًا لهذه الفاتورة.',
      );
    }

    var refunds = List<int>.from(rawRefunds);
    var totalReturn = rawTotal;
    if (rawTotal > maxReturnable) {
      // Never refund more than the invoice is still worth.
      var assigned = 0;
      for (var i = 0; i < refunds.length; i++) {
        if (i == refunds.length - 1) {
          refunds[i] = maxReturnable - assigned;
        } else {
          refunds[i] = (rawRefunds[i] * maxReturnable) ~/ rawTotal;
          assigned += refunds[i];
        }
      }
      totalReturn = maxReturnable;
    }

    final lineResults = <PosReturnLineResult>[
      for (var i = 0; i < returnItems.length; i++)
        PosReturnLineResult(
          invoiceItemId: returnItems[i].id,
          productId: returnItems[i].productId,
          quantityThousandths: request.lines[i].quantityThousandths,
          refundPiasters: refunds[i],
        ),
    ];

    final journal = journalEngine.buildSalesReturn(
      receivingBranchId: request.branchId,
      goodsReturnPiasters: totalReturn,
      originalSaleCostTotalPiasters: costOfReturned,
      returnedQtyThousandths:
          request.lines.fold(0, (sum, line) => sum + line.quantityThousandths),
      didPlumberInstall: false,
      commissionForReturnedGoodsPiasters: 0,
      plumberCurrentBalancePiasters: 0,
      isDeliveryPending: false,
      deliveryFeePiasters: 0,
      invoiceTotalPaidPiasters: cashAvailable,
      invoiceRemainingDebtPiasters: openBefore,
      refundPaymentMethod: request.refundPaymentMethod,
    );
    if (!journal.entry.isBalanced) {
      throw const ReturnValidationException(
        'تعذّر بناء قيد متوازن لهذا الاسترجاع. راجع قيمة الفاتورة والمدفوع.',
      );
    }

    final ledger = LocalStockDeltaLedger(db);
    late String shiftId;
    final entryId = newId();
    final cashRefund = journal.cashRefundPiasters;
    final debtReduced = journal.debtReducedPiasters;

    await db.transaction(() async {
      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
      ))
          .id;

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
        // Re-read inside the transaction: another return may have run meanwhile.
        final fresh = await (db.select(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(item.id)))
            .getSingle();
        if (fresh.returnedQtyThousandths + line.quantityThousandths >
            fresh.qtyThousandths) {
          throw const ReturnValidationException(
            'الكمية المطلوب استرجاعها تجاوزت المتبقي من الصنف.',
          );
        }
        final returnItemId = newId();
        final unitRefund = line.quantityThousandths <= 0
            ? 0
            : (line.refundPiasters * 1000 + line.quantityThousandths ~/ 2) ~/
                line.quantityThousandths;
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
              fresh.returnedQtyThousandths + line.quantityThousandths,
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
        final costRow = await (db.select(db.localSalesInvoiceItemCosts)
              ..where((t) => t.invoiceItemId.equals(item.id)))
            .getSingleOrNull();
        final unitCost = costRow?.costPiastersAtSale ?? 0;
        if (unitCost > 0) {
          await LocalStockCostLedger(db).receive(
            branchId: request.branchId,
            productId: item.productId,
            qtyInThousandths: line.quantityThousandths,
            unitCostPiasters: unitCost,
          );
        }
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: item.productId,
          qtyDeltaThousandths: line.quantityThousandths,
        );
      }

      // The return reduced debt, so the customer's balance must follow.
      if (debtReduced > 0 && invoice.customerId != null) {
        final customer = await (db.select(db.localCustomers)
              ..where((t) => t.id.equals(invoice.customerId!)))
            .getSingleOrNull();
        if (customer != null) {
          await db.customUpdate(
            'update local_customers set balance_piasters = balance_piasters - ? where id = ?',
            variables: [
              Variable.withInt(debtReduced),
              Variable.withString(customer.id),
            ],
            updates: {db.localCustomers},
          );
          await (db.update(db.localCustomers)
                ..where((t) => t.id.equals(customer.id)))
              .write(
            LocalCustomersCompanion(
              lastActivityAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );
        }
      }

      // Keep installment plan consistent with the reduced open amount.
      final newOpen = await openAmountOf(db, invoice);
      final scheduleRows = await (db.select(db.localInstallmentSchedules)
            ..where((t) => t.invoiceId.equals(invoice.id))
            ..orderBy([(t) => OrderingTerm.desc(t.installmentNo)]))
          .get();
      if (scheduleRows.isNotEmpty) {
        var remainingCap = newOpen < 0 ? 0 : newOpen;
        // Keep paid amounts, trim from the end.
        final asc = scheduleRows.reversed.toList();
        var remainingToDistribute = remainingCap;
        for (final row in asc) {
          if (row.status == 'voided') continue;
          final keep = remainingToDistribute <= 0
              ? 0
              : (remainingToDistribute >= row.paidPiasters
                  ? (remainingToDistribute >= row.amountPiasters
                      ? row.amountPiasters
                      : remainingToDistribute)
                  : row.paidPiasters);
          remainingToDistribute -= keep;
          final newPaid = row.paidPiasters > keep ? keep : row.paidPiasters;
          final newAmount = keep;
          final status = newAmount <= 0
              ? 'voided'
              : (newPaid >= newAmount
                  ? 'paid'
                  : (newPaid > 0 ? 'partial' : 'pending'));
          if (newAmount != row.amountPiasters ||
              newPaid != row.paidPiasters ||
              status != row.status) {
            await (db.update(db.localInstallmentSchedules)
                  ..where((t) => t.id.equals(row.id)))
                .write(
              LocalInstallmentSchedulesCompanion(
                amountPiasters: Value(newAmount),
                paidPiasters: Value(newPaid),
                status: Value(status),
              ),
            );
          }
        }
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
              dependsOnTxUuid: Value(invoice.clientTxUuid),
              eventType: 'sync_sale_return',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_return_id': request.returnId,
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
