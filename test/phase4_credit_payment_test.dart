import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/application/invoice_balance_ledger.dart';
import 'package:shop_manager/features/sales/application/pos_credit_payment_service.dart';

void main() {
  late Phase1Database db;
  late PosCreditPaymentService service;

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    var counter = 0;
    service = PosCreditPaymentService(db: db, newId: () => 'id-${++counter}');
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل'),
            balancePiasters: const Value(7000),
          ),
        );
    for (final (id, remaining, createdAt) in [
      ('INV-1', 3000, DateTime.utc(2026, 12, 1)),
      ('INV-2', 4000, DateTime.utc(2026, 12, 5)),
    ]) {
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: id,
              clientTxUuid: 'TX-$id',
              invoiceNumber: id,
              branchId: 'B1',
              customerId: const Value('C1'),
              totalPiasters: remaining,
              paidPiasters: 0,
              remainingPiasters: Value(remaining),
              clientCreatedAt: createdAt,
            ),
          );
    }
  });

  tearDown(() => db.close());

  PosCreditPaymentRequest request({int amount = 5000}) =>
      PosCreditPaymentRequest(
        paymentId: 'PAY-1',
        clientTxUuid: 'PTX-1',
        receiptNumber: 'RCPT-1',
        customerId: 'C1',
        branchId: 'B1',
        employeeId: 'U1',
        amountPiasters: amount,
        clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
        isOwnerDevice: true,
      );

  test('allocates to the oldest invoice first and reduces the balance',
      () async {
    final result = await service.pay(request());

    expect(result.allocatedPiasters, 5000);
    expect(result.unallocatedPiasters, 0);
    expect(result.customerBalanceAfterPiasters, 2000);
    expect(result.journal.isBalanced, isTrue);

    final invoices = await db.select(db.localSalesInvoices).get();
    final byId = {for (final invoice in invoices) invoice.id: invoice};
    // The invoices are immutable documents; the allocation is the link.
    expect(byId['INV-1']!.remainingPiasters, 3000);
    expect(byId['INV-2']!.remainingPiasters, 4000);
    expect(await openAmountOf(db, byId['INV-1']!), 0);
    expect(await openAmountOf(db, byId['INV-2']!), 2000);

    final allocations = await db.select(db.localPaymentAllocations).get();
    expect(allocations, hasLength(2));
    expect(
      allocations.firstWhere((a) => a.invoiceId == 'INV-1').amountPiasters,
      3000,
    );

    final customer = await db.select(db.localCustomers).getSingle();
    expect(customer.balancePiasters, 2000);

    final cash = await db.select(db.localCashboxMovements).getSingle();
    expect(cash.direction, 'in');
    expect(cash.amountPiasters, 5000);

    final outbox = await (db.select(db.syncOutbox)
          ..where((t) => t.eventType.equals('sync_payment')))
        .getSingle();
    expect(outbox.eventType, 'sync_payment');
  });

  test('an overpayment is kept as customer credit', () async {
    final result = await service.pay(request(amount: 9000));
    expect(result.allocatedPiasters, 7000);
    expect(result.unallocatedPiasters, 2000);
    expect(result.customerBalanceAfterPiasters, -2000);
  });

  test('an existing credit is reduced by the full payment', () async {
    await (db.update(db.localCustomers)
          ..where((t) => t.id.equals('C1')))
        .write(const LocalCustomersCompanion(balancePiasters: Value(-2000)));
    final result = await service.pay(request(amount: 5000));
    expect(result.unallocatedPiasters, 0);
    expect(result.customerBalanceAfterPiasters, -7000);
  });

  test('rejects a non-positive amount', () async {
    await expectLater(
      service.pay(request(amount: 0)),
      throwsA(isA<CreditPaymentException>()),
    );
  });

  test('rejects an unknown customer', () async {
    await expectLater(
      service.pay(
        PosCreditPaymentRequest(
          paymentId: 'PAY-2',
          clientTxUuid: 'PTX-2',
          receiptNumber: 'RCPT-2',
          customerId: 'missing',
          branchId: 'B1',
          employeeId: 'U1',
          amountPiasters: 100,
          clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
        ),
      ),
      throwsA(isA<CreditPaymentException>()),
    );
  });
}
