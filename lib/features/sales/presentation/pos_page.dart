import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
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
  List<LocalProduct> _products = const [];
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

  late final PosCheckoutService _service =
      PosCheckoutService(db: widget.db);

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
    final branch = await (widget.db.select(widget.db.localBranches)
          ..where((t) => t.id.equals(widget.branchId)))
        .getSingleOrNull();
    final profile = await (widget.db.select(widget.db.localUserProfiles)
          ..where((t) => t.id.equals(widget.employeeId)))
        .getSingleOrNull();
    final settingsRows = await widget.db.select(widget.db.localInvoiceSettings).get();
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
    final rows = await (widget.db.select(widget.db.localProducts)
          ..where((t) => t.isActive.equals(true))
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
    if (!mounted) return;
    setState(() {
      _products = rows;
      _loading = false;
    });
  }

  Future<void> _loadCustomers() async {
    final rows = await (widget.db.select(widget.db.localCustomers)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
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
    await widget.db.transaction(() async {
      await widget.db.into(widget.db.localCustomers).insert(
            LocalCustomersCompanion.insert(
              id: id,
              clientTxUuid: Value(txUuid),
              name: Value(trimmedName),
              phone: Value(trimmedPhone),
              lastActivityAt: Value(now),
            ),
          );
      await widget.db.into(widget.db.syncOutbox).insert(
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
    name.dispose();
    phone.dispose();
    setState(() => _customerId = id);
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
    setState(() => _customerId = result.customerId);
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

  int get _discountPiasters => resolveDiscountPiasters(
        text: _discount.text,
        mode: _invoiceDiscountMode,
        basePiasters: _subtotal,
      );

  static int _egpToPiasters(String text) {
    final normalized =
        text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }
  int get _total {
    final afterDiscount = _subtotal - _discountPiasters;
    final goods = afterDiscount < 0 ? 0 : afterDiscount;
    return goods + _services.totalPiasters;
  }

  Future<void> _checkout() async {
    if (_cart.isEmpty) return;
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
            lineDiscountPiasters:
                _lineDiscountPiasters(product, entry.value),
          ),
        );
      }
      final invoiceNumber =
          await WorkstationDocumentNumbers(widget.db).nextNumber('POS');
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
      await _loadCustomers();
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
        setState(
          () => _error = 'المخزون غير كافٍ لهذه الأصناف:\n$details',
        );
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
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          'تم الحجز ${result.invoiceNumber} • عربون ${formatEgp(result.paidPiasters)}',
        ),
      ),
    );
  }

  Future<void> _openReturns() => showReturnDialog(
        context,
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
        printPreferences: widget.printPreferences,
      );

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

  Future<void> _openDeposits() => showDepositsDialog(
        context,
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
      );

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
      return;
    }
    final items = await (widget.db.select(widget.db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(invoice.id)))
        .get();
    final products = await widget.db.select(widget.db.localProducts).get();
    final productById = {for (final product in products) product.id: product};
    var customerName = 'عميل نقدي';
    int? customerBalance;
    if (invoice.customerId != null) {
      final customer = await (widget.db.select(widget.db.localCustomers)
            ..where((t) => t.id.equals(invoice.customerId!)))
          .getSingleOrNull();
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
              buildDocument: (
                reprintCopy, {
                bool includeServicesInInvoice = true,
              }) =>
                  result.toPrintData(
                storeName: _storeNameOrFallback,
                branchName: _branchName,
                employeeName: _employeeName,
                customerName: _customerLabel,
                formattedDate: DateTime.now().toString().split('.').first,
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
                        formattedDate:
                            DateTime.now().toString().split('.').first,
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
    return Row(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Expanded(child: _buildCatalog(context)),
        const VerticalDivider(width: 1),
        SizedBox(width: 360, child: _buildCart(context)),
      ],
    );
  }

  Widget _buildCatalog(BuildContext context) {
    final query = _search.text.trim();
    final filtered = _products
        .where((product) {
          final matchesSearch = query.isEmpty ||
              product.name.contains(query) ||
              product.code.contains(query);
          return matchesSearch &&
              _filter.matches(
                brand: product.brand,
                category: product.category,
                model: product.model,
                supplierId: _productSupplier[product.id],
              );
        })
        .toList();
    final brands = {
      for (final product in _products)
        if (product.brand != null) product.brand!,
    }.toList()
      ..sort();
    final categories = {
      for (final product in _products) product.category,
    }.toList()
      ..sort();
    final models = {
      for (final product in _products)
        if (product.model != null) product.model!,
    }.toList()
      ..sort();
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: (_) => setState(() {}),
            decoration: const InputDecoration(
              prefixIcon: Icon(Icons.search),
              hintText: 'بحث بالاسم أو الكود',
              border: OutlineInputBorder(),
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
        Expanded(
          child: filtered.isEmpty
              ? const Center(
                  child: Text(
                    'لا توجد منتجات. زامن المنتجات من الخادم أو أضفها أولاً.',
                  ),
                )
              : ListView.builder(
                  itemCount: filtered.length,
                  itemBuilder: (context, index) {
                    final product = filtered[index];
                    return ListTile(
                      leading: const Icon(Icons.inventory_2_outlined),
                      title: Text(product.name),
                      subtitle: Text(
                        '${product.code} • ${formatEgp(product.sellingPricePiasters)}',
                      ),
                      trailing: IconButton(
                        icon: const Icon(Icons.add_shopping_cart),
                        onPressed: () => setState(() {
                          _lineDiscounts.putIfAbsent(
                            product.id,
                            () => TextEditingController(),
                          );
                          _cart.update(
                            product.id,
                            (qty) => qty + 1000,
                            ifAbsent: () => 1000,
                          );
                        }),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  Widget _buildCart(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Text('السلة', style: theme.textTheme.titleLarge),
            const Spacer(),
            IconButton(
              tooltip: 'إفراغ السلة',
              icon: const Icon(Icons.remove_shopping_cart_outlined),
              onPressed: _cart.isEmpty ? null : _clearCart,
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_cart.isEmpty)
          const Text('السلة فارغة')
        else
          for (final entry in _cart.entries)
            if (_product(entry.key) case final product?)
              ListTile(
                dense: true,
                contentPadding: EdgeInsets.zero,
                title: Text(product.name),
                subtitle: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الكمية: ${formatQuantity(entry.value / 1000)} • '
                      'سعر الصنف: ${formatEgp(product.sellingPricePiasters)}',
                    ),
                    Text(
                      'الإجمالي: ${formatEgp(_lineNetPiasters(product, entry.value))}',
                      style: theme.textTheme.bodyMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                      ),
                    ),
                    const SizedBox(height: 4),
                    DiscountInput(
                      controller: _lineDiscounts.putIfAbsent(
                        entry.key,
                        () => TextEditingController(),
                      ),
                      mode: _lineDiscountModes[entry.key] ?? DiscountMode.cash,
                      label: 'خصم الصنف',
                      outlined: false,
                      onModeChanged: (mode) => setState(
                        () => _lineDiscountModes[entry.key] = mode,
                      ),
                      onChanged: (_) => setState(() {}),
                    ),
                  ],
                ),
                trailing: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    IconButton(
                      icon: const Icon(Icons.remove),
                      onPressed: () => setState(() {
                        final next = entry.value - 1000;
                        if (next <= 0) {
                          _cart.remove(entry.key);
                          _lineDiscounts.remove(entry.key)?.dispose();
                          _lineDiscountModes.remove(entry.key);
                        } else {
                          _cart[entry.key] = next;
                        }
                      }),
                    ),
                    IconButton(
                      icon: const Icon(Icons.add),
                      onPressed: () => setState(
                        () => _cart[entry.key] = entry.value + 1000,
                      ),
                    ),
                  ],
                ),
              ),
        const Divider(),
        DiscountInput(
          controller: _discount,
          mode: _invoiceDiscountMode,
          label: 'خصم الفاتورة',
          onModeChanged: (mode) =>
              setState(() => _invoiceDiscountMode = mode),
          onChanged: (_) => setState(() {}),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _paid,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'المدفوع (جنيه) - فارغ = الإجمالي',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<String>(
          initialValue: _paymentMethod,
          decoration: const InputDecoration(
            labelText: 'طريقة الدفع',
            border: OutlineInputBorder(),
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
          onChanged: (value) => setState(() => _paymentMethod = value ?? 'cash'),
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _cart.isEmpty ? null : _reserveDeposit,
              icon: const Icon(Icons.bookmark_add_outlined),
              label: const Text('حجز بعربون'),
            ),
            OutlinedButton.icon(
              onPressed: _openReturns,
              icon: const Icon(Icons.assignment_return_outlined),
              label: const Text('استرجاع'),
            ),
            OutlinedButton.icon(
              onPressed: _openDeposits,
              icon: const Icon(Icons.bookmarks_outlined),
              label: const Text('الحجوزات'),
            ),
            OutlinedButton.icon(
              onPressed: _openInvoices,
              icon: const Icon(Icons.receipt_long_outlined),
              label: const Text('الفواتير'),
            ),
            OutlinedButton.icon(
              onPressed: _openQuotations,
              icon: const Icon(Icons.request_quote_outlined),
              label: const Text('عروض الأسعار'),
            ),
            OutlinedButton.icon(
              onPressed: _openInstallments,
              icon: const Icon(Icons.calendar_month_outlined),
              label: const Text('الأقساط'),
            ),
            OutlinedButton.icon(
              onPressed: _openServices,
              icon: const Icon(Icons.plumbing),
              label: const Text('خدمات'),
            ),
            OutlinedButton.icon(
              onPressed: _openCreditPayment,
              icon: const Icon(Icons.price_check),
              label: const Text('تحصيل'),
            ),
          ],
        ),
        const Divider(),
        Row(
          children: [
            Expanded(
              child: OutlinedButton.icon(
                onPressed: _pickCustomer,
                icon: Icon(
                  _customerId == null
                      ? Icons.payments_outlined
                      : Icons.person_outline,
                ),
                label: Text(
                  'العميل: $_customerLabel',
                  overflow: TextOverflow.ellipsis,
                ),
              ),
            ),
            IconButton(
              tooltip: 'عميل جديد',
              icon: const Icon(Icons.person_add_alt),
              onPressed: _addCustomer,
            ),
          ],
        ),
        Text('الإجمالي: ${formatEgp(_total)}',
            style: theme.textTheme.titleMedium),
        if (_services.totalPiasters > 0)
          Text(
            'منها خدمات: ${formatEgp(_services.totalPiasters)}',
            style: theme.textTheme.bodySmall,
          ),
        const SizedBox(height: 12),
        ElevatedButton.icon(
          onPressed: _busy || _cart.isEmpty ? null : _checkout,
          icon: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Icon(Icons.point_of_sale),
          label: const Text('إتمام البيع'),
        ),
        if (_error != null) ...[
          const SizedBox(height: 8),
          Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
        ],
        if (_last != null) ...[
          const SizedBox(height: 8),
          Text(
            'آخر فاتورة: ${_last!.invoiceNumber}',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ],
    );
  }
}
