import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/features/sales/application/pos_checkout_service.dart';
import 'package:shop_manager/features/sales/application/pos_invoice_cancel_service.dart';

void main() {
  late Phase1Database db;
  late PosCheckoutService service;

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    var counter = 0;
    service = PosCheckoutService(db: db, newId: () => 'id-${++counter}');
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(10000),
          ),
        );
  });

  tearDown(() => db.close());

  PosCheckoutRequest request({
    int quantity = 2000,
    int unitPrice = 10000,
    int unitCost = 6000,
    int discount = 0,
    int paid = 25000,
    String transportStatus = 'pending',
    int deliveryFee = 5000,
    int plumberCommission = 0,
    int lineDiscount = 0,
    bool isOwnerDevice = true,
    String paymentMethod = 'cash',
    String? customerId = 'C1',
  }) =>
      PosCheckoutRequest(
        invoiceId: 'INV-1',
        clientTxUuid: 'TX-1',
        invoiceNumber: 'B1-W1-000001',
        branchId: 'B1',
        employeeId: 'U1',
        customerId: customerId,
        lines: [
          PosSaleLineInput(
            productId: 'P1',
            productCode: 'P1',
            productName: 'Product 1',
            quantityThousandths: quantity,
            unitPricePiasters: unitPrice,
            unitCostPiasters: unitCost,
            lineDiscountPiasters: lineDiscount,
          ),
        ],
        invoiceDiscountPiasters: discount,
        paidPiasters: paid,
        paymentMethod: paymentMethod,
        services: PosSaleServices(
          driverId: 'D1',
          deliveryFeePiasters: deliveryFee,
          transportStatus: transportStatus,
          plumberId: 'PL1',
          plumberCommissionPiasters: plumberCommission,
        ),
        clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
        isOwnerDevice: isOwnerDevice,
      );

  test('complete offline flow: stock, invoice, cashbox, journal and outbox', () async {
    final result = await service.checkout(request());

    expect(result.subtotalPiasters, 20000);
    expect(result.discountPiasters, 0);
    expect(result.goodsTotalPiasters, 20000);
    expect(result.servicesTotalPiasters, 5000);
    expect(result.totalPiasters, 25000);
    expect(result.paidPiasters, 25000);
    expect(result.remainingPiasters, 0);
    expect(result.changePiasters, 0);
    expect(result.journal.isBalanced, isTrue);

    final invoice = await db.select(db.localSalesInvoices).getSingle();
    expect(invoice.totalPiasters, 25000);
    expect(invoice.remainingPiasters, 0);
    expect(await db.select(db.localSalesInvoiceItems).get(), hasLength(1));

    final movement = await db.select(db.localStockMovements).getSingle();
    expect(movement.deltaQtyThousandths, -2000);

    final effective = await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: 10000,
      serverReservedThousandths: 0,
      branchId: 'B1',
      productId: 'P1',
    );
    expect(effective.effectiveQuantityThousandths, 8000);
    expect(effective.unconfirmedQtyDeltaThousandths, -2000);

    final cash = await db.select(db.localCashboxMovements).getSingle();
    expect(cash.amountPiasters, 25000);
    expect(cash.sourceType, 'sale');
    expect(cash.direction, 'in');
    expect(await db.select(db.localCashboxShifts).get(), hasLength(1));

    final entry = await db.select(db.localJournalEntries).getSingle();
    expect(entry.referenceId, 'INV-1');
    final lines = await db.select(db.localJournalLines).get();
    expect(lines.where((l) => l.accountCode == AccountCodes.salesRevenue).single.creditPiasters, 20000);
    // Pending delivery fee is a 2204 liability for a standard sale.
    expect(lines.where((l) => l.accountCode == AccountCodes.deliveryFeesHeld).single.creditPiasters, 5000);
    expect(lines.where((l) => l.accountCode == AccountCodes.cogs).single.debitPiasters, 12000);

    final outbox = await (db.select(db.syncOutbox)
          ..where((t) => t.eventType.equals('sync_sale')))
        .getSingle();
    expect(outbox.eventType, 'sync_sale');
    expect(outbox.goodsPhysicallyMoved, isTrue);
  });

  test('overselling is blocked and the whole transaction rolls back', () async {
    await expectLater(
      service.checkout(request(quantity: 11000)),
      throwsA(isA<StockShortageException>()),
    );
    expect(await db.select(db.localSalesInvoices).get(), isEmpty);
    expect(await db.select(db.localStockDeltas).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('an unpaid sale without a customer is rejected before writing', () async {
    await expectLater(
      service.checkout(request(paid: 8000, customerId: null)),
      throwsArgumentError,
    );
    expect(await db.select(db.localSalesInvoices).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('services are stored, credited to the parties and reversed on cancel',
      () async {
    await db.into(db.localPlumbers).insert(
          LocalPlumbersCompanion.insert(id: 'PL1', name: const Value('سباك')),
        );
    await db.into(db.localDrivers).insert(
          LocalDriversCompanion.insert(id: 'D1', name: const Value('سائق')),
        );

    final result = await service.checkout(
      request(plumberCommission: 3000, deliveryFee: 5000),
    );

    final rows = await db.select(db.localSalesInvoiceServices).get();
    expect(rows, hasLength(2));
    expect(
      rows.map((row) => row.serviceType),
      containsAll(['plumber', 'delivery']),
    );
    expect((await db.select(db.localPlumbers).getSingle()).balancePiasters, 3000);
    expect((await db.select(db.localDrivers).getSingle()).balancePiasters, 5000);

    final data = result.toPrintData(
      storeName: 'المتجر',
      branchName: 'الفرع',
      employeeName: 'موظف',
      customerName: 'عميل',
      formattedDate: '2026-12-24',
    );
    expect(data.services, hasLength(2));
    expect(data.servicesTotalPiasters, 8000);
    expect(data.services.first.description, contains('تركيب سباك'));

    final receipt = result.toServicesReceiptData(
      storeName: 'المتجر',
      branchName: 'الفرع',
      employeeName: 'موظف',
      customerName: 'عميل',
      formattedDate: '2026-12-24',
    );
    expect(receipt.documentTitle, 'وصل خدمات');
    expect(receipt.totalPiasters, 8000);
    expect(receipt.lines, hasLength(2));
    expect(receipt.referenceNote, contains(result.invoiceNumber));

    await PosInvoiceCancelService(db: db).cancel(
      PosInvoiceCancelRequest(
        invoiceId: result.invoiceId,
        reversalInvoiceId: 'REV-1',
        clientTxUuid: 'TX-CAN',
        branchId: 'B1',
        employeeId: 'U1',
        clientCreatedAt: DateTime.utc(2026, 12, 21, 11),
        canCancelInvoice: true,
      ),
    );
    expect((await db.select(db.localPlumbers).getSingle()).balancePiasters, 0);
    expect((await db.select(db.localDrivers).getSingle()).balancePiasters, 0);
  });

  test('partial payment posts AR and keeps remaining', () async {
    final result = await service.checkout(request(paid: 8000));
    expect(result.paidPiasters, 8000);
    expect(result.remainingPiasters, 17000);
    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == AccountCodes.accountsReceivable).single.debitPiasters,
      17000,
    );
  });

  test('overpayment returns change and only retains the total', () async {
    final result = await service.checkout(request(paid: 30000));
    expect(result.changePiasters, 5000);
    expect(result.paidPiasters, 25000);
    final cash = await db.select(db.localCashboxMovements).getSingle();
    expect(cash.amountPiasters, 25000);
  });

  test('employee device writes the outbox but never the owner journal', () async {
    await service.checkout(request(isOwnerDevice: false));
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
    expect(await db.select(db.localJournalLines).get(), isEmpty);
    expect(
      await (db.select(db.syncOutbox)
            ..where((t) => t.eventType.equals('sync_sale')))
          .get(),
      hasLength(1),
    );
  });

  test('per-item discount reduces the line net before invoice discount', () async {
    final result = await service.checkout(
      request(lineDiscount: 1000, discount: 500),
    );
    expect(result.subtotalPiasters, 19000); // 20,000 gross - 1,000 line discount
    expect(result.goodsTotalPiasters, 18500); // then - 500 invoice discount
    final item = await db.select(db.localSalesInvoiceItems).getSingle();
    expect(item.discountPiasters, 1000);
    expect(item.lineTotalPiasters, 19000);
    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == AccountCodes.salesRevenue).single.creditPiasters,
      18500,
    );
  });

  test('a line discount larger than the line gross is capped', () async {
    final result = await service.checkout(request(lineDiscount: 999999));
    expect(result.subtotalPiasters, 0);
    final item = await db.select(db.localSalesInvoiceItems).getSingle();
    expect(item.discountPiasters, 20000);
    expect(item.lineTotalPiasters, 0);
  });

  test('done transport and plumber commission use 2203 / 2202 with parties', () async {
    await service.checkout(
      request(transportStatus: 'done', plumberCommission: 2000),
    );
    final lines = await db.select(db.localJournalLines).get();
    final driver = lines.where((l) => l.accountCode == AccountCodes.deliveryPayable).single;
    expect(driver.creditPiasters, 5000);
    expect(driver.partyType, 'driver');
    expect(driver.partyId, 'D1');
    final plumber = lines.where((l) => l.accountCode == AccountCodes.plumberPayable).single;
    expect(plumber.creditPiasters, 2000);
    expect(plumber.partyId, 'PL1');
    expect(lines.any((l) => l.accountCode == AccountCodes.deliveryFeesHeld), isFalse);
  });

  test('credit sale posts AR, grows the customer balance and takes no cash',
      () async {
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل آجل'),
          ),
        );
    final result =
        await service.checkout(request(paymentMethod: 'customer_credit'));

    expect(result.paidPiasters, 0);
    expect(result.remainingPiasters, 25000);
    expect(result.changePiasters, 0);
    expect(result.journal.isBalanced, isTrue);
    expect(await db.select(db.localCashboxMovements).get(), isEmpty);

    final customer = await db.select(db.localCustomers).getSingle();
    expect(customer.balancePiasters, 25000);

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines
          .where((l) => l.accountCode == AccountCodes.accountsReceivable)
          .single
          .debitPiasters,
      25000,
    );
  });

  test('an existing customer credit is applied to the new invoice', () async {
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل'),
            balancePiasters: const Value(-5000),
          ),
        );
    final result = await service.checkout(request(paid: 0));

    expect(result.customerCreditAppliedPiasters, 5000);
    expect(result.remainingPiasters, 20000);
    final invoice = await db.select(db.localSalesInvoices).getSingle();
    expect(invoice.paidPiasters, 5000);
    expect(invoice.remainingPiasters, 20000);
    final customer = await db.select(db.localCustomers).getSingle();
    expect(customer.balancePiasters, 20000);
  });

  test('credit applied never exceeds the unpaid total', () async {
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل'),
            balancePiasters: const Value(-40000),
          ),
        );
    final result = await service.checkout(request(paid: 0));

    expect(result.customerCreditAppliedPiasters, 25000);
    expect(result.remainingPiasters, 0);
  });

  test('a shortage hints at a stocked set containing the product', () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'SET-1',
            code: 'SET-1',
            name: 'طقم حمام',
            sellingPricePiasters: 50000,
            isSet: const Value(true),
          ),
        );
    await db.into(db.localProductSetComponents).insert(
          LocalProductSetComponentsCompanion.insert(
            setProductId: 'SET-1',
            componentProductId: 'P1',
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'SET-1',
            serverQuantityThousandths: const Value(3000),
          ),
        );

    try {
      await service.checkout(request(quantity: 11000));
      fail('expected a shortage');
    } on StockShortageException catch (error) {
      expect(error.shortages.single.setHints.single, contains('طقم حمام'));
      expect(error.shortages.single.setHints.single, contains('3.0'));
    }
  });

  test('credit sale requires a customer', () async {
    await expectLater(
      service.checkout(
        request(paymentMethod: 'customer_credit', customerId: null),
      ),
      throwsArgumentError,
    );
  });
}
