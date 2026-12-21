/// Selected catalog filters. A null field means "all".
class ProductFilter {
  final String? brand;
  final String? category;
  final String? model;
  final String? supplierId;

  const ProductFilter({
    this.brand,
    this.category,
    this.model,
    this.supplierId,
  });

  bool get isActive =>
      brand != null || category != null || model != null || supplierId != null;

  /// Matches a product's own fields plus its (cost-row) supplier id.
  bool matches({
    String? brand,
    String? category,
    String? model,
    String? supplierId,
  }) {
    bool same(String? selected, String? value) =>
        selected == null || selected == value;
    return same(this.brand, brand) &&
        same(this.category, category) &&
        same(this.model, model) &&
        same(this.supplierId, supplierId);
  }

  ProductFilter withBrand(String? brand) => ProductFilter(
        brand: brand,
        category: category,
        model: model,
        supplierId: supplierId,
      );

  ProductFilter withCategory(String? category) => ProductFilter(
        brand: brand,
        category: category,
        model: model,
        supplierId: supplierId,
      );

  ProductFilter withModel(String? model) => ProductFilter(
        brand: brand,
        category: category,
        model: model,
        supplierId: supplierId,
      );

  ProductFilter withSupplier(String? supplierId) => ProductFilter(
        brand: brand,
        category: category,
        model: model,
        supplierId: supplierId,
      );
}
