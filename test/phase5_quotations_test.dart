import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/application/pos_checkout_service.dart';
import 'package:shop_manager/features/sales/application/quotation_service.dart';

void main() {
  late Phase1Database db;
  late QuotationService service;
  var counter = 0;

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = QuotationService(db: db, newId: () => 'id-${++counter}');
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 10000,
            contractorPricePiasters: const Value(8000),
          ),
        );
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'منتج 2',
            sellingPricePiasters: 5000,
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(10000),
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P2',
            serverQuantityThousandths: const Value(10000),
          ),
        );
  });

  tearDown(() => db.close());

  QuotationRequest quotation({
    String quotationId = 'Q1',
    String clientTxUuid = 'QTX-1',
    String quoteNumber = 'QT-000001',
    String? customerId,
    String? walkInName,
    String? walkInPhone,
    bool contractor = false,
    int discount = 0,
    int validityDays = 14,
    List<QuotationLineInput>? lines,
    DateTime? at,
  }) =>
      QuotationRequest(
        quotationId: quotationId,
        clientTxUuid: clientTxUuid,
        quoteNumber: quoteNumber,
        branchId: 'B1',
        employeeId: 'U1',
        customerId: customerId,
        walkInName: walkInName,
        walkInPhone: walkInPhone,
        isContractorPrice: contractor,
        discountPiasters: discount,
        validityDays: validityDays,
        lines: lines ??
            [
              const QuotationLineInput(
                productId: 'P1',
                quantityThousandths: 2000,
                unitPricePiasters: 7000,
              ),
            ],
        clientCreatedAt: at ?? DateTime.utc(2026, 12, 22, 9),
      );

  test('create quotation stores header, items, totals and one outbox event',
      () async {
    final result = await service.createQuotation(
      quotation(
        walkInName: 'زائر',
        walkInPhone: '01000000000',
        contractor: true,
        discount: 500,
        validityDays: 7,
        lines: const [
          QuotationLineInput(
            productId: 'P1',
            quantityThousandths: 1500,
            unitPricePiasters: 333,
          ),
          QuotationLineInput(
            productId: 'P2',
            quantityThousandths: 1000,
            unitPricePiasters: 5000,
          ),
        ],
      ),
    );

    // 1500 * 333 = 499500 -> round half up 500; + 5000.
    expect(result.subtotalPiasters, 5500);
    expect(result.discountPiasters, 500);
    expect(result.totalPiasters, 5000);
    expect(result.lines.first.lineTotalPiasters, 500);
    expect(result.validityDays, 7);
    expect(
      result.validUntil,
      DateTime.utc(2026, 12, 22, 9).add(const Duration(days: 7)),
    );

    final row = await db.select(db.localQuotations).getSingle();
    expect(row.id, 'Q1');
    expect(row.quoteNumber, 'QT-000001');
    expect(row.branchId, 'B1');
    expect(row.employeeId, 'U1');
    expect(row.status, 'open');
    expect(row.customerId, isNull);
    expect(row.walkInName, 'زائر');
    expect(row.walkInPhone, '01000000000');
    expect(row.isContractorPrice, isTrue);
    expect(row.discountPiasters, 500);
    expect(row.totalPiasters, 5000);
    expect(row.validityDays, 7);
    expect(row.validUntil?.toUtc(), DateTime.utc(2026, 12, 29, 9));
    expect(row.createdAt?.toUtc(), DateTime.utc(2026, 12, 22, 9));

    final items = await service.quotationItems('Q1');
    expect(items, hasLength(2));
    expect(items.first.quantityThousandths, 1500);
    expect(items.first.unitPricePiasters, 333);
    expect(items.first.lineTotalPiasters, 500);

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_quotation');
    expect(outbox.goodsPhysicallyMoved, isFalse);
    final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
    expect(payload['p_quotation_id'], 'Q1');
    expect(payload['p_sync_protocol_version'], 1);
    expect(payload['p_client_total_piasters'], 5000);
    expect(payload['p_items'], hasLength(2));
  });

  test('create quotation validates lines, quantities, prices and discount',
      () async {
    await expectLater(
      service.createQuotation(quotation(lines: const [])),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createQuotation(
        quotation(
          lines: const [
            QuotationLineInput(
              productId: 'P1',
              quantityThousandths: 0,
              unitPricePiasters: 100,
            ),
          ],
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createQuotation(
        quotation(
          lines: const [
            QuotationLineInput(
              productId: 'P1',
              quantityThousandths: 1000,
              unitPricePiasters: -1,
            ),
          ],
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createQuotation(quotation(discount: 999999)),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createQuotation(quotation(validityDays: 0)),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localQuotations).get(), isEmpty);
    expect(await db.select(db.localQuotationItems).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('list search matches quote number, customer name and walk-in phone',
      () async {
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('أحمد علي'),
            phone: const Value('0155'),
          ),
        );
    await service.createQuotation(
      quotation(
        quotationId: 'Q1',
        clientTxUuid: 'QTX-1',
        quoteNumber: 'QT-111',
        customerId: 'C1',
      ),
    );
    await service.createQuotation(
      quotation(
        quotationId: 'Q2',
        clientTxUuid: 'QTX-2',
        quoteNumber: 'QT-222',
        walkInName: 'سامي',
        walkInPhone: '0100',
        at: DateTime.utc(2026, 12, 22, 10),
      ),
    );

    expect(
      (await service.listQuotations(query: 'أحمد')).single.id,
      'Q1',
    );
    expect(
      (await service.listQuotations(query: 'QT-222')).single.id,
      'Q2',
    );
    expect(
      (await service.listQuotations(query: '0100')).single.id,
      'Q2',
    );
    expect(await service.listQuotations(query: 'لا يوجد'), isEmpty);
    // Newest first.
    expect(
      (await service.listQuotations()).map((row) => row.id).toList(),
      ['Q2', 'Q1'],
    );

    await service.cancelQuotation('Q2');
    expect(
      (await service.listQuotations(status: 'open')).map((row) => row.id),
      ['Q1'],
    );
    expect(
      (await service.listQuotations(status: 'cancelled')).single.id,
      'Q2',
    );
    final cancelEvent = (await db.select(db.syncOutbox).get())
        .where((row) => row.eventType == 'sync_quotation')
        .last;
    expect(
      (jsonDecode(cancelEvent.payloadJson) as Map<String, dynamic>)['p_action'],
      'cancel',
    );
  });

  test('conversion re-prices at CURRENT catalog prices and writes the sale',
      () async {
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('أحمد علي'),
          ),
        );
    await service.createQuotation(quotation(customerId: 'C1'));
    // Quoted at 70.00 EGP, current catalog price is now 120.00 EGP.
    await (db.update(db.localProducts)
          ..where((t) => t.id.equals('P1')))
        .write(const LocalProductsCompanion(sellingPricePiasters: Value(12000)));

    final outcome = await service.convertToInvoice(
      'Q1',
      paidPiasters: 24000,
      convertedAt: DateTime.utc(2026, 12, 22, 11),
    );

    expect(outcome.lines.single.quotedUnitPricePiasters, 7000);
    expect(outcome.lines.single.currentLocalUnitPricePiasters, 12000);
    expect(outcome.lines.single.lineTotalPiasters, 24000);
    expect(outcome.subtotalPiasters, 24000);
    expect(outcome.totalPiasters, 24000);
    expect(outcome.remainingPiasters, 0);

    final invoice = await db.select(db.localSalesInvoices).getSingle();
    expect(invoice.id, outcome.invoiceId);
    expect(invoice.invoiceNumber, outcome.invoiceNumber);
    expect(invoice.totalPiasters, 24000);
    expect(invoice.paidPiasters, 24000);
    expect(invoice.customerId, 'C1');
    expect(invoice.convertedFromQuotationId, 'Q1');

    final invoiceItem = await db.select(db.localSalesInvoiceItems).getSingle();
    expect(invoiceItem.unitPricePiasters, 12000);
    expect(invoiceItem.lineTotalPiasters, 24000);

    final movement = await db.select(db.localStockMovements).getSingle();
    expect(movement.deltaQtyThousandths, -2000);
    expect(movement.movementType, 'sale');
    final effective = await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: 10000,
      serverReservedThousandths: 0,
      branchId: 'B1',
      productId: 'P1',
    );
    expect(effective.effectiveQuantityThousandths, 8000);

    final quotationRow = await db.select(db.localQuotations).getSingle();
    expect(quotationRow.status, 'converted');
    expect(quotationRow.convertedInvoiceId, outcome.invoiceId);

    final events = await (db.select(db.syncOutbox)
          ..where((t) => t.eventType.isNotIn(['sync_shift_open_close'])))
        .get();
    expect(events, hasLength(2));
    final saleEvent = events.singleWhere((row) => row.eventType == 'sync_sale');
    expect(saleEvent.goodsPhysicallyMoved, isTrue);
  });

  test('conversion uses the contractor price when requested', () async {
    await service.createQuotation(quotation(contractor: true));
    final outcome = await service.convertToInvoice(
      'Q1',
      paidPiasters: 16000,
    );
    // Contractor price 8000 beats the 10000 selling price.
    expect(outcome.lines.single.currentLocalUnitPricePiasters, 8000);
    expect(outcome.totalPiasters, 16000);
  });

  test('conversion is blocked on oversell and leaves the quotation open',
      () async {
    await service.createQuotation(quotation());
    await (db.update(db.localBranchStock)
          ..where((t) => t.branchId.equals('B1') & t.productId.equals('P1')))
        .write(
      const LocalBranchStockCompanion(
        serverQuantityThousandths: Value(1000),
      ),
    );

    await expectLater(
      service.convertToInvoice('Q1', paidPiasters: 20000),
      throwsA(isA<StockShortageException>()),
    );

    final quotationRow = await db.select(db.localQuotations).getSingle();
    expect(quotationRow.status, 'open');
    expect(quotationRow.convertedInvoiceId, isNull);
    expect(await db.select(db.localSalesInvoices).get(), isEmpty);
    expect(await db.select(db.localStockMovements).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), hasLength(1));
  });

  test('partial payment requires a customer', () async {
    await service.createQuotation(quotation());
    await expectLater(
      service.convertToInvoice('Q1', paidPiasters: 1000),
      throwsA(isA<ValidationFailure>()),
    );
    final quotationRow = await db.select(db.localQuotations).getSingle();
    expect(quotationRow.status, 'open');
    expect(await db.select(db.localSalesInvoices).get(), isEmpty);
  });

  test('a converted quotation cannot be converted or cancelled again',
      () async {
    await service.createQuotation(quotation());
    await service.convertToInvoice('Q1', paidPiasters: 20000);

    await expectLater(
      service.convertToInvoice('Q1', paidPiasters: 20000),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.cancelQuotation('Q1'),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localSalesInvoices).get(), hasLength(1));
  });
}
