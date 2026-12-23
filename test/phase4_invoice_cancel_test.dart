import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/application/pos_checkout_service.dart';
import 'package:shop_manager/features/sales/application/pos_invoice_cancel_service.dart';
import 'package:shop_manager/features/sales/application/pos_return_service.dart';
import 'package:shop_manager/features/sales/presentation/invoice_actions.dart';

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

  Future<PosCheckoutResult> sell({
    int paid = 20000,
    String method = 'cash',
    String? customerId,
  }) =>
      PosCheckoutService(db: db, newId: nextId).checkout(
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
              productCode: 'P-1',
              productName: 'منتج 1',
              quantityThousandths: 2000,
              unitPricePiasters: 10000,
            ),
          ],
          paidPiasters: paid,
          paymentMethod: method,
          clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
          isOwnerDevice: true,
        ),
      );

  PosInvoiceCancelRequest cancelRequest({bool canCancel = true}) =>
      PosInvoiceCancelRequest(
        invoiceId: 'INV-1',
        reversalInvoiceId: 'REV-1',
        clientTxUuid: 'RTX-1',
        branchId: 'B1',
        employeeId: 'U1',
        reason: 'خطأ في البيع',
        clientCreatedAt: DateTime.utc(2026, 12, 21, 12),
        isOwnerDevice: true,
        canCancelInvoice: canCancel,
      );

  test('cancelling restores stock, refunds cash and mirrors the journal',
      () async {
    await sell();
    final result =
        await PosInvoiceCancelService(db: db, newId: nextId).cancel(cancelRequest());

    expect(result.cashRefundPiasters, 20000);
    expect(result.restoredStockThousandths, 2000);
    expect(result.journal, isNotNull);
    expect(result.journal!.isBalanced, isTrue);

    final original = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals('INV-1')))
        .getSingle();
    expect(original.status, 'reversed');
    expect(original.remainingPiasters, 0);

    final reversal = await (db.select(db.localSalesInvoices)
          ..where((t) => t.reversalOf.equals('INV-1')))
        .getSingle();
    expect(reversal.id, 'REV-1');
    expect(reversal.totalPiasters, -20000);

    final stock = await db.select(db.localBranchStock).getSingle();
    final effective = await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: stock.serverQuantityThousandths,
      serverReservedThousandths: stock.serverReservedQtyThousandths,
      branchId: 'B1',
      productId: 'P1',
    );
    expect(effective.effectiveQuantityThousandths, 10000);

    final refund = await (db.select(db.localCashboxMovements)
          ..where((t) => t.direction.equals('out')))
        .get();
    expect(refund.single.amountPiasters, 20000);

    // Sale entry + mirrored reversal entry.
    expect(await db.select(db.localJournalEntries).get(), hasLength(2));
    final lines = await db.select(db.localJournalLines).get();
    final revenueCredits = lines
        .where((l) => l.accountCode == '4101')
        .fold(0, (sum, l) => sum + l.creditPiasters);
    final revenueDebits = lines
        .where((l) => l.accountCode == '4101')
        .fold(0, (sum, l) => sum + l.debitPiasters);
    expect(revenueCredits, revenueDebits);

    final outbox = await (db.select(db.syncOutbox)
          ..where((t) => t.eventType.equals('sync_document_reversal')))
        .get();
    expect(outbox, hasLength(1));
  });

  test('requires the cancellation permission', () async {
    await sell();
    await expectLater(
      PosInvoiceCancelService(db: db, newId: nextId)
          .cancel(cancelRequest(canCancel: false)),
      throwsA(isA<PermissionFailure>()),
    );
  });

  test('cannot cancel twice', () async {
    await sell();
    final service = PosInvoiceCancelService(db: db, newId: nextId);
    await service.cancel(cancelRequest());
    await expectLater(
      service.cancel(
        cancelRequest().copyForTest(reversalInvoiceId: 'REV-2'),
      ),
      throwsA(isA<CancelValidationException>()),
    );
  });

  test('cannot cancel an invoice that has returns', () async {
    final sale = await sell();
    final item = await db.select(db.localSalesInvoiceItems).getSingle();
    await PosReturnService(db: db, newId: nextId).createReturn(
      PosReturnRequest(
        returnId: 'RET-1',
        clientTxUuid: 'RET-TX-1',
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
        clientCreatedAt: DateTime.utc(2026, 12, 21, 11),
      ),
    );
    await expectLater(
      PosInvoiceCancelService(db: db, newId: nextId).cancel(cancelRequest()),
      throwsA(isA<CancelValidationException>()),
    );
  });

  test('cancelling a credit sale reverses the customer balance, not cash',
      () async {
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(id: 'C1', name: const Value('عميل')),
        );
    await sell(method: 'customer_credit', paid: 0, customerId: 'C1');

    final result = await PosInvoiceCancelService(db: db, newId: nextId)
        .cancel(cancelRequest());

    expect(result.cashRefundPiasters, 0);
    expect(result.customerBalanceReducedPiasters, 20000);
    final customer = await db.select(db.localCustomers).getSingle();
    expect(customer.balancePiasters, 0);
    expect(await db.select(db.localCashboxMovements).get(), isEmpty);
  });

  test('a cancelled invoice prints as a cancelled document', () async {
    await sell();
    await PosInvoiceCancelService(db: db, newId: nextId).cancel(cancelRequest());
    final products = {
      for (final product in await db.select(db.localProducts).get())
        product.id: product,
    };

    final original = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals('INV-1')))
        .getSingle();
    final originalDoc = invoiceDocument(
      invoice: original,
      items: await (db.select(db.localSalesInvoiceItems)
            ..where((t) => t.invoiceId.equals('INV-1')))
          .get(),
      products: products,
      storeName: 'المتجر',
      branchName: 'B1',
      employeeName: 'موظف',
      customerName: 'عميل',
      referenceNote: 'ألغيت',
    );
    expect(originalDoc.isCancelled, isTrue);
    expect(originalDoc.documentTitle, 'فاتورة ملغاة');
    expect(originalDoc.referenceNote, 'ألغيت');

    final reversal = await (db.select(db.localSalesInvoices)
          ..where((t) => t.id.equals('REV-1')))
        .getSingle();
    final reversalDoc = invoiceDocument(
      invoice: reversal,
      items: const [],
      products: const {},
      storeName: 'المتجر',
      branchName: 'B1',
      employeeName: 'موظف',
      customerName: 'عميل',
    );
    expect(reversalDoc.isCancelled, isTrue);
    expect(reversalDoc.documentTitle, 'مستند إلغاء فاتورة');
  });
}

extension on PosInvoiceCancelRequest {
  PosInvoiceCancelRequest copyForTest({String? reversalInvoiceId}) =>
      PosInvoiceCancelRequest(
        invoiceId: invoiceId,
        reversalInvoiceId: reversalInvoiceId ?? this.reversalInvoiceId,
        clientTxUuid: 'RTX-2',
        branchId: branchId,
        employeeId: employeeId,
        reason: reason,
        clientCreatedAt: clientCreatedAt,
        isOwnerDevice: isOwnerDevice,
        canCancelInvoice: canCancelInvoice,
      );
}
