import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/phase2_rules.dart';
import 'pos_checkout_service.dart';

/// One product line of a quotation (quantities are thousandths, money piasters).
class QuotationLineInput {
  final String productId;
  final int quantityThousandths;
  final int unitPricePiasters;
  final int lineDiscountPiasters;

  const QuotationLineInput({
    required this.productId,
    required this.quantityThousandths,
    required this.unitPricePiasters,
    this.lineDiscountPiasters = 0,
  });
}

class QuotationRequest {
  final String quotationId;
  final String clientTxUuid;
  final String quoteNumber;
  final String branchId;
  final String employeeId;
  final String? customerId;
  final String? walkInName;
  final String? walkInPhone;
  final bool isContractorPrice;
  final int discountPiasters;
  final int validityDays;
  final List<QuotationLineInput> lines;
  final DateTime clientCreatedAt;

  const QuotationRequest({
    required this.quotationId,
    required this.clientTxUuid,
    required this.quoteNumber,
    required this.branchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.customerId,
    this.walkInName,
    this.walkInPhone,
    this.isContractorPrice = false,
    this.discountPiasters = 0,
    this.validityDays = 14,
  });
}

class QuotationLineResult {
  final String productId;
  final int quantityThousandths;
  final int unitPricePiasters;
  final int discountPiasters;
  final int lineTotalPiasters;

  const QuotationLineResult({
    required this.productId,
    required this.quantityThousandths,
    required this.unitPricePiasters,
    required this.discountPiasters,
    required this.lineTotalPiasters,
  });
}

class QuotationResult {
  final String quotationId;
  final String quoteNumber;
  final int subtotalPiasters;
  final int discountPiasters;
  final int totalPiasters;
  final int validityDays;
  final DateTime validUntil;
  final List<QuotationLineResult> lines;

  const QuotationResult({
    required this.quotationId,
    required this.quoteNumber,
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.totalPiasters,
    required this.validityDays,
    required this.validUntil,
    required this.lines,
  });
}

/// Outcome of converting a quotation into a real sale invoice.
class QuotationConversionOutcome {
  final String quotationId;
  final String invoiceId;
  final String invoiceNumber;

  /// Lines priced at the CURRENT local catalog prices (never quote prices).
  final List<QuotationConversionLineResult> lines;
  final int subtotalPiasters;
  final int discountPiasters;
  final int totalPiasters;
  final int paidPiasters;
  final int remainingPiasters;
  final int changePiasters;
  final PosCheckoutResult checkout;

  const QuotationConversionOutcome({
    required this.quotationId,
    required this.invoiceId,
    required this.invoiceNumber,
    required this.lines,
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.totalPiasters,
    required this.paidPiasters,
    required this.remainingPiasters,
    required this.changePiasters,
    required this.checkout,
  });
}

/// Quotations (عروض الأسعار): a priced offer that does not move stock, and a
/// conversion that re-prices at current catalog prices and goes through the
/// atomic POS checkout so the invoice, stock and outbox are written together.
class QuotationService {
  final Phase1Database db;
  final String Function() newId;

  QuotationService({
    required this.db,
    String Function()? newId,
  }) : newId = newId ?? (() => const Uuid().v4());

  static int _lineTotal(int qtyThousandths, int unitPrice) =>
      (qtyThousandths * unitPrice + 500) ~/ 1000;

  Future<QuotationResult> createQuotation(QuotationRequest request) async {
    if (request.lines.isEmpty) {
      throw const ValidationFailure('أضف صنفاً واحداً على الأقل لعرض السعر.');
    }
    if (request.discountPiasters < 0) {
      throw const ValidationFailure('الخصم لا يمكن أن يكون سالباً.');
    }
    if (request.validityDays <= 0) {
      throw const ValidationFailure('صلاحية العرض يجب أن تكون يوماً واحداً على الأقل.');
    }

    final lineResults = <QuotationLineResult>[];
    var subtotal = 0;
    for (final line in request.lines) {
      if (line.productId.trim().isEmpty) {
        throw const ValidationFailure('صنف بدون منتج.');
      }
      if (line.quantityThousandths <= 0 || line.unitPricePiasters < 0) {
        throw const ValidationFailure('كمية أو سعر غير صحيح.');
      }
      if (line.lineDiscountPiasters < 0) {
        throw const ValidationFailure('خصم الصنف لا يمكن أن يكون سالباً.');
      }
      final gross = _lineTotal(line.quantityThousandths, line.unitPricePiasters);
      final lineDiscount = min(line.lineDiscountPiasters, gross);
      final lineTotal = gross - lineDiscount;
      subtotal += lineTotal;
      lineResults.add(
        QuotationLineResult(
          productId: line.productId,
          quantityThousandths: line.quantityThousandths,
          unitPricePiasters: line.unitPricePiasters,
          discountPiasters: lineDiscount,
          lineTotalPiasters: lineTotal,
        ),
      );
    }
    if (request.discountPiasters > subtotal) {
      throw const ValidationFailure('الخصم أكبر من إجمالي عرض السعر.');
    }
    final discount = request.discountPiasters;
    final total = subtotal - discount;
    final createdAt = request.clientCreatedAt.toUtc();
    final validUntil = createdAt.add(Duration(days: request.validityDays));
    final walkInName =
        request.customerId == null ? request.walkInName : null;
    final walkInPhone =
        request.customerId == null ? request.walkInPhone : null;

    await db.transaction(() async {
      await db.into(db.localQuotations).insert(
            LocalQuotationsCompanion.insert(
              id: request.quotationId,
              clientTxUuid: Value(request.clientTxUuid),
              quoteNumber: Value(request.quoteNumber),
              branchId: Value(request.branchId),
              customerId: Value(request.customerId),
              employeeId: Value(request.employeeId),
              status: const Value('open'),
              validUntil: Value(validUntil),
              validityDays: Value(request.validityDays),
              walkInName: Value(walkInName),
              walkInPhone: Value(walkInPhone),
              isContractorPrice: Value(request.isContractorPrice),
              discountPiasters: Value(discount),
              totalPiasters: Value(total),
              createdAt: Value(createdAt),
            ),
          );

      for (final line in lineResults) {
        await db.into(db.localQuotationItems).insert(
              LocalQuotationItemsCompanion.insert(
                id: newId(),
                quotationId: request.quotationId,
                productId: Value(line.productId),
                quantityThousandths: Value(line.quantityThousandths),
                unitPricePiasters: Value(line.unitPricePiasters),
                discountPiasters: Value(line.discountPiasters),
                lineTotalPiasters: Value(line.lineTotalPiasters),
                updatedAt: Value(createdAt),
              ),
            );
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_quotation',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_quotation_id': request.quotationId,
                'p_quote_number': request.quoteNumber,
                'p_branch_id': request.branchId,
                'p_customer_id': request.customerId,
                'p_walk_in_name': walkInName,
                'p_walk_in_phone': walkInPhone,
                'p_employee_id': request.employeeId,
                'p_is_contractor_price': request.isContractorPrice,
                'p_discount_piasters': discount,
                'p_client_total_piasters': total,
                'p_validity_days': request.validityDays,
                'p_valid_until': validUntil.toIso8601String(),
                'p_client_created_at': createdAt.toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  for (final line in lineResults)
                    {
                      'product_id': line.productId,
                      'quantity': line.quantityThousandths / 1000,
                      'unit_price_piasters': line.unitPricePiasters,
                      'discount_piasters': line.discountPiasters,
                      'line_total_piasters': line.lineTotalPiasters,
                    },
                ],
              }),
              createdAt: createdAt,
            ),
          );
    });

    return QuotationResult(
      quotationId: request.quotationId,
      quoteNumber: request.quoteNumber,
      subtotalPiasters: subtotal,
      discountPiasters: discount,
      totalPiasters: total,
      validityDays: request.validityDays,
      validUntil: validUntil,
      lines: lineResults,
    );
  }

  /// Newest first. A query matches the quote number, the customer name or the
  /// walk-in name/phone.
  Future<List<LocalQuotation>> listQuotations({
    String query = '',
    String? status,
    int limit = 200,
  }) async {
    final select = db.select(db.localQuotations)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    final trimmedStatus = status?.trim() ?? '';
    if (trimmedStatus.isNotEmpty) {
      select.where((t) => t.status.equals(trimmedStatus));
    }
    final trimmedQuery = query.trim().toLowerCase();
    if (trimmedQuery.isEmpty) {
      select.limit(limit);
      return select.get();
    }
    final rows = await select.get();
    final customers = await db.select(db.localCustomers).get();
    final namesById = {
      for (final customer in customers) customer.id: customer.name ?? '',
    };
    final matches = rows
        .where((row) {
          final haystack = [
            row.quoteNumber ?? '',
            row.customerId == null ? '' : namesById[row.customerId] ?? '',
            row.walkInName ?? '',
            row.walkInPhone ?? '',
          ].join(' ').toLowerCase();
          return haystack.contains(trimmedQuery);
        })
        .toList();
    return matches.length > limit ? matches.sublist(0, limit) : matches;
  }

  Future<List<LocalQuotationItem>> quotationItems(String quotationId) =>
      (db.select(db.localQuotationItems)
            ..where((t) => t.quotationId.equals(quotationId)))
          .get();

  Future<void> cancelQuotation(String quotationId, {DateTime? now}) async {
    final at = (now ?? DateTime.now()).toUtc();
    await db.transaction(() async {
      final quotation = await (db.select(db.localQuotations)
            ..where((t) => t.id.equals(quotationId)))
          .getSingleOrNull();
      if (quotation == null) {
        throw const ValidationFailure('عرض السعر غير موجود.');
      }
      if (quotation.status != 'open') {
        throw const ValidationFailure('لا يمكن إلغاء عرض سعر غير مفتوح.');
      }
      await (db.update(db.localQuotations)
            ..where((t) => t.id.equals(quotationId)))
          .write(const LocalQuotationsCompanion(status: Value('cancelled')));

      final txUuid = newId();
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: txUuid,
              eventType: 'sync_quotation',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': txUuid,
                'p_quotation_id': quotationId,
                'p_action': 'cancel',
                'p_branch_id': quotation.branchId,
                'p_client_created_at': at.toIso8601String(),
                'p_sync_protocol_version': 1,
              }),
              createdAt: at,
            ),
          );
    });
  }

  /// Converts an open quotation into a sale invoice.
  ///
  /// Lines are re-priced at the CURRENT local catalog prices (contractor price
  /// when the quotation asked for it and it is positive, else the selling
  /// price), then handed to [PosCheckoutService.checkout] which atomically
  /// writes the invoice, stock movement and `sync_sale` outbox event. The
  /// quotation is marked converted only after that succeeds.
  Future<QuotationConversionOutcome> convertToInvoice(
    String quotationId, {
    required int paidPiasters,
    String paymentMethod = 'cash',
    String? branchId,
    String? employeeId,
    String? shiftId,
    bool isOwnerDevice = false,
    DateTime? convertedAt,
  }) async {
    if (paidPiasters < 0) {
      throw const ValidationFailure('المبلغ المدفوع لا يمكن أن يكون سالباً.');
    }
    final quotation = await (db.select(db.localQuotations)
          ..where((t) => t.id.equals(quotationId)))
        .getSingleOrNull();
    if (quotation == null) {
      throw const ValidationFailure('عرض السعر غير موجود.');
    }
    if (quotation.status != 'open') {
      throw const ValidationFailure('عرض السعر محوّل أو ملغي بالفعل.');
    }
    final items = await quotationItems(quotationId);
    if (items.isEmpty) {
      throw const ValidationFailure('عرض السعر لا يحتوي على أصناف.');
    }

    final products = await db.select(db.localProducts).get();
    final productById = {for (final product in products) product.id: product};
    final currentPrices = <String, int>{};
    final quotedLines = <QuotationConversionLineInput>[];
    for (final item in items) {
      final productId = item.productId;
      if (productId == null) {
        throw const ValidationFailure('صنف في عرض السعر بدون منتج.');
      }
      final product = productById[productId];
      if (product == null) {
        throw ValidationFailure('المنتج $productId غير موجود محلياً.');
      }
      final useContractor =
          quotation.isContractorPrice && product.contractorPricePiasters > 0;
      currentPrices[productId] = useContractor
          ? product.contractorPricePiasters
          : product.sellingPricePiasters;
      quotedLines.add(
        QuotationConversionLineInput(
          productId: productId,
          quantityThousandths: item.quantityThousandths,
          quotedUnitPricePiasters: item.unitPricePiasters,
        ),
      );
    }

    final conversion = convertQuotationAtCurrentPrices(
      quotationId: quotationId,
      lines: quotedLines,
      currentLocalUnitPricesByProductId: currentPrices,
    );
    final discount = min(quotation.discountPiasters, conversion.subtotalPiasters);
    final total = conversion.subtotalPiasters - discount;

    if (paidPiasters < total && quotation.customerId == null) {
      throw const ValidationFailure('الدفع الجزئي يتطلب اختيار عميل.');
    }
    if (paymentMethod == 'customer_credit' && quotation.customerId == null) {
      throw const ValidationFailure('البيع الآجل يتطلب اختيار عميل.');
    }
    final resolvedBranchId = branchId ?? quotation.branchId;
    if (resolvedBranchId == null || resolvedBranchId.isEmpty) {
      throw const ValidationFailure('عرض السعر غير مرتبط بفرع.');
    }
    final resolvedEmployeeId = employeeId ?? quotation.employeeId;
    if (resolvedEmployeeId == null || resolvedEmployeeId.isEmpty) {
      throw const ValidationFailure('تحويل العرض يتطلب موظفاً.');
    }

    final checkoutLines = <PosSaleLineInput>[];
    for (final line in conversion.lines) {
      final product = productById[line.productId]!;
      checkoutLines.add(
        PosSaleLineInput(
          productId: line.productId,
          productCode: product.code,
          productName: product.name,
          quantityThousandths: line.quantityThousandths,
          unitPricePiasters: line.currentLocalUnitPricePiasters,
          unitCostPiasters:
              await _unitCost(resolvedBranchId, line.productId),
        ),
      );
    }

    final invoiceId = newId();
    final invoiceNumber = 'INV-${quotation.quoteNumber ?? quotation.id}';
    final at = (convertedAt ?? DateTime.now()).toUtc();
    final checkout = await PosCheckoutService(db: db, newId: newId).checkout(
      PosCheckoutRequest(
        invoiceId: invoiceId,
        clientTxUuid: newId(),
        invoiceNumber: invoiceNumber,
        branchId: resolvedBranchId,
        employeeId: resolvedEmployeeId,
        customerId: quotation.customerId,
        shiftId: shiftId,
        lines: checkoutLines,
        invoiceDiscountPiasters: discount,
        paidPiasters: paidPiasters,
        paymentMethod: paymentMethod,
        clientCreatedAt: at,
        isOwnerDevice: isOwnerDevice,
      ),
    );

    // The sale is committed; now flag the quotation (and link the invoice back).
    await db.transaction(() async {
      await (db.update(db.localQuotations)
            ..where((t) => t.id.equals(quotationId)))
          .write(
        LocalQuotationsCompanion(
          status: const Value('converted'),
          convertedInvoiceId: Value(invoiceId),
        ),
      );
      await (db.update(db.localSalesInvoices)
            ..where((t) => t.id.equals(invoiceId)))
          .write(
        LocalSalesInvoicesCompanion(
          convertedFromQuotationId: Value(quotationId),
        ),
      );
    });

    return QuotationConversionOutcome(
      quotationId: quotationId,
      invoiceId: invoiceId,
      invoiceNumber: invoiceNumber,
      lines: conversion.lines,
      subtotalPiasters: conversion.subtotalPiasters,
      discountPiasters: discount,
      totalPiasters: total,
      paidPiasters: checkout.paidPiasters,
      remainingPiasters: checkout.remainingPiasters,
      changePiasters: checkout.changePiasters,
      checkout: checkout,
    );
  }

  Future<int> _unitCost(String branchId, String productId) async {
    final branchCost = await (db.select(db.localBranchStockCosts)
          ..where((t) =>
              t.branchId.equals(branchId) & t.productId.equals(productId)))
        .getSingleOrNull();
    if (branchCost != null && branchCost.wacPiasters > 0) {
      return branchCost.wacPiasters;
    }
    final productCost = await (db.select(db.localProductCosts)
          ..where((t) => t.productId.equals(productId)))
        .getSingleOrNull();
    return productCost?.defaultPurchasePricePiasters ?? 0;
  }
}
