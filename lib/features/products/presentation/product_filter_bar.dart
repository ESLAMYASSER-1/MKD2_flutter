import 'package:material_ui/material_ui.dart';

import '../domain/product_filter.dart';

class SupplierFilterOption {
  final String id;
  final String name;

  const SupplierFilterOption({required this.id, required this.name});
}

/// Compact filter row shared by the POS catalog and the products page:
/// company/brand, supplier, category and model.
class ProductFilterBar extends StatelessWidget {
  const ProductFilterBar({
    super.key,
    required this.value,
    required this.onChanged,
    this.brands = const [],
    this.categories = const [],
    this.models = const [],
    this.suppliers = const [],
    this.showSupplier = true,
  });

  final ProductFilter value;
  final ValueChanged<ProductFilter> onChanged;
  final List<String> brands;
  final List<String> categories;
  final List<String> models;
  final List<SupplierFilterOption> suppliers;
  final bool showSupplier;

  @override
  Widget build(BuildContext context) {
    return Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _textFilter('الشركة / الماركة', value.brand, brands, value.withBrand),
        if (showSupplier)
          _supplierFilter(
            value.supplierId,
            [
              for (final supplier in suppliers)
                (id: supplier.id, name: supplier.name),
            ],
            value.withSupplier,
          ),
        _textFilter('التصنيف', value.category, categories, value.withCategory),
        _textFilter('الموديل', value.model, models, value.withModel),
      ],
    );
  }

  Widget _textFilter(
    String label,
    String? selected,
    List<String> options,
    ProductFilter Function(String?) apply,
  ) {
    return SizedBox(
      width: 190,
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: label,
          isDense: true,
          border: const OutlineInputBorder(),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selected,
            isDense: true,
            isExpanded: true,
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('الكل'),
              ),
              for (final option in options)
                DropdownMenuItem<String>(
                  value: option,
                  child: Text(option, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (next) => onChanged(apply(next)),
          ),
        ),
      ),
    );
  }

  Widget _supplierFilter(
    String? selected,
    List<({String id, String name})> options,
    ProductFilter Function(String?) apply,
  ) {
    return SizedBox(
      width: 190,
      child: InputDecorator(
        decoration: const InputDecoration(
          labelText: 'المورد',
          isDense: true,
          border: OutlineInputBorder(),
        ),
        child: DropdownButtonHideUnderline(
          child: DropdownButton<String>(
            value: selected,
            isDense: true,
            isExpanded: true,
            items: [
              const DropdownMenuItem<String>(
                value: null,
                child: Text('الكل'),
              ),
              for (final option in options)
                DropdownMenuItem<String>(
                  value: option.id,
                  child: Text(option.name, overflow: TextOverflow.ellipsis),
                ),
            ],
            onChanged: (next) => onChanged(apply(next)),
          ),
        ),
      ),
    );
  }
}
