import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/local_cashbox_shift_resolver.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/purchases/application/purchase_service.dart';
import 'package:shop_manager/features/sales/application/pos_checkout_service.dart';
import 'package:shop_manager/features/treasury/application/treasury_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  final t0 = DateTime.utc(2026, 12, 22, 9);
  final t1 = DateTime.utc(2026, 12, 22, 11);

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    await db
        .into(db.localBranchStock)
        .insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(100000),
          ),
        );
  });

  tearDown(() => db.close());

  PosCheckoutRequest sale(String invoiceId, String tx) => PosCheckoutRequest(
    invoiceId: invoiceId,
    clientTxUuid: tx,
    invoiceNumber: 'POS-$invoiceId',
    branchId: 'B1',
    employeeId: 'U1',
    lines: const [
      PosSaleLineInput(
        productId: 'P1',
        productCode: 'P1',
        productName: 'منتج',
        quantityThousandths: 2000,
        unitPricePiasters: 10000,
        unitCostPiasters: 6000,
      ),
    ],
    paidPiasters: 20000,
    paymentMethod: 'cash',
    clientCreatedAt: t0,
    isOwnerDevice: true,
  );

  test('resolver returns the same shift and isolates other branches', () async {
    final resolver = LocalCashboxShiftResolver(
      db,
      newId: () => 'shift-${++counter}',
    );
    final first = await resolver.resolveOrOpen(
      branchId: 'B1',
      employeeId: 'U1',
      at: t0,
    );
    final second = await resolver.resolveOrOpen(
      branchId: 'B1',
      employeeId: 'U2',
      at: t1,
    );
    expect(second.id, first.id);
    expect(second.openedBy, 'U1');

    final otherBranch = await resolver.resolveOrOpen(
      branchId: 'B2',
      employeeId: 'U1',
      at: t0,
    );
    expect(otherBranch.id, isNot(first.id));
    expect(await db.select(db.localCashboxShifts).get(), hasLength(2));
  });

  test('two POS sales share one shift', () async {
    final pos = PosCheckoutService(db: db, newId: () => 'id-${++counter}');
    await pos.checkout(sale('INV-1', 'TX-1'));
    await pos.checkout(sale('INV-2', 'TX-2'));

    final shifts = await db.select(db.localCashboxShifts).get();
    expect(shifts, hasLength(1));
    final movements = await db.select(db.localCashboxMovements).get();
    expect(movements, hasLength(2));
    expect(movements.map((m) => m.shiftId).toSet(), {shifts.single.id});
  });

  test('POS and purchases attach to a treasury-opened shift', () async {
    final treasury = TreasuryService(db: db, newId: () => 'id-${++counter}');
    await treasury.openShift(
      shiftId: 'S1',
      branchId: 'B1',
      employeeId: 'U1',
      openingCashPiasters: 5000,
      openedAt: t0,
    );

    final pos = PosCheckoutService(db: db, newId: () => 'id-${++counter}');
    await pos.checkout(sale('INV-1', 'TX-1'));

    final purchase = PurchaseService(db: db, newId: () => 'id-${++counter}');
    await purchase.createPurchase(
      PurchaseRequest(
        purchaseId: 'PUR-1',
        clientTxUuid: 'PTX-1',
        purchaseNumber: 'PUR-000001',
        branchId: 'B1',
        employeeId: 'U1',
        lines: const [
          PurchaseLineInput(
            productId: 'P1',
            productName: 'منتج',
            quantityThousandths: 1000,
            unitCostPiasters: 4000,
          ),
        ],
        paidPiasters: 3000,
        clientCreatedAt: t0,
      ),
    );

    final shifts = await db.select(db.localCashboxShifts).get();
    expect(shifts, hasLength(1));
    expect(shifts.single.id, 'S1');
    expect(shifts.single.openingCashPiasters, 5000);

    final summary = await treasury.shiftSummary('S1');
    expect(summary.cashInPiasters, 20000);
    expect(summary.cashOutNonOwnerPiasters, 3000);
    expect(summary.expectedCashPiasters, 22000);
  });
}
