import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/purchases/application/purchase_return_service.dart';
import 'package:shop_manager/features/purchases/application/purchase_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late PurchaseService purchases;
  late PurchaseReturnService returns;
  final t0 = DateTime.utc(2026, 12, 22, 10);

  String id() => 'id-${++counter}';

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    purchases = PurchaseService(db: db, newId: id);
    returns = PurchaseReturnService(db: db, newId: id);
    await db
        .into(db.localProducts)
        .insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 10000,
          ),
        );
    await db
        .into(db.localBranchStock)
        .insert(
          LocalBranchStockCompanion.insert(branchId: 'B1', productId: 'P1'),
        );
    await db
        .into(db.localSuppliers)
        .insert(
          LocalSuppliersCompanion.insert(
            id: 'S1',
            name: const Value('مورد'),
            balancePiasters: const Value(10000),
          ),
        );
  });

  tearDown(() => db.close());

  Future<void> seedPurchase({int qty = 5000, int cost = 4000, int paid = 0}) {
    return purchases.createPurchase(
      PurchaseRequest(
        purchaseId: 'PUR-1',
        clientTxUuid: 'PTX-1',
        purchaseNumber: 'PUR-000001',
        branchId: 'B1',
        employeeId: 'U1',
        supplierId: 'S1',
        lines: [
          PurchaseLineInput(
            productId: 'P1',
            productName: 'منتج 1',
            quantityThousandths: qty,
            unitCostPiasters: cost,
          ),
        ],
        paidPiasters: paid,
        clientCreatedAt: t0,
      ),
    );
  }

  Future<PurchaseReturnRequest> returnRequest({
    int qty = 2000,
    bool refundCash = false,
    bool owner = true,
    String? returnId,
  }) async {
    final item = (await db.select(db.localPurchaseItems).getSingle());
    return PurchaseReturnRequest(
      returnId: returnId ?? 'RET-1',
      clientTxUuid: 'RTX-1',
      returnNumber: 'PRET-01',
      originalPurchaseId: 'PUR-1',
      branchId: 'B1',
      employeeId: 'U1',
      lines: [
        PurchaseReturnLineInput(
          purchaseItemId: item.id,
          quantityThousandths: qty,
        ),
      ],
      refundCash: refundCash,
      reason: 'تالف',
      clientCreatedAt: t0,
      isOwnerDevice: owner,
    );
  }

  test(
    'a return reduces stock and the supplier payable with a journal',
    () async {
      await seedPurchase();
      final result = await returns.createReturn(await returnRequest());

      expect(result.totalPiasters, 8000);
      expect(result.journal.isBalanced, isTrue);

      final row = await db.select(db.localPurchaseReturns).getSingle();
      expect(row.totalPiasters, 8000);
      expect(row.supplierId, 'S1');
      expect(await db.select(db.localPurchaseReturnItems).get(), hasLength(1));

      final item = await db.select(db.localPurchaseItems).getSingle();
      expect(item.returnedQtyThousandths, 2000);

      final movement = (await db.select(db.localStockMovements).get())
          .singleWhere((m) => m.movementType == 'purchase_return');
      expect(movement.deltaQtyThousandths, -2000);
      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: 0,
        serverReservedThousandths: 0,
        branchId: 'B1',
        productId: 'P1',
      );
      expect(effective.effectiveQuantityThousandths, 3000);

      final supplier = await db.select(db.localSuppliers).getSingle();
      // Seeded 10000 + purchase AP 20000 (paid 0) - AP return 8000 = 22000.
      expect(supplier.balancePiasters, 22000);

      final entry = (await db.select(db.localJournalEntries).get()).singleWhere(
        (e) => e.referenceType == 'purchase_return',
      );
      final lines = await (db.select(
        db.localJournalLines,
      )..where((l) => l.entryId.equals(entry.id))).get();
      expect(
        lines.where((l) => l.accountCode == '2101').single.debitPiasters,
        8000,
      );
      expect(
        lines.where((l) => l.accountCode == '1301').single.creditPiasters,
        8000,
      );

      final outbox = (await db.select(db.syncOutbox).get()).singleWhere(
        (e) => e.eventType == 'sync_purchase_return',
      );
      expect(outbox.goodsPhysicallyMoved, isTrue);
    },
  );

  test('a cash refund goes into the open shift drawer', () async {
    await seedPurchase();
    final result = await returns.createReturn(
      await returnRequest(refundCash: true),
    );

    expect(result.shiftId, isNotNull);
    final movement = await db.select(db.localCashboxMovements).getSingle();
    expect(movement.direction, 'in');
    expect(movement.amountPiasters, 8000);
    expect(movement.sourceType, 'purchase_return');

    final entry = (await db.select(db.localJournalEntries).get()).singleWhere(
      (e) => e.referenceType == 'purchase_return',
    );
    final lines = await (db.select(
      db.localJournalLines,
    )..where((l) => l.entryId.equals(entry.id))).get();
    expect(
      lines.where((l) => l.accountCode == '1101').single.debitPiasters,
      8000,
    );
    expect(lines.where((l) => l.accountCode == '2101'), isEmpty);

    final supplier = await db.select(db.localSuppliers).getSingle();
    // Seeded 10000 + purchase AP 20000 (paid 0); cash refund does not reduce AP.
    expect(supplier.balancePiasters, 30000);
  });

  test('returns are capped by the purchased quantity', () async {
    await seedPurchase();
    await expectLater(
      returns.createReturn(await returnRequest(qty: 6000)),
      throwsA(isA<ValidationFailure>()),
    );
    await returns.createReturn(await returnRequest(qty: 2000));
    await expectLater(
      returns.createReturn(await returnRequest(qty: 4000, returnId: 'RET-2')),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localPurchaseReturns).get(), hasLength(1));
  });

  test('returns are capped by the available branch stock', () async {
    await seedPurchase();
    await LocalStockDeltaLedger(db).applyDelta(
      txUuid: 'OTHER-TX',
      branchId: 'B1',
      productId: 'P1',
      qtyDeltaThousandths: -4500,
    );
    await expectLater(
      returns.createReturn(await returnRequest(qty: 1000)),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localPurchaseReturns).get(), isEmpty);
  });

  test('an employee device writes no owner journal', () async {
    await seedPurchase();
    await returns.createReturn(await returnRequest(owner: false));
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
    expect(await db.select(db.localPurchaseReturns).get(), hasLength(1));
    expect(await db.select(db.syncOutbox).get(), hasLength(2));
  });
}
