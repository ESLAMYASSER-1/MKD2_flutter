import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/purchases/application/supplier_payment_service.dart';
import 'package:shop_manager/features/suppliers/application/supplier_directory_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late SupplierPaymentService service;

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = SupplierPaymentService(db: db, newId: () => 'id-${++counter}');
    await db.into(db.localSuppliers).insert(
          LocalSuppliersCompanion.insert(
            id: 'S1',
            name: const Value('مورد'),
          ),
        );
    for (final (id, total, paid, day) in [
      ('PUR-1', 10000, 2000, 1),
      ('PUR-2', 5000, 0, 2),
    ]) {
      await db.into(db.localPurchases).insert(
            LocalPurchasesCompanion.insert(
              id: id,
              purchaseNumber: Value(id),
              supplierId: const Value('S1'),
              totalPiasters: Value(total),
              paidPiasters: Value(paid),
              clientCreatedAt: Value(DateTime.utc(2026, 12, day)),
            ),
          );
    }
  });

  tearDown(() => db.close());

  SupplierPaymentRequest request({int amount = 5000}) =>
      SupplierPaymentRequest(
        paymentId: 'SPAY-1',
        clientTxUuid: 'STX-1',
        paymentNumber: 'SPAY-0001',
        supplierId: 'S1',
        branchId: 'B1',
        employeeId: 'U1',
        amountPiasters: amount,
        clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
        isOwnerDevice: true,
      );

  test('a payment allocates to the oldest open purchase first', () async {
    final result = await service.pay(request());

    expect(result.allocatedPiasters, 5000);
    expect(result.unallocatedPiasters, 0);
    expect(result.journal.isBalanced, isTrue);

    final allocations =
        await db.select(db.localSupplierPaymentAllocations).get();
    expect(allocations.single.purchaseId, 'PUR-1');
    expect(allocations.single.amountPiasters, 5000);

    final cash = await db.select(db.localCashboxMovements).getSingle();
    expect(cash.direction, 'out');
    expect(cash.amountPiasters, 5000);

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == '2101').single.debitPiasters,
      5000,
    );
    final outbox = await (db.select(db.syncOutbox)
          ..where((t) => t.eventType.equals('sync_supplier_payment')))
        .getSingle();
    expect(outbox.eventType, 'sync_supplier_payment');
  });

  test('a payment larger than the debt is partly unallocated', () async {
    final result = await service.pay(request(amount: 20000));
    // Open: PUR-1 = 8000, PUR-2 = 5000.
    expect(result.allocatedPiasters, 13000);
    expect(result.unallocatedPiasters, 7000);
    expect(
      await db.select(db.localSupplierPaymentAllocations).get(),
      hasLength(2),
    );
  });

  test('rejects a zero amount and an unknown supplier', () async {
    await expectLater(
      service.pay(request(amount: 0)),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.pay(
        SupplierPaymentRequest(
          paymentId: 'P',
          clientTxUuid: 'T',
          paymentNumber: 'N',
          supplierId: 'missing',
          branchId: 'B1',
          employeeId: 'U1',
          amountPiasters: 100,
          clientCreatedAt: DateTime.utc(2026, 12, 21),
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('outstanding follows open purchases and allocations', () async {
    final directory = SupplierDirectoryService(db: db);
    expect((await directory.outstandingBySupplier())['S1'], 13000);
    await service.pay(request());
    expect((await directory.outstandingBySupplier())['S1'], 8000);
  });
}
