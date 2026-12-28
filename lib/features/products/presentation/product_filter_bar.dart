import 'package:material_ui/material_ui.dart';

import '../domain/product_filter.dart';

class SupplierFilterOption {
  final String id;
  final String name;

  const SupplierFilterOption({required this.id, required this.name});
}

/// Compact filter row shared by the POS catalog, inventory and products page:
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
    final filters = <Widget>[
      _textFilter(
        context,
        'الشركة / الماركة',
        value.brand,
        brands,
        value.withBrand,
      ),
      if (showSupplier)
        _supplierFilter(context, value.supplierId, [
          for (final supplier in suppliers)
            (id: supplier.id, name: supplier.name),
        ], value.withSupplier),
      _textFilter(
        context,
        'التصنيف',
        value.category,
        categories,
        value.withCategory,
      ),
      _textFilter(context, 'الموديل', value.model, models, value.withModel),
    ];

    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 8.0;
        final width = constraints.maxWidth;
        final count = filters.length;
        final columns = width.isFinite
            ? (width / 170).floor().clamp(1, count)
            : 1;
        final itemWidth = width.isFinite
            ? (width - spacing * (columns - 1)) / columns
            : 190.0;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final filter in filters)
              SizedBox(width: itemWidth, child: filter),
          ],
        );
      },
    );
  }

  Widget _textFilter(
    BuildContext context,
    String label,
    String? selected,
    List<String> options,
    ProductFilter Function(String?) apply,
  ) {
    final safeSelected = selected != null && options.contains(selected)
        ? selected
        : null;
    return _FilterDropdown(
      label: label,
      selected: safeSelected,
      items: [
        const DropdownMenuItem<String>(
          value: null,
          child: Text('الكل', overflow: TextOverflow.ellipsis),
        ),
        for (final option in options)
          DropdownMenuItem<String>(
            value: option,
            child: Text(option, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (next) => onChanged(apply(next)),
    );
  }

  Widget _supplierFilter(
    BuildContext context,
    String? selected,
    List<({String id, String name})> options,
    ProductFilter Function(String?) apply,
  ) {
    final safeSelected =
        selected != null && options.any((option) => option.id == selected)
        ? selected
        : null;
    return _FilterDropdown(
      label: 'المورد',
      selected: safeSelected,
      items: [
        const DropdownMenuItem<String>(
          value: null,
          child: Text('الكل', overflow: TextOverflow.ellipsis),
        ),
        for (final option in options)
          DropdownMenuItem<String>(
            value: option.id,
            child: Text(option.name, overflow: TextOverflow.ellipsis),
          ),
      ],
      onChanged: (next) => onChanged(apply(next)),
    );
  }
}

class _FilterDropdown extends StatelessWidget {
  const _FilterDropdown({
    required this.label,
    required this.selected,
    required this.items,
    required this.onChanged,
  });

  final String label;
  final String? selected;
  final List<DropdownMenuItem<String>> items;
  final ValueChanged<String?> onChanged;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    final active = selected != null;
    final borderColor = active
        ? scheme.primary
        : scheme.outlineVariant.withValues(alpha: 0.9);
    final radius = BorderRadius.circular(12);
    return InputDecorator(
      decoration: InputDecoration(
        labelText: label,
        isDense: true,
        filled: true,
        fillColor: active
            ? scheme.primary.withValues(alpha: 0.06)
            : scheme.surface,
        contentPadding: const EdgeInsetsDirectional.fromSTEB(12, 10, 8, 10),
        enabledBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: borderColor, width: active ? 1.4 : 1),
        ),
        border: OutlineInputBorder(borderRadius: radius),
        focusedBorder: OutlineInputBorder(
          borderRadius: radius,
          borderSide: BorderSide(color: scheme.primary, width: 1.6),
        ),
        labelStyle: TextStyle(
          color: active ? scheme.primary : scheme.onSurfaceVariant,
          fontWeight: active ? FontWeight.w700 : FontWeight.w500,
        ),
      ),
      child: DropdownButtonHideUnderline(
        child: DropdownButton<String>(
          value: selected,
          isDense: true,
          isExpanded: true,
          icon: const Icon(Icons.expand_more_rounded, size: 20),
          borderRadius: BorderRadius.circular(12),
          style: Theme.of(context).textTheme.bodyMedium,
          items: items,
          onChanged: onChanged,
        ),
      ),
    );
  }
}
