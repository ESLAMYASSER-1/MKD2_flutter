import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/remote/remote_gateway.dart';
import 'package:shop_manager/features/products/application/product_catalog_service.dart';
import 'package:shop_manager/features/products/domain/product_filter.dart';

class _FakeRpc implements RemoteRpcGateway {
  final calls = <(String, Map<String, dynamic>)>[];
  Object? response;
  Object? error;

  @override
  Future<Object?> call(String rpcName, Map<String, dynamic> params) async {
    calls.add((rpcName, params));
    if (error != null) throw error!;
    return response;
  }
}

void main() {
  late Phase1Database db;
  late _FakeRpc rpc;

  setUp(() {
    db = Phase1Database(NativeDatabase.memory());
    rpc = _FakeRpc();
  });

  tearDown(() => db.close());

  ProductCatalogService service({RemoteRpcGateway? gateway}) =>
      ProductCatalogService(
        db: db,
        rpc: gateway ?? rpc,
        newId: () => 'P-new',
      );

  ProductDraft draft({String? id, String code = 'P-100', int price = 5000}) =>
      ProductDraft(
        id: id,
        code: code,
        name: 'منتج تجريبي',
        category: 'أدوات',
        unit: 'قطعة',
        sellingPricePiasters: price,
        contractorPricePiasters: 4000,
        brand: 'شركة الاختبار',
        defaultPurchasePricePiasters: 3000,
      );

  test('canManage needs the Owner and an online gateway', () {
    final s = service();
    expect(s.canManage(isOwner: true), isTrue);
    expect(s.canManage(isOwner: false), isFalse);
    final offline = ProductCatalogService(db: db, newId: () => 'P-new');
    expect(offline.canManage(isOwner: true), isFalse);
  });

  test('non-owner cannot change the catalog', () async {
    await expectLater(
      service().save(draft(), isOwner: false),
      throwsA(isA<PermissionFailure>()),
    );
    expect(rpc.calls, isEmpty);
  });

  test('offline (no gateway) is rejected without touching the catalog',
      () async {
    final offline = ProductCatalogService(db: db, newId: () => 'P-new');
    await expectLater(
      offline.save(draft(), isOwner: true),
      throwsA(isA<OfflineFailure>()),
    );
    expect(await db.select(db.localProducts).get(), isEmpty);
  });

  test('transient server error maps to OfflineFailure', () async {
    rpc.error = RemoteException.transient('connection lost');
    await expectLater(
      service().save(draft(), isOwner: true),
      throwsA(isA<OfflineFailure>()),
    );
    expect(await db.select(db.localProducts).get(), isEmpty);
  });

  test('duplicate local code is rejected before the RPC', () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-100',
            name: 'قديم',
            sellingPricePiasters: 1000,
          ),
        );
    await expectLater(
      service().save(draft(), isOwner: true),
      throwsA(
        isA<ValidationFailure>()
            .having((e) => e.message, 'message', contains('مستخدم')),
      ),
    );
    expect(rpc.calls, isEmpty);
  });

  test('owner online upsert goes through rpc_upsert_product and mirrors row',
      () async {
    rpc.response = {
      'id': 'P-new',
      'code': 'P-100',
      'name': 'منتج من الخادم',
      'category': 'أدوات',
      'unit': 'قطعة',
      'selling_price_piasters': 7500,
      'contractor_price_piasters': 4000,
      'is_active': true,
      'sync_seq': 42,
    };

    final saved = await service().save(draft(), isOwner: true);

    expect(rpc.calls, hasLength(1));
    final (name, params) = rpc.calls.single;
    expect(name, 'rpc_upsert_product');
    expect(params['p_product_id'], 'P-new');
    expect(params['p_code'], 'P-100');
    expect(params['p_selling_price_piasters'], 5000);
    expect(params['p_brand'], 'شركة الاختبار');

    expect(saved.id, 'P-new');
    expect(saved.name, 'منتج من الخادم');
    expect(saved.sellingPricePiasters, 7500);
    expect(saved.syncSeq, 42);
    final costs = await db.select(db.localProductCosts).getSingle();
    expect(costs.productId, 'P-new');
    expect(costs.defaultPurchasePricePiasters, 3000);
  });

  test('editing keeps the id and does not trip the duplicate-code check',
      () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-100',
            name: 'قديم',
            sellingPricePiasters: 1000,
          ),
        );
    rpc.response = null;
    final saved = await service()
        .save(draft(id: 'P1', price: 9000), isOwner: true);
    expect(saved.id, 'P1');
    expect(saved.sellingPricePiasters, 9000);
    expect(rpc.calls.single.$2['p_product_id'], 'P1');
  });

  test('search matches name or code', () async {
    for (final (id, code, name) in [
      ('P1', 'A-1', 'مفك'),
      ('P2', 'B-2', 'مفتاح'),
    ]) {
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: id,
              code: code,
              name: name,
              sellingPricePiasters: 100,
            ),
          );
    }
    final s = service();
    expect((await s.search('مفك')).map((p) => p.id), ['P1']);
    expect((await s.search('B-2')).map((p) => p.id), ['P2']);
    expect(await s.search(''), hasLength(2));
  });

  test('effective stock combines branch stock and unconfirmed deltas',
      () async {
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(10000),
          ),
        );
    await db.into(db.localStockDeltas).insert(
          LocalStockDeltasCompanion.insert(
            txUuid: 'T1',
            branchId: 'B1',
            productId: 'P1',
            qtyDeltaThousandths: const Value(-2000),
          ),
        );
    final stock = await service().effectiveStockFor('B1', ['P1', 'P2']);
    expect(stock['P1'], 8000);
    expect(stock['P2'], 0);
  });

  test('set components are saved and replaced', () async {
    final s = service();
    await s.saveSetComponents('SET-1', [
      (productId: 'P1', quantityThousandths: 2000),
      (productId: 'P2', quantityThousandths: 1000),
    ]);
    expect(await s.setComponents('SET-1'), hasLength(2));

    await s.saveSetComponents('SET-1', [
      (productId: 'P2', quantityThousandths: 3000),
    ]);
    final rows = await s.setComponents('SET-1');
    expect(rows.single.componentProductId, 'P2');
    expect(rows.single.quantityThousandths, 3000);
  });

  group('filters', () {
    setUp(() async {
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P1',
              code: 'A-1',
              name: 'مفك',
              sellingPricePiasters: 100,
              brand: const Value('شركة أ'),
              category: const Value('أدوات'),
              model: const Value('M1'),
              manufacturer: const Value('المصنّع أ'),
            ),
          );
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'P2',
              code: 'B-2',
              name: 'مفتاح',
              sellingPricePiasters: 200,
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
      await db.into(db.localSuppliers).insert(
            LocalSuppliersCompanion.insert(
              id: 'S1',
              name: const Value('المورد الأول'),
            ),
          );
    });

    test('search applies each filter and combines them', () async {
      final s = service();
      expect(
        (await s.search('', filter: const ProductFilter(brand: 'شركة أ')))
            .map((p) => p.id),
        ['P1'],
      );
      expect(
        (await s.search('', filter: const ProductFilter(category: 'سباكة')))
            .map((p) => p.id),
        ['P2'],
      );
      expect(
        (await s.search('', filter: const ProductFilter(model: 'M2')))
            .map((p) => p.id),
        ['P2'],
      );
      expect(
        (await s.search('', filter: const ProductFilter(supplierId: 'S1')))
            .map((p) => p.id),
        ['P2'],
      );
      expect(
        await s.search('', filter: const ProductFilter(supplierId: 'S9')),
        isEmpty,
      );
      expect(
        await s.search(
          '',
          filter: const ProductFilter(brand: 'شركة أ', category: 'سباكة'),
        ),
        isEmpty,
      );
    });

    test('search also matches brand, category, model and manufacturer',
        () async {
      final s = service();
      expect((await s.search('شركة ب')).map((p) => p.id), ['P2']);
      expect((await s.search('سباكة')).map((p) => p.id), ['P2']);
      expect((await s.search('M1')).map((p) => p.id), ['P1']);
      expect((await s.search('المصنّع أ')).map((p) => p.id), ['P1']);
    });

    test('distinct options and supplier mapping come from local rows',
        () async {
      final s = service();
      expect(await s.distinctBrands(), ['شركة أ', 'شركة ب']);
      expect(await s.distinctCategories(), ['أدوات', 'سباكة']);
      expect(await s.distinctModels(), ['M1', 'M2']);
      expect((await s.suppliers()).single.id, 'S1');
      expect((await s.supplierByProduct())['P2'], 'S1');
    });

    test('ProductFilter.matches treats null as all', () {
      const filter = ProductFilter(brand: 'شركة أ');
      expect(filter.matches(brand: 'شركة أ', category: 'أدوات'), isTrue);
      expect(filter.matches(brand: 'شركة ب'), isFalse);
      expect(
        filter.matches(brand: 'شركة أ', supplierId: 'S1'),
        isTrue,
      );
      expect(
        const ProductFilter(supplierId: 'S1').matches(supplierId: 'S2'),
        isFalse,
      );
    });
  });
}
