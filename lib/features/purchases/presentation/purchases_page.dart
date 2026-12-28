import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../core/utils/discount_calc.dart';
import '../../../core/widgets/discount_input.dart';
import '../../../data/local/phase1_db.dart';
import '../../sales/presentation/invoice_printing.dart';
import '../application/purchase_return_service.dart';
import '../application/purchase_service.dart';

/// Purchase invoices from suppliers with stock-in and cash/AP settlement.
class PurchasesPage extends StatefulWidget {
  const PurchasesPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.canPurchase = false,
    this.printPreferences,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final bool canPurchase;
  final PrintPreferencesStore? printPreferences;

  @override
  State<PurchasesPage> createState() => _PurchasesPageState();
}

class _PurchasesPageState extends State<PurchasesPage> {
  final _search = TextEditingController();
  late final PurchaseService _service = PurchaseService(db: widget.db);
  List<LocalPurchase> _purchases = const [];
  Map<String, String> _supplierNames = const {};
  String? _branchLabel;
  String? _employeeLabel;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
    _loadIdentityLabels();
  }

  Future<void> _loadIdentityLabels() async {
    final branch = await (widget.db.select(
      widget.db.localBranches,
    )..where((t) => t.id.equals(widget.branchId))).getSingleOrNull();
    final profile = await (widget.db.select(
      widget.db.localUserProfiles,
    )..where((t) => t.id.equals(widget.employeeId))).getSingleOrNull();
    if (!mounted) return;
    setState(() {
      _branchLabel = branch == null ? null : '${branch.code} - ${branch.name}';
      _employeeLabel = profile?.fullName ?? profile?.username;
    });
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await _service.purchases(query: _search.text);
    final suppliers = await widget.db.select(widget.db.localSuppliers).get();
    if (!mounted) return;
    setState(() {
      _purchases = rows;
      _supplierNames = {
        for (final supplier in suppliers)
          supplier.id: supplier.name ?? supplier.id,
      };
      _loading = false;
    });
  }

  Future<void> _create() async {
    final saved = await showDialog<PurchaseResult>(
      context: context,
      builder: (_) => _PurchaseEditorDialog(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
      ),
    );
    if (saved == null || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم حفظ فاتورة الشراء ${saved.purchaseNumber} • '
          'الإجمالي ${formatEgp(saved.totalPiasters)}',
        ),
      ),
    );
  }

  Future<void> _returnPurchase(LocalPurchase purchase) async {
    final result = await showDialog<PurchaseReturnResult>(
      context: context,
      builder: (_) => _PurchaseReturnDialog(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
        purchase: purchase,
      ),
    );
    if (result == null || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم حفظ المرتجع ${result.returnNumber} • '
          'الإجمالي ${formatEgp(result.totalPiasters)}',
        ),
      ),
    );
  }

  Future<void> _print(LocalPurchase purchase) async {
    final items = await (widget.db.select(
      widget.db.localPurchaseItems,
    )..where((t) => t.purchaseId.equals(purchase.id))).get();
    final products = await widget.db.select(widget.db.localProducts).get();
    final productById = {for (final product in products) product.id: product};
    final supplierName = purchase.supplierId == null
        ? 'بدون مورد'
        : (_supplierNames[purchase.supplierId] ?? purchase.supplierId!);
    if (!mounted) return;
    await showInvoicePrintOptions(
      context,
      invoiceNumber: purchase.purchaseNumber ?? purchase.id,
      preferencesStore: widget.printPreferences,
      buildDocument: (reprintCopy, {bool includeServicesInInvoice = true}) =>
          Phase1InvoiceDocumentData(
            storeName: 'مدير المتجر',
            branchName: _branchLabel ?? widget.branchId,
            invoiceNumber: purchase.purchaseNumber ?? purchase.id,
            formattedDate:
                purchase.clientCreatedAt?.toString().split('.').first ?? '',
            customerName: supplierName,
            employeeName: _employeeLabel ?? widget.employeeId,
            lines: [
              for (final item in items)
                Phase1InvoiceLine(
                  code: item.productId == null
                      ? ''
                      : (productById[item.productId]?.code ?? item.productId!),
                  name: item.productId == null
                      ? ''
                      : (productById[item.productId]?.name ?? item.productId!),
                  quantity: item.quantityThousandths / 1000,
                  unitPricePiasters: item.netUnitCostPiasters,
                  lineTotalPiasters: item.lineTotalPiasters,
                ),
            ],
            subtotalPiasters: purchase.subtotalPiasters,
            discountPiasters: purchase.discountPiasters,
            totalPiasters: purchase.totalPiasters,
            paidPiasters: purchase.paidPiasters,
            remainingPiasters: purchase.totalPiasters - purchase.paidPiasters,
            warrantyMonths: 0,
            reprintCopy: reprintCopy,
            documentTitle: 'فاتورة مشتريات',
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [scheme.primary, const Color(0xFF0A5C4B)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.local_shipping_outlined,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'فواتير الشراء',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'إجمالي الفواتير: ${_purchases.length}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: widget.canPurchase ? _create : null,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: scheme.primary,
                  ),
                  icon: const Icon(Icons.add_shopping_cart),
                  label: const Text('فاتورة شراء'),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: (_) {
              setState(() {});
              _load();
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'بحث برقم فاتورة الشراء',
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.9),
                ),
              ),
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
            ),
          ),
        ),
        if (!widget.canPurchase)
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
            child: Text(
              'عرض فقط: إنشاء فواتير الشراء يتطلب صلاحية المشتريات.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _purchases.isEmpty
              ? Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(
                        Icons.local_shipping_outlined,
                        size: 40,
                        color: scheme.onSurfaceVariant,
                      ),
                      const SizedBox(height: 10),
                      Text(
                        _search.text.trim().isEmpty
                            ? 'لا توجد فواتير شراء.'
                            : 'لا توجد نتائج مطابقة.',
                        style: theme.textTheme.titleSmall,
                      ),
                    ],
                  ),
                )
              : ListView.separated(
                  itemCount: _purchases.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final purchase = _purchases[index];
                    final supplier = purchase.supplierId == null
                        ? 'بدون مورد'
                        : (_supplierNames[purchase.supplierId] ??
                              purchase.supplierId!);
                    return ListTile(
                      leading: const Icon(Icons.local_shipping_outlined),
                      title: Text(purchase.purchaseNumber ?? purchase.id),
                      subtitle: Text(
                        '$supplier • '
                        '${purchase.clientCreatedAt?.toString().split('.').first ?? ''}',
                      ),
                      trailing: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              Text(formatEgp(purchase.totalPiasters)),
                              Text(
                                'مدفوع ${formatEgp(purchase.paidPiasters)}',
                                style: theme.textTheme.bodySmall,
                              ),
                            ],
                          ),
                          IconButton(
                            tooltip: 'مرتجع شراء',
                            icon: const Icon(Icons.assignment_return_outlined),
                            onPressed: widget.canPurchase
                                ? () => _returnPurchase(purchase)
                                : null,
                          ),
                          IconButton(
                            tooltip: 'طباعة',
                            icon: const Icon(Icons.print_outlined),
                            onPressed: () => _print(purchase),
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

class _LineDraft {
  final String productId;
  final String productName;
  final TextEditingController quantity;
  final TextEditingController cost;

  _LineDraft({
    required this.productId,
    required this.productName,
    String quantity = '1',
    String cost = '0',
  }) : quantity = TextEditingController(text: quantity),
       cost = TextEditingController(text: cost);

  void dispose() {
    quantity.dispose();
    cost.dispose();
  }
}

class _PurchaseEditorDialog extends StatefulWidget {
  const _PurchaseEditorDialog({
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
  State<_PurchaseEditorDialog> createState() => _PurchaseEditorDialogState();
}

class _PurchaseEditorDialogState extends State<_PurchaseEditorDialog> {
  late final PurchaseService _service = PurchaseService(db: widget.db);
  final _productSearch = TextEditingController();
  final _discount = TextEditingController();
  DiscountMode _discountMode = DiscountMode.cash;
  final _paid = TextEditingController();
  List<LocalProduct> _products = const [];
  List<LocalSupplier> _suppliers = const [];
  final List<_LineDraft> _lines = [];
  String? _supplierId;
  String _method = 'cash';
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
    _discount.dispose();
    _paid.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  Future<void> _loadOptions() async {
    final products = await widget.db.select(widget.db.localProducts).get();
    final suppliers = await widget.db.select(widget.db.localSuppliers).get();
    if (!mounted) return;
    setState(() {
      _products = products;
      _suppliers = suppliers;
    });
  }

  int get _subtotal {
    var sum = 0;
    for (final line in _lines) {
      final qty = ((double.tryParse(line.quantity.text.trim()) ?? 0) * 1000)
          .round();
      final cost = ((double.tryParse(line.cost.text.trim()) ?? 0) * 100)
          .round();
      sum += (qty * cost + 500) ~/ 1000;
    }
    return sum;
  }

  int get _discountPiasters => resolveDiscountPiasters(
    text: _discount.text,
    mode: _discountMode,
    basePiasters: _subtotal,
  );

  int get _total {
    final after = _subtotal - _discountPiasters;
    return after < 0 ? 0 : after;
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _service.createPurchase(
        PurchaseRequest(
          purchaseId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          purchaseNumber: 'PUR-${DateTime.now().millisecondsSinceEpoch}',
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          supplierId: _supplierId,
          lines: [
            for (final line in _lines)
              PurchaseLineInput(
                productId: line.productId,
                productName: line.productName,
                quantityThousandths:
                    ((double.tryParse(line.quantity.text.trim()) ?? 0) * 1000)
                        .round(),
                unitCostPiasters:
                    ((double.tryParse(line.cost.text.trim()) ?? 0) * 100)
                        .round(),
              ),
          ],
          discountPiasters: _discountPiasters,
          paidPiasters: ((double.tryParse(_paid.text.trim()) ?? 0) * 100)
              .round(),
          paymentMethod: _method,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (mounted) Navigator.of(context).pop(result);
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
    final query = _productSearch.text.trim();
    final matches = query.isEmpty
        ? const <LocalProduct>[]
        : _products
              .where((p) => p.name.contains(query) || p.code.contains(query))
              .take(6)
              .toList();
    return AlertDialog(
      title: const Text('فاتورة شراء'),
      content: SizedBox(
        width: 680,
        height: 520,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String?>(
              initialValue: _supplierId,
              decoration: const InputDecoration(
                labelText: 'المورد',
                isDense: true,
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('بدون مورد'),
                ),
                for (final supplier in _suppliers)
                  DropdownMenuItem<String?>(
                    value: supplier.id,
                    child: Text(supplier.name ?? supplier.id),
                  ),
              ],
              onChanged: (value) => setState(() => _supplierId = value),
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
                constraints: const BoxConstraints(maxHeight: 130),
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
                            _LineDraft(
                              productId: product.id,
                              productName: product.name,
                              cost: (product.sellingPricePiasters / 100)
                                  .toStringAsFixed(2),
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
                                Expanded(
                                  flex: 3,
                                  child: Text(_lines[i].productName),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 90,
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
                                    onChanged: (_) => setState(() {}),
                                  ),
                                ),
                                const SizedBox(width: 8),
                                SizedBox(
                                  width: 120,
                                  child: TextField(
                                    controller: _lines[i].cost,
                                    keyboardType:
                                        const TextInputType.numberWithOptions(
                                          decimal: true,
                                        ),
                                    decoration: const InputDecoration(
                                      labelText: 'سعر الشراء',
                                      isDense: true,
                                      border: OutlineInputBorder(),
                                    ),
                                    onChanged: (_) => setState(() {}),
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
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  flex: 2,
                  child: DiscountInput(
                    controller: _discount,
                    mode: _discountMode,
                    onModeChanged: (mode) =>
                        setState(() => _discountMode = mode),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _paid,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'المدفوع للمورد (جنيه)',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _method,
                    decoration: const InputDecoration(
                      labelText: 'طريقة الدفع',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                      DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                      DropdownMenuItem(
                        value: 'instapay',
                        child: Text('إنستاباي'),
                      ),
                      DropdownMenuItem(
                        value: 'mobile_wallet',
                        child: Text('محفظة'),
                      ),
                    ],
                    onChanged: (value) =>
                        setState(() => _method = value ?? 'cash'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              'الإجمالي: ${formatEgp(_total)}',
              style: Theme.of(context).textTheme.titleMedium,
            ),
            if (_error != null)
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy || _lines.isEmpty ? null : _save,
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
}

class _PurchaseReturnDialog extends StatefulWidget {
  const _PurchaseReturnDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    required this.purchase,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final LocalPurchase purchase;

  @override
  State<_PurchaseReturnDialog> createState() => _PurchaseReturnDialogState();
}

class _PurchaseReturnDialogState extends State<_PurchaseReturnDialog> {
  late final PurchaseReturnService _service = PurchaseReturnService(
    db: widget.db,
  );
  final _reason = TextEditingController();
  final Map<String, TextEditingController> _quantities = {};
  List<LocalPurchaseItem> _items = const [];
  Map<String, LocalProduct> _products = const {};
  bool _refundCash = false;
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final items = await (widget.db.select(
      widget.db.localPurchaseItems,
    )..where((t) => t.purchaseId.equals(widget.purchase.id))).get();
    final products = await widget.db.select(widget.db.localProducts).get();
    if (!mounted) return;
    setState(() {
      _items = items
          .where(
            (item) => item.quantityThousandths > item.returnedQtyThousandths,
          )
          .toList();
      _products = {for (final product in products) product.id: product};
      for (final item in _items) {
        _quantities[item.id] = TextEditingController(text: '0');
      }
      _loading = false;
    });
  }

  @override
  void dispose() {
    _reason.dispose();
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  int _qtyOf(LocalPurchaseItem item) =>
      ((double.tryParse(_quantities[item.id]?.text.trim() ?? '') ?? 0) * 1000)
          .round();

  int _unitCostOf(LocalPurchaseItem item) => item.netUnitCostPiasters > 0
      ? item.netUnitCostPiasters
      : item.unitCostPiasters;

  int get _total {
    var sum = 0;
    for (final item in _items) {
      final qty = _qtyOf(item);
      if (qty <= 0) continue;
      sum += (qty * _unitCostOf(item) + 500) ~/ 1000;
    }
    return sum;
  }

  Future<void> _save() async {
    final lines = <PurchaseReturnLineInput>[];
    for (final item in _items) {
      final qty = _qtyOf(item);
      if (qty <= 0) continue;
      final remaining = item.quantityThousandths - item.returnedQtyThousandths;
      if (qty > remaining) {
        setState(
          () => _error =
              'الكمية المرتجعة أكبر من المتاح لـ ${_products[item.productId]?.name ?? item.productId}',
        );
        return;
      }
      lines.add(
        PurchaseReturnLineInput(
          purchaseItemId: item.id,
          quantityThousandths: qty,
        ),
      );
    }
    if (lines.isEmpty) {
      setState(() => _error = 'أدخل كمية لصنف واحد على الأقل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final result = await _service.createReturn(
        PurchaseReturnRequest(
          returnId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          returnNumber: 'PRET-${DateTime.now().millisecondsSinceEpoch}',
          originalPurchaseId: widget.purchase.id,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          lines: lines,
          refundCash: _refundCash,
          reason: _reason.text.trim(),
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (mounted) Navigator.of(context).pop(result);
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
    return AlertDialog(
      title: Text('مرتجع مشتريات ${widget.purchase.purchaseNumber ?? ''}'),
      content: SizedBox(
        width: 640,
        height: 460,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (_items.isEmpty)
                    const Text('كل أصناف الفاتورة مرتجعة بالفعل.')
                  else
                    Expanded(
                      child: ListView(
                        children: [
                          for (final item in _items)
                            Padding(
                              padding: const EdgeInsets.only(bottom: 6),
                              child: Row(
                                children: [
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      _products[item.productId]?.name ??
                                          item.productId ??
                                          '',
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  Expanded(
                                    flex: 3,
                                    child: Text(
                                      'مشتري ${item.quantityThousandths / 1000} • '
                                      'مرتجع ${item.returnedQtyThousandths / 1000}',
                                      style: theme.textTheme.bodySmall,
                                    ),
                                  ),
                                  const SizedBox(width: 8),
                                  SizedBox(
                                    width: 100,
                                    child: TextField(
                                      controller: _quantities[item.id],
                                      keyboardType:
                                          const TextInputType.numberWithOptions(
                                            decimal: true,
                                          ),
                                      onChanged: (_) => setState(() {}),
                                      decoration: const InputDecoration(
                                        labelText: 'الكمية',
                                        isDense: true,
                                        border: OutlineInputBorder(),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ),
                        ],
                      ),
                    ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: DropdownButtonFormField<bool>(
                          initialValue: _refundCash,
                          decoration: const InputDecoration(
                            labelText: 'طريقة التسوية',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                          items: const [
                            DropdownMenuItem(
                              value: false,
                              child: Text('خصم من حساب المورد'),
                            ),
                            DropdownMenuItem(
                              value: true,
                              child: Text('استرداد نقدي من الخزينة'),
                            ),
                          ],
                          onChanged: (value) =>
                              setState(() => _refundCash = value ?? false),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _reason,
                          decoration: const InputDecoration(
                            labelText: 'سبب الإرجاع',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'الإجمالي: ${formatEgp(_total)}',
                    style: theme.textTheme.titleMedium,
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
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy || _loading ? null : _save,
          child: const Text('حفظ المرتجع'),
        ),
      ],
    );
  }
}
