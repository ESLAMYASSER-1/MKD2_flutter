import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/inventory/application/inventory_service.dart';
import 'package:shop_manager/features/inventory/application/set_conversion_service.dart';
import 'package:shop_manager/features/products/application/product_catalog_service.dart';
import 'package:shop_manager/features/products/domain/product_filter.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late InventoryService service;

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = InventoryService(db: db, newId: () => 'id-${++counter}');
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 10000,
            minStockThousandths: const Value(9000),
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(10000),
            serverReservedQtyThousandths: const Value(500),
          ),
        );
    await db.into(db.localBranchStockCosts).insert(
          LocalBranchStockCostsCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            wacPiasters: const Value(6000),
          ),
        );
  });

  tearDown(() => db.close());

  test('effective stock is server plus unconfirmed deltas', () async {
    await LocalStockDeltaLedger(db).applyDelta(
      txUuid: 'TX-1',
      branchId: 'B1',
      productId: 'P1',
      qtyDeltaThousandths: -2000,
    );

    final row = (await service.stock('B1')).single;
    expect(row.effectiveQuantityThousandths, 8000);
    expect(row.effectiveReservedThousandths, 500);
    expect(row.sellableThousandths, 7500);
    expect(row.belowMinStock, isTrue);
  });

  test('costs are only read when requested', () async {
    expect((await service.stock('B1')).single.wacPiasters, 0);
    expect(
      (await service.stock('B1', includeCosts: true)).single.wacPiasters,
      6000,
    );
  });

  test('stock lists the whole catalog, not just the first page', () async {
    await db.batch((batch) {
      batch.insertAll(db.localProducts, [
        for (var i = 0; i < 520; i++)
          LocalProductsCompanion.insert(
            id: 'BULK-$i',
            code: 'BULK-C-$i',
            name: 'منتج ${i.toString().padLeft(3, '0')}',
            sellingPricePiasters: 100,
          ),
      ]);
    });

    final rows = await service.stock('B1');
    expect(rows.length, greaterThan(500),
        reason: 'a hard limit hid most of the catalog');

    final limited = await service.stock('B1', limit: 10);
    expect(limited, hasLength(10));
  });

  test('stock applies the brand, category, model and supplier filters',
      () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'منتج 2',
            sellingPricePiasters: 500,
            brand: const Value('شركة ب'),
            category: const Value('سباكة'),
            model: const Value('M2'),
          ),
        );
    await db.into(db.localProductCosts).insert(
          LocalProductCostsCompanion.insert(
            productId: 'P2',
            defaultSupplierId: const Value('S1'),
          ),
        );

    Future<String?> first(ProductFilter filter) async {
      final rows = await service.stock('B1', filter: filter);
      return rows.isEmpty ? null : rows.single.product.id;
    }

    expect(await first(const ProductFilter(brand: 'شركة ب')), 'P2');
    expect(await first(const ProductFilter(category: 'سباكة')), 'P2');
    expect(await first(const ProductFilter(model: 'M2')), 'P2');
    expect(await first(const ProductFilter(supplierId: 'S1')), 'P2');
    expect(await first(const ProductFilter(supplierId: 'S9')), isNull);
  });

  test('a counted adjustment writes the document, movement and outbox',
      () async {    final result = await service.adjust(
      branchId: 'B1',
      employeeId: 'U1',
      productId: 'P1',
      countedQtyThousandths: 7000,
      reason: 'تالف',
      clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
      isOwnerDevice: true,
      canInventoryOps: true,
      unitCostPiasters: 6000,
    );

    expect(result.expectedQtyThousandths, 10000);
    expect(result.deltaQtyThousandths, -3000);
    expect(result.journal?.isBalanced, isTrue);

    final adjustment = await db.select(db.localInventoryAdjustments).getSingle();
    expect(adjustment.notes, 'تالف');
    final item = await db.select(db.localInventoryAdjustmentItems).getSingle();
    expect(item.deltaQtyThousandths, -3000);
    expect(
      (await db.select(db.localInventoryAdjustmentItemCosts).getSingle())
          .unitCostPiasters,
      6000,
    );
    final movement = await db.select(db.localStockMovements).getSingle();
    expect(movement.deltaQtyThousandths, -3000);
    expect(movement.movementType, 'inventory_adjustment');

    final row = (await service.stock('B1')).single;
    expect(row.effectiveQuantityThousandths, 7000);

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_inventory_adjustment');
    expect(await db.select(db.localJournalEntries).get(), hasLength(1));
  });

  test('an increase adjustment adds stock', () async {
    final result = await service.adjust(
      branchId: 'B1',
      employeeId: 'U1',
      productId: 'P1',
      countedQtyThousandths: 12000,
      reason: 'زيادة جرد',
      clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
      isOwnerDevice: false,
      canInventoryOps: true,
    );
    expect(result.deltaQtyThousandths, 2000);
    expect((await service.stock('B1')).single.effectiveQuantityThousandths, 12000);
    // Employee device: no Owner journal.
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
  });

  test('a set can be disassembled into components and assembled back',
      () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'طقم',
            sellingPricePiasters: 30000,
            isSet: const Value(true),
          ),
        );
    await ProductCatalogService(db: db).saveSetComponents('P2', [
      (productId: 'P1', quantityThousandths: 2000),
    ]);
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P2',
            serverQuantityThousandths: const Value(5000),
          ),
        );

    final conversions =
        SetConversionService(db: db, newId: () => 'id-${++counter}');

    Future<int> effective(String productId) async {
      final stock = await (db.select(db.localBranchStock)
            ..where((t) =>
                t.branchId.equals('B1') & t.productId.equals(productId)))
          .getSingleOrNull();
      return (await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
        serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
        branchId: 'B1',
        productId: productId,
      ))
          .effectiveQuantityThousandths;
    }

    await conversions.convert(
      SetConversionRequest(
        conversionId: 'CV-1',
        clientTxUuid: 'CTX-1',
        conversionNumber: 'SET-1',
        branchId: 'B1',
        employeeId: 'U1',
        setProductId: 'P2',
        direction: 'disassembly',
        quantityThousandths: 1000,
        clientCreatedAt: DateTime.utc(2026, 12, 21),
      ),
    );
    expect(await effective('P2'), 4000);
    expect(await effective('P1'), 12000);
    expect(await db.select(db.localSetConversions).get(), hasLength(1));
    expect(await db.select(db.localSetConversionItems).get(), hasLength(2));
    expect(await db.select(db.syncOutbox).get(), hasLength(1));

    await conversions.convert(
      SetConversionRequest(
        conversionId: 'CV-2',
        clientTxUuid: 'CTX-2',
        conversionNumber: 'SET-2',
        branchId: 'B1',
        employeeId: 'U1',
        setProductId: 'P2',
        direction: 'assembly',
        quantityThousandths: 1000,
        clientCreatedAt: DateTime.utc(2026, 12, 21),
      ),
    );
    expect(await effective('P2'), 5000);
    expect(await effective('P1'), 10000);
  });

  test('set conversion blocks a missing recipe and short components',
      () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'طقم',
            sellingPricePiasters: 30000,
            isSet: const Value(true),
          ),
        );
    final conversions =
        SetConversionService(db: db, newId: () => 'id-${++counter}');

    SetConversionRequest request(String id) => SetConversionRequest(
          conversionId: id,
          clientTxUuid: 'CTX-$id',
          conversionNumber: id,
          branchId: 'B1',
          employeeId: 'U1',
          setProductId: 'P2',
          direction: 'assembly',
          quantityThousandths: 1000,
          clientCreatedAt: DateTime.utc(2026, 12, 21),
        );

    await expectLater(
      conversions.convert(request('CV-A')),
      throwsA(isA<SetConversionException>()),
    );

    await ProductCatalogService(db: db).saveSetComponents('P2', [
      (productId: 'P1', quantityThousandths: 20000),
    ]);
    await expectLater(
      conversions.convert(request('CV-B')),
      throwsA(
        isA<SetConversionException>().having(
          (e) => e.messageAr,
          'messageAr',
          allOf(contains('منتج 1'), contains('متاح'), contains('مطلوب')),
        ),
      ),
    );
    expect(await db.select(db.localSetConversions).get(), isEmpty);
  });

  test('rejects matching counts, missing permission and empty reasons',
      () async {
    Future<void> adjust({
      int counted = 7000,
      bool canInventoryOps = true,
      String reason = 'سبب',
    }) =>
        service.adjust(
          branchId: 'B1',
          employeeId: 'U1',
          productId: 'P1',
          countedQtyThousandths: counted,
          reason: reason,
          clientCreatedAt: DateTime.utc(2026, 12, 21, 10),
          isOwnerDevice: true,
          canInventoryOps: canInventoryOps,
        );

    await expectLater(
      adjust(counted: 10000),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      adjust(canInventoryOps: false),
      throwsA(isA<PermissionFailure>()),
    );
    await expectLater(
      adjust(reason: '  '),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localInventoryAdjustments).get(), isEmpty);
  });
}
