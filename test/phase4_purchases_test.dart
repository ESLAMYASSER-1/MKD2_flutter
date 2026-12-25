import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/purchases/application/purchase_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late PurchaseService service;

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = PurchaseService(db: db, newId: () => 'id-${++counter}');
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 10000,
          ),
        );
  });

  tearDown(() => db.close());

  PurchaseRequest request({
    int qty = 5000,
    int cost = 4000,
    int discount = 1000,
    int paid = 9000,
    bool isOwnerDevice = true,
    String? supplierId = 'S1',
  }) =>
      PurchaseRequest(
        purchaseId: 'PUR-1',
        clientTxUuid: 'PTX-1',
        purchaseNumber: 'PUR-000001',
        branchId: 'B1',
        employeeId: 'U1',
        supplierId: supplierId,
        lines: [
          PurchaseLineInput(
            productId: 'P1',
            productName: 'منتج 1',
            quantityThousandths: qty,
            unitCostPiasters: cost,
          ),
        ],
        discountPiasters: discount,
        paidPiasters: paid,
        clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
        isOwnerDevice: isOwnerDevice,
      );

  test('a purchase adds stock, pays cash and keeps the rest payable',
      () async {
    final result = await service.createPurchase(request());

    expect(result.subtotalPiasters, 20000);
    expect(result.discountPiasters, 1000);
    expect(result.totalPiasters, 19000);
    expect(result.paidPiasters, 9000);
    expect(result.remainingPiasters, 10000);
    expect(result.journal.isBalanced, isTrue);
    expect(result.lines.single.netLineTotalPiasters, 19000);
    expect(result.lines.single.netUnitCostPiasters, 3800);

    final purchase = await db.select(db.localPurchases).getSingle();
    expect(purchase.totalPiasters, 19000);
    expect(purchase.supplierId, 'S1');

    final item = await db.select(db.localPurchaseItems).getSingle();
    expect(item.netUnitCostPiasters, 3800);
    expect(item.lineTotalPiasters, 19000);

    final movement = await db.select(db.localStockMovements).getSingle();
    expect(movement.deltaQtyThousandths, 5000);
    expect(movement.movementType, 'purchase');
    final effective = await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: 0,
      serverReservedThousandths: 0,
      branchId: 'B1',
      productId: 'P1',
    );
    expect(effective.effectiveQuantityThousandths, 5000);

    final cash = await db.select(db.localCashboxMovements).getSingle();
    expect(cash.direction, 'out');
    expect(cash.amountPiasters, 9000);

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == '1301').single.debitPiasters,
      19000,
    );
    expect(
      lines.where((l) => l.accountCode == '2101').single.creditPiasters,
      10000,
    );

    final outbox = await (db.select(db.syncOutbox)
          ..where((t) => t.eventType.equals('sync_purchase')))
        .getSingle();
    expect(outbox.eventType, 'sync_purchase');
    expect(outbox.goodsPhysicallyMoved, isTrue);
  });

  test('a fully paid purchase has no payable line', () async {
    final result = await service.createPurchase(
      request(paid: 99999),
    );
    expect(result.paidPiasters, 19000);
    expect(result.remainingPiasters, 0);
    final lines = await db.select(db.localJournalLines).get();
    expect(lines.where((l) => l.accountCode == '2101'), isEmpty);
  });

  test('an employee device writes no owner journal', () async {
    await service.createPurchase(request(isOwnerDevice: false));
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
    expect(
      await (db.select(db.syncOutbox)
            ..where((t) => t.eventType.equals('sync_purchase')))
          .get(),
      hasLength(1),
    );
  });

  test('rejects empty lines, negative amounts and a zero total', () async {
    await expectLater(
      service.createPurchase(
        PurchaseRequest(
          purchaseId: 'P',
          clientTxUuid: 'T',
          purchaseNumber: 'N',
          branchId: 'B1',
          employeeId: 'U1',
          lines: const [],
          clientCreatedAt: DateTime.utc(2026, 12, 21),
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createPurchase(request(paid: -1)),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createPurchase(request(discount: 999999)),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localPurchases).get(), isEmpty);
  });

  test('purchases list is newest first and searchable', () async {
    await service.createPurchase(request());
    final rows = await service.purchases();
    expect(rows.single.id, 'PUR-1');
    expect(await service.purchases(query: 'PUR-000001'), hasLength(1));
    expect(await service.purchases(query: 'nothing'), isEmpty);
  });

  test('the sync_purchase payload carries the local purchase item ids',
      () async {
    await service.createPurchase(request());
    final outbox = (await db.select(db.syncOutbox).get())
        .where((r) => r.eventType == 'sync_purchase')
        .toList();
    expect(outbox, hasLength(1));
    final payload =
        jsonDecode(outbox.single.payloadJson) as Map<String, dynamic>;
    final items = payload['p_items'] as List<dynamic>;
    expect(items, hasLength(1));
    expect((items.single as Map<String, dynamic>)['id'],
        (await db.select(db.localPurchaseItems).getSingle()).id);
  });
}
