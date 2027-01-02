import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../core/theme/mkd_theme.dart';
import '../../../core/utils/discount_calc.dart';
import '../../../core/utils/workstation_document_numbers.dart';
import '../../../core/widgets/discount_input.dart';
import '../../../data/local/phase1_db.dart';
import '../../products/application/product_catalog_service.dart';
import '../../products/domain/product_filter.dart';
import '../../products/presentation/product_filter_bar.dart';
import '../application/pos_cart_controller.dart';
import '../application/pos_checkout_service.dart';
import '../application/pos_deposit_service.dart';
import 'customer_picker.dart';
import 'installments_page.dart';
import 'invoice_actions.dart';
import 'invoice_printing.dart';
import 'pos_invoice_lookup.dart';
import 'pos_returns_deposits.dart';
import 'pos_services_and_payments.dart';
import 'quotations_page.dart';

/// One complete offline flow: pick products -> cart -> checkout -> receipt print.
class PosPage extends StatefulWidget {
  const PosPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    required this.cart,
    this.printPreferences,
    this.canCancelInvoice = false,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final PosCartController cart;
  final PrintPreferencesStore? printPreferences;
  final bool canCancelInvoice;

  @override
  State<PosPage> createState() => _PosPageState();
}

class _PosPageState extends State<PosPage> {
  final _discount = TextEditingController();
  final _paid = TextEditingController();
  final _search = TextEditingController();
  final _cart = <String, int>{}; // productId -> qty thousandths
  final _lineDiscounts = <String, TextEditingController>{};
  final _lineDiscountModes = <String, DiscountMode>{};
  DiscountMode _invoiceDiscountMode = DiscountMode.cash;
  int _compactTab = 0;
  List<LocalProduct> _products = const [];
  Map<String, int> _stockByProduct = const {};
  List<LocalCustomer> _customers = const [];
  String? _customerId;
  String _paymentMethod = 'cash';
  PosSaleServices _services = const PosSaleServices();
  bool _loading = true;
  bool _busy = false;
  String? _error;
  PosCheckoutResult? _last;
  ProductFilter _filter = const ProductFilter();
  List<SupplierFilterOption> _suppliers = const [];
  Map<String, String> _productSupplier = const {};
  String? _branchLabel;
  String? _employeeLabel;
  String? _storeName;

  late final PosCheckoutService _service = PosCheckoutService(db: widget.db);

  @override
  void initState() {
    super.initState();
    _restoreDraft();
    _loadProducts();
    _loadCustomers();
    _loadFilterData();
    _loadIdentityLabels();
  }

  void _restoreDraft() {
    _cart.addAll(widget.cart.quantities);
    widget.cart.lineDiscountTexts.forEach((productId, text) {
      _lineDiscounts[productId] = TextEditingController(text: text);
      _lineDiscountModes[productId] =
          widget.cart.lineDiscountModes[productId] ?? DiscountMode.cash;
    });
    _discount.text = widget.cart.invoiceDiscountText;
    _invoiceDiscountMode = widget.cart.invoiceDiscountMode;
    _paid.text = widget.cart.paidText;
    _customerId = widget.cart.customerId;
    _paymentMethod = widget.cart.paymentMethod;
    _services = widget.cart.services;
  }

  /// Copies the in-progress sale into the session cart so it survives a
  /// section switch (called on dispose, clear and checkout).
  void _persistDraft() {
    widget.cart.save(
      quantities: _cart,
      lineDiscountTexts: {
        for (final entry in _lineDiscounts.entries) entry.key: entry.value.text,
      },
      lineDiscountModes: {
        for (final entry in _lineDiscountModes.entries) entry.key: entry.value,
      },
      invoiceDiscountText: _discount.text,
      invoiceDiscountMode: _invoiceDiscountMode,
      paidText: _paid.text,
      customerId: _customerId,
      paymentMethod: _paymentMethod,
      services: _services,
    );
  }

  Future<void> _loadIdentityLabels() async {
    final branch = await (widget.db.select(
      widget.db.localBranches,
    )..where((t) => t.id.equals(widget.branchId))).getSingleOrNull();
    final profile = await (widget.db.select(
      widget.db.localUserProfiles,
    )..where((t) => t.id.equals(widget.employeeId))).getSingleOrNull();
    final settingsRows = await widget.db
        .select(widget.db.localInvoiceSettings)
        .get();
    LocalInvoiceSetting? settings;
    for (final row in settingsRows) {
      if (row.branchId == widget.branchId) {
        settings = row;
        break;
      }
    }
    if (settings == null) {
      for (final row in settingsRows) {
        if (row.branchId == null) {
          settings = row;
          break;
        }
      }
    }
    settings ??= settingsRows.isEmpty ? null : settingsRows.first;
    if (!mounted) return;
    setState(() {
      _branchLabel = branch == null ? null : '${branch.code} - ${branch.name}';
      _employeeLabel = profile?.fullName ?? profile?.username;
      _storeName = settings?.storeName;
    });
  }

  String get _branchName => _branchLabel ?? widget.branchId;
  String get _employeeName => _employeeLabel ?? widget.employeeId;
  String get _storeNameOrFallback => _storeName ?? 'مدير المتجر';

  /// The customer's recorded account balance (net debt/credit), which is what
  /// the invoice balance line must show - not the sum of invoice remainders.
  int? _customerAccountBalance(String? customerId) {
    if (customerId == null) return null;
    for (final customer in _customers) {
      if (customer.id == customerId) return customer.balancePiasters;
    }
    return null;
  }

  Future<void> _loadFilterData() async {
    final catalog = ProductCatalogService(db: widget.db);
    final suppliers = await catalog.suppliers();
    final supplierByProduct = widget.isOwnerDevice
        ? await catalog.supplierByProduct()
        : <String, String>{};
    if (!mounted) return;
    setState(() {
      _suppliers = [
        for (final supplier in suppliers)
          SupplierFilterOption(
            id: supplier.id,
            name: supplier.name ?? supplier.id,
          ),
      ];
      _productSupplier = supplierByProduct;
    });
  }

  @override
  void dispose() {
    _persistDraft();
    _discount.dispose();
    _paid.dispose();
    _search.dispose();
    for (final controller in _lineDiscounts.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadProducts() async {
    // The whole active catalog: the POS filters it in memory (works offline),
    // and a hard cap silently hides every product after the first page.
    final rows =
        await (widget.db.select(widget.db.localProducts)
              ..where((t) => t.isActive.equals(true))
              ..orderBy([(t) => OrderingTerm.asc(t.name)]))
            .get();
    final ids = [for (final row in rows) row.id];
    final stockByProduct = <String, int>{for (final id in ids) id: 0};
    if (ids.isNotEmpty) {
      final stocks =
          await (widget.db.select(widget.db.localBranchStock)..where(
                (t) =>
                    t.branchId.equals(widget.branchId) & t.productId.isIn(ids),
              ))
              .get();
      final deltas =
          await (widget.db.select(widget.db.localStockDeltas)..where(
                (t) =>
                    t.branchId.equals(widget.branchId) &
                    t.productId.isIn(ids) &
                    t.confirmed.equals(false),
              ))
              .get();
      for (final stock in stocks) {
        final sellable =
            stock.serverQuantityThousandths -
            stock.serverReservedQtyThousandths;
        stockByProduct.update(
          stock.productId,
          (value) => value + sellable,
          ifAbsent: () => sellable,
        );
      }
      for (final delta in deltas) {
        final sellable =
            delta.qtyDeltaThousandths - delta.reservedDeltaThousandths;
        stockByProduct.update(
          delta.productId,
          (value) => value + sellable,
          ifAbsent: () => sellable,
        );
      }
    }
    if (!mounted) return;
    setState(() {
      _products = rows;
      _stockByProduct = stockByProduct;
      _loading = false;
    });
  }

  Future<void> _loadCustomers() async {
    final rows = await (widget.db.select(
      widget.db.localCustomers,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    if (mounted) setState(() => _customers = rows);
  }

  Future<void> _addCustomer() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('عميل جديد'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'الاسم'),
            ),
            TextField(
              controller: phone,
              decoration: const InputDecoration(labelText: 'الهاتف'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('حفظ'),
          ),
        ],
      ),
    );
    if (saved != true) {
      name.dispose();
      phone.dispose();
      return;
    }
    final id = const Uuid().v4();
    final txUuid = const Uuid().v4();
    final now = DateTime.now().toUtc();
    final trimmedName = name.text.trim();
    final trimmedPhone = phone.text.trim();
    name.dispose();
    phone.dispose();
    if (trimmedName.isEmpty) {
      if (mounted) setState(() => _error = 'أدخل اسم العميل.');
      return;
    }
    try {
      await widget.db.transaction(() async {
        await widget.db
            .into(widget.db.localCustomers)
            .insert(
              LocalCustomersCompanion.insert(
                id: id,
                clientTxUuid: Value(txUuid),
                name: Value(trimmedName),
                phone: Value(trimmedPhone),
                lastActivityAt: Value(now),
              ),
            );
        await widget.db
            .into(widget.db.syncOutbox)
            .insert(
              SyncOutboxCompanion.insert(
                id: const Uuid().v4(),
                clientTxUuid: txUuid,
                eventType: 'sync_party',
                payloadJson: jsonEncode({
                  'party_type': 'customer',
                  'id': id,
                  'name': trimmedName,
                  'phone': trimmedPhone,
                  'p_client_tx_uuid': txUuid,
                  'p_client_created_at': now.toIso8601String(),
                  'p_sync_protocol_version': 1,
                }),
                createdAt: now,
              ),
            );
      });
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
      return;
    }
    if (!mounted) return;
    setState(() {
      _customerId = id;
      _error = null;
    });
    await _loadCustomers();
  }

  LocalProduct? _product(String id) {
    for (final product in _products) {
      if (product.id == id) return product;
    }
    return null;
  }

  String get _customerLabel {
    if (_customerId == null) return 'عميل نقدي';
    for (final customer in _customers) {
      if (customer.id == _customerId) {
        return customer.name ?? customer.id;
      }
    }
    return _customerId!;
  }

  Future<void> _pickCustomer() async {
    final result = await pickCustomer(
      context,
      customers: _customers,
      selectedId: _customerId,
    );
    if (result == null || !mounted) return;
    if (result.createNew) {
      await _addCustomer();
      return;
    }
    setState(() {
      _customerId = result.customerId;
      _error = null;
    });
  }

  int _lineGrossPiasters(LocalProduct product, int qtyThousandths) =>
      (qtyThousandths * product.sellingPricePiasters + 500) ~/ 1000;

  int _lineDiscountPiasters(LocalProduct product, int qtyThousandths) {
    final gross = _lineGrossPiasters(product, qtyThousandths);
    return resolveDiscountPiasters(
      text: _lineDiscounts[product.id]?.text ?? '',
      mode: _lineDiscountModes[product.id] ?? DiscountMode.cash,
      basePiasters: gross,
    );
  }

  int _lineNetPiasters(LocalProduct product, int qtyThousandths) {
    final gross = _lineGrossPiasters(product, qtyThousandths);
    final discount = _lineDiscountPiasters(product, qtyThousandths);
    return gross - (discount > gross ? gross : discount);
  }

  int get _subtotal {
    var sum = 0;
    _cart.forEach((productId, qty) {
      final product = _product(productId);
      if (product != null) sum += _lineNetPiasters(product, qty);
    });
    return sum;
  }

  /// Sum of line discounts actually applied (clamped to each line gross), so
  /// it always matches the difference between gross items and subtotal.
  int get _lineDiscountTotalPiasters {
    var sum = 0;
    _cart.forEach((productId, qty) {
      final product = _product(productId);
      if (product == null) return;
      final gross = _lineGrossPiasters(product, qty);
      final discount = _lineDiscountPiasters(product, qty);
      sum += discount > gross ? gross : discount;
    });
    return sum;
  }

  int get _appliedInvoiceDiscountPiasters {
    final discount = _discountPiasters;
    return discount > _subtotal ? _subtotal : discount;
  }

  int get _editedPaidPiasters => _egpToPiasters(_paid.text);

  void _showStockNotice(LocalProduct product) {
    final available = _stockByProduct[product.id] ?? 0;
    final message = available <= 0
        ? '${product.name}: غير متوفر بالمخزون.'
        : '${product.name}: الكمية المتاحة بالمخزون '
              '${formatQuantity(available / 1000)} ${product.unit} فقط.';
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(content: Text(message), duration: const Duration(seconds: 2)),
      );
  }

  void _addProductToCart(LocalProduct product) {
    if (_busy) return;
    final available = _stockByProduct[product.id] ?? 0;
    final current = _cart[product.id] ?? 0;
    if (available <= 0 || current + 1000 > available) {
      _showStockNotice(product);
      return;
    }
    setState(() {
      _error = null;
      _lineDiscounts.putIfAbsent(product.id, () => TextEditingController());
      _cart.update(product.id, (qty) => qty + 1000, ifAbsent: () => 1000);
    });
  }

  void _removeCartLine(String productId) {
    setState(() {
      _error = null;
      _cart.remove(productId);
      _lineDiscounts.remove(productId)?.dispose();
      _lineDiscountModes.remove(productId);
    });
  }

  void _decreaseCartQty(String productId) {
    final current = _cart[productId];
    if (current == null) return;
    final next = current - 1000;
    if (next <= 0) {
      _removeCartLine(productId);
    } else {
      setState(() {
        _error = null;
        _cart[productId] = next;
      });
    }
  }

  void _increaseCartQty(String productId) {
    if (_busy || !_cart.containsKey(productId)) return;
    final product = _product(productId);
    final available = _stockByProduct[productId] ?? 0;
    if (product != null && _cart[productId]! + 1000 > available) {
      _showStockNotice(product);
      return;
    }
    setState(() {
      _error = null;
      _cart[productId] = _cart[productId]! + 1000;
    });
  }

  Future<void> _editLineQuantity(LocalProduct product) async {
    final current = _cart[product.id] ?? 0;
    final available = _stockByProduct[product.id] ?? 0;
    final result = await showDialog<int>(
      context: context,
      builder: (context) => _QuantityDialog(
        productName: product.name,
        unit: product.unit,
        initialThousandths: current,
        availableThousandths: available,
      ),
    );
    if (result == null || !mounted) return;
    setState(() {
      _error = null;
      _cart[product.id] = result;
    });
  }

  void _clearSearchAndFilters() {
    _search.clear();
    setState(() => _filter = const ProductFilter());
  }

  List<LocalProduct> _filteredProducts() {
    final query = _search.text.trim().toLowerCase();
    return _products.where((product) {
      final matchesSearch =
          query.isEmpty ||
          product.name.toLowerCase().contains(query) ||
          product.code.toLowerCase().contains(query);
      return matchesSearch &&
          _filter.matches(
            brand: product.brand,
            category: product.category,
            model: product.model,
            supplierId: _productSupplier[product.id],
          );
    }).toList();
  }

  /// Barcode/quick-entry helper: Enter adds an exact code match (or the single
  /// remaining search result) straight to the cart and clears the search box.
  void _submitSearch(String value) {
    final query = value.trim();
    if (query.isEmpty) return;
    LocalProduct? match;
    for (final product in _products) {
      if (product.code.toLowerCase() == query.toLowerCase()) {
        match = product;
        break;
      }
    }
    if (match == null) {
      final hits = _filteredProducts();
      if (hits.length == 1) match = hits.first;
    }
    if (match == null) return;
    _search.clear();
    _addProductToCart(match);
    // Rebuild the catalog even if the add was rejected by the stock cap.
    setState(() {});
  }

  int get _discountPiasters => resolveDiscountPiasters(
    text: _discount.text,
    mode: _invoiceDiscountMode,
    basePiasters: _subtotal,
  );

  static int _egpToPiasters(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }

  int get _total {
    final afterDiscount = _subtotal - _discountPiasters;
    final goods = afterDiscount < 0 ? 0 : afterDiscount;
    return goods + _services.totalPiasters;
  }

  Future<void> _checkout() async {
    if (_busy || _cart.isEmpty) return;
    if (_paid.text.trim().isNotEmpty && _egpToPiasters(_paid.text) < 0) {
      setState(() => _error = 'المبلغ المدفوع لا يمكن أن يكون سالباً.');
      return;
    }
    if (_paymentMethod == 'customer_credit' && _customerId == null) {
      setState(() => _error = 'البيع الآجل يتطلب اختيار عميل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final balanceBefore = _customerAccountBalance(_customerId);
    try {
      final lines = <PosSaleLineInput>[];
      for (final entry in _cart.entries) {
        final product = _product(entry.key);
        if (product == null) continue;
        lines.add(
          PosSaleLineInput(
            productId: product.id,
            productCode: product.code,
            productName: product.name,
            quantityThousandths: entry.value,
            unitPricePiasters: product.sellingPricePiasters,
            lineDiscountPiasters: _lineDiscountPiasters(product, entry.value),
          ),
        );
      }
      final invoiceNumber = await WorkstationDocumentNumbers(widget.db)
          .nextNumber('POS');
      final result = await _service.checkout(
        PosCheckoutRequest(
          invoiceId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          invoiceNumber: invoiceNumber,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          customerId: _customerId,
          lines: lines,
          invoiceDiscountPiasters: _discountPiasters,
          paidPiasters: _paid.text.trim().isEmpty
              ? _total
              : _egpToPiasters(_paid.text),
          paymentMethod: _paymentMethod,
          services: _services,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (!mounted) return;
      setState(() {
        _last = result;
        _cart.clear();
        _compactTab = 0;
        _services = const PosSaleServices();
        for (final controller in _lineDiscounts.values) {
          controller.dispose();
        }
        _lineDiscounts.clear();
        _lineDiscountModes.clear();
        _invoiceDiscountMode = DiscountMode.cash;
        _discount.clear();
        _paid.clear();
      });
      widget.cart.clear();
      await _loadProducts();
      await _loadCustomers();
      if (!mounted) return;
      // Read the balance actually stored by the checkout, not an estimate.
      final balanceAfter = _customerAccountBalance(_customerId);
      await _showReceipt(
        result,
        previousBalancePiasters: balanceBefore,
        currentBalancePiasters: balanceAfter,
      );
    } on StockShortageException catch (error) {
      if (mounted) {
        final details = error.shortages
            .map(
              (s) =>
                  '• ${s.productName}: متاح ${s.availableThousandths / 1000}، مطلوب ${s.requestedThousandths / 1000}'
                  '${s.setHints.isEmpty ? '' : '\n   يمكن تفكيك الطقم: ${s.setHints.join('، ')}'}',
            )
            .join('\n');
        setState(() => _error = 'المخزون غير كافٍ لهذه الأصناف:\n$details');
      }
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _reserveDeposit() async {
    if (_cart.isEmpty) return;
    final lines = <DepositLineInput>[];
    for (final entry in _cart.entries) {
      final product = _product(entry.key);
      if (product == null) continue;
      lines.add(
        DepositLineInput(
          productId: product.id,
          productCode: product.code,
          productName: product.name,
          quantityThousandths: entry.value,
          unitPricePiasters: product.sellingPricePiasters,
        ),
      );
    }
    final result = await showCreateDepositDialog(
      context,
      db: widget.db,
      branchId: widget.branchId,
      employeeId: widget.employeeId,
      isOwnerDevice: widget.isOwnerDevice,
      lines: lines,
      invoiceDiscountPiasters: _discountPiasters,
      totalPiasters: _total,
      customerId: _customerId,
    );
    if (result == null || !mounted) return;
    setState(() {
      _cart.clear();
      for (final controller in _lineDiscounts.values) {
        controller.dispose();
      }
      _lineDiscounts.clear();
      _lineDiscountModes.clear();
      _invoiceDiscountMode = DiscountMode.cash;
      _discount.clear();
      _paid.clear();
    });
    widget.cart.clear();
    await _loadProducts();
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم الحجز ${result.invoiceNumber} • عربون ${formatEgp(result.paidPiasters)}',
        ),
      ),
    );
  }

  Future<void> _openReturns() async {
    await showReturnDialog(
      context,
      db: widget.db,
      branchId: widget.branchId,
      employeeId: widget.employeeId,
      isOwnerDevice: widget.isOwnerDevice,
      printPreferences: widget.printPreferences,
    );
    if (mounted) await _loadProducts();
  }

  Future<void> _openQuotations() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => QuotationsPage(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
      ),
    ),
  );

  Future<void> _openInstallments() => Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => InstallmentsPage(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
      ),
    ),
  );

  Future<void> _openDeposits() async {
    await showDepositsDialog(
      context,
      db: widget.db,
      branchId: widget.branchId,
      employeeId: widget.employeeId,
      isOwnerDevice: widget.isOwnerDevice,
    );
    if (mounted) await _loadProducts();
  }

  Future<void> _openServices() async {
    final result = await showPosServicesDialog(
      context,
      db: widget.db,
      initial: _services,
    );
    if (result != null && mounted) setState(() => _services = result);
  }

  Future<void> _openCreditPayment() => showCreditPaymentDialog(
    context,
    db: widget.db,
    branchId: widget.branchId,
    employeeId: widget.employeeId,
    isOwnerDevice: widget.isOwnerDevice,
    printPreferences: widget.printPreferences,
  );

  Future<void> _openInvoices() async {
    final selection = await showInvoiceLookupDialog(
      context,
      db: widget.db,
      canCancel: widget.canCancelInvoice,
    );
    if (selection == null || !mounted) return;
    final invoice = selection.invoice;
    if (selection.action == InvoiceLookupAction.cancel) {
      await showCancelInvoiceDialog(
        context,
        db: widget.db,
        invoice: invoice,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
        canCancelInvoice: widget.canCancelInvoice,
      );
      if (mounted) await _loadProducts();
      return;
    }
    final items = await (widget.db.select(
      widget.db.localSalesInvoiceItems,
    )..where((t) => t.invoiceId.equals(invoice.id))).get();
    final products = await widget.db.select(widget.db.localProducts).get();
    final productById = {for (final product in products) product.id: product};
    var customerName = 'عميل نقدي';
    int? customerBalance;
    if (invoice.customerId != null) {
      final customer = await (widget.db.select(
        widget.db.localCustomers,
      )..where((t) => t.id.equals(invoice.customerId!))).getSingleOrNull();
      customerName = customer?.name ?? invoice.customerId!;
      customerBalance = customer?.balancePiasters;
    }
    if (!mounted) return;
    await printInvoiceDocument(
      context,
      db: widget.db,
      invoice: invoice,
      items: items,
      products: productById,
      storeName: _storeNameOrFallback,
      branchName: _branchName,
      employeeName: _employeeName,
      customerName: customerName,
      customerBalancePiasters: customerBalance,
      preferencesStore: widget.printPreferences,
    );
  }

  Future<void> _clearCart() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إفراغ السلة؟'),
        content: const Text('سيتم حذف كل الأصناف والخصومات من السلة.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('رجوع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('إفراغ'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    setState(() {
      _cart.clear();
      for (final controller in _lineDiscounts.values) {
        controller.dispose();
      }
      _lineDiscounts.clear();
      _lineDiscountModes.clear();
      _invoiceDiscountMode = DiscountMode.cash;
      _discount.clear();
      _paid.clear();
      _services = const PosSaleServices();
    });
    _persistDraft();
  }

  Future<void> _showReceipt(
    PosCheckoutResult result, {
    int? previousBalancePiasters,
    int? currentBalancePiasters,
  }) async {
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تم الحفظ محلياً'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('رقم الفاتورة: ${result.invoiceNumber}'),
            Text('الإجمالي: ${formatEgp(result.totalPiasters)}'),
            Text('المدفوع: ${formatEgp(result.paidPiasters)}'),
            Text('المتبقي: ${formatEgp(result.remainingPiasters)}'),
            Text('الباقي للعميل: ${formatEgp(result.changePiasters)}'),
            if (currentBalancePiasters != null)
              Text(
                previousBalancePiasters != null &&
                        previousBalancePiasters != currentBalancePiasters
                    ? 'رصيد العميل: ${formatEgp(previousBalancePiasters)} ← '
                          '${formatEgp(currentBalancePiasters)}'
                    : 'رصيد العميل: ${formatEgp(currentBalancePiasters)}',
              ),
            if (result.customerCreditAppliedPiasters > 0)
              Text(
                'من رصيد العميل: '
                '${formatEgp(result.customerCreditAppliedPiasters)}',
              ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
          ElevatedButton.icon(
            onPressed: () => showInvoicePrintOptions(
              context,
              invoiceNumber: result.invoiceNumber,
              preferencesStore: widget.printPreferences,
              buildDocument:
                  (reprintCopy, {bool includeServicesInInvoice = true}) =>
                      result.toPrintData(
                        storeName: _storeNameOrFallback,
                        branchName: _branchName,
                        employeeName: _employeeName,
                        customerName: _customerLabel,
                        formattedDate: DateTime.now()
                            .toString()
                            .split('.')
                            .first,
                        reprintCopy: reprintCopy,
                        previousBalancePiasters: previousBalancePiasters,
                        currentBalancePiasters: currentBalancePiasters,
                        includeServices: includeServicesInInvoice,
                      ),
              buildServicesReceipt: result.services.isEmpty
                  ? null
                  : (reprintCopy) => result.toServicesReceiptData(
                      storeName: _storeNameOrFallback,
                      branchName: _branchName,
                      employeeName: _employeeName,
                      customerName: _customerLabel,
                      formattedDate: DateTime.now().toString().split('.').first,
                      reprintCopy: reprintCopy,
                    ),
            ),
            icon: const Icon(Icons.print),
            label: const Text('طباعة'),
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (_loading) return const Center(child: CircularProgressIndicator());
    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 900;
        if (!compact) {
          return Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Expanded(child: _buildCatalog(context)),
              const VerticalDivider(width: 1),
              SizedBox(width: 390, child: _buildCart(context)),
            ],
          );
        }
        return Column(
          children: [
            _buildCompactTabs(context),
            const Divider(height: 1),
            Expanded(
              child: _compactTab == 0
                  ? _buildCatalog(context)
                  : _buildCart(context),
            ),
          ],
        );
      },
    );
  }

  Widget _buildCompactTabs(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    Widget tab({
      required bool selected,
      required IconData icon,
      required String label,
      required VoidCallback onTap,
    }) {
      final foreground = selected ? colors.primary : colors.onSurfaceVariant;
      return Expanded(
        child: Material(
          color: selected
              ? colors.primaryContainer.withValues(alpha: 0.55)
              : Colors.transparent,
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 12),
              child: Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, color: foreground),
                  const SizedBox(width: 8),
                  Text(
                    label,
                    style: theme.textTheme.titleSmall?.copyWith(
                      color: foreground,
                      fontWeight: selected ? FontWeight.w800 : FontWeight.w600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      );
    }

    return Material(
      color: colors.surface,
      child: Row(
        children: [
          tab(
            selected: _compactTab == 0,
            icon: Icons.grid_view_rounded,
            label: 'المنتجات',
            onTap: () => setState(() => _compactTab = 0),
          ),
          tab(
            selected: _compactTab == 1,
            icon: Icons.shopping_cart_outlined,
            label: _cart.isEmpty ? 'السلة' : 'السلة (${_cart.length})',
            onTap: () => setState(() => _compactTab = 1),
          ),
        ],
      ),
    );
  }

  Widget _buildCatalog(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final filtered = _filteredProducts();
    final brands = {
      for (final product in _products)
        if (product.brand != null) product.brand!,
    }.toList()..sort();
    final categories = {
      for (final product in _products) product.category,
    }.toList()..sort();
    final models = {
      for (final product in _products)
        if (product.model != null) product.model!,
    }.toList()..sort();
    final hasActiveFilters = _filter.isActive || _search.text.trim().isNotEmpty;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _search,
            autofocus: true,
            textInputAction: TextInputAction.search,
            onChanged: (_) => setState(() {}),
            onSubmitted: _submitSearch,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search),
              hintText: 'ابحث بالاسم أو الكود أو امسح الباركود',
              border: const OutlineInputBorder(),
              filled: true,
              fillColor: colors.surface,
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'مسح البحث',
                      icon: const Icon(Icons.close),
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                      },
                    ),
            ),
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
            onChanged: (next) => setState(() => _filter = next),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
          child: Row(
            children: [
              Icon(
                Icons.inventory_2_outlined,
                size: 16,
                color: colors.onSurfaceVariant,
              ),
              const SizedBox(width: 6),
              Text(
                'عدد الأصناف: ${filtered.length}',
                style: theme.textTheme.labelMedium?.copyWith(
                  color: colors.onSurfaceVariant,
                ),
              ),
              const Spacer(),
              if (hasActiveFilters)
                TextButton.icon(
                  onPressed: _clearSearchAndFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined, size: 18),
                  label: const Text('مسح البحث والفلاتر'),
                ),
            ],
          ),
        ),
        Expanded(
          child: filtered.isEmpty
              ? _buildCatalogEmpty(hasActiveFilters)
              : ListView.separated(
                  padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
                  itemCount: filtered.length,
                  separatorBuilder: (context, index) =>
                      const SizedBox(height: 8),
                  itemBuilder: (context, index) =>
                      _buildProductTile(context, filtered[index]),
                ),
        ),
      ],
    );
  }

  Widget _buildCatalogEmpty(bool hasActiveFilters) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.search_off_rounded, size: 56, color: colors.outline),
            const SizedBox(height: 12),
            Text(
              hasActiveFilters
                  ? 'لا توجد منتجات مطابقة للبحث أو الفلاتر.'
                  : 'لا توجد منتجات. زامن المنتجات من الخادم أو أضفها أولاً.',
              textAlign: TextAlign.center,
              style: theme.textTheme.bodyLarge?.copyWith(
                color: colors.onSurfaceVariant,
              ),
            ),
            if (hasActiveFilters) ...[
              const SizedBox(height: 8),
              TextButton.icon(
                onPressed: _clearSearchAndFilters,
                icon: const Icon(Icons.filter_alt_off_outlined),
                label: const Text('مسح البحث والفلاتر'),
              ),
            ],
          ],
        ),
      ),
    );
  }

  Widget _buildProductTile(BuildContext context, LocalProduct product) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final available = _stockByProduct[product.id] ?? 0;
    final shownAvailable = available < 0 ? 0 : available;
    final inCart = _cart[product.id] ?? 0;
    final outOfStock = available <= 0;
    final lowStock =
        !outOfStock &&
        product.minStockThousandths > 0 &&
        available <= product.minStockThousandths;
    final stockBackground = outOfStock
        ? colors.errorContainer
        : lowStock
        ? const Color(0xFFFFF4E5)
        : colors.surfaceContainerHighest;
    final stockForeground = outOfStock
        ? colors.onErrorContainer
        : lowStock
        ? MkdTheme.warning
        : colors.onSurfaceVariant;
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: outOfStock || _busy ? null : () => _addProductToCart(product),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
          child: Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: outOfStock
                      ? colors.surfaceContainerHighest
                      : colors.primaryContainer,
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(
                  Icons.inventory_2_outlined,
                  color: outOfStock
                      ? colors.onSurfaceVariant
                      : colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Row(
                      children: [
                        Flexible(
                          child: Text(
                            product.code,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.textTheme.bodySmall?.copyWith(
                              color: colors.onSurfaceVariant,
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          formatEgp(product.sellingPricePiasters),
                          style: theme.textTheme.titleSmall?.copyWith(
                            color: colors.primary,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Wrap(
                      spacing: 6,
                      runSpacing: 4,
                      children: [
                        _StatusBadge(
                          label: outOfStock
                              ? 'غير متوفر'
                              : 'متاح: ${formatQuantity(shownAvailable / 1000)} ${product.unit}',
                          backgroundColor: stockBackground,
                          foregroundColor: stockForeground,
                        ),
                        if (inCart > 0)
                          _StatusBadge(
                            label: 'في السلة: ${formatQuantity(inCart / 1000)}',
                            backgroundColor: colors.primaryContainer,
                            foregroundColor: colors.onPrimaryContainer,
                          ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              IconButton.filledTonal(
                tooltip: outOfStock ? 'غير متوفر بالمخزون' : 'إضافة إلى السلة',
                icon: const Icon(Icons.add_shopping_cart),
                onPressed: outOfStock || _busy
                    ? null
                    : () => _addProductToCart(product),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildEmptyCart(ThemeData theme) {
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 24, horizontal: 12),
      child: Column(
        children: [
          Icon(Icons.shopping_cart_outlined, size: 48, color: colors.outline),
          const SizedBox(height: 8),
          Text(
            'السلة فارغة',
            style: theme.textTheme.titleMedium?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'اضغط على منتج لإضافته إلى السلة، أو ابحث بالكود ثم اضغط Enter.',
            textAlign: TextAlign.center,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCart(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 8, 6),
          child: Row(
            children: [
              Icon(
                Icons.shopping_cart_outlined,
                size: 22,
                color: colors.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'السلة',
                style: theme.textTheme.titleLarge?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(width: 8),
              if (_cart.isNotEmpty)
                _StatusBadge(
                  label: '${_cart.length} صنف',
                  backgroundColor: colors.primaryContainer,
                  foregroundColor: colors.onPrimaryContainer,
                ),
              const Spacer(),
              IconButton(
                tooltip: 'إفراغ السلة',
                icon: const Icon(Icons.remove_shopping_cart_outlined),
                onPressed: _cart.isEmpty ? null : _clearCart,
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView(
            padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
            children: [
              if (_cart.isEmpty)
                _buildEmptyCart(theme)
              else ...[
                for (final entry in _cart.entries)
                  if (_product(entry.key) case final product?)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 8),
                      child: _buildCartLine(context, product, entry.value),
                    ),
                const SizedBox(height: 4),
                _buildSaleOptions(context),
              ],
              const SizedBox(height: 8),
              _buildCustomerRow(context),
              const SizedBox(height: 8),
              _buildQuickActions(context),
              if (_last != null) ...[
                const SizedBox(height: 8),
                Text(
                  'آخر فاتورة: ${_last!.invoiceNumber}',
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: colors.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (_cart.isNotEmpty) _buildCheckoutFooter(context),
      ],
    );
  }

  Widget _buildCartLine(BuildContext context, LocalProduct product, int qty) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final available = _stockByProduct[product.id] ?? 0;
    final overStock = qty > available;
    final gross = _lineGrossPiasters(product, qty);
    final discount = _lineDiscountPiasters(product, qty);
    final appliedDiscount = discount > gross ? gross : discount;
    final lineTotal = gross - appliedDiscount;
    return Container(
      padding: const EdgeInsets.fromLTRB(12, 8, 8, 10),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: overStock ? colors.error : colors.outlineVariant,
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      product.name,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'سعر الصنف: ${formatEgp(product.sellingPricePiasters)}',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                tooltip: 'حذف الصنف',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close, size: 18),
                onPressed: () => _removeCartLine(product.id),
              ),
            ],
          ),
          const SizedBox(height: 2),
          Row(
            children: [
              _QtyButton(
                icon: Icons.remove,
                tooltip: 'تقليل الكمية',
                onPressed: () => _decreaseCartQty(product.id),
              ),
              SizedBox(
                width: 44,
                child: Tooltip(
                  message: 'اضغط لتعديل الكمية',
                  child: InkWell(
                    borderRadius: BorderRadius.circular(8),
                    onTap: () => _editLineQuantity(product),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        vertical: 7,
                        horizontal: 2,
                      ),
                      child: Text(
                        formatQuantity(qty / 1000),
                        textAlign: TextAlign.center,
                        style: theme.textTheme.titleMedium?.copyWith(
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              _QtyButton(
                icon: Icons.add,
                tooltip: 'زيادة الكمية',
                onPressed: () => _increaseCartQty(product.id),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: AlignmentDirectional.centerEnd,
                  child: Text(
                    'الإجمالي: ${formatEgp(lineTotal)}',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      fontWeight: FontWeight.w800,
                      color: colors.primary,
                    ),
                  ),
                ),
              ),
            ],
          ),
          if (appliedDiscount > 0)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                'الخصم: -${formatEgp(appliedDiscount)}',
                style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
              ),
            ),
          if (overStock)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text(
                available <= 0
                    ? 'غير متوفر بالمخزون حالياً.'
                    : 'الكمية أكبر من المتاح بالمخزون '
                          '(${formatQuantity(available / 1000)} ${product.unit}).',
                style: theme.textTheme.bodySmall?.copyWith(
                  color: colors.error,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          const SizedBox(height: 6),
          DiscountInput(
            controller: _lineDiscounts.putIfAbsent(
              product.id,
              () => TextEditingController(),
            ),
            mode: _lineDiscountModes[product.id] ?? DiscountMode.cash,
            label: 'خصم الصنف',
            onModeChanged: (mode) => setState(() {
              _error = null;
              _lineDiscountModes[product.id] = mode;
            }),
            onChanged: (_) => setState(() => _error = null),
          ),
        ],
      ),
    );
  }

  Widget _buildSaleOptions(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final paid = _editedPaidPiasters;
    final hasPaid = _paid.text.trim().isNotEmpty;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: colors.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: colors.outlineVariant),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'الفاتورة والدفع',
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 10),
          DiscountInput(
            controller: _discount,
            mode: _invoiceDiscountMode,
            label: 'خصم الفاتورة',
            onModeChanged: (mode) => setState(() {
              _error = null;
              _invoiceDiscountMode = mode;
            }),
            onChanged: (_) => setState(() => _error = null),
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _paid,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onChanged: (_) => setState(() => _error = null),
            decoration: const InputDecoration(
              labelText: 'المدفوع (جنيه) - فارغ = الإجمالي',
              border: OutlineInputBorder(),
              isDense: true,
              prefixIcon: Icon(Icons.payments_outlined),
            ),
          ),
          if (hasPaid && _cart.isNotEmpty) ...[
            const SizedBox(height: 4),
            Text(
              paid > _total
                  ? 'الباقي للعميل: ${formatEgp(paid - _total)}'
                  : paid < _total
                  ? 'المتبقي على العميل: ${formatEgp(_total - paid)}'
                  : 'المدفوع مطابق للإجمالي.',
              style: theme.textTheme.bodySmall?.copyWith(
                fontWeight: FontWeight.w600,
                color: paid == _total ? colors.primary : MkdTheme.warning,
              ),
            ),
          ],
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(
            initialValue: _paymentMethod,
            isExpanded: true,
            decoration: const InputDecoration(
              labelText: 'طريقة الدفع',
              border: OutlineInputBorder(),
              isDense: true,
              prefixIcon: Icon(Icons.credit_card_outlined),
            ),
            items: const [
              DropdownMenuItem(value: 'cash', child: Text('نقدي')),
              DropdownMenuItem(value: 'card', child: Text('بطاقة')),
              DropdownMenuItem(value: 'instapay', child: Text('إنستاباي')),
              DropdownMenuItem(value: 'mobile_wallet', child: Text('محفظة')),
              DropdownMenuItem(
                value: 'customer_credit',
                child: Text('آجل (حساب العميل)'),
              ),
            ],
            onChanged: (value) => setState(() {
              _error = null;
              _paymentMethod = value ?? 'cash';
            }),
          ),
          if (_paymentMethod == 'customer_credit' && _customerId == null) ...[
            const SizedBox(height: 4),
            Text(
              'البيع الآجل يتطلب اختيار عميل من الأسفل.',
              style: theme.textTheme.bodySmall?.copyWith(color: colors.error),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildCustomerRow(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final balance = _customerAccountBalance(_customerId);
    return Material(
      color: colors.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(12),
        side: BorderSide(color: colors.outlineVariant),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: _pickCustomer,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(12, 8, 4, 8),
          child: Row(
            children: [
              CircleAvatar(
                radius: 17,
                backgroundColor: _customerId == null
                    ? colors.surfaceContainerHighest
                    : colors.primaryContainer,
                child: Icon(
                  _customerId == null
                      ? Icons.payments_outlined
                      : Icons.person_outline,
                  size: 19,
                  color: _customerId == null
                      ? colors.onSurfaceVariant
                      : colors.onPrimaryContainer,
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'العميل',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: colors.onSurfaceVariant,
                      ),
                    ),
                    Text(
                      _customerLabel,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: theme.textTheme.titleSmall?.copyWith(
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (balance != null)
                      Text(
                        'رصيد الحساب: ${formatEgp(balance)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: colors.onSurfaceVariant,
                        ),
                      ),
                  ],
                ),
              ),
              Icon(Icons.unfold_more, size: 18, color: colors.onSurfaceVariant),
              IconButton(
                tooltip: 'عميل جديد',
                icon: const Icon(Icons.person_add_alt_1_outlined),
                onPressed: _addCustomer,
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActions(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 560 ? 6 : 4;
        final tileWidth = (constraints.maxWidth - (columns - 1) * 6) / columns;
        return GridView.count(
          crossAxisCount: columns,
          shrinkWrap: true,
          physics: const NeverScrollableScrollPhysics(),
          mainAxisSpacing: 6,
          crossAxisSpacing: 6,
          childAspectRatio: tileWidth / 74,
          children: [
            _QuickActionTile(
              icon: Icons.bookmark_add_outlined,
              label: 'حجز بعربون',
              tooltip: 'حجز بعربون',
              onTap: _cart.isEmpty ? null : _reserveDeposit,
            ),
            _QuickActionTile(
              icon: Icons.assignment_return_outlined,
              label: 'استرجاع',
              tooltip: 'استرجاع',
              onTap: _openReturns,
            ),
            _QuickActionTile(
              icon: Icons.bookmarks_outlined,
              label: 'الحجوزات',
              tooltip: 'الحجوزات',
              onTap: _openDeposits,
            ),
            _QuickActionTile(
              icon: Icons.receipt_long_outlined,
              label: 'الفواتير',
              tooltip: 'الفواتير',
              onTap: _openInvoices,
            ),
            _QuickActionTile(
              icon: Icons.request_quote_outlined,
              label: 'عروض الأسعار',
              tooltip: 'عروض الأسعار',
              onTap: _openQuotations,
            ),
            _QuickActionTile(
              icon: Icons.calendar_month_outlined,
              label: 'الأقساط',
              tooltip: 'الأقساط',
              onTap: _openInstallments,
            ),
            _QuickActionTile(
              icon: Icons.plumbing,
              label: 'خدمات',
              tooltip: 'خدمات إضافية',
              onTap: _openServices,
            ),
            _QuickActionTile(
              icon: Icons.price_check,
              label: 'تحصيل',
              tooltip: 'تحصيل دفعة من عميل',
              onTap: _openCreditPayment,
            ),
          ],
        );
      },
    );
  }

  Widget _buildErrorBanner(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: colors.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxHeight: 84),
        child: SingleChildScrollView(
          child: Text(
            _error!,
            style: TextStyle(color: colors.onErrorContainer, fontSize: 12.5),
          ),
        ),
      ),
    );
  }

  Widget _summaryRow(String label, String value) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    return Padding(
      padding: const EdgeInsets.only(bottom: 2),
      child: Row(
        children: [
          Text(
            label,
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const Spacer(),
          Text(
            value,
            style: theme.textTheme.bodySmall?.copyWith(
              fontWeight: FontWeight.w700,
              color: colors.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildCheckoutFooter(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final lineDiscounts = _lineDiscountTotalPiasters;
    final invoiceDiscount = _appliedInvoiceDiscountPiasters;
    return Material(
      color: colors.surface,
      elevation: 8,
      shadowColor: Colors.black26,
      child: Container(
        decoration: BoxDecoration(
          border: Border(top: BorderSide(color: colors.outlineVariant)),
        ),
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 12),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (_error != null) ...[
              _buildErrorBanner(context),
              const SizedBox(height: 8),
            ],
            if (lineDiscounts > 0)
              _summaryRow('خصم الأصناف', '-${formatEgp(lineDiscounts)}'),
            if (invoiceDiscount > 0)
              _summaryRow('خصم الفاتورة', '-${formatEgp(invoiceDiscount)}'),
            if (_services.totalPiasters > 0)
              _summaryRow('الخدمات', '+${formatEgp(_services.totalPiasters)}'),
            Row(
              children: [
                Text(
                  'الإجمالي',
                  style: theme.textTheme.titleMedium?.copyWith(
                    fontWeight: FontWeight.w800,
                  ),
                ),
                const Spacer(),
                Flexible(
                  child: FittedBox(
                    fit: BoxFit.scaleDown,
                    alignment: AlignmentDirectional.centerEnd,
                    child: Text(
                      formatEgp(_total),
                      style: theme.textTheme.headlineSmall?.copyWith(
                        fontWeight: FontWeight.w900,
                        color: colors.primary,
                      ),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                minimumSize: const Size.fromHeight(46),
                textStyle: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w800,
                ),
              ),
              onPressed: _busy || _cart.isEmpty ? null : _checkout,
              icon: _busy
                  ? const SizedBox(
                      width: 16,
                      height: 16,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Icon(Icons.point_of_sale),
              label: Text(_busy ? 'جارٍ الحفظ...' : 'إتمام البيع'),
            ),
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({
    required this.label,
    required this.backgroundColor,
    required this.foregroundColor,
  });

  final String label;
  final Color backgroundColor;
  final Color foregroundColor;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
      decoration: BoxDecoration(
        color: backgroundColor,
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: Theme.of(context).textTheme.labelSmall
            ?.copyWith(color: foregroundColor, fontWeight: FontWeight.w700),
      ),
    );
  }
}

class _QtyButton extends StatelessWidget {
  const _QtyButton({
    required this.icon,
    required this.tooltip,
    required this.onPressed,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      icon: Icon(icon, size: 18),
      padding: EdgeInsets.zero,
      constraints: const BoxConstraints.tightFor(width: 34, height: 34),
      style: IconButton.styleFrom(
        backgroundColor: colors.surfaceContainerHighest,
        foregroundColor: colors.onSurface,
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({
    required this.icon,
    required this.label,
    required this.tooltip,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final String tooltip;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final enabled = onTap != null;
    final disabledColor = colors.onSurface.withValues(alpha: 0.38);
    final foreground = enabled ? colors.primary : disabledColor;
    return Tooltip(
      message: tooltip,
      child: Material(
        color: enabled
            ? colors.surface
            : colors.surfaceContainerHighest.withValues(alpha: 0.5),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(color: colors.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                Icon(icon, size: 20, color: foreground),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: enabled ? colors.onSurface : disabledColor,
                    fontWeight: FontWeight.w600,
                    height: 1.15,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _QuantityDialog extends StatefulWidget {
  const _QuantityDialog({
    required this.productName,
    required this.unit,
    required this.initialThousandths,
    required this.availableThousandths,
  });

  final String productName;
  final String unit;
  final int initialThousandths;
  final int availableThousandths;

  @override
  State<_QuantityDialog> createState() => _QuantityDialogState();
}

class _QuantityDialogState extends State<_QuantityDialog> {
  late final TextEditingController _controller = TextEditingController(
    text: formatQuantity(widget.initialThousandths / 1000),
  );
  String? _error;

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  void _submit() {
    final normalized = _controller.text
        .trim()
        .replaceAll('٫', '.')
        .replaceAll(',', '.');
    final value = double.tryParse(normalized);
    if (value == null || value.isNaN || value.isInfinite || value <= 0) {
      setState(() => _error = 'أدخل كمية أكبر من صفر');
      return;
    }
    final thousandths = (value * 1000).round();
    if (thousandths > widget.availableThousandths) {
      setState(
        () => _error =
            'الكمية المتاحة بالمخزون '
            '${formatQuantity(widget.availableThousandths / 1000)} '
            '${widget.unit} فقط',
      );
      return;
    }
    Navigator.of(context).pop(thousandths);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final colors = theme.colorScheme;
    final available = widget.availableThousandths < 0
        ? 0
        : widget.availableThousandths;
    return AlertDialog(
      title: const Text('تعديل الكمية'),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            widget.productName,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 4),
          Text(
            'المتاح بالمخزون: ${formatQuantity(available / 1000)} '
            '${widget.unit}',
            style: theme.textTheme.bodySmall?.copyWith(
              color: colors.onSurfaceVariant,
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: _controller,
            autofocus: true,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            onSubmitted: (_) => _submit(),
            decoration: InputDecoration(
              labelText: 'الكمية (${widget.unit})',
              border: const OutlineInputBorder(),
              errorText: _error,
            ),
          ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        FilledButton(onPressed: _submit, child: const Text('تأكيد')),
      ],
    );
  }
}
