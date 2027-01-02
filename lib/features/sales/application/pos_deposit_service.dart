import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import 'invoice_balance_ledger.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import '../../../domain/phase2_round4_rules.dart';
import '../../../domain/phase2_rules.dart' show addCalendarMonths;

class DepositValidationException implements Exception {
  final String messageAr;

  const DepositValidationException(this.messageAr);

  @override
  String toString() => 'DepositValidationException: $messageAr';
}

class DepositLineInput {
  final String productId;
  final String productCode;
  final String productName;
  final int quantityThousandths;
  final int unitPricePiasters;
  final int unitCostPiasters;

  const DepositLineInput({
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.quantityThousandths,
    required this.unitPricePiasters,
    this.unitCostPiasters = 0,
  });
}

class PosDepositRequest {
  final String invoiceId;
  final String clientTxUuid;
  final String invoiceNumber;
  final String branchId;
  final String employeeId;
  final String? customerId;
  final String? shiftId;
  final List<DepositLineInput> lines;
  final int invoiceDiscountPiasters;
  final int depositPaidPiasters;
  final String paymentMethod;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const PosDepositRequest({
    required this.invoiceId,
    required this.clientTxUuid,
    required this.invoiceNumber,
    required this.branchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.customerId,
    this.shiftId,
    this.invoiceDiscountPiasters = 0,
    this.depositPaidPiasters = 0,
    this.paymentMethod = 'cash',
    this.isOwnerDevice = false,
  });
}

class PosDepositResult {
  final String invoiceId;
  final String invoiceNumber;
  final int totalPiasters;
  final int paidPiasters;
  final int remainingPiasters;

  const PosDepositResult({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.totalPiasters,
    required this.paidPiasters,
    required this.remainingPiasters,
  });
}

class DepositDeliveryLineInput {
  final String invoiceItemId;
  final int quantityThousandths;

  const DepositDeliveryLineInput({
    required this.invoiceItemId,
    required this.quantityThousandths,
  });
}

class PosDepositDeliveryRequest {
  final String deliveryId;
  final String clientTxUuid;
  final String invoiceId;
  final String branchId;
  final String employeeId;
  final List<DepositDeliveryLineInput> lines;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const PosDepositDeliveryRequest({
    required this.deliveryId,
    required this.clientTxUuid,
    required this.invoiceId,
    required this.branchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.isOwnerDevice = false,
  });
}

class PosDepositDeliveryResult {
  final String deliveryId;
  final int deliveredGoodsNetPiasters;
  final int deliveredCostPiasters;
  final JournalEntrySpec journal;

  const PosDepositDeliveryResult({
    required this.deliveryId,
    required this.deliveredGoodsNetPiasters,
    required this.deliveredCostPiasters,
    required this.journal,
  });
}

class PosDepositCancelRequest {
  final String invoiceId;
  final String branchId;
  final String employeeId;
  final DateTime clientCreatedAt;
  final String refundPaymentMethod;
  final String? shiftId;
  final String? reason;
  final bool isOwnerDevice;

  const PosDepositCancelRequest({
    required this.invoiceId,
    required this.branchId,
    required this.employeeId,
    required this.clientCreatedAt,
    this.refundPaymentMethod = 'cash',
    this.shiftId,
    this.reason,
    this.isOwnerDevice = false,
  });
}

class PosDepositCancelResult {
  final int refundPiasters;
  final int customerDebtPiasters;
  final int releasedReservedThousandths;
  final JournalEntrySpec? journal;

  const PosDepositCancelResult({
    required this.refundPiasters,
    required this.customerDebtPiasters,
    required this.releasedReservedThousandths,
    this.journal,
  });
}

/// Deposit / reservation flow: reserve stock with an advance payment, then
/// deliver the goods (turning the reservation into a physical movement and
/// recognizing revenue) or cancel the rest and refund.
class PosDepositService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PosDepositService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  static int _lineTotal(int qtyThousandths, int unitPrice) =>
      (qtyThousandths * unitPrice + 500) ~/ 1000;

  static int _proportional(int whole, int part, int total) =>
      total <= 0 ? 0 : ((whole * part) + (total ~/ 2)) ~/ total;

  Future<int> _resolveUnitCost(String branchId, String productId) async {
    final branchCost = await (db.select(db.localBranchStockCosts)
          ..where(
            (t) => t.branchId.equals(branchId) & t.productId.equals(productId),
          ))
        .getSingleOrNull();
    if (branchCost != null && branchCost.wacPiasters > 0) {
      return branchCost.wacPiasters;
    }
    final productCost = await (db.select(db.localProductCosts)
          ..where((t) => t.productId.equals(productId)))
        .getSingleOrNull();
    return productCost?.defaultPurchasePricePiasters ?? 0;
  }

  /// Creates a reservation invoice: stock is reserved (not removed), the paid
  /// deposit is booked to `2201` Customer Deposits.
  Future<PosDepositResult> createDeposit(PosDepositRequest request) async {
    if (request.lines.isEmpty) {
      throw const DepositValidationException('أضف صنفاً واحداً على الأقل.');
    }
    if (request.depositPaidPiasters < 0) {
      throw const DepositValidationException('قيمة العربون لا يمكن أن تكون سالبة.');
    }
    final grossLineTotals = <int>[];
    var subtotal = 0;
    for (final line in request.lines) {
      if (line.quantityThousandths <= 0 || line.unitPricePiasters < 0) {
        throw const DepositValidationException('كمية أو سعر غير صالح.');
      }
      final gross = _lineTotal(line.quantityThousandths, line.unitPricePiasters);
      grossLineTotals.add(gross);
      subtotal += gross;
    }
    final discount = min(request.invoiceDiscountPiasters, subtotal);
    final allocations = allocateInvoiceDiscountAcrossLines(
      invoiceDiscountPiasters: discount,
      lines: [
        for (var i = 0; i < grossLineTotals.length; i++)
          InvoiceDiscountLineNetInput(
            lineId: '$i',
            lineNetPiasters: grossLineTotals[i],
          ),
      ],
    );
    final lineTotals = <int>[
      for (var i = 0; i < grossLineTotals.length; i++)
        grossLineTotals[i] - allocations[i].allocatedInvoiceDiscountPiasters,
    ];
    final total = lineTotals.fold<int>(0, (sum, value) => sum + value);
    if (request.depositPaidPiasters > total) {
      throw const DepositValidationException(
        'المبلغ المدفوع يتجاوز إجمالي الحجز. يرجى تصحيح المبلغ.',
      );
    }
    final paid = request.depositPaidPiasters;
    final remaining = total - paid;
    // A reservation always leaves a remainder, and the server requires a
    // customer for that debt.
    if (remaining > 0 && request.customerId == null) {
      throw const DepositValidationException('الحجز بعربون يتطلب اختيار عميل.');
    }

    final resolvedCosts = <String, int>{};
    for (final line in request.lines) {
      resolvedCosts[line.productId] =
          await _resolveUnitCost(request.branchId, line.productId);
    }

    final ledger = LocalStockDeltaLedger(db);
    late String shiftId;
    final entryId = newId();

    await db.transaction(() async {
      // Stock guard: the reservation must fit in sellable stock.
      for (final line in request.lines) {
        final stock = await (db.select(db.localBranchStock)
              ..where((t) =>
                  t.branchId.equals(request.branchId) &
                  t.productId.equals(line.productId)))
            .getSingleOrNull();
        final effective = await ledger.effectiveStock(
          serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
          serverReservedThousandths:
              stock?.serverReservedQtyThousandths ?? 0,
          branchId: request.branchId,
          productId: line.productId,
        );
        if (effective.effectiveSellableThousandths <
            line.quantityThousandths) {
          throw DepositValidationException(
            'المخزون غير كافٍ لحجز ${line.productName}: متاح '
            '${effective.effectiveSellableThousandths / 1000}.',
          );
        }
      }

      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
        shiftId: request.shiftId,
      ))
          .id;

      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: request.invoiceId,
              clientTxUuid: request.clientTxUuid,
              invoiceNumber: request.invoiceNumber,
              branchId: request.branchId,
              customerId: Value(request.customerId),
              employeeId: Value(request.employeeId),
              saleType: const Value('deposit_reservation'),
              subtotalPiasters: Value(subtotal),
              discountPiasters: Value(discount),
              totalPiasters: total,
              paidPiasters: paid,
              remainingPiasters: Value(remaining),
              clientCreatedAt: request.clientCreatedAt.toUtc(),
            ),
          );

      for (var i = 0; i < request.lines.length; i++) {
        final line = request.lines[i];
        final lineId = newId();
        await db.into(db.localSalesInvoiceItems).insert(
              LocalSalesInvoiceItemsCompanion.insert(
                id: lineId,
                invoiceId: request.invoiceId,
                productId: line.productId,
                sourceBranchId: Value(request.branchId),
                qtyThousandths: line.quantityThousandths,
                unitPricePiasters: line.unitPricePiasters,
                lineTotalPiasters: lineTotals[i],
              ),
            );
        await db.into(db.localSalesInvoiceItemCosts).insert(
              LocalSalesInvoiceItemCostsCompanion.insert(
                invoiceItemId: lineId,
                costPiastersAtSale: Value(resolvedCosts[line.productId] ?? 0),
              ),
            );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: line.productId,
          reservedDeltaThousandths: line.quantityThousandths,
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
                direction: const Value('in'),
                amountPiasters: Value(paid),
                sourceType: const Value('deposit'),
                sourceId: Value(request.invoiceId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }

      final journal = JournalEntrySpec(
        description: 'عربون حجز',
        lines: [
          if (paid > 0)
            JournalLineSpec(
              accountCode: request.paymentMethod == 'cash'
                  ? AccountCodes.cashPhysical
                  : AccountCodes.cashElectronic,
              branchId: request.branchId,
              debitPiasters: paid,
            ),
          if (paid > 0)
            JournalLineSpec(
              accountCode: AccountCodes.customerDeposits,
              branchId: request.branchId,
              creditPiasters: paid,
            ),
        ],
      );
      if (request.isOwnerDevice && journal.lines.isNotEmpty) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('deposit'),
                referenceId: Value(request.invoiceId),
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
                ),
              );
        }
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_sale',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_invoice_id': request.invoiceId,
                'p_invoice_number': request.invoiceNumber,
                'p_branch_id': request.branchId,
                'p_customer_id': request.customerId,
                'p_sale_type': 'deposit_reservation',
                'p_discount_piasters': discount,
                'p_paid_piasters': paid,
                'p_client_total_piasters': total,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_payment_method': request.paymentMethod,
                'p_items': [
                  for (final line in request.lines)
                    {
                      'product_id': line.productId,
                      'quantity': line.quantityThousandths / 1000,
                      'unit_price_piasters': line.unitPricePiasters,
                    },
                ],
              }),
              // Reservation only: nothing physically leaves the store yet.
              goodsPhysicallyMoved: const Value(false),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosDepositResult(
      invoiceId: request.invoiceId,
      invoiceNumber: request.invoiceNumber,
      totalPiasters: total,
      paidPiasters: paid,
      remainingPiasters: remaining,
    );
  }

  /// Delivers reserved quantities: releases the reservation and moves stock.
  Future<PosDepositDeliveryResult> deliver(
    PosDepositDeliveryRequest request,
  ) async {
    if (request.lines.isEmpty) {
      throw const DepositValidationException('حدد كمية للتسليم.');
    }
    final invoice = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals(request.invoiceId)))
        .getSingleOrNull();
    if (invoice == null || invoice.saleType != 'deposit_reservation') {
      throw const DepositValidationException('فاتورة الحجز غير موجودة.');
    }

    final allItems = await (db.select(db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(request.invoiceId)))
        .get();
    final allItemsById = {for (final item in allItems) item.id: item};

    final items = <(LocalSalesInvoiceItem, int)>[];
    var goodsNet = 0;
    var cost = 0;
    for (final line in request.lines) {
      if (line.quantityThousandths <= 0) {
        throw const DepositValidationException('كمية التسليم يجب أن تكون أكبر من صفر.');
      }
      final item = allItemsById[line.invoiceItemId];
      if (item == null) {
        throw const DepositValidationException('سطر الفاتورة غير موجود.');
      }
      final remaining = item.qtyThousandths -
          item.deliveredQtyThousandths -
          item.cancelledQtyThousandths;
      if (line.quantityThousandths > remaining) {
        throw DepositValidationException(
          'الكمية المطلوبة تتجاوز المتبقي (المتبقي ${remaining / 1000}).',
        );
      }
      goodsNet += _proportional(
        item.lineTotalPiasters,
        line.quantityThousandths,
        item.qtyThousandths,
      );
      final itemCost = await (db.select(db.localSalesInvoiceItemCosts)
            ..where((t) => t.invoiceItemId.equals(item.id)))
          .getSingleOrNull();
      if (itemCost != null) {
        cost += _proportional(
          itemCost.costPiastersAtSale,
          line.quantityThousandths,
          item.qtyThousandths,
        );
      }
      items.add((item, line.quantityThousandths));
    }

    var previouslyDeliveredGoodsNet = 0;
    for (final item in allItems) {
      previouslyDeliveredGoodsNet += _proportional(
        item.lineTotalPiasters,
        item.deliveredQtyThousandths,
        item.qtyThousandths,
      );
    }
    final depositAvailableBefore = max(
      0,
      invoice.paidPiasters - previouslyDeliveredGoodsNet,
    );
    final depositApplied = min(depositAvailableBefore, goodsNet);
    final arAmount = max(0, goodsNet - depositApplied);

    final journal = journalEngine.buildDepositDeliveryRecognitionEntry(
      branchId: request.branchId,
      deliveredGoodsNetPiasters: goodsNet,
      deliveredCostPiasters: cost,
      commissionPiasters: 0,
      deliveryFeePiasters: 0,
      depositAppliedPiasters: depositApplied,
      accountsReceivablePiasters: arAmount,
      customerId: invoice.customerId,
    );
    final ledger = LocalStockDeltaLedger(db);
    final entryId = newId();

    await db.transaction(() async {
      await db.into(db.localDeliveries).insert(
            LocalDeliveriesCompanion.insert(
              id: request.deliveryId,
              clientTxUuid: Value(request.clientTxUuid),
              invoiceId: Value(request.invoiceId),
              branchId: Value(request.branchId),
              employeeId: Value(request.employeeId),
              deliveryDate: Value(request.clientCreatedAt.toUtc()),
              clientCreatedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      for (final (item, quantity) in items) {
        final deliveryItemId = newId();
        await db.into(db.localDeliveryItems).insert(
              LocalDeliveryItemsCompanion.insert(
                id: deliveryItemId,
                deliveryId: request.deliveryId,
                invoiceItemId: Value(item.id),
                productId: Value(item.productId),
                quantityThousandths: Value(quantity),
                unitPricePiasters: Value(item.unitPricePiasters),
                lineDiscountPiasters: Value(_proportional(
                  item.discountPiasters,
                  quantity,
                  item.qtyThousandths,
                )),
                netLineTotalPiasters: Value(_proportional(
                  item.lineTotalPiasters,
                  quantity,
                  item.qtyThousandths,
                )),
              ),
            );

        // Re-read the item inside the transaction to get the current delivered
        // / cancelled quantities (prevents lost updates from concurrent
        // deliveries), then use optimistic locking so the update is a no-op if
        // another delivery already changed the row.
        final freshItem = await (db.select(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(item.id)))
            .getSingle();
        final remaining = freshItem.qtyThousandths -
            freshItem.deliveredQtyThousandths -
            freshItem.cancelledQtyThousandths;
        if (quantity > remaining) {
          throw DepositValidationException(
            'الكمية المطلوبة تتجاوز المتبقي (المتبقي ${remaining / 1000}).',
          );
        }
        DateTime? warrantyStart = freshItem.warrantyStartDate;
        DateTime? warrantyEnd = freshItem.warrantyEndDate;
        if (freshItem.warrantyMonths > 0) {
          warrantyStart ??= DateTime.utc(
            request.clientCreatedAt.year,
            request.clientCreatedAt.month,
            request.clientCreatedAt.day,
          );
          warrantyEnd ??= addCalendarMonths(warrantyStart, freshItem.warrantyMonths);
        }
        final updated = await (db.update(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(item.id) &
                  t.deliveredQtyThousandths.equals(freshItem.deliveredQtyThousandths)))
            .write(
          LocalSalesInvoiceItemsCompanion(
            deliveredQtyThousandths: Value(
              freshItem.deliveredQtyThousandths + quantity,
            ),
            warrantyStartDate: Value(warrantyStart),
            warrantyEndDate: Value(warrantyEnd),
          ),
        );
        if (updated == 0) {
          throw DepositValidationException(
            'تم تعديل السطر بواسطة عملية Concurrent. يرجى إعادة المحاولة.',
          );
        }

        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                documentLineId: Value(item.id),
                branchId: request.branchId,
                productId: item.productId,
                deltaQtyThousandths: -quantity,
                movementType: const Value('deposit_delivery'),
                referenceId: request.deliveryId,
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: item.productId,
          qtyDeltaThousandths: -quantity,
          reservedDeltaThousandths: -quantity,
        );
      }

      if (request.isOwnerDevice) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('deposit_delivery'),
                referenceId: Value(request.deliveryId),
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
                ),
              );
        }
      }

      await _closeIfFullyHandled(request.invoiceId, delivered: true);

      // G-3: the delivery's AR portion (arAmount) is now owed on the
      // reservation invoice. Fold it into the invoice's paid/remaining so
      // openAmountOf agrees with the customer balance movement below.
      if (arAmount > 0) {
        final newPaid = invoice.paidPiasters + arAmount;
        final newRemaining = max(0, invoice.totalPiasters - newPaid);
        await db.customUpdate(
          'update local_sales_invoices set paid_piasters = ?, remaining_piasters = ? where id = ?',
          variables: [
            Variable.withInt(newPaid),
            Variable.withInt(newRemaining),
            Variable.withString(request.invoiceId),
          ],
          updates: {db.localSalesInvoices},
        );
      }

      if (arAmount > 0 && invoice.customerId != null) {
        await db.customUpdate(
          'update local_customers set balance_piasters = balance_piasters + ? where id = ?',
          variables: [
            Variable.withInt(arAmount),
            Variable.withString(invoice.customerId!),
          ],
          updates: {db.localCustomers},
        );
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              dependsOnTxUuid: Value(invoice.clientTxUuid),
              eventType: 'sync_delivery',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_delivery_id': request.deliveryId,
                'p_invoice_id': request.invoiceId,
                'p_branch_id': request.branchId,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_items': [
                  for (final (item, quantity) in items)
                    {
                      'invoice_item_id': item.id,
                      'product_id': item.productId,
                      'quantity': quantity / 1000,
                    },
                ],
              }),
              goodsPhysicallyMoved: const Value(true),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosDepositDeliveryResult(
      deliveryId: request.deliveryId,
      deliveredGoodsNetPiasters: goodsNet,
      deliveredCostPiasters: cost,
      journal: journal,
    );
  }

  /// Cancels every undelivered reserved quantity and refunds the unearned
  /// deposit (or keeps the excess as customer debt).
  Future<PosDepositCancelResult> cancel(
    PosDepositCancelRequest request,
  ) async {
    final invoice = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals(request.invoiceId)))
        .getSingleOrNull();
    if (invoice == null || invoice.saleType != 'deposit_reservation') {
      throw const DepositValidationException('فاتورة الحجز غير موجودة.');
    }
    if (invoice.status != 'posted') {
      throw const DepositValidationException('لا يمكن إلغاء فاتورة غير مرحّلة.');
    }
    final items = await (db.select(db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(request.invoiceId)))
        .get();
    final undelivered = <(LocalSalesInvoiceItem, int)>[];
    var deliveredGoodsNet = 0;
    var totalOrderGoods = 0;
    for (final item in items) {
      totalOrderGoods += item.lineTotalPiasters;
      deliveredGoodsNet += _proportional(
        item.lineTotalPiasters,
        item.deliveredQtyThousandths,
        item.qtyThousandths,
      );
      final open = item.qtyThousandths -
          item.deliveredQtyThousandths -
          item.cancelledQtyThousandths;
      if (open > 0) undelivered.add((item, open));
    }
    if (undelivered.isEmpty) {
      throw const DepositValidationException('لا توجد كميات محجوزة متبقية.');
    }

    // Include payment allocations (collections) in the total collected so the
    // refund reflects every piaster the customer paid, not just the original
    // deposit. Without this, allocations made against a deposit invoice are
    // orphaned on cancellation and the refund underpays the customer.
    final allocated = await allocatedToInvoice(db, request.invoiceId);
    final totalCollected = invoice.paidPiasters + allocated;

    final cancellation = journalEngine.cancelDepositAfterPartialDelivery(
      branchId: request.branchId,
      totalPaidDepositPiasters: totalCollected,
      deliveredGoodsNetPiasters: deliveredGoodsNet,
      totalOrderGoodsNetPiasters: totalOrderGoods,
      totalOrderPlumberCommissionPiasters: 0,
      didPlumberInstallDeliveredGoods: false,
      isDeliveryDone: false,
      deliveryFeePiasters: 0,
      remainingDepositLiabilityOnBooksPiasters:
          max(0, totalCollected - deliveredGoodsNet),
      existingArOnBooksPiasters:
          max(0, deliveredGoodsNet - totalCollected),
      reservedQtyUndeliveredThousandths: [
        for (final (_, quantity) in undelivered) quantity,
      ],
      refundPaymentMethod: request.refundPaymentMethod,
    );

    final ledger = LocalStockDeltaLedger(db);
    late String shiftId;
    final entryId = newId();
    var released = 0;

    await db.transaction(() async {
      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
        shiftId: request.shiftId,
      ))
          .id;
      for (final (item, quantity) in undelivered) {
        released += quantity;
        await (db.update(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(item.id)))
            .write(
          LocalSalesInvoiceItemsCompanion(
            cancelledQtyThousandths: Value(
              item.cancelledQtyThousandths + quantity,
            ),
          ),
        );
        await ledger.applyDelta(
          txUuid: 'cancel-${request.invoiceId}',
          branchId: request.branchId,
          productId: item.productId,
          reservedDeltaThousandths: -quantity,
        );
      }

      if (cancellation.cashRefundPiasters > 0) {
        await db.into(db.localCashboxMovements).insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(request.refundPaymentMethod),
                direction: const Value('out'),
                amountPiasters: Value(cancellation.cashRefundPiasters),
                sourceType: const Value('deposit_cancel'),
                sourceId: Value(request.invoiceId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }

      // Optimistic status transition: only cancel if still 'posted', so a
      // concurrent cancel cannot double-refund or double-release stock.
      final statusUpdated = await (db.update(db.localSalesInvoices)
            ..where((t) => t.id.equals(request.invoiceId) &
                t.status.equals('posted')))
          .write(
        LocalSalesInvoicesCompanion(
          remainingPiasters: Value(cancellation.customerDebtPiasters),
          status: const Value('cancelled'),
        ),
      );
      if (statusUpdated == 0) {
        throw const DepositValidationException(
          'تم إلغاء الفاتورة بالفعل بواسطة عملية أخرى.',
        );
      }

      // Void any pending/partial installment schedules on this cancelled
      // reservation so they don't linger as phantom receivables.
      await (db.update(db.localInstallmentSchedules)
            ..where((t) => t.invoiceId.equals(request.invoiceId) &
                t.status.isIn(const ['pending', 'partial'])))
          .write(const LocalInstallmentSchedulesCompanion(
            status: Value('voided'),
          ));

      final existingArOnBooks =
          max(0, deliveredGoodsNet - totalCollected);
      final balanceDelta =
          cancellation.customerDebtPiasters - existingArOnBooks;
      if (balanceDelta != 0 && invoice.customerId != null) {
        await db.customUpdate(
          'update local_customers set balance_piasters = balance_piasters + ? where id = ?',
          variables: [
            Variable.withInt(balanceDelta),
            Variable.withString(invoice.customerId!),
          ],
          updates: {db.localCustomers},
        );
      }

      final entry = cancellation.cancellationEntry;
      if (request.isOwnerDevice && entry != null) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('deposit_cancel'),
                referenceId: Value(request.invoiceId),
                description: Value(entry.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
        for (final line in entry.lines) {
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

      final cancelTxUuid = newId();
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: cancelTxUuid,
              dependsOnTxUuid: Value(invoice.clientTxUuid),
              eventType: 'sync_deposit_cancel',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': cancelTxUuid,
                'p_invoice_id': request.invoiceId,
                'p_branch_id': request.branchId,
                'p_reason': request.reason,
                'p_refund_payment_method': request.refundPaymentMethod,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  for (final (item, quantity) in undelivered)
                    {'invoice_item_id': item.id, 'quantity': quantity / 1000},
                ],
              }),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosDepositCancelResult(
      refundPiasters: cancellation.cashRefundPiasters,
      customerDebtPiasters: cancellation.customerDebtPiasters,
      releasedReservedThousandths: released,
      journal: cancellation.cancellationEntry,
    );
  }

  /// Open reservations that still have undelivered quantities.
  Future<List<LocalSalesInvoice>> openDeposits() async {
    final invoices = await (db.select(db.localSalesInvoices)
          ..where((t) =>
              t.saleType.equals('deposit_reservation') &
              t.status.equals('posted')))
        .get();
    final open = <LocalSalesInvoice>[];
    for (final invoice in invoices) {
      final items = await (db.select(db.localSalesInvoiceItems)
            ..where((t) => t.invoiceId.equals(invoice.id)))
          .get();
      final hasOpen = items.any((item) =>
          item.qtyThousandths -
              item.deliveredQtyThousandths -
              item.cancelledQtyThousandths >
          0);
      if (hasOpen) open.add(invoice);
    }
    return open;
  }

  Future<void> _closeIfFullyHandled(
    String invoiceId, {
    required bool delivered,
  }) async {
    final items = await (db.select(db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(invoiceId)))
        .get();
    final stillOpen = items.any((item) =>
        item.qtyThousandths -
            item.deliveredQtyThousandths -
            item.cancelledQtyThousandths >
        0);
    if (!stillOpen) {
      await (db.update(db.localSalesInvoices)
            ..where((t) => t.id.equals(invoiceId)))
          .write(
        LocalSalesInvoicesCompanion(
          status: Value(delivered ? 'delivered' : 'closed'),
        ),
      );
    }
  }
}
