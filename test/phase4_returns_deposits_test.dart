import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/application/invoice_balance_ledger.dart';
import 'package:shop_manager/features/sales/application/invoice_search.dart';
import 'package:shop_manager/features/sales/application/pos_checkout_service.dart';
import 'package:shop_manager/features/sales/application/pos_credit_payment_service.dart';
import 'package:shop_manager/features/sales/application/pos_deposit_service.dart';
import 'package:shop_manager/features/sales/application/pos_return_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  String nextId() => 'id-${++counter}';

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 10000,
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(10000),
          ),
        );
  });

  tearDown(() => db.close());

  PosCheckoutService checkoutService() =>
      PosCheckoutService(db: db, newId: nextId);

  Future<PosCheckoutResult> sell({
    int quantity = 2000,
    int paid = 20000,
    DateTime? createdAt,
  }) =>
      checkoutService().checkout(
        PosCheckoutRequest(
          invoiceId: 'INV-${++counter}',
          clientTxUuid: 'TX-${++counter}',
          invoiceNumber: 'B1-W1-${counter.toString().padLeft(6, '0')}',
          branchId: 'B1',
          employeeId: 'U1',
          lines: [
            PosSaleLineInput(
              productId: 'P1',
              productCode: 'P-1',
              productName: 'منتج 1',
              quantityThousandths: quantity,
              unitPricePiasters: 10000,
            ),
          ],
          paidPiasters: paid,
          clientCreatedAt: createdAt ?? DateTime.utc(2026, 12, 21, 10),
          isOwnerDevice: true,
        ),
      );

  group('returns', () {
    test('returns goods to stock and refunds the paid value', () async {
      final sale = await sell();
      final item = await db.select(db.localSalesInvoiceItems).getSingle();

      final result = await PosReturnService(db: db, newId: nextId)
          .createReturn(
        PosReturnRequest(
          returnId: 'RET-1',
          clientTxUuid: 'RTX-1',
          returnNumber: 'RET-000001',
          originalInvoiceId: sale.invoiceId,
          branchId: 'B1',
          employeeId: 'U1',
          lines: [
            PosReturnLineInput(
              invoiceItemId: item.id,
              productId: 'P1',
              productName: 'منتج 1',
              quantityThousandths: 1000,
            ),
          ],
          clientCreatedAt: DateTime.utc(2026, 12, 21, 12),
          isOwnerDevice: true,
        ),
      );

      expect(result.totalReturnPiasters, 10000);
      expect(result.cashRefundPiasters, 10000);
      expect(result.debtReducedPiasters, 0);
      expect(result.flaggedOver14Days, isFalse);
      expect(result.journal.isBalanced, isTrue);

      final updated = await db.select(db.localSalesInvoiceItems).getSingle();
      expect(updated.returnedQtyThousandths, 1000);

      final stock = await db.select(db.localBranchStock).getSingle();
      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: stock.serverQuantityThousandths,
        serverReservedThousandths: stock.serverReservedQtyThousandths,
        branchId: 'B1',
        productId: 'P1',
      );
      // 10000 - 2000 sold + 1000 returned.
      expect(effective.effectiveQuantityThousandths, 9000);

      final outbox = await (db.select(db.syncOutbox)
            ..where((t) => t.eventType.equals('sync_sale_return')))
          .get();
      expect(outbox, hasLength(1));

      final cashOut = await (db.select(db.localCashboxMovements)
            ..where((t) => t.direction.equals('out')))
          .get();
      expect(cashOut.single.amountPiasters, 10000);
    });

    test('rejects a quantity larger than what was sold', () async {
      final sale = await sell();
      final item = await db.select(db.localSalesInvoiceItems).getSingle();
      await expectLater(
        PosReturnService(db: db, newId: nextId).createReturn(
          PosReturnRequest(
            returnId: 'RET-1',
            clientTxUuid: 'RTX-1',
            returnNumber: 'RET-000001',
            originalInvoiceId: sale.invoiceId,
            branchId: 'B1',
            employeeId: 'U1',
            lines: [
              PosReturnLineInput(
                invoiceItemId: item.id,
                productId: 'P1',
                productName: 'منتج 1',
                quantityThousandths: 3000,
              ),
            ],
            clientCreatedAt: DateTime.utc(2026, 12, 21, 12),
          ),
        ),
        throwsA(isA<ReturnValidationException>()),
      );
    });

    test('flags a return made after 14 days', () async {
      final sale = await sell(createdAt: DateTime.utc(2026, 11, 1, 10));
      final item = await db.select(db.localSalesInvoiceItems).getSingle();
      final result = await PosReturnService(db: db, newId: nextId)
          .createReturn(
        PosReturnRequest(
          returnId: 'RET-1',
          clientTxUuid: 'RTX-1',
          returnNumber: 'RET-000001',
          originalInvoiceId: sale.invoiceId,
          branchId: 'B1',
          employeeId: 'U1',
          lines: [
            PosReturnLineInput(
              invoiceItemId: item.id,
              productId: 'P1',
              productName: 'منتج 1',
              quantityThousandths: 1000,
            ),
          ],
          clientCreatedAt: DateTime.utc(2026, 12, 21, 12),
        ),
      );
      expect(result.flaggedOver14Days, isTrue);
    });

    test('a settled invoice refunds the full net price, not just the sale payment',
        () async {
      await db.into(db.localCustomers).insert(
            LocalCustomersCompanion.insert(
              id: 'C1',
              name: const Value('عميل'),
            ),
          );
      await PosCheckoutService(db: db, newId: nextId).checkout(
        PosCheckoutRequest(
          invoiceId: 'INV-BIG',
          clientTxUuid: 'TX-BIG',
          invoiceNumber: 'B1-W1-000099',
          branchId: 'B1',
          employeeId: 'U1',
          customerId: 'C1',
          lines: [
            PosSaleLineInput(
              productId: 'P1',
              productCode: 'P-1',
              productName: 'منتج 1',
              quantityThousandths: 1000,
              unitPricePiasters: 66000,
            ),
          ],
          invoiceDiscountPiasters: 3000,
          paidPiasters: 60000,
          clientCreatedAt: DateTime.utc(2026, 12, 20, 10),
          isOwnerDevice: true,
        ),
      );
      // Settle the remaining 30 EGP.
      await PosCreditPaymentService(db: db, newId: nextId).pay(
        PosCreditPaymentRequest(
          paymentId: 'PAY-1',
          clientTxUuid: 'PTX-1',
          receiptNumber: 'RCPT-1',
          customerId: 'C1',
          branchId: 'B1',
          employeeId: 'U1',
          amountPiasters: 3000,
          clientCreatedAt: DateTime.utc(2026, 12, 20, 11),
          isOwnerDevice: true,
        ),
      );

      final settled = await (db.select(db.localSalesInvoices)
            ..where((t) => t.id.equals('INV-BIG')))
          .getSingle();
      // The original invoice is immutable: the collection is a linked receipt.
      expect(settled.paidPiasters, 60000);
      expect(settled.remainingPiasters, 3000);
      expect(await openAmountOf(db, settled), 0);
      expect(await settledAmountOf(db, settled), 63000);

      final item = await (db.select(db.localSalesInvoiceItems)
            ..where((t) => t.invoiceId.equals('INV-BIG')))
          .getSingle();
      final result = await PosReturnService(db: db, newId: nextId).createReturn(
        PosReturnRequest(
          returnId: 'RET-1',
          clientTxUuid: 'RTX-1',
          returnNumber: 'RET-000001',
          originalInvoiceId: 'INV-BIG',
          branchId: 'B1',
          employeeId: 'U1',
          lines: [
            PosReturnLineInput(
              invoiceItemId: item.id,
              productId: 'P1',
              productName: 'منتج 1',
              quantityThousandths: 1000,
            ),
          ],
          clientCreatedAt: DateTime.utc(2026, 12, 20, 12),
        ),
      );
      expect(result.cashRefundPiasters, 63000);
    });

    test('cross-branch return is rejected while offline', () async {      final sale = await sell();
      final item = await db.select(db.localSalesInvoiceItems).getSingle();
      await expectLater(
        PosReturnService(db: db, newId: nextId).createReturn(
          PosReturnRequest(
            returnId: 'RET-1',
            clientTxUuid: 'RTX-1',
            returnNumber: 'RET-000001',
            originalInvoiceId: sale.invoiceId,
            branchId: 'B2',
            employeeId: 'U1',
            lines: [
              PosReturnLineInput(
                invoiceItemId: item.id,
                productId: 'P1',
                productName: 'منتج 1',
                quantityThousandths: 1000,
              ),
            ],
            clientCreatedAt: DateTime.utc(2026, 12, 21, 12),
          ),
        ),
        throwsA(
          isA<ReturnValidationException>().having(
            (e) => e.messageAr,
            'messageAr',
            contains('الإنترنت'),
          ),
        ),
      );
    });
  });

  group('deposits', () {
    PosDepositService depositService() =>
        PosDepositService(db: db, newId: nextId);

    Future<PosDepositResult> reserve({int paid = 5000}) =>
        depositService().createDeposit(
          PosDepositRequest(
            invoiceId: 'DEP-INV-1',
            clientTxUuid: 'DEP-TX-1',
            invoiceNumber: 'DEP-000001',
            branchId: 'B1',
            employeeId: 'U1',
            customerId: 'C1',
            lines: const [
              DepositLineInput(
                productId: 'P1',
                productCode: 'P-1',
                productName: 'منتج 1',
                quantityThousandths: 2000,
                unitPricePiasters: 10000,
              ),
            ],
            depositPaidPiasters: paid,
            clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
            isOwnerDevice: true,
          ),
        );

    test('reserves stock instead of removing it and books the deposit', () async {
      final result = await reserve();

      expect(result.totalPiasters, 20000);
      expect(result.paidPiasters, 5000);
      expect(result.remainingPiasters, 15000);

      final invoice = await db.select(db.localSalesInvoices).getSingle();
      expect(invoice.saleType, 'deposit_reservation');

      final stock = await db.select(db.localBranchStock).getSingle();
      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: stock.serverQuantityThousandths,
        serverReservedThousandths: stock.serverReservedQtyThousandths,
        branchId: 'B1',
        productId: 'P1',
      );
      expect(effective.effectiveQuantityThousandths, 10000);
      expect(effective.effectiveReservedThousandths, 2000);
      expect(effective.effectiveSellableThousandths, 8000);

      final outbox = await (db.select(db.syncOutbox)
            ..where((t) => t.eventType.equals('sync_sale')))
          .getSingle();
      expect(outbox.goodsPhysicallyMoved, isFalse);

      final journal = await db.select(db.localJournalLines).get();
      expect(journal.map((l) => l.accountCode), containsAll(['1101', '2201']));
    });

    test('blocks reserving more than the sellable stock', () async {
      await expectLater(
        depositService().createDeposit(
          PosDepositRequest(
            invoiceId: 'DEP-INV-2',
            clientTxUuid: 'DEP-TX-2',
            invoiceNumber: 'DEP-000002',
            branchId: 'B1',
            employeeId: 'U1',
            customerId: 'C1',
            lines: const [
              DepositLineInput(
                productId: 'P1',
                productCode: 'P-1',
                productName: 'منتج 1',
                quantityThousandths: 11000,
                unitPricePiasters: 10000,
              ),
            ],
            depositPaidPiasters: 1000,
            clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
          ),
        ),
        throwsA(isA<DepositValidationException>()),
      );
    });

    test('a reservation with a remainder requires a customer', () async {
      await expectLater(
        depositService().createDeposit(
          PosDepositRequest(
            invoiceId: 'DEP-INV-3',
            clientTxUuid: 'DEP-TX-3',
            invoiceNumber: 'DEP-000003',
            branchId: 'B1',
            employeeId: 'U1',
            lines: const [
              DepositLineInput(
                productId: 'P1',
                productCode: 'P-1',
                productName: 'منتج 1',
                quantityThousandths: 1000,
                unitPricePiasters: 10000,
              ),
            ],
            depositPaidPiasters: 1000,
            clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
          ),
        ),
        throwsA(isA<DepositValidationException>()),
      );
    });

    test('delivery releases the reservation and moves the goods', () async {
      await reserve();
      final item = await db.select(db.localSalesInvoiceItems).getSingle();

      final result = await depositService().deliver(
        PosDepositDeliveryRequest(
          deliveryId: 'DEL-1',
          clientTxUuid: 'DEL-TX-1',
          invoiceId: 'DEP-INV-1',
          branchId: 'B1',
          employeeId: 'U1',
          lines: [
            DepositDeliveryLineInput(
              invoiceItemId: item.id,
              quantityThousandths: 1000,
            ),
          ],
          clientCreatedAt: DateTime.utc(2026, 12, 22, 10),
          isOwnerDevice: true,
        ),
      );

      expect(result.deliveredGoodsNetPiasters, 10000);
      expect(result.journal.isBalanced, isTrue);

      final updated = await db.select(db.localSalesInvoiceItems).getSingle();
      expect(updated.deliveredQtyThousandths, 1000);

      final delivery = await db.select(db.localDeliveries).getSingle();
      expect(delivery.invoiceId, 'DEP-INV-1');
      final deliveryItems = await db.select(db.localDeliveryItems).get();
      expect(deliveryItems.single.quantityThousandths, 1000);

      final stock = await db.select(db.localBranchStock).getSingle();
      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: stock.serverQuantityThousandths,
        serverReservedThousandths: stock.serverReservedQtyThousandths,
        branchId: 'B1',
        productId: 'P1',
      );
      expect(effective.effectiveQuantityThousandths, 9000);
      expect(effective.effectiveReservedThousandths, 1000);

      final outbox = await (db.select(db.syncOutbox)
            ..where((t) => t.eventType.equals('sync_delivery')))
          .get();
      expect(outbox, hasLength(1));
    });

    test('cancelling releases the reservation and refunds the deposit',
        () async {
      await reserve();
      final result = await depositService().cancel(
        PosDepositCancelRequest(
          invoiceId: 'DEP-INV-1',
          branchId: 'B1',
          employeeId: 'U1',
          clientCreatedAt: DateTime.utc(2026, 12, 22, 10),
          isOwnerDevice: true,
        ),
      );

      expect(result.refundPiasters, 5000);
      expect(result.releasedReservedThousandths, 2000);

      final invoice = await db.select(db.localSalesInvoices).getSingle();
      expect(invoice.status, 'cancelled');

      final stock = await db.select(db.localBranchStock).getSingle();
      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: stock.serverQuantityThousandths,
        serverReservedThousandths: stock.serverReservedQtyThousandths,
        branchId: 'B1',
        productId: 'P1',
      );
      expect(effective.effectiveReservedThousandths, 0);
      expect(effective.effectiveSellableThousandths, 10000);

      final refund = await (db.select(db.localCashboxMovements)
            ..where((t) => t.direction.equals('out')))
          .get();
      expect(refund.single.amountPiasters, 5000);

      expect(await depositService().openDeposits(), isEmpty);
    });
  });

  group('invoice search', () {
    setUp(() async {
      await db.into(db.localCustomers).insert(
            LocalCustomersCompanion.insert(
              id: 'C1',
              name: const Value('أحمد'),
            ),
          );
      await db.into(db.localCustomers).insert(
            LocalCustomersCompanion.insert(
              id: 'C2',
              name: const Value('سامي'),
            ),
          );
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P2',
              code: 'P-2',
              name: 'مفتاح',
              sellingPricePiasters: 100,
            ),
          );
      var day = 1;
      for (final (id, customer, product) in [
        ('INV-A', 'C1', 'P1'),
        ('INV-B', 'C1', 'P2'),
        ('INV-C', 'C2', 'P1'),
      ]) {
        await db.into(db.localSalesInvoices).insert(
              LocalSalesInvoicesCompanion.insert(
                id: id,
                clientTxUuid: 'TX-$id',
                invoiceNumber: id,
                branchId: 'B1',
                customerId: Value(customer),
                totalPiasters: 100,
                paidPiasters: 100,
                clientCreatedAt: DateTime.utc(2026, 12, day++),
              ),
            );
        await db.into(db.localSalesInvoiceItems).insert(
              LocalSalesInvoiceItemsCompanion.insert(
                id: 'I-$id',
                invoiceId: id,
                productId: product,
                qtyThousandths: 1000,
                unitPricePiasters: 100,
                lineTotalPiasters: 100,
              ),
            );
      }
    });

    Set<String> idsOf(List<LocalSalesInvoice> rows) =>
        {for (final row in rows) row.id};

    test('combines customer and item with AND', () async {
      final rows = await searchLocalInvoices(
        db,
        const InvoiceSearchCriteria(customer: 'أحمد', product: 'منتج 1'),
      );
      expect(idsOf(rows), {'INV-A'});
    });

    test('single conditions match each field', () async {
      expect(
        idsOf(await searchLocalInvoices(
          db,
          const InvoiceSearchCriteria(product: 'منتج 1'),
        )),
        {'INV-A', 'INV-C'},
      );
      expect(
        idsOf(await searchLocalInvoices(
          db,
          const InvoiceSearchCriteria(customer: 'أحمد'),
        )),
        {'INV-A', 'INV-B'},
      );
      expect(
        idsOf(await searchLocalInvoices(
          db,
          const InvoiceSearchCriteria(invoiceNumber: 'INV-C'),
        )),
        {'INV-C'},
      );
    });

    test('an impossible combination returns nothing', () async {
      expect(
        await searchLocalInvoices(
          db,
          const InvoiceSearchCriteria(customer: 'سامي', product: 'مفتاح'),
        ),
        isEmpty,
      );
    });
  });
}
