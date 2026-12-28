import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../../products/application/product_catalog_service.dart';
import '../../products/domain/product_filter.dart';
import '../../products/presentation/product_filter_bar.dart';
import '../application/branch_transfer_service.dart';
import '../application/inventory_service.dart';
import '../application/set_conversion_service.dart';

/// Branch stock overview with counted adjustments.
class InventoryPage extends StatefulWidget {
  const InventoryPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.canInventoryOps = false,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final bool canInventoryOps;

  @override
  State<InventoryPage> createState() => _InventoryPageState();
}

enum _InventorySort { name, sellableAsc, sellableDesc }

extension on _InventorySort {
  String get label => switch (this) {
    _InventorySort.name => 'الاسم (أ - ي)',
    _InventorySort.sellableAsc => 'الوصول للبيع: الأقل أولاً',
    _InventorySort.sellableDesc => 'الوصول للبيع: الأعلى أولاً',
  };

  IconData get icon => switch (this) {
    _InventorySort.name => Icons.sort_by_alpha_rounded,
    _InventorySort.sellableAsc => Icons.arrow_downward_rounded,
    _InventorySort.sellableDesc => Icons.arrow_upward_rounded,
  };
}

class _InventoryPageState extends State<InventoryPage> {
  final _search = TextEditingController();
  late final InventoryService _service = InventoryService(db: widget.db);
  List<StockRow> _rows = const [];
  ProductFilter _filter = const ProductFilter();
  List<SupplierFilterOption> _suppliers = const [];
  List<String> _brands = const [];
  List<String> _categories = const [];
  List<String> _models = const [];
  bool _loading = true;
  _InventorySort _sort = _InventorySort.name;

  @override
  void initState() {
    super.initState();
    _load();
    _loadFilterData();
  }

  Future<void> _loadFilterData() async {
    final catalog = ProductCatalogService(db: widget.db);
    final suppliers = await catalog.suppliers();
    // Filter options come from the whole catalog, not the current page:
    // otherwise choosing a value hides every other option.
    final brands = await catalog.distinctBrands();
    final categories = await catalog.distinctCategories();
    final models = await catalog.distinctModels();
    if (!mounted) return;
    setState(() {
      _brands = brands;
      _categories = categories;
      _models = models;
      _suppliers = [
        for (final supplier in suppliers)
          SupplierFilterOption(
            id: supplier.id,
            name: supplier.name ?? supplier.id,
          ),
      ];
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await _service.stock(
      widget.branchId,
      query: _search.text,
      filter: _filter,
      includeCosts: widget.isOwnerDevice,
    );
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _loading = false;
    });
  }

  List<StockRow> _sortedRows() {
    final rows = [..._rows];
    switch (_sort) {
      case _InventorySort.name:
        rows.sort((a, b) => a.product.name.compareTo(b.product.name));
      case _InventorySort.sellableAsc:
        rows.sort(
          (a, b) => a.sellableThousandths.compareTo(b.sellableThousandths),
        );
      case _InventorySort.sellableDesc:
        rows.sort(
          (a, b) => b.sellableThousandths.compareTo(a.sellableThousandths),
        );
    }
    return rows;
  }

  void _clearSearchAndFilters() {
    _search.clear();
    setState(() => _filter = const ProductFilter());
    _load();
  }

  Future<void> _openSetConversion() async {
    final converted = await showDialog<bool>(
      context: context,
      builder: (_) => _SetConversionDialog(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
      ),
    );
    if (converted == true && mounted) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم تنفيذ تحويل الطقم.')));
    }
  }

  Future<void> _openBranchTransfer() async {
    final dispatched = await showDialog<bool>(
      context: context,
      builder: (_) => _BranchTransferDispatchDialog(
        db: widget.db,
        fromBranchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
      ),
    );
    if (dispatched == true && mounted) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم إرسال التحويل إلى الفرع الوجهة.')),
      );
    }
  }

  Future<void> _openTransfers() async {
    final received = await showDialog<bool>(
      context: context,
      builder: (_) => _BranchTransfersDialog(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
      ),
    );
    if (!mounted) return;
    // A receive changes this branch's stock even if the dialog is dismissed.
    await _load();
    if (received == true && mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم استلام التحويل وتحديث المخزون.')),
      );
    }
  }

  Future<void> _adjust(StockRow row) async {
    final counted = TextEditingController(
      text: (row.effectiveQuantityThousandths / 1000).toString(),
    );
    final reason = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('تسوية جرد: ${row.product.name}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'المخزون الحالي: '
                '${row.effectiveQuantityThousandths / 1000} • '
                'محجوز: ${row.effectiveReservedThousandths / 1000}',
              ),
              if (row.wacPiasters > 0)
                Text('متوسط التكلفة: ${formatEgp(row.wacPiasters)}'),
              const SizedBox(height: 12),
              TextField(
                controller: counted,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'الكمية المجرودة',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reason,
                decoration: const InputDecoration(
                  labelText: 'سبب التسوية',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('حفظ التسوية'),
          ),
        ],
      ),
    );
    if (saved != true || !mounted) {
      counted.dispose();
      reason.dispose();
      return;
    }
    try {
      final result = await _service.adjust(
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        productId: row.product.id,
        countedQtyThousandths:
            ((double.tryParse(counted.text.trim()) ?? 0) * 1000).round(),
        reason: reason.text,
        clientCreatedAt: DateTime.now().toUtc(),
        isOwnerDevice: widget.isOwnerDevice,
        canInventoryOps: widget.canInventoryOps,
        unitCostPiasters: row.wacPiasters,
      );
      if (!mounted) return;
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تمت التسوية: الفرق ${result.deltaQtyThousandths / 1000}',
          ),
        ),
      );
    } on Failure catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      counted.dispose();
      reason.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final rows = _sortedRows();
    final stats = _InventoryStats.from(rows);
    final hasActiveQuery = _filter.isActive || _search.text.trim().isNotEmpty;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: _InventoryHeader(stats: stats),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) {
                    setState(() {});
                    _load();
                  },
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'بحث بالاسم أو الكود',
                    suffixIcon: _search.text.isEmpty
                        ? null
                        : IconButton(
                            tooltip: 'مسح البحث',
                            icon: const Icon(Icons.close_rounded),
                            onPressed: () {
                              _search.clear();
                              setState(() {});
                              _load();
                            },
                          ),
                    filled: true,
                    fillColor: theme.colorScheme.surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: theme.colorScheme.outlineVariant.withValues(
                          alpha: 0.9,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              OutlinedButton.icon(
                onPressed: _openSetConversion,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('تحويل طقم'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _openBranchTransfer,
                icon: const Icon(Icons.alt_route),
                label: const Text('تحويل بين الفروع'),
              ),
              const SizedBox(width: 8),
              OutlinedButton.icon(
                onPressed: _openTransfers,
                icon: const Icon(Icons.receipt_long_outlined),
                label: const Text('التحويلات'),
              ),
              const SizedBox(width: 8),
              IconButton(
                tooltip: 'تحديث',
                icon: const Icon(Icons.refresh),
                onPressed: _load,
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: ProductFilterBar(
            value: _filter,
            brands: _brands,
            categories: _categories,
            models: _models,
            suppliers: _suppliers,
            showSupplier: widget.isOwnerDevice,
            onChanged: (next) {
              setState(() => _filter = next);
              _load();
            },
          ),
        ),
        if (_filter.isActive)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: _ActiveFiltersRow(
              filter: _filter,
              supplierName: _filter.supplierId == null
                  ? null
                  : _supplierName(_filter.supplierId!),
              onChanged: (next) {
                setState(() => _filter = next);
                _load();
              },
              onClearAll: _clearSearchAndFilters,
            ),
          ),
        if (!widget.canInventoryOps)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'عرض فقط: تسوية المخزون تتطلب صلاحية إدارة المخزون.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: _ResultsBar(
            count: rows.length,
            sort: _sort,
            onSortChanged: (value) => setState(() => _sort = value),
            hasActiveQuery: hasActiveQuery,
            onClearQuery: _clearSearchAndFilters,
          ),
        ),
        Expanded(
          child: _buildBody(
            context,
            rows: rows,
            canAdjust: widget.canInventoryOps,
          ),
        ),
      ],
    );
  }

  String _supplierName(String id) {
    for (final supplier in _suppliers) {
      if (supplier.id == id) return supplier.name;
    }
    return id;
  }

  Widget _buildBody(
    BuildContext context, {
    required List<StockRow> rows,
    required bool canAdjust,
  }) {
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (rows.isEmpty) {
      final hasActiveQuery = _filter.isActive || _search.text.trim().isNotEmpty;
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 72,
                  height: 72,
                  decoration: BoxDecoration(
                    color: Theme.of(context)
                        .colorScheme
                        .surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    hasActiveQuery
                        ? Icons.search_off_rounded
                        : Icons.inventory_2_outlined,
                    size: 34,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  hasActiveQuery
                      ? 'لا توجد منتجات مطابقة.'
                      : 'لا توجد منتجات بعد.',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (hasActiveQuery)
                  OutlinedButton.icon(
                    onPressed: _clearSearchAndFilters,
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    label: const Text('مسح البحث والفلاتر'),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      itemCount: rows.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final row = rows[index];
        return ListTile(
          leading: Icon(
            row.belowMinStock
                ? Icons.warning_amber_outlined
                : Icons.inventory_2_outlined,
            color: row.belowMinStock ? Colors.orange : null,
          ),
          title: Text(row.product.name),
          subtitle: Text(
            '${row.product.code} • '
            'متاح ${row.sellableThousandths / 1000}'
            '${row.effectiveReservedThousandths > 0 ? ' • محجوز ${row.effectiveReservedThousandths / 1000}' : ''}'
            '${row.product.minStockThousandths > 0 ? ' • حد أدنى ${row.product.minStockThousandths / 1000}' : ''}',
          ),
          trailing: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                '${row.effectiveQuantityThousandths / 1000}',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              if (canAdjust)
                IconButton(
                  tooltip: 'تسوية جرد',
                  icon: const Icon(Icons.fact_check_outlined),
                  onPressed: () => _adjust(row),
                ),
            ],
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Helper widgets: stats header, active filter chips, results bar
// ---------------------------------------------------------------------------

class _InventoryStats {
  const _InventoryStats({
    required this.total,
    required this.belowMin,
    required this.outOfStock,
  });

  factory _InventoryStats.from(List<StockRow> rows) {
    var belowMin = 0;
    var outOfStock = 0;
    for (final row in rows) {
      if (row.belowMinStock) belowMin++;
      if (row.sellableThousandths <= 0) outOfStock++;
    }
    return _InventoryStats(
      total: rows.length,
      belowMin: belowMin,
      outOfStock: outOfStock,
    );
  }

  final int total;
  final int belowMin;
  final int outOfStock;
}

class _InventoryHeader extends StatelessWidget {
  const _InventoryHeader({required this.stats});

  final _InventoryStats stats;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(18),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [scheme.primary, const Color(0xFF0A5C4B)],
        ),
      ),
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: Colors.white.withValues(alpha: 0.16),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: Colors.white.withValues(alpha: 0.22),
                  ),
                ),
                child: const Icon(
                  Icons.inventory_2_rounded,
                  color: Colors.white,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'نظرة عامة على المخزون',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'المخزون الفعلي، المحجوز، والحد الأدنى',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.82),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _HeroStatPill(
                label: 'المنتجات: ${stats.total}',
                icon: Icons.inventory_2_outlined,
              ),
              _HeroStatPill(
                label: 'تحت الحد الأدنى: ${stats.belowMin}',
                icon: Icons.warning_amber_rounded,
                highlight: stats.belowMin > 0,
              ),
              _HeroStatPill(
                label: 'غير متوفر: ${stats.outOfStock}',
                icon: Icons.remove_circle_outline,
                highlight: stats.outOfStock > 0,
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _HeroStatPill extends StatelessWidget {
  const _HeroStatPill({
    required this.label,
    required this.icon,
    this.highlight = false,
  });

  final String label;
  final IconData icon;
  final bool highlight;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final color = highlight ? const Color(0xFFFDE68A) : Colors.white;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 14, color: color),
          const SizedBox(width: 5),
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

class _ActiveFiltersRow extends StatelessWidget {
  const _ActiveFiltersRow({
    required this.filter,
    required this.supplierName,
    required this.onChanged,
    required this.onClearAll,
  });

  final ProductFilter filter;
  final String? supplierName;
  final ValueChanged<ProductFilter> onChanged;
  final VoidCallback onClearAll;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Wrap(
      spacing: 8,
      runSpacing: 6,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (filter.brand != null)
          _ActiveFilterChip(
            label: 'الشركة: ${filter.brand}',
            onRemoved: () => onChanged(filter.withBrand(null)),
          ),
        if (filter.supplierId != null)
          _ActiveFilterChip(
            label: 'المورد: ${supplierName ?? filter.supplierId}',
            onRemoved: () => onChanged(filter.withSupplier(null)),
          ),
        if (filter.category != null)
          _ActiveFilterChip(
            label: 'التصنيف: ${filter.category}',
            onRemoved: () => onChanged(filter.withCategory(null)),
          ),
        if (filter.model != null)
          _ActiveFilterChip(
            label: 'الموديل: ${filter.model}',
            onRemoved: () => onChanged(filter.withModel(null)),
          ),
        TextButton.icon(
          onPressed: onClearAll,
          style: TextButton.styleFrom(
            foregroundColor: scheme.primary,
            visualDensity: VisualDensity.compact,
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            minimumSize: const Size(0, 32),
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
          ),
          icon: const Icon(Icons.filter_alt_off_rounded, size: 17),
          label: const Text('مسح الفلاتر'),
        ),
      ],
    );
  }
}

class _ActiveFilterChip extends StatelessWidget {
  const _ActiveFilterChip({required this.label, required this.onRemoved});

  final String label;
  final VoidCallback onRemoved;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsetsDirectional.only(start: 10, end: 2),
      decoration: BoxDecoration(
        color: scheme.primary.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: scheme.primary.withValues(alpha: 0.25)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Flexible(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.primary,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
          IconButton(
            tooltip: 'إزالة الفلتر',
            onPressed: onRemoved,
            visualDensity: VisualDensity.compact,
            padding: EdgeInsets.zero,
            constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
            iconSize: 16,
            color: scheme.primary,
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
    );
  }
}

class _ResultsBar extends StatelessWidget {
  const _ResultsBar({
    required this.count,
    required this.sort,
    required this.onSortChanged,
    required this.hasActiveQuery,
    required this.onClearQuery,
  });

  final int count;
  final _InventorySort sort;
  final ValueChanged<_InventorySort> onSortChanged;
  final bool hasActiveQuery;
  final VoidCallback onClearQuery;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Row(
      children: [
        Icon(Icons.list_alt_rounded, size: 18, color: scheme.primary),
        const SizedBox(width: 6),
        Text(
          'النتائج: $count',
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w700,
          ),
        ),
        if (hasActiveQuery) ...[
          const SizedBox(width: 6),
          IconButton(
            tooltip: 'مسح البحث والفلاتر',
            onPressed: onClearQuery,
            visualDensity: VisualDensity.compact,
            iconSize: 18,
            icon: const Icon(Icons.filter_alt_off_outlined),
          ),
        ],
        const Spacer(),
        PopupMenuButton<_InventorySort>(
          tooltip: 'ترتيب النتائج',
          initialValue: sort,
          onSelected: onSortChanged,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          itemBuilder: (context) => [
            for (final option in _InventorySort.values)
              PopupMenuItem<_InventorySort>(
                value: option,
                child: Row(
                  children: [
                    Icon(
                      option.icon,
                      size: 18,
                      color: option == sort
                          ? scheme.primary
                          : scheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        option.label,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: option == sort
                              ? FontWeight.w700
                              : FontWeight.w500,
                          color: option == sort ? scheme.primary : null,
                        ),
                      ),
                    ),
                    if (option == sort)
                      Icon(
                        Icons.check_rounded,
                        size: 18,
                        color: scheme.primary,
                      ),
                  ],
                ),
              ),
          ],
          child: Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
            decoration: BoxDecoration(
              color: scheme.surface,
              borderRadius: BorderRadius.circular(999),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.8),
              ),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                Icon(Icons.sort_rounded, size: 16, color: scheme.primary),
                const SizedBox(width: 5),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 150),
                  child: Text(
                    sort.label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
                const SizedBox(width: 2),
                Icon(
                  Icons.expand_more_rounded,
                  size: 17,
                  color: scheme.onSurfaceVariant,
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }
}

class _SetConversionDialog extends StatefulWidget {
  const _SetConversionDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;

  @override
  State<_SetConversionDialog> createState() => _SetConversionDialogState();
}

class _SetConversionDialogState extends State<_SetConversionDialog> {
  final _quantity = TextEditingController(text: '1');
  List<LocalProduct> _setProducts = const [];
  List<String> _recipe = const [];
  String? _setId;
  String _direction = 'disassembly';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadSets();
  }

  @override
  void dispose() {
    _quantity.dispose();
    super.dispose();
  }

  Future<void> _loadSets() async {
    final products = await widget.db.select(widget.db.localProducts).get();
    if (!mounted) return;
    setState(() {
      _setProducts = products.where((p) => p.isSet).toList();
      _loading = false;
    });
  }

  Future<void> _loadRecipe(String? setId) async {
    setState(() {
      _setId = setId;
      _recipe = const [];
    });
    if (setId == null) return;
    final rows = await ProductCatalogService(db: widget.db)
        .setComponents(setId);
    final products = await widget.db.select(widget.db.localProducts).get();
    final names = {for (final product in products) product.id: product.name};
    if (!mounted) return;
    setState(() {
      _recipe = [
        for (final row in rows)
          '${names[row.componentProductId] ?? row.componentProductId} × '
              '${row.quantityThousandths / 1000}',
      ];
    });
  }

  Future<void> _convert() async {
    final setId = _setId;
    if (setId == null) {
      setState(() => _error = 'اختر الطقم.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await SetConversionService(db: widget.db).convert(
        SetConversionRequest(
          conversionId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          conversionNumber: 'SET-${DateTime.now().millisecondsSinceEpoch}',
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          setProductId: setId,
          direction: _direction,
          quantityThousandths:
              ((double.tryParse(_quantity.text.trim()) ?? 0) * 1000).round(),
          clientCreatedAt: DateTime.now().toUtc(),
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on SetConversionException catch (error) {
      if (mounted) setState(() => _error = error.messageAr);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تجميع / تفكيك طقم'),
      content: SizedBox(
        width: 460,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  DropdownButtonFormField<String>(
                    initialValue: _setId,
                    decoration: const InputDecoration(
                      labelText: 'الطقم',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final product in _setProducts)
                        DropdownMenuItem(
                          value: product.id,
                          child: Text(product.name),
                        ),
                    ],
                    onChanged: _loadRecipe,
                  ),
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: _direction,
                    decoration: const InputDecoration(
                      labelText: 'الاتجاه',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(
                        value: 'disassembly',
                        child: Text('تفكيك الطقم إلى مكونات'),
                      ),
                      DropdownMenuItem(
                        value: 'assembly',
                        child: Text('تجميع الطقم من المكونات'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _direction = value ?? 'disassembly'),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _quantity,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'الكمية (عدد الأطقم)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  if (_recipe.isNotEmpty) ...[
                    const Text(
                      'المكونات:',
                      style: TextStyle(fontWeight: FontWeight.bold),
                    ),
                    for (final line in _recipe) Text(line),
                  ] else if (_setId != null)
                    const Text('لا توجد مكونات معرفة لهذا الطقم.'),
                  if (_error != null) ...[
                    const SizedBox(height: 8),
                    Text(
                      _error!,
                      style: TextStyle(
                        color: Theme.of(context).colorScheme.error,
                      ),
                    ),
                  ],
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _convert,
          child: const Text('تنفيذ'),
        ),
      ],
    );
  }
}

class _TransferLineDraft {
  final String productId;
  final String productName;
  final TextEditingController quantity;

  _TransferLineDraft({
    required this.productId,
    required this.productName,
    String quantity = '1',
  }) : quantity = TextEditingController(text: quantity);

  void dispose() {
    quantity.dispose();
  }
}

/// Dispatch a stock transfer to another branch: destination + product lines.
class _BranchTransferDispatchDialog extends StatefulWidget {
  const _BranchTransferDispatchDialog({
    required this.db,
    required this.fromBranchId,
    required this.employeeId,
    required this.isOwnerDevice,
  });

  final Phase1Database db;
  final String fromBranchId;
  final String employeeId;
  final bool isOwnerDevice;

  @override
  State<_BranchTransferDispatchDialog> createState() =>
      _BranchTransferDispatchDialogState();
}

class _BranchTransferDispatchDialogState
    extends State<_BranchTransferDispatchDialog> {
  late final BranchTransferService _service = BranchTransferService(
    db: widget.db,
  );
  final _productSearch = TextEditingController();
  List<LocalBranche> _branches = const [];
  List<LocalProduct> _products = const [];
  final List<_TransferLineDraft> _lines = [];
  String? _toBranchId;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadOptions();
  }

  @override
  void dispose() {
    _productSearch.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final branches = await widget.db.select(widget.db.localBranches).get();
    final products = await widget.db.select(widget.db.localProducts).get();
    if (!mounted) return;
    setState(() {
      _branches = branches
          .where((branch) => branch.id != widget.fromBranchId)
          .toList();
      _products = products;
    });
  }

  Future<void> _dispatch() async {
    final toBranchId = _toBranchId;
    if (toBranchId == null) {
      setState(() => _error = 'اختر الفرع الوجهة.');
      return;
    }
    if (_lines.isEmpty) {
      setState(() => _error = 'أضف صنفاً واحداً على الأقل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.dispatch(
        BranchTransferDispatchRequest(
          transferId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          transferNumber: 'TRF-${DateTime.now().millisecondsSinceEpoch}',
          fromBranchId: widget.fromBranchId,
          toBranchId: toBranchId,
          employeeId: widget.employeeId,
          lines: [
            for (final line in _lines)
              BranchTransferLineInput(
                productId: line.productId,
                quantityThousandths:
                    ((double.tryParse(line.quantity.text.trim()) ?? 0) * 1000)
                        .round(),
              ),
          ],
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (mounted) Navigator.of(context).pop(true);
    } on Failure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final query = _productSearch.text.trim();
    final matches = query.isEmpty
        ? const <LocalProduct>[]
        : _products
              .where((p) => p.name.contains(query) || p.code.contains(query))
              .take(6)
              .toList();
    return AlertDialog(
      title: const Text('تحويل مخزون بين الفروع'),
      content: SizedBox(
        width: 560,
        height: 460,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _toBranchId,
              decoration: const InputDecoration(
                labelText: 'الفرع الوجهة',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: [
                for (final branch in _branches)
                  DropdownMenuItem(
                    value: branch.id,
                    child: Text('${branch.code} - ${branch.name}'),
                  ),
              ],
              onChanged: (value) => setState(() => _toBranchId = value),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _productSearch,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'أضف صنفاً (بحث بالاسم أو الكود)',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            if (matches.isNotEmpty)
              Container(
                constraints: const BoxConstraints(maxHeight: 120),
                child: ListView(
                  shrinkWrap: true,
                  children: [
                    for (final product in matches)
                      ListTile(
                        dense: true,
                        title: Text(product.name),
                        subtitle: Text(product.code),
                        onTap: () => setState(() {
                          _lines.add(
                            _TransferLineDraft(
                              productId: product.id,
                              productName: product.name,
                            ),
                          );
                          _productSearch.clear();
                        }),
                      ),
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Expanded(
              child: _lines.isEmpty
                  ? const Center(child: Text('لا توجد أصناف بعد.'))
                  : ListView(
                      children: [
                        for (var i = 0; i < _lines.length; i++)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              children: [
                                Expanded(child: Text(_lines[i].productName)),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 100,
                                  child: TextField(
                                    controller: _lines[i].quantity,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText: 'الكمية',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                  ),
                                ),
                                IconButton(
                                  icon: const Icon(Icons.delete_outline),
                                  onPressed: () => setState(() {
                                    _lines.removeAt(i).dispose();
                                  }),
                                ),
                              ],
                            ),
                          ),
                      ],
                    ),
            ),
            if (_error != null)
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _dispatch,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('إرسال التحويل'),
        ),
      ],
    );
  }
}

/// Lists transfers touching this branch and receives incoming ones.
class _BranchTransfersDialog extends StatefulWidget {
  const _BranchTransfersDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;

  @override
  State<_BranchTransfersDialog> createState() => _BranchTransfersDialogState();
}

class _BranchTransfersDialogState extends State<_BranchTransfersDialog> {
  late final BranchTransferService _service = BranchTransferService(
    db: widget.db,
  );
  List<BranchTransferView> _transfers = const [];
  Map<String, String> _branchNames = const {};
  bool _loading = true;
  bool _busy = false;
  bool _changed = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final transfers = await _service.listTransfers(branchId: widget.branchId);
    final branches = await widget.db.select(widget.db.localBranches).get();
    if (!mounted) return;
    setState(() {
      _transfers = transfers;
      _branchNames = {
        for (final branch in branches)
          branch.id: '${branch.code} - ${branch.name}',
      };
      _loading = false;
    });
  }

  Future<void> _receive(BranchTransferView view) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.receive(
        BranchTransferReceiveRequest(
          transferId: view.transferId,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          clientReceivedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      _changed = true;
      await _load();
    } on Failure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _branchName(String? id) => id == null ? '' : (_branchNames[id] ?? id);

  Widget _tile(BranchTransferView view) {
    final transfer = view.transfer;
    final isIncoming = transfer.toBranchId == widget.branchId;
    final canReceive = isIncoming && view.isInTransit;
    final theme = Theme.of(context);
    return ListTile(
      leading: Icon(
        isIncoming ? Icons.call_received : Icons.call_made,
        color: view.isInTransit
            ? theme.colorScheme.primary
            : theme.colorScheme.outline,
      ),
      title: Text(
        '${transfer.transferNumber ?? transfer.id} • '
        '${_branchName(transfer.fromBranchId)} ← '
        '${_branchName(transfer.toBranchId)}',
      ),
      subtitle: Text(
        '${transfer.createdAt?.toString().split('.').first ?? ''} • '
        '${view.items.length} صنف • '
        '${view.totalQuantityThousandths / 1000} قطعة'
        '${view.totalCostPiasters > 0 ? ' • ${formatEgp(view.totalCostPiasters)}' : ''}',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            view.isInTransit ? 'قيد التحويل' : 'تم الاستلام',
            style: theme.textTheme.bodySmall,
          ),
          if (canReceive) ...[
            const SizedBox(width: 8),
            ElevatedButton(
              onPressed: _busy ? null : () => _receive(view),
              child: const Text('استلام'),
            ),
          ],
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final incoming = [
      for (final view in _transfers)
        if (view.transfer.toBranchId == widget.branchId) view,
    ];
    final outgoing = [
      for (final view in _transfers)
        if (view.transfer.fromBranchId == widget.branchId) view,
    ];
    return AlertDialog(
      title: const Text('تحويلات المخزون بين الفروع'),
      content: SizedBox(
        width: 640,
        height: 460,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _transfers.isEmpty
            ? const Center(child: Text('لا توجد تحويلات لهذا الفرع.'))
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: ListView(
                      children: [
                        if (incoming.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'واردة إلى فرعك',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          for (final view in incoming) _tile(view),
                        ],
                        if (outgoing.isNotEmpty) ...[
                          const Padding(
                            padding: EdgeInsets.symmetric(vertical: 4),
                            child: Text(
                              'صادرة من فرعك',
                              style: TextStyle(fontWeight: FontWeight.bold),
                            ),
                          ),
                          for (final view in outgoing) _tile(view),
                        ],
                      ],
                    ),
                  ),
                  if (_error != null)
                    Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(_changed),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}
