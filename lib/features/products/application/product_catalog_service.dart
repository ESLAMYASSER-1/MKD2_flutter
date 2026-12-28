import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../../data/remote/remote_gateway.dart';
import '../domain/product_filter.dart';

/// Editable catalog values for one product.
///
/// [id] is null for a new product and set when editing an existing row.
class ProductDraft {
  final String? id;
  final String code;
  final String name;
  final String category;
  final String unit;
  final int sellingPricePiasters;
  final int contractorPricePiasters;
  final bool isSet;
  final String? brand;
  final String? manufacturer;
  final String? description;
  final String? color;
  final String? size;
  final String? model;
  final int defaultWarrantyMonths;
  final int minStockThousandths;
  final bool isActive;
  final int defaultPurchasePricePiasters;

  const ProductDraft({
    this.id,
    required this.code,
    required this.name,
    this.category = 'عام',
    this.unit = 'قطعة',
    required this.sellingPricePiasters,
    this.contractorPricePiasters = 0,
    this.isSet = false,
    this.brand,
    this.manufacturer,
    this.description,
    this.color,
    this.size,
    this.model,
    this.defaultWarrantyMonths = 0,
    this.minStockThousandths = 0,
    this.isActive = true,
    this.defaultPurchasePricePiasters = 0,
  });

  factory ProductDraft.fromProduct(LocalProduct product) => ProductDraft(
        id: product.id,
        code: product.code,
        name: product.name,
        category: product.category,
        unit: product.unit,
        sellingPricePiasters: product.sellingPricePiasters,
        contractorPricePiasters: product.contractorPricePiasters,
        isSet: product.isSet,
        brand: product.brand,
        manufacturer: product.manufacturer,
        description: product.description,
        color: product.color,
        size: product.size,
        model: product.model,
        defaultWarrantyMonths: product.defaultWarrantyMonths,
        minStockThousandths: product.minStockThousandths,
        isActive: product.isActive,
      );
}

/// Product add/edit from the POS PC.
///
/// Only the Owner may change the catalog and only while online: the change goes
/// through the `rpc_upsert_product` RPC (which validates the unique code and
/// writes `price_history`). The local row is refreshed from the RPC response so
/// the catalog reflects the change immediately.
class ProductCatalogService {
  final Phase1Database db;
  final RemoteRpcGateway? rpc;
  final String Function() newId;

  ProductCatalogService({
    required this.db,
    this.rpc,
    String Function()? newId,
  }) : newId = newId ?? (() => const Uuid().v4());

  /// Owner and an online RPC available.
  bool canManage({required bool isOwner}) => isOwner && rpc != null;

  Future<LocalProduct> save(
    ProductDraft draft, {
    required bool isOwner,
  }) async {
    if (!isOwner) {
      throw const PermissionFailure(
        'إضافة أو تعديل المنتجات متاح للمالك فقط.',
      );
    }
    final gateway = rpc;
    if (gateway == null) {
      throw const OfflineFailure(
        'إضافة أو تعديل المنتجات يتطلب الاتصال بالإنترنت.',
      );
    }
    _validate(draft);
    await _ensureCodeAvailable(draft);

    final id = draft.id ?? newId();
    Object? response;
    try {
      response = await gateway.call('rpc_upsert_product', {
        'p_product_id': id,
        'p_code': draft.code.trim(),
        'p_name': draft.name.trim(),
        'p_category': draft.category.trim().isEmpty ? 'عام' : draft.category.trim(),
        'p_unit': draft.unit.trim().isEmpty ? 'قطعة' : draft.unit.trim(),
        'p_selling_price_piasters': draft.sellingPricePiasters,
        'p_contractor_price_piasters': draft.contractorPricePiasters,
        'p_is_set': draft.isSet,
        'p_brand': _emptyToNull(draft.brand),
        'p_manufacturer': _emptyToNull(draft.manufacturer),
        'p_description': _emptyToNull(draft.description),
        'p_color': _emptyToNull(draft.color),
        'p_size': _emptyToNull(draft.size),
        'p_model': _emptyToNull(draft.model),
        'p_default_warranty_months': draft.defaultWarrantyMonths,
        'p_min_stock': draft.minStockThousandths / 1000,
        'p_is_active': draft.isActive,
        'p_default_purchase_price_piasters':
            draft.defaultPurchasePricePiasters,
      });
    } on RemoteException catch (error) {
      if (error.transient) {
        throw OfflineFailure(
          'تعذر الاتصال بالخادم. إضافة أو تعديل المنتجات يتطلب الاتصال بالإنترنت.',
          error,
        );
      }
      if (error.code == '23505') {
        throw ValidationFailure('كود المنتج مستخدم بالفعل.', cause: error);
      }
      throw ValidationFailure(error.message, cause: error);
    }

    final row = _firstRow(response);
    final savedId = (row?['id'] as String?) ?? id;
    return _saveLocally(id: savedId, draft: draft, row: row);
  }

  /// Local catalog search used by the products page.
  Future<List<LocalProduct>> search(
    String query, {
    int limit = 300,
    ProductFilter filter = const ProductFilter(),
  }) async {
    final select = db.select(db.localProducts)
      ..orderBy([(t) => OrderingTerm.asc(t.name)])
      ..limit(limit);
    final table = db.localProducts;
    Expression<bool>? predicate;
    void add(Expression<bool> expression) {
      predicate = predicate == null ? expression : predicate! & expression;
    }

    final trimmed = query.trim();
    if (trimmed.isNotEmpty) {
      add(
        table.name.contains(trimmed) |
            table.code.contains(trimmed) |
            table.brand.contains(trimmed) |
            table.category.contains(trimmed) |
            table.model.contains(trimmed) |
            table.manufacturer.contains(trimmed),
      );
    }
    if (filter.brand != null) {
      add(table.brand.equals(filter.brand!));
    }
    if (filter.category != null) {
      add(table.category.equals(filter.category!));
    }
    if (filter.model != null) {
      add(table.model.equals(filter.model!));
    }
    if (filter.supplierId != null) {
      final productIds = await (db.select(db.localProductCosts)
            ..where((t) => t.defaultSupplierId.equals(filter.supplierId!)))
          .get()
          .then((rows) => rows.map((row) => row.productId).toList());
      if (productIds.isEmpty) return const [];
      add(table.id.isIn(productIds));
    }
    if (predicate != null) {
      select.where((_) => predicate!);
    }
    return select.get();
  }

  /// Distinct values for the filter dropdowns.
  Future<List<String>> distinctBrands() => _distinct('brand');

  Future<List<String>> distinctCategories() => _distinct('category');

  Future<List<String>> distinctModels() => _distinct('model');

  Future<List<String>> _distinct(String column) async {
    final rows = await db
        .customSelect(
          'select distinct $column as value from local_products '
          'where $column is not null and $column <> \'\' order by value',
        )
        .get();
    return [for (final row in rows) row.read<String>('value')];
  }

  Future<List<LocalSupplier>> suppliers() => (db.select(db.localSuppliers)
        ..orderBy([(t) => OrderingTerm.asc(t.name)]))
      .get();

  /// Supplier id per product, from the Owner/can-purchase cost rows.
  Future<Map<String, String>> supplierByProduct() async {
    final rows = await (db.select(db.localProductCosts)
          ..where((t) => t.defaultSupplierId.isNotNull()))
        .get();
    return {
      for (final row in rows) row.productId: row.defaultSupplierId!,
    };
  }

  /// Effective stock (server branch stock + unconfirmed local deltas) for the
  /// given products - the same number the inventory screen shows.
  Future<Map<String, int>> effectiveStockFor(
    String branchId,
    List<String> productIds,
  ) async {
    if (productIds.isEmpty) return const {};
    final stocks = await (db.select(db.localBranchStock)
          ..where((t) =>
              t.branchId.equals(branchId) & t.productId.isIn(productIds)))
        .get();
    final deltas = await (db.select(db.localStockDeltas)
          ..where((t) =>
              t.branchId.equals(branchId) &
              t.productId.isIn(productIds) &
              t.confirmed.equals(false)))
        .get();
    final result = {for (final id in productIds) id: 0};
    for (final stock in stocks) {
      result.update(
        stock.productId,
        (value) => value + stock.serverQuantityThousandths,
      );
    }
    for (final delta in deltas) {
      result.update(
        delta.productId,
        (value) => value + delta.qtyDeltaThousandths,
      );
    }
    return result;
  }

  /// Replaces the Set recipe of [setProductId] (empty list clears it).
  Future<void> saveSetComponents(
    String setProductId,
    List<({String productId, int quantityThousandths})> components,
  ) async {
    await db.transaction(() async {
      await (db.delete(db.localProductSetComponents)
            ..where((t) => t.setProductId.equals(setProductId)))
          .go();
      for (final component in components) {
        if (component.quantityThousandths <= 0) continue;
        await db.into(db.localProductSetComponents).insertOnConflictUpdate(
              LocalProductSetComponentsCompanion.insert(
                setProductId: setProductId,
                componentProductId: component.productId,
                quantityThousandths: Value(component.quantityThousandths),
                updatedAt: Value(DateTime.now().toUtc()),
              ),
            );
      }
    });
  }

  Future<List<LocalProductSetComponent>> setComponents(String setProductId) =>
      (db.select(db.localProductSetComponents)
            ..where((t) => t.setProductId.equals(setProductId)))
          .get();

  void _validate(ProductDraft draft) {
    if (draft.code.trim().isEmpty) {
      throw const ValidationFailure('كود المنتج مطلوب.');
    }
    if (draft.name.trim().isEmpty) {
      throw const ValidationFailure('اسم المنتج مطلوب.');
    }
    if (draft.sellingPricePiasters < 0 ||
        draft.contractorPricePiasters < 0 ||
        draft.defaultPurchasePricePiasters < 0) {
      throw const ValidationFailure('الأسعار لا يمكن أن تكون سالبة.');
    }
    if (draft.minStockThousandths < 0 || draft.defaultWarrantyMonths < 0) {
      throw const ValidationFailure('الحد الأدنى للمخزون والضمان لا يقل عن صفر.');
    }
  }

  Future<void> _ensureCodeAvailable(ProductDraft draft) async {
    final existing = await (db.select(db.localProducts)
          ..where((t) => t.code.equals(draft.code.trim())))
        .getSingleOrNull();
    if (existing != null && existing.id != draft.id) {
      throw const ValidationFailure('كود المنتج مستخدم بالفعل.');
    }
  }

  Future<LocalProduct> _saveLocally({
    required String id,
    required ProductDraft draft,
    Map<String, Object?>? row,
  }) async {
    await db.transaction(() async {
      await db.into(db.localProducts).insertOnConflictUpdate(
            LocalProductsCompanion.insert(
              id: id,
              code: _text(row?['code'], draft.code.trim()),
              name: _text(row?['name'], draft.name.trim()),
              sellingPricePiasters: _integer(
                row?['selling_price_piasters'],
                draft.sellingPricePiasters,
              ),
              category: Value(_text(row?['category'], draft.category)),
              unit: Value(_text(row?['unit'], draft.unit)),
              contractorPricePiasters: Value(
                _integer(
                  row?['contractor_price_piasters'],
                  draft.contractorPricePiasters,
                ),
              ),
              isSet: Value(_boolean(row?['is_set'], draft.isSet)),
              brand: Value(_nullableText(row?['brand'], draft.brand)),
              manufacturer:
                  Value(_nullableText(row?['manufacturer'], draft.manufacturer)),
              description:
                  Value(_nullableText(row?['description'], draft.description)),
              color: Value(_nullableText(row?['color'], draft.color)),
              size: Value(_nullableText(row?['size'], draft.size)),
              model: Value(_nullableText(row?['model'], draft.model)),
              defaultWarrantyMonths: Value(
                _integer(
                  row?['default_warranty_months'],
                  draft.defaultWarrantyMonths,
                ),
              ),
              minStockThousandths: Value(
                draft.minStockThousandths,
              ),
              isActive: Value(_boolean(row?['is_active'], draft.isActive)),
              syncSeq: Value(
                _integer(row?['sync_seq'], 0),
              ),
              updatedAt: Value(DateTime.now().toUtc()),
            ),
          );
      if (draft.defaultPurchasePricePiasters > 0) {
        await db.into(db.localProductCosts).insertOnConflictUpdate(
              LocalProductCostsCompanion.insert(
                productId: id,
                defaultPurchasePricePiasters: Value(
                  draft.defaultPurchasePricePiasters,
                ),
                updatedAt: Value(DateTime.now().toUtc()),
              ),
            );
      }
    });
    return (db.select(db.localProducts)..where((t) => t.id.equals(id)))
        .getSingle();
  }

  static Map<String, Object?>? _firstRow(Object? response) {
    if (response is Map) return Map<String, Object?>.from(response);
    if (response is List && response.isNotEmpty) {
      final first = response.first;
      if (first is Map) return Map<String, Object?>.from(first);
    }
    return null;
  }

  static String _text(Object? value, String fallback) =>
      value is String && value.isNotEmpty ? value : fallback;

  static String? _nullableText(Object? value, String? fallback) {
    if (value is String) return value.isEmpty ? null : value;
    final trimmed = fallback?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }

  static int _integer(Object? value, int fallback) {
    if (value is num) return value.toInt();
    return int.tryParse('${value ?? ''}') ?? fallback;
  }

  static bool _boolean(Object? value, bool fallback) =>
      value is bool ? value : fallback;

  static String? _emptyToNull(String? value) {
    final trimmed = value?.trim();
    return trimmed == null || trimmed.isEmpty ? null : trimmed;
  }
}
