import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../../products/application/product_catalog_service.dart';
import '../../products/domain/product_filter.dart';
import '../../products/presentation/product_filter_bar.dart';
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

class _InventoryPageState extends State<InventoryPage> {
  final _search = TextEditingController();
  late final InventoryService _service = InventoryService(db: widget.db);
  List<StockRow> _rows = const [];
  ProductFilter _filter = const ProductFilter();
  List<SupplierFilterOption> _suppliers = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _loadFilterData();
  }

  Future<void> _loadFilterData() async {
    final suppliers = await ProductCatalogService(db: widget.db).suppliers();
    if (!mounted) return;
    setState(() {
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
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم تنفيذ تحويل الطقم.')),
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
                keyboardType:
                    const TextInputType.numberWithOptions(decimal: true),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } finally {
      counted.dispose();
      reason.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final brands = {
      for (final row in _rows)
        if (row.product.brand != null) row.product.brand!,
    }.toList()
      ..sort();
    final categories = {for (final row in _rows) row.product.category}.toList()
      ..sort();
    final models = {
      for (final row in _rows)
        if (row.product.model != null) row.product.model!,
    }.toList()
      ..sort();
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
                    hintText: 'بحث بالاسم أو الكود',
                    border: OutlineInputBorder(),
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
            brands: brands,
            categories: categories,
            models: models,
            suppliers: _suppliers,
            showSupplier: widget.isOwnerDevice,
            onChanged: (next) {
              setState(() => _filter = next);
              _load();
            },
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
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _rows.isEmpty
                  ? const Center(child: Text('لا توجد منتجات مطابقة.'))
                  : ListView.separated(
                      itemCount: _rows.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final row = _rows[index];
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
                                style: theme.textTheme.titleMedium,
                              ),
                              if (widget.canInventoryOps)
                                IconButton(
                                  tooltip: 'تسوية جرد',
                                  icon: const Icon(Icons.fact_check_outlined),
                                  onPressed: () => _adjust(row),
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
    final rows = await ProductCatalogService(db: widget.db).setComponents(setId);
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
                    onChanged: (value) => setState(
                      () => _direction = value ?? 'disassembly',
                    ),
                  ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _quantity,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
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
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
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
