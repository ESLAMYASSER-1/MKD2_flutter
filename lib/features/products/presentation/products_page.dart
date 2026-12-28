import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/theme/mkd_theme.dart';
import '../../../core/widgets/app_surface_card.dart';
import '../../../data/local/phase1_db.dart';
import '../../../data/remote/remote_gateway.dart';
import '../application/product_catalog_service.dart';
import '../domain/product_filter.dart';
import 'product_filter_bar.dart';

/// Catalog search for everyone; add/edit only for the Owner while online.
class ProductsPage extends StatefulWidget {
  const ProductsPage({
    super.key,
    required this.db,
    required this.isOwner,
    this.rpc,
    this.branchId = '',
  });

  final Phase1Database db;
  final bool isOwner;
  final RemoteRpcGateway? rpc;
  final String branchId;

  @override
  State<ProductsPage> createState() => _ProductsPageState();
}

enum _ProductSort { name, priceAsc, priceDesc, stockAsc }

extension on _ProductSort {
  String get label => switch (this) {
    _ProductSort.name => 'الاسم (أ - ي)',
    _ProductSort.priceAsc => 'السعر: الأقل أولاً',
    _ProductSort.priceDesc => 'السعر: الأعلى أولاً',
    _ProductSort.stockAsc => 'المخزون: الأقل أولاً',
  };

  IconData get icon => switch (this) {
    _ProductSort.name => Icons.sort_by_alpha_rounded,
    _ProductSort.priceAsc => Icons.arrow_upward_rounded,
    _ProductSort.priceDesc => Icons.arrow_downward_rounded,
    _ProductSort.stockAsc => Icons.inventory_2_outlined,
  };
}

class _ProductsPageState extends State<ProductsPage> {
  final _search = TextEditingController();
  late final ProductCatalogService _service = ProductCatalogService(
    db: widget.db,
    rpc: widget.rpc,
  );
  List<LocalProduct> _products = const [];
  Map<String, int> _stock = const {};
  ProductFilter _filter = const ProductFilter();
  List<String> _brands = const [];
  List<String> _categories = const [];
  List<String> _models = const [];
  List<SupplierFilterOption> _suppliers = const [];
  bool _loading = true;
  bool _refreshing = false;
  String? _error;
  int _loadToken = 0;
  _ProductSort _sort = _ProductSort.name;

  @override
  void initState() {
    super.initState();
    _load();
    _loadOptions();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final token = ++_loadToken;
    final query = _search.text;
    final filter = _filter;
    if (mounted && !_loading) {
      setState(() {
        _refreshing = true;
        _error = null;
      });
    }
    try {
      final rows = await _service.search(query, filter: filter);
      final stock = widget.branchId.isEmpty
          ? const <String, int>{}
          : await _service.effectiveStockFor(
              widget.branchId,
              rows.map((product) => product.id).toList(),
            );
      if (!mounted || token != _loadToken) return;
      setState(() {
        _products = rows;
        _stock = stock;
        _loading = false;
        _refreshing = false;
        _error = null;
      });
    } catch (error) {
      if (!mounted || token != _loadToken) return;
      setState(() {
        _loading = false;
        _refreshing = false;
        _error = error is Failure ? error.message : error.toString();
      });
    }
  }

  Future<void> _loadOptions() async {
    try {
      final brands = await _service.distinctBrands();
      final categories = await _service.distinctCategories();
      final models = await _service.distinctModels();
      final suppliers = await _service.suppliers();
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
    } catch (_) {
      // Filters stay usable with whatever options were already loaded.
    }
  }

  Future<void> _refreshAll() async {
    await Future.wait([_load(), _loadOptions()]);
  }

  int _stockFor(LocalProduct product) =>
      _stock[product.id] ?? product.stockQtyThousandths;

  List<LocalProduct> _sortedProducts() {
    final rows = [..._products];
    switch (_sort) {
      case _ProductSort.name:
        rows.sort((a, b) => a.name.compareTo(b.name));
      case _ProductSort.priceAsc:
        rows.sort(
          (a, b) => a.sellingPricePiasters.compareTo(b.sellingPricePiasters),
        );
      case _ProductSort.priceDesc:
        rows.sort(
          (a, b) => b.sellingPricePiasters.compareTo(a.sellingPricePiasters),
        );
      case _ProductSort.stockAsc:
        rows.sort((a, b) => _stockFor(a).compareTo(_stockFor(b)));
    }
    return rows;
  }

  Future<void> _openEditor([LocalProduct? product]) async {
    final saved = await showDialog<LocalProduct>(
      context: context,
      builder: (context) => _ProductEditorDialog(
        service: _service,
        isOwner: widget.isOwner,
        product: product,
      ),
    );
    if (saved != null && mounted) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(
          content: Text(
            product == null
                ? 'تمت إضافة المنتج "${saved.name}".'
                : 'تم تحديث المنتج "${saved.name}".',
          ),
        ),
      );
      await _load();
      await _loadOptions();
    }
  }

  Future<void> _openDetails(LocalProduct product) async {
    final canManage = _service.canManage(isOwner: widget.isOwner);
    final rows = <({String name, String code, int quantityThousandths})>[];
    if (product.isSet) {
      try {
        final components = await _service.setComponents(product.id);
        final catalog = components.isEmpty
            ? const <LocalProduct>[]
            : await _service.search('', limit: 5000);
        for (final row in components) {
          LocalProduct? component;
          for (final item in catalog) {
            if (item.id == row.componentProductId) {
              component = item;
              break;
            }
          }
          rows.add((
            name: component?.name ?? row.componentProductId,
            code: component?.code ?? '',
            quantityThousandths: row.quantityThousandths,
          ));
        }
      } catch (_) {
        // Details still open with the core product fields.
      }
    }
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => _ProductDetailsDialog(
        product: product,
        stockThousandths: _stockFor(product),
        isOwner: widget.isOwner,
        canManage: canManage,
        setComponents: rows,
      ),
    );
    if (action == 'edit' && canManage && mounted) {
      await _openEditor(product);
    }
  }

  void _clearSearchAndFilters() {
    _search.clear();
    setState(() => _filter = const ProductFilter());
    _load();
  }

  String _supplierName(String id) {
    for (final supplier in _suppliers) {
      if (supplier.id == id) return supplier.name;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final canManage = _service.canManage(isOwner: widget.isOwner);
    final products = _sortedProducts();
    final stats = _CatalogStats.from(products, _stockFor);
    final compact = MediaQuery.sizeOf(context).width < 680;
    final horizontal = compact ? 12.0 : 18.0;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(
            horizontal,
            compact ? 12 : 16,
            horizontal,
            8,
          ),
          child: _CatalogHeader(
            stats: stats,
            canManage: canManage,
            refreshing: _refreshing,
            onRefresh: _refreshAll,
            onCreate: () => unawaited(_openEditor()),
          ),
        ),
        Padding(
          padding: EdgeInsetsDirectional.fromSTEB(horizontal, 0, horizontal, 8),
          child: AppSurfaceCard(
            padding: EdgeInsets.all(compact ? 12 : 14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: _search,
                  textInputAction: TextInputAction.search,
                  onChanged: (_) {
                    setState(() {});
                    _load();
                  },
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'بحث بالاسم أو الكود أو الشركة',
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
                    fillColor: Theme.of(context)
                        .colorScheme
                        .surfaceContainerLow,
                    border: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                    ),
                    enabledBorder: OutlineInputBorder(
                      borderRadius: BorderRadius.circular(12),
                      borderSide: BorderSide(
                        color: Theme.of(context).colorScheme.outlineVariant
                            .withValues(alpha: 0.9),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 12),
                ProductFilterBar(
                  value: _filter,
                  brands: _brands,
                  categories: _categories,
                  models: _models,
                  suppliers: _suppliers,
                  showSupplier: widget.isOwner,
                  onChanged: (next) {
                    setState(() => _filter = next);
                    _load();
                  },
                ),
                if (_filter.isActive) ...[
                  const SizedBox(height: 10),
                  _ActiveFiltersRow(
                    filter: _filter,
                    supplierName: _filter.supplierId == null
                        ? null
                        : _supplierName(_filter.supplierId!),
                    onChanged: (next) {
                      setState(() => _filter = next);
                      _load();
                    },
                    onClearAll: () {
                      setState(() => _filter = const ProductFilter());
                      _load();
                    },
                  ),
                ],
              ],
            ),
          ),
        ),
        if (!widget.isOwner)
          _Banner(
            icon: Icons.lock_outline_rounded,
            text: 'يمكنك البحث في المنتجات فقط. الإضافة والتعديل للمالك.',
          )
        else if (!canManage)
          const _Banner(
            icon: Icons.wifi_off_rounded,
            text: 'إضافة وتعديل المنتجات يتطلب الاتصال بالإنترنت.',
          ),
        Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 8),
          child: _ResultsBar(
            count: products.length,
            refreshing: _refreshing,
            sort: _sort,
            onSortChanged: (value) => setState(() => _sort = value),
            hasActiveQuery: _filter.isActive || _search.text.trim().isNotEmpty,
            onClearQuery: _clearSearchAndFilters,
          ),
        ),
        Expanded(
          child: _buildBody(
            context,
            products: products,
            canManage: canManage,
            horizontal: horizontal,
          ),
        ),
      ],
    );
  }

  Widget _buildBody(
    BuildContext context, {
    required List<LocalProduct> products,
    required bool canManage,
    required double horizontal,
  }) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (_loading) {
      return Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const CircularProgressIndicator(),
            const SizedBox(height: 12),
            Text(
              'جارٍ تحميل المنتجات...',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ],
        ),
      );
    }
    if (_error != null && _products.isEmpty) {
      return Center(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(24),
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 460),
            child: AppSurfaceCard(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Container(
                    width: 56,
                    height: 56,
                    decoration: BoxDecoration(
                      color: scheme.error.withValues(alpha: 0.1),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.error_outline_rounded,
                      color: scheme.error,
                      size: 28,
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    'تعذر تحميل المنتجات',
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 6),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                  const SizedBox(height: 14),
                  FilledButton.icon(
                    onPressed: _refreshAll,
                    icon: const Icon(Icons.refresh_rounded),
                    label: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }
    if (products.isEmpty) {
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
                    color: scheme.surfaceContainerHighest,
                    shape: BoxShape.circle,
                  ),
                  child: Icon(
                    hasActiveQuery
                        ? Icons.search_off_rounded
                        : Icons.inventory_2_outlined,
                    size: 34,
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  hasActiveQuery
                      ? 'لا توجد منتجات مطابقة.'
                      : 'لا توجد منتجات بعد.',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 6),
                Text(
                  hasActiveQuery
                      ? 'جرّب كلمة بحث أخرى أو امسح الفلاتر لعرض الكتالوج كاملًا.'
                      : canManage
                      ? 'ابدأ بإضافة أول منتج إلى الكتالوج.'
                      : 'قم بمزامنة البيانات من الخادم لعرض المنتجات.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                if (hasActiveQuery)
                  OutlinedButton.icon(
                    onPressed: _clearSearchAndFilters,
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    label: const Text('مسح البحث والفلاتر'),
                  )
                else if (canManage)
                  FilledButton.icon(
                    onPressed: () => unawaited(_openEditor()),
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('منتج جديد'),
                  ),
              ],
            ),
          ),
        ),
      );
    }

    final list = ListView.separated(
      padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, horizontal + 8),
      itemCount: products.length,
      separatorBuilder: (context, index) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final product = products[index];
        return _ProductCard(
          product: product,
          stockThousandths: _stockFor(product),
          isOwner: widget.isOwner,
          canManage: canManage,
          onTap: () => unawaited(_openDetails(product)),
          onEdit: () => unawaited(_openEditor(product)),
        );
      },
    );
    if (_error == null) return list;
    return Column(
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(horizontal, 0, horizontal, 8),
          child: _InlineError(
            message: _error!,
            onRetry: () => unawaited(_load()),
          ),
        ),
        Expanded(child: list),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Header and stats
// ---------------------------------------------------------------------------

class _CatalogStats {
  const _CatalogStats({
    required this.total,
    required this.sets,
    required this.shortages,
    required this.inactive,
  });

  final int total;
  final int sets;
  final int shortages;
  final int inactive;

  factory _CatalogStats.from(
    List<LocalProduct> products,
    int Function(LocalProduct) stockFor,
  ) {
    var sets = 0;
    var shortages = 0;
    var inactive = 0;
    for (final product in products) {
      if (product.isSet) sets++;
      if (!product.isActive) inactive++;
      final stock = stockFor(product);
      final out = stock <= 0;
      final belowMin =
          product.minStockThousandths > 0 &&
          stock <= product.minStockThousandths;
      if (out || belowMin) shortages++;
    }
    return _CatalogStats(
      total: products.length,
      sets: sets,
      shortages: shortages,
      inactive: inactive,
    );
  }
}

class _CatalogHeader extends StatelessWidget {
  const _CatalogHeader({
    required this.stats,
    required this.canManage,
    required this.refreshing,
    required this.onRefresh,
    required this.onCreate,
  });

  final _CatalogStats stats;
  final bool canManage;
  final bool refreshing;
  final Future<void> Function() onRefresh;
  final VoidCallback onCreate;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final radius = BorderRadius.circular(18);

    final createButton = FilledButton.icon(
      onPressed: canManage ? onCreate : null,
      style: FilledButton.styleFrom(
        backgroundColor: Colors.white,
        foregroundColor: scheme.primary,
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.16),
        disabledForegroundColor: Colors.white.withValues(alpha: 0.65),
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        textStyle: const TextStyle(fontWeight: FontWeight.w700),
      ),
      icon: const Icon(Icons.add_rounded),
      label: const Text('منتج جديد'),
    );

    final refreshButton = IconButton(
      tooltip: 'تحديث المنتجات',
      onPressed: refreshing ? null : () => unawaited(onRefresh()),
      style: IconButton.styleFrom(
        foregroundColor: Colors.white,
        disabledForegroundColor: Colors.white.withValues(alpha: 0.6),
        backgroundColor: Colors.white.withValues(alpha: 0.14),
        disabledBackgroundColor: Colors.white.withValues(alpha: 0.08),
      ),
      icon: refreshing
          ? const SizedBox(
              width: 18,
              height: 18,
              child: CircularProgressIndicator(
                strokeWidth: 2,
                color: Colors.white,
              ),
            )
          : const Icon(Icons.refresh_rounded),
    );

    final iconBox = Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.16),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.22)),
      ),
      child: const Icon(
        Icons.inventory_2_rounded,
        color: Colors.white,
        size: 25,
      ),
    );

    final titleBlock = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'دليل المنتجات',
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.titleLarge?.copyWith(
            color: Colors.white,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 2),
        Text(
          'الأسعار، المخزون وتفاصيل الأصناف في مكان واحد',
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: theme.textTheme.bodySmall?.copyWith(
            color: Colors.white.withValues(alpha: 0.82),
          ),
        ),
      ],
    );

    final statsWrap = Wrap(
      spacing: 8,
      runSpacing: 8,
      children: [
        _HeroStatPill(
          icon: Icons.inventory_2_outlined,
          label: 'المعروض: ${stats.total}',
        ),
        _HeroStatPill(
          icon: Icons.widgets_outlined,
          label: 'أطقم: ${stats.sets}',
        ),
        _HeroStatPill(
          icon: Icons.warning_amber_rounded,
          label: 'نواقص المخزون: ${stats.shortages}',
          highlight: stats.shortages > 0,
        ),
        if (stats.inactive > 0)
          _HeroStatPill(
            icon: Icons.visibility_off_outlined,
            label: 'غير نشط: ${stats.inactive}',
          ),
      ],
    );

    return Container(
      decoration: BoxDecoration(
        borderRadius: radius,
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [scheme.primary, const Color(0xFF0A5C4B)],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.22),
            blurRadius: 18,
            offset: const Offset(0, 7),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: radius,
        child: Stack(
          children: [
            PositionedDirectional(
              top: -55,
              start: -35,
              child: _decorCircle(150),
            ),
            PositionedDirectional(
              bottom: -80,
              end: -40,
              child: _decorCircle(190),
            ),
            Padding(
              padding: const EdgeInsets.all(16),
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final narrow = constraints.maxWidth < 560;
                  if (narrow) {
                    return Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Row(
                          children: [
                            iconBox,
                            const SizedBox(width: 12),
                            Expanded(child: titleBlock),
                            const SizedBox(width: 8),
                            refreshButton,
                          ],
                        ),
                        const SizedBox(height: 12),
                        createButton,
                        const SizedBox(height: 12),
                        statsWrap,
                      ],
                    );
                  }
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          iconBox,
                          const SizedBox(width: 12),
                          Expanded(child: titleBlock),
                          refreshButton,
                          const SizedBox(width: 8),
                          createButton,
                        ],
                      ),
                      const SizedBox(height: 12),
                      statsWrap,
                    ],
                  );
                },
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _decorCircle(double size) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        shape: BoxShape.circle,
      ),
    ),
  );
}

class _HeroStatPill extends StatelessWidget {
  const _HeroStatPill({
    required this.icon,
    required this.label,
    this.highlight = false,
  });

  final IconData icon;
  final String label;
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

// ---------------------------------------------------------------------------
// Filter chips and results bar
// ---------------------------------------------------------------------------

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
    final scheme = Theme.of(context).colorScheme;
    final theme = Theme.of(context);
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
    required this.refreshing,
    required this.sort,
    required this.onSortChanged,
    required this.hasActiveQuery,
    required this.onClearQuery,
  });

  final int count;
  final bool refreshing;
  final _ProductSort sort;
  final ValueChanged<_ProductSort> onSortChanged;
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
        if (refreshing) ...[
          const SizedBox(width: 4),
          const SizedBox(
            width: 14,
            height: 14,
            child: CircularProgressIndicator(strokeWidth: 2),
          ),
        ],
        const Spacer(),
        PopupMenuButton<_ProductSort>(
          tooltip: 'ترتيب النتائج',
          initialValue: sort,
          onSelected: onSortChanged,
          shape: RoundedRectangleBorder(
            borderRadius: BorderRadius.circular(12),
          ),
          itemBuilder: (context) => [
            for (final option in _ProductSort.values)
              PopupMenuItem<_ProductSort>(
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

// ---------------------------------------------------------------------------
// Product card
// ---------------------------------------------------------------------------

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    required this.product,
    required this.stockThousandths,
    required this.isOwner,
    required this.canManage,
    required this.onTap,
    required this.onEdit,
  });

  final LocalProduct product;
  final int stockThousandths;
  final bool isOwner;
  final bool canManage;
  final VoidCallback onTap;
  final VoidCallback onEdit;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final inactive = !product.isActive;
    final isOut = stockThousandths <= 0;
    final lowStock =
        !isOut &&
        product.minStockThousandths > 0 &&
        stockThousandths <= product.minStockThousandths;
    final stockColor = isOut
        ? scheme.error
        : lowStock
        ? MkdTheme.warning
        : scheme.primary;
    final stockBackground = isOut
        ? scheme.errorContainer.withValues(alpha: 0.75)
        : lowStock
        ? const Color(0xFFFFF4E5)
        : scheme.primary.withValues(alpha: 0.09);
    final quantity = formatQuantity(stockThousandths / 1000);
    final stockLabel = isOut
        ? 'غير متوفر'
        : lowStock
        ? 'المخزون: $quantity ${product.unit} • منخفض'
        : 'المخزون: $quantity ${product.unit}';
    final meta = <(IconData, String)>[
      (Icons.qr_code_2_rounded, product.code),
      (Icons.category_outlined, product.category),
      if (product.brand != null && product.brand!.trim().isNotEmpty)
        (Icons.business_outlined, product.brand!.trim()),
      if (product.model != null && product.model!.trim().isNotEmpty)
        (Icons.memory_outlined, product.model!.trim()),
    ];

    return Material(
      color: inactive ? scheme.surfaceContainerLow : scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(14),
        side: BorderSide(
          color: inactive
              ? scheme.outlineVariant.withValues(alpha: 0.55)
              : scheme.outlineVariant.withValues(alpha: 0.82),
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  color: inactive
                      ? scheme.surfaceContainerHighest
                      : scheme.primary.withValues(alpha: 0.10),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(
                  product.isSet
                      ? Icons.widgets_rounded
                      : Icons.inventory_2_outlined,
                  color: inactive ? scheme.onSurfaceVariant : scheme.primary,
                  size: 24,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(
                          child: Text(
                            product.name,
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.titleSmall?.copyWith(
                              fontWeight: FontWeight.w700,
                              color: inactive
                                  ? scheme.onSurfaceVariant
                                  : scheme.onSurface,
                              height: 1.3,
                            ),
                          ),
                        ),
                        if (product.isSet) ...[
                          const SizedBox(width: 6),
                          const _Tag(
                            label: 'طقم',
                            icon: Icons.widgets_outlined,
                            color: MkdTheme.seed,
                          ),
                        ],
                        if (inactive) ...[
                          const SizedBox(width: 6),
                          _Tag(
                            label: 'غير نشط',
                            icon: Icons.visibility_off_outlined,
                            color: scheme.onSurfaceVariant,
                          ),
                        ],
                      ],
                    ),
                    const SizedBox(height: 5),
                    Wrap(
                      spacing: 10,
                      runSpacing: 3,
                      children: [
                        for (final item in meta)
                          _MetaItem(icon: item.$1, text: item.$2),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Wrap(
                      spacing: 8,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        Text(
                          formatEgp(product.sellingPricePiasters),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: inactive
                                ? scheme.onSurfaceVariant
                                : scheme.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Container(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 4,
                          ),
                          decoration: BoxDecoration(
                            color: stockBackground,
                            borderRadius: BorderRadius.circular(999),
                          ),
                          child: Tooltip(
                            message: product.minStockThousandths > 0
                                ? 'الحد الأدنى: '
                                      '${formatQuantity(product.minStockThousandths / 1000)} '
                                      '${product.unit}'
                                : 'الكمية المتاحة للبيع',
                            child: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                Icon(
                                  isOut
                                      ? Icons.remove_circle_outline_rounded
                                      : lowStock
                                      ? Icons.warning_amber_rounded
                                      : Icons.check_circle_outline_rounded,
                                  size: 14,
                                  color: stockColor,
                                ),
                                const SizedBox(width: 4),
                                Flexible(
                                  child: Text(
                                    stockLabel,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: stockColor,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                              ],
                            ),
                          ),
                        ),
                        if (isOwner && product.contractorPricePiasters > 0)
                          Text(
                            'المقاول: '
                            '${formatEgp(product.contractorPricePiasters)}',
                            style: theme.textTheme.labelSmall?.copyWith(
                              color: scheme.onSurfaceVariant,
                            ),
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              if (canManage) ...[
                const SizedBox(width: 6),
                IconButton.filledTonal(
                  tooltip: 'تعديل',
                  onPressed: onEdit,
                  visualDensity: VisualDensity.compact,
                  icon: const Icon(Icons.edit_outlined, size: 19),
                ),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _Tag extends StatelessWidget {
  const _Tag({required this.label, required this.icon, required this.color});

  final String label;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 3),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.24)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 12, color: color),
          const SizedBox(width: 4),
          Text(
            label,
            style: Theme.of(context).textTheme.labelSmall
                ?.copyWith(color: color, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

class _MetaItem extends StatelessWidget {
  const _MetaItem({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final color = Theme.of(context).colorScheme.onSurfaceVariant;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(icon, size: 14, color: color),
        const SizedBox(width: 4),
        Text(
          text,
          style: Theme.of(context).textTheme.labelSmall?.copyWith(color: color),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Banners and small notices
// ---------------------------------------------------------------------------

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = MkdTheme.warning;
    return Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 0, 12, 8),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: color.withValues(alpha: 0.08),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: color.withValues(alpha: 0.25)),
        ),
        child: Row(
          children: [
            Icon(icon, size: 19, color: color),
            const SizedBox(width: 8),
            Expanded(
              child: Text(
                text,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurface,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _InlineError extends StatelessWidget {
  const _InlineError({required this.message, required this.onRetry});

  final String message;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: scheme.error.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: scheme.error.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(Icons.error_outline_rounded, color: scheme.error, size: 20),
          const SizedBox(width: 8),
          Expanded(
            child: Text(
              'تعذر تحديث النتائج: $message',
              style: Theme.of(context).textTheme.bodySmall
                  ?.copyWith(color: scheme.error),
            ),
          ),
          TextButton(onPressed: onRetry, child: const Text('إعادة المحاولة')),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product details dialog
// ---------------------------------------------------------------------------

class _ProductDetailsDialog extends StatelessWidget {
  const _ProductDetailsDialog({
    required this.product,
    required this.stockThousandths,
    required this.isOwner,
    required this.canManage,
    required this.setComponents,
  });

  final LocalProduct product;
  final int stockThousandths;
  final bool isOwner;
  final bool canManage;
  final List<({String name, String code, int quantityThousandths})>
  setComponents;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.sizeOf(context);
    final isOut = stockThousandths <= 0;
    final lowStock =
        !isOut &&
        product.minStockThousandths > 0 &&
        stockThousandths <= product.minStockThousandths;
    final stockColor = isOut
        ? scheme.error
        : lowStock
        ? MkdTheme.warning
        : scheme.primary;
    final quantity = formatQuantity(stockThousandths / 1000);
    final statusLabel = isOut
        ? 'غير متوفر'
        : lowStock
        ? 'تحت الحد الأدنى'
        : 'متوفر';
    final details = <(String, String)>[
      ('التصنيف', product.category),
      ('الوحدة', product.unit),
      if (product.brand != null && product.brand!.trim().isNotEmpty)
        ('الشركة / الماركة', product.brand!.trim()),
      if (product.manufacturer != null &&
          product.manufacturer!.trim().isNotEmpty)
        ('المصنّع', product.manufacturer!.trim()),
      if (product.model != null && product.model!.trim().isNotEmpty)
        ('الموديل', product.model!.trim()),
      if (product.color != null && product.color!.trim().isNotEmpty)
        ('اللون', product.color!.trim()),
      if (product.size != null && product.size!.trim().isNotEmpty)
        ('المقاس', product.size!.trim()),
      if (product.minStockThousandths > 0)
        (
          'الحد الأدنى للمخزون',
          '${formatQuantity(product.minStockThousandths / 1000)} '
              '${product.unit}',
        ),
      if (product.defaultWarrantyMonths > 0)
        ('الضمان', '${product.defaultWarrantyMonths} شهر'),
      ('الحالة', product.isActive ? 'نشط' : 'غير نشط'),
    ];

    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: media.width < 560 ? 14 : 24,
        vertical: 22,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      clipBehavior: Clip.antiAlias,
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxWidth: 620,
          maxHeight: media.height * 0.88,
        ),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              padding: const EdgeInsets.fromLTRB(18, 16, 10, 14),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.06),
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 48,
                    height: 48,
                    decoration: BoxDecoration(
                      color: scheme.primary.withValues(alpha: 0.12),
                      borderRadius: BorderRadius.circular(13),
                    ),
                    child: Icon(
                      product.isSet
                          ? Icons.widgets_rounded
                          : Icons.inventory_2_outlined,
                      color: scheme.primary,
                      size: 25,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          product.name,
                          style: theme.textTheme.titleLarge?.copyWith(
                            fontWeight: FontWeight.w800,
                            height: 1.25,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              product.code,
                              style: theme.textTheme.labelMedium?.copyWith(
                                color: scheme.onSurfaceVariant,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            if (product.isSet)
                              const _Tag(
                                label: 'طقم',
                                icon: Icons.widgets_outlined,
                                color: MkdTheme.seed,
                              ),
                            if (!product.isActive)
                              _Tag(
                                label: 'غير نشط',
                                icon: Icons.visibility_off_outlined,
                                color: scheme.onSurfaceVariant,
                              ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'إغلاق',
                    onPressed: () => Navigator.of(context).pop(),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
            ),
            Flexible(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(18),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _DetailMetric(
                          icon: Icons.sell_outlined,
                          label: 'سعر البيع',
                          value: formatEgp(product.sellingPricePiasters),
                          color: scheme.primary,
                        ),
                        if (isOwner && product.contractorPricePiasters > 0)
                          _DetailMetric(
                            icon: Icons.handshake_outlined,
                            label: 'سعر المقاول',
                            value: formatEgp(product.contractorPricePiasters),
                            color: const Color(0xFF0E7490),
                          ),
                        _DetailMetric(
                          icon: isOut || lowStock
                              ? Icons.warning_amber_rounded
                              : Icons.inventory_2_outlined,
                          label: 'المخزون ($statusLabel)',
                          value: '$quantity ${product.unit}',
                          color: stockColor,
                        ),
                      ],
                    ),
                    if (product.isSet) ...[
                      const SizedBox(height: 18),
                      const _DialogSectionTitle(
                        icon: Icons.widgets_outlined,
                        title: 'مكونات الطقم',
                      ),
                      const SizedBox(height: 8),
                      if (setComponents.isEmpty)
                        Text(
                          'لم تُضف مكونات لهذا الطقم بعد.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        )
                      else
                        for (final component in setComponents)
                          Container(
                            margin: const EdgeInsets.only(bottom: 6),
                            padding: const EdgeInsets.symmetric(
                              horizontal: 12,
                              vertical: 9,
                            ),
                            decoration: BoxDecoration(
                              color: scheme.surfaceContainerLow,
                              borderRadius: BorderRadius.circular(10),
                              border: Border.all(
                                color: scheme.outlineVariant.withValues(
                                  alpha: 0.55,
                                ),
                              ),
                            ),
                            child: Row(
                              children: [
                                Icon(
                                  Icons.subdirectory_arrow_left_rounded,
                                  size: 17,
                                  color: scheme.primary,
                                ),
                                const SizedBox(width: 8),
                                Expanded(
                                  child: Text(
                                    component.name,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  '${formatQuantity(component.quantityThousandths / 1000)} '
                                  '${product.unit}',
                                  style: theme.textTheme.labelSmall?.copyWith(
                                    color: scheme.onSurfaceVariant,
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            ),
                          ),
                    ],
                    const SizedBox(height: 18),
                    const _DialogSectionTitle(
                      icon: Icons.info_outline_rounded,
                      title: 'تفاصيل المنتج',
                    ),
                    const SizedBox(height: 8),
                    LayoutBuilder(
                      builder: (context, constraints) {
                        final columns = constraints.maxWidth >= 440 ? 2 : 1;
                        const spacing = 8.0;
                        final width =
                            (constraints.maxWidth - spacing * (columns - 1)) /
                            columns;
                        return Wrap(
                          spacing: spacing,
                          runSpacing: spacing,
                          children: [
                            for (final item in details)
                              SizedBox(
                                width: width,
                                child: _DetailField(
                                  label: item.$1,
                                  value: item.$2,
                                ),
                              ),
                          ],
                        );
                      },
                    ),
                    if (product.description != null &&
                        product.description!.trim().isNotEmpty) ...[
                      const SizedBox(height: 14),
                      Text(
                        'الوصف',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(10),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.55,
                            ),
                          ),
                        ),
                        child: Text(
                          product.description!.trim(),
                          style: theme.textTheme.bodySmall?.copyWith(
                            height: 1.5,
                          ),
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
            Container(
              padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
              decoration: BoxDecoration(
                border: Border(
                  top: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
              ),
              child: Wrap(
                alignment: WrapAlignment.end,
                spacing: 8,
                runSpacing: 8,
                children: [
                  TextButton(
                    onPressed: () => Navigator.of(context).pop(),
                    child: const Text('إغلاق'),
                  ),
                  if (canManage)
                    FilledButton.icon(
                      onPressed: () => Navigator.of(context).pop('edit'),
                      icon: const Icon(Icons.edit_outlined, size: 18),
                      label: const Text('تعديل المنتج'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _DialogSectionTitle extends StatelessWidget {
  const _DialogSectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 18, color: theme.colorScheme.primary),
        const SizedBox(width: 7),
        Text(
          title,
          style: theme.textTheme.titleSmall?.copyWith(
            fontWeight: FontWeight.w800,
          ),
        ),
      ],
    );
  }
}

class _DetailMetric extends StatelessWidget {
  const _DetailMetric({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.07),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 18, color: color),
          const SizedBox(width: 8),
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
              const SizedBox(height: 1),
              Text(
                value,
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _DetailField extends StatelessWidget {
  const _DetailField({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 8),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: scheme.outlineVariant.withValues(alpha: 0.5)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 2),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Product editor dialog
// ---------------------------------------------------------------------------

class _ProductEditorDialog extends StatefulWidget {
  const _ProductEditorDialog({
    required this.service,
    required this.isOwner,
    this.product,
  });

  final ProductCatalogService service;
  final bool isOwner;
  final LocalProduct? product;

  @override
  State<_ProductEditorDialog> createState() => _ProductEditorDialogState();
}

class _ProductEditorDialogState extends State<_ProductEditorDialog> {
  late final _code = TextEditingController(text: widget.product?.code);
  late final _name = TextEditingController(text: widget.product?.name);
  late final _category = TextEditingController(
    text: widget.product?.category ?? 'عام',
  );
  late final _unit = TextEditingController(
    text: widget.product?.unit ?? 'قطعة',
  );
  late final _selling = TextEditingController(
    text: widget.product == null
        ? ''
        : _piastersToEgp(widget.product!.sellingPricePiasters),
  );
  late final _contractor = TextEditingController(
    text: widget.product == null
        ? ''
        : _piastersToEgp(widget.product!.contractorPricePiasters),
  );
  late final _purchase = TextEditingController();
  late final _brand = TextEditingController(text: widget.product?.brand);
  late final _manufacturer = TextEditingController(
    text: widget.product?.manufacturer,
  );
  late final _model = TextEditingController(text: widget.product?.model);
  late final _color = TextEditingController(text: widget.product?.color);
  late final _size = TextEditingController(text: widget.product?.size);
  late final _description = TextEditingController(
    text: widget.product?.description,
  );
  late final _minStock = TextEditingController(
    text: (widget.product?.minStockThousandths ?? 0) == 0
        ? ''
        : (widget.product!.minStockThousandths / 1000).toString(),
  );
  late final _warranty = TextEditingController(
    text: (widget.product?.defaultWarrantyMonths ?? 0) == 0
        ? ''
        : '${widget.product!.defaultWarrantyMonths}',
  );
  late bool _isSet = widget.product?.isSet ?? false;
  late bool _isActive = widget.product?.isActive ?? true;
  final _componentSearch = TextEditingController();
  List<LocalProduct> _catalog = const [];
  final List<_RecipeLineDraft> _recipe = [];
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadRecipe();
  }

  Future<void> _loadRecipe() async {
    try {
      final products = await widget.service.search('', limit: 5000);
      final existing = widget.product == null
          ? const <LocalProductSetComponent>[]
          : await widget.service.setComponents(widget.product!.id);
      if (widget.product != null && _purchase.text.trim().isEmpty) {
        final cost =
            await (widget.service.db.select(widget.service.db.localProductCosts)
                  ..where((t) => t.productId.equals(widget.product!.id)))
                .getSingleOrNull();
        if (cost != null &&
            cost.defaultPurchasePricePiasters > 0 &&
            _purchase.text.trim().isEmpty) {
          _purchase.text = _piastersToEgp(cost.defaultPurchasePricePiasters);
        }
      }
      if (!mounted) return;
      setState(() {
        _catalog = products;
        for (final row in existing) {
          var name = row.componentProductId;
          for (final product in products) {
            if (product.id == row.componentProductId) {
              name = product.name;
              break;
            }
          }
          _recipe.add(
            _RecipeLineDraft(
              productId: row.componentProductId,
              name: name,
              quantity: (row.quantityThousandths / 1000).toString(),
            ),
          );
        }
      });
    } catch (_) {
      // The form remains usable even if the component catalog fails to load.
    }
  }

  List<LocalProduct> get _componentMatches {
    final query = _componentSearch.text.trim();
    if (query.isEmpty) return const [];
    return _catalog
        .where((p) => p.name.contains(query) || p.code.contains(query))
        .take(6)
        .toList();
  }

  @override
  void dispose() {
    for (final controller in [
      _code,
      _name,
      _category,
      _unit,
      _selling,
      _contractor,
      _purchase,
      _brand,
      _manufacturer,
      _model,
      _color,
      _size,
      _description,
      _minStock,
      _warranty,
    ]) {
      controller.dispose();
    }
    _componentSearch.dispose();
    for (final line in _recipe) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.service.save(
        ProductDraft(
          id: widget.product?.id,
          code: _code.text,
          name: _name.text,
          category: _category.text,
          unit: _unit.text,
          sellingPricePiasters: _egpToPiasters(_selling.text),
          contractorPricePiasters: _egpToPiasters(_contractor.text),
          isSet: _isSet,
          brand: _brand.text,
          manufacturer: _manufacturer.text,
          description: _description.text,
          color: _color.text,
          size: _size.text,
          model: _model.text,
          defaultWarrantyMonths: int.tryParse(_warranty.text.trim()) ?? 0,
          minStockThousandths: (_doubleOrZero(_minStock.text) * 1000).round(),
          isActive: _isActive,
          defaultPurchasePricePiasters: _egpToPiasters(_purchase.text),
        ),
        isOwner: widget.isOwner,
      );
      await widget.service.saveSetComponents(
        saved.id,
        _isSet
            ? [
                for (final line in _recipe)
                  (
                    productId: line.productId,
                    quantityThousandths:
                        ((double.tryParse(line.quantity.text.trim()) ?? 0) *
                                1000)
                            .round(),
                  ),
              ]
            : const [],
      );
      if (mounted) Navigator.of(context).pop(saved);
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
    final canManage = widget.service.canManage(isOwner: widget.isOwner);
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final media = MediaQuery.sizeOf(context);
    final width = (media.width - 40).clamp(280.0, 640.0);
    final isEdit = widget.product != null;

    return AlertDialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: media.width < 420 ? 12 : 20,
        vertical: 20,
      ),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
      titlePadding: const EdgeInsetsDirectional.fromSTEB(20, 16, 10, 6),
      contentPadding: const EdgeInsetsDirectional.fromSTEB(20, 6, 20, 8),
      actionsPadding: const EdgeInsetsDirectional.fromSTEB(16, 0, 16, 14),
      title: Row(
        children: [
          Container(
            width: 42,
            height: 42,
            decoration: BoxDecoration(
              color: scheme.primary.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Icon(
              isEdit ? Icons.edit_outlined : Icons.add_box_outlined,
              color: scheme.primary,
            ),
          ),
          const SizedBox(width: 11),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  isEdit ? 'تعديل منتج' : 'منتج جديد',
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  isEdit
                      ? 'حدّث بيانات المنتج وأسعاره'
                      : 'أدخل بيانات المنتج لإضافته إلى الكتالوج',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ),
          ),
          IconButton(
            tooltip: 'إغلاق',
            onPressed: _busy ? null : () => Navigator.of(context).pop(),
            icon: const Icon(Icons.close_rounded),
          ),
        ],
      ),
      content: SizedBox(
        width: width,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (!canManage) ...[
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: scheme.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: scheme.error.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    children: [
                      Icon(Icons.lock_outline_rounded, color: scheme.error),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          'الحفظ يتطلب حساب المالك مع اتصال بالإنترنت.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              const _EditorSectionTitle(
                icon: Icons.badge_outlined,
                title: 'البيانات الأساسية',
              ),
              const SizedBox(height: 8),
              _responsiveFields([
                _field(_code, 'الكود', ltr: true),
                _field(_name, 'الاسم'),
                _field(_category, 'التصنيف'),
                _field(_unit, 'الوحدة'),
              ]),
              const SizedBox(height: 12),
              const _EditorSectionTitle(
                icon: Icons.payments_outlined,
                title: 'التسعير',
              ),
              const SizedBox(height: 8),
              _responsiveFields([
                _field(_selling, 'سعر البيع (جنيه)', numeric: true, ltr: true),
                _field(
                  _contractor,
                  'سعر المقاول (جنيه)',
                  numeric: true,
                  ltr: true,
                ),
                _field(
                  _purchase,
                  'سعر الشراء (جنيه)',
                  numeric: true,
                  ltr: true,
                ),
              ], minFieldWidth: 145),
              const SizedBox(height: 12),
              const _EditorSectionTitle(
                icon: Icons.tune_rounded,
                title: 'تفاصيل إضافية',
              ),
              const SizedBox(height: 8),
              _responsiveFields([
                _field(_brand, 'الشركة / الماركة'),
                _field(_manufacturer, 'المصنّع'),
                _field(_model, 'الموديل'),
                _field(_color, 'اللون'),
                _field(_size, 'المقاس'),
                _field(
                  _minStock,
                  'الحد الأدنى للمخزون',
                  numeric: true,
                  ltr: true,
                ),
                _field(_warranty, 'ضمان (شهور)', numeric: true, ltr: true),
              ]),
              const SizedBox(height: 2),
              _field(_description, 'الوصف', maxLines: 3),
              const SizedBox(height: 8),
              _responsiveFields([
                _switchTile(
                  title: 'طقم (Set)',
                  subtitle: 'صنف مركب من عدة مكونات',
                  value: _isSet,
                  onChanged: (value) => setState(() => _isSet = value),
                ),
                _switchTile(
                  title: 'نشط',
                  subtitle: 'يظهر في الكتالوج ونقطة البيع',
                  value: _isActive,
                  onChanged: (value) => setState(() => _isActive = value),
                ),
              ], minFieldWidth: 220),
              if (_isSet) ...[
                const SizedBox(height: 12),
                _buildRecipeEditor(scheme, theme),
              ],
              if (_error != null) ...[
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.all(11),
                  decoration: BoxDecoration(
                    color: scheme.error.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(11),
                    border: Border.all(
                      color: scheme.error.withValues(alpha: 0.25),
                    ),
                  ),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Icon(
                        Icons.error_outline_rounded,
                        color: scheme.error,
                        size: 20,
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          _error!,
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.error,
                            height: 1.4,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton.icon(
          onPressed: _busy || !canManage ? null : _save,
          icon: _busy
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.onPrimary,
                  ),
                )
              : const Icon(Icons.save_outlined, size: 18),
          label: Text(_busy ? 'جارٍ الحفظ...' : 'حفظ'),
        ),
      ],
    );
  }

  Widget _buildRecipeEditor(ColorScheme scheme, ThemeData theme) {
    final matches = _componentMatches;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(Icons.widgets_outlined, size: 18, color: scheme.primary),
              const SizedBox(width: 7),
              Expanded(
                child: Text(
                  'مكونات الطقم',
                  style: theme.textTheme.titleSmall?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 3),
          Text(
            'ابحث عن صنف ثم اضغط عليه لإضافته إلى مكونات الطقم.',
            style: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 10),
          TextField(
            controller: _componentSearch,
            onChanged: (_) => setState(() {}),
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded, size: 20),
              suffixIcon: _componentSearch.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'مسح البحث',
                      icon: const Icon(Icons.close_rounded, size: 18),
                      onPressed: () {
                        _componentSearch.clear();
                        setState(() {});
                      },
                    ),
              labelText: 'أضف مكوناً (من الأصناف الموجودة)',
              isDense: true,
              filled: true,
              fillColor: scheme.surface,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(11),
              ),
            ),
          ),
          if (_componentSearch.text.trim().isNotEmpty) ...[
            const SizedBox(height: 6),
            if (matches.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'لا توجد أصناف مطابقة.',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: scheme.surface,
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(
                    color: scheme.outlineVariant.withValues(alpha: 0.6),
                  ),
                ),
                child: Column(
                  children: [
                    for (final match in matches)
                      ListTile(
                        dense: true,
                        visualDensity: VisualDensity.compact,
                        leading: Icon(
                          Icons.add_circle_outline_rounded,
                          size: 20,
                          color: scheme.primary,
                        ),
                        title: Text(
                          match.name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${match.code} • ${formatEgp(match.sellingPricePiasters)}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        trailing: alreadyAdded(match.id)
                            ? Text(
                                'مضاف',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: scheme.onSurfaceVariant,
                                ),
                              )
                            : null,
                        onTap: () => _addRecipeComponent(match),
                      ),
                  ],
                ),
              ),
          ],
          const SizedBox(height: 8),
          if (_recipe.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Text(
                'لم تُضف مكونات بعد.',
                textAlign: TextAlign.center,
                style: theme.textTheme.bodySmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            )
          else
            for (final line in _recipe)
              Padding(
                padding: const EdgeInsets.only(bottom: 7),
                child: Row(
                  children: [
                    Icon(
                      Icons.subdirectory_arrow_left_rounded,
                      size: 17,
                      color: scheme.primary,
                    ),
                    const SizedBox(width: 7),
                    Expanded(
                      child: Text(
                        line.name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    SizedBox(
                      width: 92,
                      child: TextField(
                        controller: line.quantity,
                        keyboardType: const TextInputType.numberWithOptions(
                          decimal: true,
                        ),
                        textAlign: TextAlign.center,
                        decoration: InputDecoration(
                          labelText: 'الكمية',
                          isDense: true,
                          border: OutlineInputBorder(
                            borderRadius: BorderRadius.circular(9),
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 4),
                    IconButton(
                      tooltip: 'حذف المكوّن',
                      onPressed: () => setState(() {
                        final index = _recipe.indexOf(line);
                        if (index >= 0) _recipe.removeAt(index).dispose();
                      }),
                      icon: Icon(
                        Icons.delete_outline_rounded,
                        color: scheme.error,
                      ),
                    ),
                  ],
                ),
              ),
        ],
      ),
    );
  }

  bool alreadyAdded(String productId) =>
      _recipe.any((line) => line.productId == productId);

  void _addRecipeComponent(LocalProduct match) {
    if (alreadyAdded(match.id)) {
      ScaffoldMessenger.maybeOf(context)?.showSnackBar(
        SnackBar(content: Text('الصنف "${match.name}" مضاف بالفعل إلى الطقم.')),
      );
      return;
    }
    setState(() {
      _recipe.add(_RecipeLineDraft(productId: match.id, name: match.name));
      _componentSearch.clear();
    });
  }

  Widget _switchTile({
    required String title,
    required String subtitle,
    required bool value,
    required ValueChanged<bool> onChanged,
  }) {
    final scheme = Theme.of(context).colorScheme;
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.65),
        ),
      ),
      child: SwitchListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 10),
        dense: true,
        title: Text(title, style: const TextStyle(fontWeight: FontWeight.w600)),
        subtitle: Text(subtitle),
        value: value,
        onChanged: onChanged,
      ),
    );
  }

  Widget _responsiveFields(List<Widget> fields, {double minFieldWidth = 165}) {
    return LayoutBuilder(
      builder: (context, constraints) {
        const spacing = 10.0;
        final width = constraints.maxWidth;
        final columns = (width / minFieldWidth).floor().clamp(1, fields.length);
        final itemWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: 8,
          children: [
            for (final field in fields)
              SizedBox(width: itemWidth, child: field),
          ],
        );
      },
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    bool ltr = false,
    int maxLines = 1,
  }) => TextField(
    controller: controller,
    textDirection: ltr ? TextDirection.ltr : null,
    maxLines: maxLines,
    keyboardType: numeric
        ? const TextInputType.numberWithOptions(decimal: true)
        : (maxLines > 1 ? TextInputType.multiline : TextInputType.text),
    decoration: InputDecoration(
      labelText: label,
      isDense: true,
      border: OutlineInputBorder(borderRadius: BorderRadius.circular(11)),
    ),
  );

  static String _piastersToEgp(int piasters) {
    final value = piasters / 100;
    return value == value.roundToDouble()
        ? value.toStringAsFixed(0)
        : value.toStringAsFixed(2);
  }

  static int _egpToPiasters(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }

  static double _doubleOrZero(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    return double.tryParse(normalized) ?? 0;
  }
}

class _EditorSectionTitle extends StatelessWidget {
  const _EditorSectionTitle({required this.icon, required this.title});

  final IconData icon;
  final String title;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Row(
      children: [
        Icon(icon, size: 17, color: theme.colorScheme.primary),
        const SizedBox(width: 6),
        Text(
          title,
          style: theme.textTheme.labelLarge?.copyWith(
            fontWeight: FontWeight.w800,
            color: theme.colorScheme.primary,
          ),
        ),
      ],
    );
  }
}

class _RecipeLineDraft {
  final String productId;
  final String name;
  final TextEditingController quantity;

  _RecipeLineDraft({
    required this.productId,
    required this.name,
    String quantity = '1',
  }) : quantity = TextEditingController(text: quantity);

  void dispose() => quantity.dispose();
}
