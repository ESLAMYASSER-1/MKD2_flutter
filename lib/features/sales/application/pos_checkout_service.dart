import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

class StockShortage {
  final String productId;
  final String productName;
  final int requestedThousandths;
  final int availableThousandths;

  /// Sets that contain this product and have stock, e.g.
  /// "طقم حمام (متاح 2)" - shown as a "disassemble a set" hint.
  final List<String> setHints;

  const StockShortage({
    required this.productId,
    required this.productName,
    required this.requestedThousandths,
    required this.availableThousandths,
    this.setHints = const [],
  });
}

class StockShortageException implements Exception {
  final List<StockShortage> shortages;

  const StockShortageException(this.shortages);

  @override
  String toString() => 'StockShortageException: ${shortages.map((s) => '${s.productName} (${s.availableThousandths}/${s.requestedThousandths})').join(', ')}';
}

class PosSaleLineInput {
  final String productId;
  final String productCode;
  final String productName;
  final int quantityThousandths;
  final int unitPricePiasters;
  final int unitCostPiasters;
  final int lineDiscountPiasters;

  const PosSaleLineInput({
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.quantityThousandths,
    required this.unitPricePiasters,
    this.unitCostPiasters = 0,
    this.lineDiscountPiasters = 0,
  });
}

class PosSaleLineResult {
  final String productId;
  final String productCode;
  final String productName;
  final int quantityThousandths;
  final int unitPricePiasters;
  final int lineTotalPiasters;
  final int discountPiasters;

  const PosSaleLineResult({
    required this.productId,
    required this.productCode,
    required this.productName,
    required this.quantityThousandths,
    required this.unitPricePiasters,
    required this.lineTotalPiasters,
    this.discountPiasters = 0,
  });
}

class PosSaleServices {
  final String? plumberId;
  final String plumberName;
  final int plumberCommissionPiasters;
  final String? driverId;
  final String driverName;
  final int deliveryFeePiasters;
  final String transportStatus; // none | pending | done

  const PosSaleServices({
    this.plumberId,
    this.plumberName = '',
    this.plumberCommissionPiasters = 0,
    this.driverId,
    this.driverName = '',
    this.deliveryFeePiasters = 0,
    this.transportStatus = 'none',
  });

  int get totalPiasters => plumberCommissionPiasters + deliveryFeePiasters;
}

class PosCheckoutRequest {
  final String invoiceId;
  final String clientTxUuid;
  final String invoiceNumber;
  final String branchId;
  final String employeeId;
  final String? customerId;
  final String? shiftId;
  final List<PosSaleLineInput> lines;
  final int invoiceDiscountPiasters;
  final int paidPiasters;
  final String paymentMethod; // cash | bank_transfer | instapay | mobile_wallet | card
  final PosSaleServices services;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const PosCheckoutRequest({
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
    this.paidPiasters = 0,
    this.paymentMethod = 'cash',
    this.services = const PosSaleServices(),
    this.isOwnerDevice = false,
  });
}

class PosCheckoutResult {
  final String invoiceId;
  final String invoiceNumber;
  final String? shiftId;
  final List<PosSaleLineResult> lines;
  final int subtotalPiasters;
  final int discountPiasters;
  final int goodsTotalPiasters;
  final int servicesTotalPiasters;
  final int totalPiasters;
  final int paidPiasters;
  final int remainingPiasters;
  final int changePiasters;

  /// Part of the unpaid total covered by an existing customer credit.
  final int customerCreditAppliedPiasters;
  final JournalEntrySpec journal;
  final List<Phase1ServiceLine> services;

  const PosCheckoutResult({
    required this.invoiceId,
    required this.invoiceNumber,
    required this.shiftId,
    required this.lines,
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.goodsTotalPiasters,
    required this.servicesTotalPiasters,
    required this.totalPiasters,
    required this.paidPiasters,
    required this.remainingPiasters,
    required this.changePiasters,
    this.customerCreditAppliedPiasters = 0,
    this.services = const [],
    required this.journal,
  });

  Phase1InvoiceDocumentData toPrintData({
    required String storeName,
    required String branchName,
    required String employeeName,
    required String customerName,
    required String formattedDate,
    int reprintCopy = 0,
    int? previousBalancePiasters,
    int? currentBalancePiasters,
    bool includeServices = true,
  }) =>
      Phase1InvoiceDocumentData(
        storeName: storeName,
        branchName: branchName,
        invoiceNumber: invoiceNumber,
        formattedDate: formattedDate,
        customerName: customerName,
        employeeName: employeeName,
        lines: [
          for (final line in lines)
            Phase1InvoiceLine(
              code: line.productCode,
              name: line.productName,
              quantity: line.quantityThousandths / 1000,
              unitPricePiasters: line.unitPricePiasters,
              lineTotalPiasters: line.lineTotalPiasters,
              discountPiasters: line.discountPiasters,
            ),
        ],
        subtotalPiasters: subtotalPiasters,
        discountPiasters: discountPiasters,
        totalPiasters: totalPiasters,
        paidPiasters: paidPiasters,
        remainingPiasters: remainingPiasters,
        warrantyMonths: 0,
        reprintCopy: reprintCopy,
        previousBalancePiasters: previousBalancePiasters,
        currentBalancePiasters: currentBalancePiasters,
        customerCreditPiasters: customerCreditAppliedPiasters,
        services: includeServices ? services : const [],
      );

  /// The separate services receipt: the same services, fully detailed, linked
  /// to the invoice by its number.
  Phase1InvoiceDocumentData toServicesReceiptData({
    required String storeName,
    required String branchName,
    required String employeeName,
    required String customerName,
    required String formattedDate,
    int reprintCopy = 0,
  }) =>
      Phase1InvoiceDocumentData(
        storeName: storeName,
        branchName: branchName,
        invoiceNumber: 'خدمات-$invoiceNumber',
        formattedDate: formattedDate,
        customerName: customerName,
        employeeName: employeeName,
        lines: [
          for (final service in services)
            Phase1InvoiceLine(
              code: '',
              name: service.description,
              quantity: 1,
              unitPricePiasters: service.amountPiasters,
              lineTotalPiasters: service.amountPiasters,
            ),
        ],
        subtotalPiasters: servicesTotalPiasters,
        discountPiasters: 0,
        totalPiasters: servicesTotalPiasters,
        paidPiasters: servicesTotalPiasters,
        remainingPiasters: 0,
        warrantyMonths: 0,
        reprintCopy: reprintCopy,
        documentTitle: 'وصل خدمات',
        referenceNote: 'الفاتورة: $invoiceNumber',
        subtotalLabel: 'إجمالي الخدمات',
        totalLabel: 'إجمالي الخدمات',
      );
}

/// Atomic POS checkout: product lines -> stock deltas/movements -> sales invoice
/// -> cashbox movement/shift -> (Owner) journal entry -> sync outbox.
class PosCheckoutService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  PosCheckoutService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  static int _lineTotal(int qtyThousandths, int unitPrice) =>
      (qtyThousandths * unitPrice + 500) ~/ 1000;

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

  Future<PosCheckoutResult> checkout(PosCheckoutRequest request) async {
    if (request.lines.isEmpty) {
      throw ArgumentError('A sale needs at least one line.');
    }
    if (request.paidPiasters < 0 || request.invoiceDiscountPiasters < 0) {
      throw ArgumentError('Sale amounts cannot be negative.');
    }
    final isCredit = request.paymentMethod == 'customer_credit';
    if (isCredit && request.customerId == null) {
      throw ArgumentError('A credit sale must be linked to a customer.');
    }

    final resolvedCosts = <String, int>{};
    for (final line in request.lines) {
      if (line.unitCostPiasters > 0) {
        resolvedCosts[line.productId] = line.unitCostPiasters;
      } else {
        resolvedCosts[line.productId] =
            await _resolveUnitCost(request.branchId, line.productId);
      }
    }

    final lineResults = <PosSaleLineResult>[];
    var subtotal = 0;
    var cogs = 0;
    for (final line in request.lines) {
      if (line.quantityThousandths <= 0 || line.unitPricePiasters < 0) {
        throw ArgumentError('Invalid line quantity or price.');
      }
      final gross = _lineTotal(line.quantityThousandths, line.unitPricePiasters);
      final lineDiscount = min(line.lineDiscountPiasters, gross);
      final total = gross - lineDiscount;
      subtotal += total;
      final unitCost = resolvedCosts[line.productId] ?? 0;
      cogs += _lineTotal(line.quantityThousandths, unitCost);
      lineResults.add(
        PosSaleLineResult(
          productId: line.productId,
          productCode: line.productCode,
          productName: line.productName,
          quantityThousandths: line.quantityThousandths,
          unitPricePiasters: line.unitPricePiasters,
          lineTotalPiasters: total,
          discountPiasters: lineDiscount,
        ),
      );
    }

    final discount = min(request.invoiceDiscountPiasters, subtotal);
    final goodsTotal = subtotal - discount;
    final servicesTotal = request.services.totalPiasters;
    final total = goodsTotal + servicesTotal;
    // A credit sale keeps the whole total as accounts receivable; no cash is
    // retained in the drawer.
    final cashRetained = isCredit ? 0 : min(request.paidPiasters, total);
    final grossRemaining = isCredit ? total : max(0, total - cashRetained);
    final change = isCredit ? 0 : max(0, request.paidPiasters - total);

    // Automatically consume an existing customer credit (negative balance)
    // before leaving anything as debt.
    final LocalCustomer? customer = request.customerId == null
        ? null
        : await (db.select(db.localCustomers)
              ..where((t) => t.id.equals(request.customerId!)))
            .getSingleOrNull();
    if (isCredit && customer == null) {
      throw ArgumentError('Customer ${request.customerId} not found.');
    }
    final creditApplied = customer == null || grossRemaining <= 0
        ? 0
        : min(max(0, -customer.balancePiasters), grossRemaining);
    final remaining = grossRemaining - creditApplied;
    // The server rejects an unpaid invoice without a customer (there is no one
    // to collect the debt from), so the POS must ask for one up front.
    if (remaining > 0 && request.customerId == null) {
      throw ArgumentError('البيع الآجل أو الجزئي يتطلب اختيار عميل.');
    }

    final paidCash = request.paymentMethod == 'cash' ? cashRetained : 0;
    final paidElectronic = request.paymentMethod == 'cash' ? 0 : cashRetained;

    final journal = journalEngine.buildStandardSale(
      branchId: request.branchId,
      goodsNetPiasters: goodsTotal,
      paidCashPiasters: paidCash,
      paidElectronicPiasters: paidElectronic,
      // The customer credit is already a 1201 credit; the new AR is the full
      // unpaid amount so the ledger nets to the remaining debt.
      remainingArPiasters: grossRemaining,
      cogsPiasters: cogs,
      deliveryFeePiasters: request.services.deliveryFeePiasters,
      transportStatus: request.services.transportStatus,
      driverId: request.services.driverId,
      plumberCommissionPiasters: request.services.plumberCommissionPiasters,
      plumberId: request.services.plumberId,
    );

    final serviceLines = <Phase1ServiceLine>[
      if (request.services.plumberCommissionPiasters > 0)
        Phase1ServiceLine(
          label: 'تركيب سباك',
          partyName: request.services.plumberName,
          amountPiasters: request.services.plumberCommissionPiasters,
        ),
      if (request.services.deliveryFeePiasters > 0)
        Phase1ServiceLine(
          label: 'توصيل',
          partyName: request.services.driverName,
          statusLabel: switch (request.services.transportStatus) {
            'pending' => 'قيد التوصيل',
            'done' => 'تم التوصيل',
            _ => '',
          },
          amountPiasters: request.services.deliveryFeePiasters,
        ),
    ];

    final ledger = LocalStockDeltaLedger(db);
    late String shiftId;
    final entryId = newId();

    await db.transaction(() async {
      // 1) Stock guard (server quantity + unconfirmed local deltas).
      // Aggregate duplicate product lines so their combined demand is checked
      // against available stock — otherwise the same product in two lines can
      // each pass individually while the sum oversells.
      final qtyByProduct = <String, int>{};
      final firstLineByProduct = <String, PosSaleLineInput>{};
      for (final line in request.lines) {
        qtyByProduct.update(
          line.productId,
          (v) => v + line.quantityThousandths,
          ifAbsent: () => line.quantityThousandths,
        );
        firstLineByProduct.putIfAbsent(line.productId, () => line);
      }

      final shortages = <StockShortage>[];
      for (final productId in qtyByProduct.keys) {
        final line = firstLineByProduct[productId]!;
        final totalQty = qtyByProduct[productId]!;
        final stock = await (db.select(db.localBranchStock)
              ..where((t) =>
                  t.branchId.equals(request.branchId) &
                  t.productId.equals(productId)))
            .getSingleOrNull();
        final effective = await ledger.effectiveStock(
          serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
          serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
          branchId: request.branchId,
          productId: productId,
        );
        if (effective.effectiveSellableThousandths < totalQty) {
          // Point the cashier at a stocked Set they could disassemble.
          final setHints = <String>[];
          final componentRows = await (db.select(db.localProductSetComponents)
                ..where((t) => t.componentProductId.equals(productId)))
              .get();
          for (final row in componentRows) {
            final setProduct = await (db.select(db.localProducts)
                  ..where((t) => t.id.equals(row.setProductId)))
                .getSingleOrNull();
            if (setProduct == null) continue;
            final setStock = await (db.select(db.localBranchStock)
                  ..where((t) =>
                      t.branchId.equals(request.branchId) &
                      t.productId.equals(row.setProductId)))
                .getSingleOrNull();
            final setEffective = await ledger.effectiveStock(
              serverQuantityThousandths:
                  setStock?.serverQuantityThousandths ?? 0,
              serverReservedThousandths:
                  setStock?.serverReservedQtyThousandths ?? 0,
              branchId: request.branchId,
              productId: row.setProductId,
            );
            if (setEffective.effectiveSellableThousandths > 0) {
              setHints.add(
                '${setProduct.name} '
                '(متاح ${setEffective.effectiveSellableThousandths / 1000})',
              );
            }
          }
          shortages.add(
            StockShortage(
              productId: productId,
              productName: line.productName,
              requestedThousandths: totalQty,
              availableThousandths:
                  effective.effectiveSellableThousandths,
              setHints: setHints,
            ),
          );
        }
      }
      if (shortages.isNotEmpty) {
        throw StockShortageException(shortages);
      }

      // 2) Attach to the branch's open shift (open a zero-cash one if none),
      //    so POS sales feed the same drawer the treasury screen counts.
      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
        shiftId: request.shiftId,
      ))
          .id;

      // 3) Invoice + items.
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: request.invoiceId,
              clientTxUuid: request.clientTxUuid,
              invoiceNumber: request.invoiceNumber,
              branchId: request.branchId,
              customerId: Value(request.customerId),
              employeeId: Value(request.employeeId),
              subtotalPiasters: Value(subtotal),
              discountPiasters: Value(discount),
              totalPiasters: total,
              paidPiasters: cashRetained + creditApplied,
              remainingPiasters: Value(remaining),
              clientCreatedAt: request.clientCreatedAt.toUtc(),
            ),
          );

      // The unpaid part grows the customer's balance. An existing credit is
      // already inside that balance, so it nets out against the new debt.
      // Use an atomic relative update so a concurrent balance change is never
      // silently overwritten (lost update).
      if (customer != null && grossRemaining > 0) {
        await db.customUpdate(
          'update local_customers set balance_piasters = balance_piasters + ? where id = ?',
          variables: [
            Variable.withInt(grossRemaining),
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

      for (final line in request.lines) {
        final lineId = newId();
        final lineGross =
            _lineTotal(line.quantityThousandths, line.unitPricePiasters);
        final lineDiscount = min(line.lineDiscountPiasters, lineGross);
        final lineTotal = lineGross - lineDiscount;
        await db.into(db.localSalesInvoiceItems).insert(
              LocalSalesInvoiceItemsCompanion.insert(
                id: lineId,
                invoiceId: request.invoiceId,
                productId: line.productId,
                sourceBranchId: Value(request.branchId),
                qtyThousandths: line.quantityThousandths,
                unitPricePiasters: line.unitPricePiasters,
                discountPiasters: Value(lineDiscount),
                lineTotalPiasters: lineTotal,
              ),
            );
        final resolvedUnitCost = resolvedCosts[line.productId] ?? 0;
        await db.into(db.localSalesInvoiceItemCosts).insert(
              LocalSalesInvoiceItemCostsCompanion.insert(
                invoiceItemId: lineId,
                costPiastersAtSale: Value(resolvedUnitCost),
              ),
            );

        // 4) Stock movement + unconfirmed local delta (server qty untouched).
        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                documentLineId: Value(lineId),
                branchId: request.branchId,
                productId: line.productId,
                deltaQtyThousandths: -line.quantityThousandths,
                movementType: const Value('sale'),
                referenceId: request.invoiceId,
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

      // Store the services as their own linked rows: the printed invoice and
      // the services receipt both read them back later.
      if (request.services.plumberCommissionPiasters > 0) {
        await db.into(db.localSalesInvoiceServices).insert(
              LocalSalesInvoiceServicesCompanion.insert(
                id: newId(),
                invoiceId: request.invoiceId,
                serviceType: 'plumber',
                plumberId: Value(request.services.plumberId),
                amountPiasters:
                    Value(request.services.plumberCommissionPiasters),
                commissionType: const Value('fixed'),
                commissionFixedPiasters:
                    Value(request.services.plumberCommissionPiasters),
              ),
            );
        // The commission is a debt of the store to the plumber (2202): it must
        // land in his account, not only in the journal.
        if (request.services.plumberId != null) {
          await db.customUpdate(
            'update local_plumbers '
            'set balance_piasters = balance_piasters + ? where id = ?',
            variables: [
              Variable.withInt(request.services.plumberCommissionPiasters),
              Variable.withString(request.services.plumberId!),
            ],
            updates: {db.localPlumbers},
          );
        }
      }
      if (request.services.deliveryFeePiasters > 0) {
        await db.into(db.localSalesInvoiceServices).insert(
              LocalSalesInvoiceServicesCompanion.insert(
                id: newId(),
                invoiceId: request.invoiceId,
                serviceType: 'delivery',
                driverId: Value(request.services.driverId),
                transportStatus: Value(request.services.transportStatus),
                amountPiasters: Value(request.services.deliveryFeePiasters),
              ),
            );
        if (request.services.driverId != null) {
          await db.customUpdate(
            'update local_drivers '
            'set balance_piasters = balance_piasters + ? where id = ?',
            variables: [
              Variable.withInt(request.services.deliveryFeePiasters),
              Variable.withString(request.services.driverId!),
            ],
            updates: {db.localDrivers},
          );
        }
      }

      // 5) Cashbox movement (net cash retained; change is handed back).
      if (cashRetained > 0) {
        await db.into(db.localCashboxMovements).insert(
              LocalCashboxMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: Value(request.clientTxUuid),
                branchId: Value(request.branchId),
                shiftId: Value(shiftId),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(request.paymentMethod),
                direction: const Value('in'),
                amountPiasters: Value(cashRetained),
                sourceType: const Value('sale'),
                sourceId: Value(request.invoiceId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
              ),
            );
      }

      // 6) Owner-only journal mirror (server remains authoritative).
      if (request.isOwnerDevice) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('sale'),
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
                  partyType: Value(line.partyType),
                  partyId: Value(line.partyId),
                ),
              );
        }
      }

      // 7) Outbox event for the server.
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_sale',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                // The server must keep this id: later documents (returns,
                // deliveries, deposit cancel, reversal) reference it.
                'p_invoice_id': request.invoiceId,
                'p_invoice_number': request.invoiceNumber,
                'p_branch_id': request.branchId,
                'p_customer_id': request.customerId,
                'p_discount_piasters': discount,
                'p_paid_piasters': cashRetained,
                'p_customer_credit_applied_piasters': creditApplied,
                'p_client_total_piasters': total,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_payment_method': request.paymentMethod,
                'p_services': {
                  'plumber_id': request.services.plumberId,
                  'plumber_commission_piasters':
                      request.services.plumberCommissionPiasters,
                  'driver_id': request.services.driverId,
                  'delivery_fee_piasters':
                      request.services.deliveryFeePiasters,
                  'transport_status': request.services.transportStatus,
                },
                'p_items': [
                  for (final line in lineResults)
                    {
                      'product_id': line.productId,
                      'quantity': line.quantityThousandths / 1000,
                      'unit_price_piasters': line.unitPricePiasters,
                      'discount_piasters': line.discountPiasters,
                    },
                ],
              }),
              goodsPhysicallyMoved: const Value(true),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return PosCheckoutResult(
      invoiceId: request.invoiceId,
      invoiceNumber: request.invoiceNumber,
      shiftId: shiftId,
      lines: lineResults,
      subtotalPiasters: subtotal,
      discountPiasters: discount,
      goodsTotalPiasters: goodsTotal,
      servicesTotalPiasters: servicesTotal,
      totalPiasters: total,
      paidPiasters: cashRetained,
      remainingPiasters: remaining,
      changePiasters: change,
      customerCreditAppliedPiasters: creditApplied,
      services: serviceLines,
      journal: journal,
    );
  }
}
