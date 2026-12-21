import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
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
    final rows = await _service.search(_search.text, filter: _filter);
    final stock = widget.branchId.isEmpty
        ? const <String, int>{}
        : await _service.effectiveStockFor(
            widget.branchId,
            rows.map((product) => product.id).toList(),
          );
    if (!mounted) return;
    setState(() {
      _products = rows;
      _stock = stock;
      _loading = false;
    });
  }

  Future<void> _loadOptions() async {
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
    if (saved != null) {
      await _load();
      await _loadOptions();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final canManage = _service.canManage(isOwner: widget.isOwner);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) => _load(),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    hintText: 'بحث بالاسم أو الكود أو الشركة',
                    border: OutlineInputBorder(),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              ElevatedButton.icon(
                onPressed: canManage ? () => _openEditor() : null,
                icon: const Icon(Icons.add),
                label: const Text('منتج جديد'),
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
            showSupplier: widget.isOwner,
            onChanged: (next) {
              setState(() => _filter = next);
              _load();
            },
          ),
        ),
        if (!widget.isOwner)
          _Banner(
            icon: Icons.lock_outline,
            text: 'يمكنك البحث في المنتجات فقط. الإضافة والتعديل للمالك.',
          )
        else if (!canManage)
          _Banner(
            icon: Icons.wifi_off,
            text: 'إضافة وتعديل المنتجات يتطلب الاتصال بالإنترنت.',
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _products.isEmpty
                  ? const Center(child: Text('لا توجد منتجات مطابقة.'))
                  : ListView.separated(
                      itemCount: _products.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final product = _products[index];
                        return ListTile(
                          leading: Icon(
                            product.isSet
                                ? Icons.widgets_outlined
                                : Icons.inventory_2_outlined,
                          ),
                          title: Text(product.name),
                          subtitle: Text(
                            '${product.code} • ${product.category} • '
                            '${formatEgp(product.sellingPricePiasters)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                'المخزون: '
                                '${(_stock[product.id] ?? product.stockQtyThousandths) / 1000}',
                                style: theme.textTheme.bodySmall,
                              ),
                              if (canManage)
                                IconButton(
                                  tooltip: 'تعديل',
                                  icon: const Icon(Icons.edit_outlined),
                                  onPressed: () => _openEditor(product),
                                ),
                            ],
                          ),
                        );
                      },
                    ),
        ),
      ],
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.icon, required this.text});

  final IconData icon;
  final String text;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      margin: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Row(
        children: [
          Icon(icon, size: 20),
          const SizedBox(width: 8),
          Expanded(child: Text(text)),
        ],
      ),
    );
  }
}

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
  late final _category =
      TextEditingController(text: widget.product?.category ?? 'عام');
  late final _unit = TextEditingController(text: widget.product?.unit ?? 'قطعة');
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
  late final _manufacturer =
      TextEditingController(text: widget.product?.manufacturer);
  late final _model = TextEditingController(text: widget.product?.model);
  late final _color = TextEditingController(text: widget.product?.color);
  late final _size = TextEditingController(text: widget.product?.size);
  late final _description =
      TextEditingController(text: widget.product?.description);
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
    final products = await widget.service.search('', limit: 5000);
    final existing = widget.product == null
        ? const <LocalProductSetComponent>[]
        : await widget.service.setComponents(widget.product!.id);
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
          minStockThousandths:
              (_doubleOrZero(_minStock.text) * 1000).round(),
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
    return AlertDialog(
      title: Text(widget.product == null ? 'منتج جديد' : 'تعديل منتج'),
      content: SizedBox(
        width: 520,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (!canManage)
                const Padding(
                  padding: EdgeInsets.only(bottom: 8),
                  child: Text(
                    'الحفظ يتطلب حساب المالك مع اتصال بالإنترنت.',
                    style: TextStyle(color: Colors.red),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: _field(_code, 'الكود', ltr: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(flex: 2, child: _field(_name, 'الاسم')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field(_category, 'التصنيف')),
                  const SizedBox(width: 8),
                  Expanded(child: _field(_unit, 'الوحدة')),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: _field(_selling, 'سعر البيع (جنيه)',
                        numeric: true, ltr: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(_contractor, 'سعر المقاول (جنيه)',
                        numeric: true, ltr: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(_purchase, 'سعر الشراء (جنيه)',
                        numeric: true, ltr: true),
                  ),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field(_brand, 'الشركة / الماركة')),
                  const SizedBox(width: 8),
                  Expanded(child: _field(_manufacturer, 'المصنّع')),
                ],
              ),
              Row(
                children: [
                  Expanded(child: _field(_model, 'الموديل')),
                  const SizedBox(width: 8),
                  Expanded(child: _field(_color, 'اللون')),
                  const SizedBox(width: 8),
                  Expanded(child: _field(_size, 'المقاس')),
                ],
              ),
              Row(
                children: [
                  Expanded(
                    child: _field(_minStock, 'الحد الأدنى للمخزون',
                        numeric: true, ltr: true),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _field(_warranty, 'ضمان (شهور)',
                        numeric: true, ltr: true),
                  ),
                ],
              ),
              _field(_description, 'الوصف'),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('طقم (Set)'),
                value: _isSet,
                onChanged: (value) => setState(() => _isSet = value),
              ),
              if (_isSet) ...[
                const Align(
                  alignment: Alignment.centerRight,
                  child: Text(
                    'مكونات الطقم',
                    style: TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _componentSearch,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    prefixIcon: Icon(Icons.search),
                    labelText: 'أضف مكوناً (من الأصناف الموجودة)',
                    isDense: true,
                    border: OutlineInputBorder(),
                  ),
                ),
                for (final match in _componentMatches)
                  ListTile(
                    dense: true,
                    title: Text(match.name),
                    subtitle: Text(match.code),
                    onTap: () => setState(() {
                      _recipe.add(
                        _RecipeLineDraft(
                          productId: match.id,
                          name: match.name,
                        ),
                      );
                      _componentSearch.clear();
                    }),
                  ),
                for (var i = 0; i < _recipe.length; i++)
                  Row(
                    children: [
                      Expanded(child: Text(_recipe[i].name)),
                      SizedBox(
                        width: 100,
                        child: TextField(
                          controller: _recipe[i].quantity,
                          keyboardType: const TextInputType.numberWithOptions(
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
                        onPressed: () => setState(
                          () => _recipe.removeAt(i).dispose(),
                        ),
                      ),
                    ],
                  ),
              ],
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('نشط'),
                value: _isActive,
                onChanged: (value) => setState(() => _isActive = value),
              ),
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(color: Theme.of(context).colorScheme.error),
                  ),
                ),
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy || !canManage ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('حفظ'),
        ),
      ],
    );
  }

  Widget _field(
    TextEditingController controller,
    String label, {
    bool numeric = false,
    bool ltr = false,
  }) =>
      Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: TextField(
          controller: controller,
          textDirection: ltr ? TextDirection.ltr : null,
          keyboardType: numeric
              ? const TextInputType.numberWithOptions(decimal: true)
              : TextInputType.text,
          decoration: InputDecoration(
            labelText: label,
            isDense: true,
            border: const OutlineInputBorder(),
          ),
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
