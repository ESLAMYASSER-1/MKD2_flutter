import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../core/utils/workstation_document_numbers.dart';
import '../../../data/local/phase1_db.dart';
import '../application/invoice_balance_ledger.dart';
import '../application/invoice_search.dart';
import '../application/pos_deposit_service.dart';
import '../application/pos_return_service.dart';
import 'invoice_actions.dart';
import 'invoice_printing.dart';

int _egpToPiasters(String text) {
  final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
  final value = double.tryParse(normalized);
  return value == null ? 0 : (value * 100).round();
}

String _formatDate(DateTime? date) => date == null
    ? ''
    : '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

// ---------------------------------------------------------------------------
// Deposit creation from the POS cart
// ---------------------------------------------------------------------------
Future<PosDepositResult?> showCreateDepositDialog(
  BuildContext context, {
  required Phase1Database db,
  required String branchId,
  required String employeeId,
  required bool isOwnerDevice,
  required List<DepositLineInput> lines,
  required int invoiceDiscountPiasters,
  required int totalPiasters,
  String? customerId,
}) =>
    showDialog<PosDepositResult>(
      context: context,
      builder: (_) => _CreateDepositDialog(
        db: db,
        branchId: branchId,
        employeeId: employeeId,
        isOwnerDevice: isOwnerDevice,
        lines: lines,
        invoiceDiscountPiasters: invoiceDiscountPiasters,
        totalPiasters: totalPiasters,
        customerId: customerId,
      ),
    );

class _CreateDepositDialog extends StatefulWidget {
  const _CreateDepositDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    required this.lines,
    required this.invoiceDiscountPiasters,
    required this.totalPiasters,
    this.customerId,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final List<DepositLineInput> lines;
  final int invoiceDiscountPiasters;
  final int totalPiasters;
  final String? customerId;

  @override
  State<_CreateDepositDialog> createState() => _CreateDepositDialogState();
}

class _CreateDepositDialogState extends State<_CreateDepositDialog> {
  late final _paid = TextEditingController(
    text: (widget.totalPiasters / 100).toStringAsFixed(2),
  );
  String _method = 'cash';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _paid.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final invoiceNumber =
          await WorkstationDocumentNumbers(widget.db).nextNumber('DEP');
      final result = await PosDepositService(db: widget.db).createDeposit(
        PosDepositRequest(
          invoiceId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          invoiceNumber: invoiceNumber,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          customerId: widget.customerId,
          lines: widget.lines,
          invoiceDiscountPiasters: widget.invoiceDiscountPiasters,
          depositPaidPiasters: _egpToPiasters(_paid.text),
          paymentMethod: _method,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (mounted) Navigator.of(context).pop(result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('حجز بضاعة بعربون'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text('إجمالي الحجز: ${formatEgp(widget.totalPiasters)}'),
            const SizedBox(height: 8),
            for (final line in widget.lines)
              Text(
                '${line.productName} × ${line.quantityThousandths / 1000} = '
                '${formatEgp((line.quantityThousandths * line.unitPricePiasters + 500) ~/ 1000)}',
              ),
            const SizedBox(height: 12),
            TextField(
              controller: _paid,
              keyboardType:
                  const TextInputType.numberWithOptions(decimal: true),
              decoration: const InputDecoration(
                labelText: 'العربون المدفوع (جنيه)',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            DropdownButtonFormField<String>(
              initialValue: _method,
              decoration: const InputDecoration(
                labelText: 'طريقة الدفع',
                border: OutlineInputBorder(),
              ),
              items: const [
                DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                DropdownMenuItem(value: 'instapay', child: Text('إنستاباي')),
                DropdownMenuItem(value: 'mobile_wallet', child: Text('محفظة')),
              ],
              onChanged: (value) => setState(() => _method = value ?? 'cash'),
            ),
            const SizedBox(height: 8),
            const Text(
              'تُحجز الكميات ولا تُخصم من المخزون حتى التسليم.',
              style: TextStyle(fontSize: 12),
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
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _confirm,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('تأكيد الحجز'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Open reservations: deliver or cancel
// ---------------------------------------------------------------------------
Future<void> showDepositsDialog(
  BuildContext context, {
  required Phase1Database db,
  required String branchId,
  required String employeeId,
  required bool isOwnerDevice,
}) =>
    showDialog<void>(
      context: context,
      builder: (_) => _DepositsDialog(
        db: db,
        branchId: branchId,
        employeeId: employeeId,
        isOwnerDevice: isOwnerDevice,
      ),
    );

class _DepositsDialog extends StatefulWidget {
  const _DepositsDialog({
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
  State<_DepositsDialog> createState() => _DepositsDialogState();
}

class _DepositsDialogState extends State<_DepositsDialog> {
  late final PosDepositService _service = PosDepositService(db: widget.db);
  List<LocalSalesInvoice> _deposits = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _service.openDeposits();
    if (!mounted) return;
    setState(() {
      _deposits = rows;
      _loading = false;
    });
  }

  Future<void> _open(LocalSalesInvoice invoice) async {
    final changed = await showDialog<bool>(
      context: context,
      builder: (_) => _DepositDetailDialog(
        service: _service,
        invoice: invoice,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        isOwnerDevice: widget.isOwnerDevice,
      ),
    );
    if (changed == true) await _load();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('الحجوزات المفتوحة'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : _deposits.isEmpty
                ? const Center(child: Text('لا توجد حجوزات مفتوحة.'))
                : ListView(
                    children: [
                      for (final deposit in _deposits)
                        ListTile(
                          leading: const Icon(Icons.bookmark_outline),
                          title: Text(deposit.invoiceNumber),
                          subtitle: Text(
                            '${_formatDate(deposit.clientCreatedAt)} • '
                            'الإجمالي ${formatEgp(deposit.totalPiasters)} • '
                            'المدفوع ${formatEgp(deposit.paidPiasters)}',
                          ),
                          trailing: const Icon(Icons.chevron_left),
                          onTap: () => _open(deposit),
                        ),
                    ],
                  ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}

class _DepositDetailDialog extends StatefulWidget {
  const _DepositDetailDialog({
    required this.service,
    required this.invoice,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
  });

  final PosDepositService service;
  final LocalSalesInvoice invoice;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;

  @override
  State<_DepositDetailDialog> createState() => _DepositDetailDialogState();
}

class _DepositDetailDialogState extends State<_DepositDetailDialog> {
  final _quantities = <String, TextEditingController>{};
  List<LocalSalesInvoiceItem> _items = const [];
  bool _loading = true;
  bool _busy = false;
  String? _error;
  String? _message;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final items = await (widget.service.db.select(
      widget.service.db.localSalesInvoiceItems,
    )..where((t) => t.invoiceId.equals(widget.invoice.id)))
        .get();
    if (!mounted) return;
    setState(() {
      _items = items;
      _loading = false;
    });
  }

  int _openQty(LocalSalesInvoiceItem item) =>
      item.qtyThousandths -
      item.deliveredQtyThousandths -
      item.cancelledQtyThousandths;

  Future<void> _deliver() async {
    final lines = <DepositDeliveryLineInput>[];
    for (final item in _items) {
      final rawText = _quantities[item.id]?.text ?? '';
      final normalized =
          rawText.trim().replaceAll('٫', '.').replaceAll(',', '.');
      final qty = ((double.tryParse(normalized) ?? 0) * 1000).round();
      if (qty > 0) {
        lines.add(
          DepositDeliveryLineInput(
            invoiceItemId: item.id,
            quantityThousandths: qty,
          ),
        );
      }
    }
    if (lines.isEmpty) {
      setState(() => _error = 'أدخل كمية للتسليم.');
      return;
    }
    await _run(() async {
      await widget.service.deliver(
        PosDepositDeliveryRequest(
          deliveryId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          invoiceId: widget.invoice.id,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          lines: lines,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      _message = 'تم التسليم.';
      for (final controller in _quantities.values) {
        controller.clear();
      }
      await _load();
    });
  }

  Future<void> _cancel() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تأكيد إلغاء الحجز المتبقي'),
        content: const Text(
          'سيتم إلغاء الكميات المتبقية من الحجز وتسجيل مبلغ الاسترداد. هل تريد المتابعة؟',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('تراجع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    await _run(() async {
      final result = await widget.service.cancel(
        PosDepositCancelRequest(
          invoiceId: widget.invoice.id,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      _message = 'تم إلغاء الحجز المتبقي. مبلغ الاسترداد: '
          '${formatEgp(result.refundPiasters)}';
      await _load();
    });
  }

  Future<void> _run(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
      _message = null;
    });
    try {
      await action();
    } catch (error) {
      _error = error.toString();
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text('حجز ${widget.invoice.invoiceNumber}'),
      content: SizedBox(
        width: 520,
        height: 420,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                children: [
                  for (final item in _items)
                    if (_openQty(item) > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${item.productId} • المتبقي ${_openQty(item) / 1000} • '
                                '${formatEgp(item.lineTotalPiasters)}',
                              ),
                            ),
                            SizedBox(
                              width: 110,
                              child: TextField(
                                controller: _quantities.putIfAbsent(
                                  item.id,
                                  () => TextEditingController(),
                                ),
                                keyboardType: const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'تسليم',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  if (_error != null)
                    Text(
                      _error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  if (_message != null) Text(_message!),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
        OutlinedButton(
          onPressed: _busy ? null : _cancel,
          child: const Text('إلغاء الحجز المتبقي'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _deliver,
          child: const Text('تسليم'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Sales return against an existing invoice
// ---------------------------------------------------------------------------
Future<PosReturnResult?> showReturnDialog(
  BuildContext context, {
  required Phase1Database db,
  required String branchId,
  required String employeeId,
  required bool isOwnerDevice,
  LocalSalesInvoice? initialInvoice,
  PrintPreferencesStore? printPreferences,
}) =>
    showDialog<PosReturnResult>(
      context: context,
      builder: (_) => _ReturnDialog(
        db: db,
        branchId: branchId,
        employeeId: employeeId,
        isOwnerDevice: isOwnerDevice,
        initialInvoice: initialInvoice,
        printPreferences: printPreferences,
      ),
    );

class _ReturnDialog extends StatefulWidget {
  const _ReturnDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.initialInvoice,
    this.printPreferences,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final LocalSalesInvoice? initialInvoice;
  final PrintPreferencesStore? printPreferences;

  @override
  State<_ReturnDialog> createState() => _ReturnDialogState();
}

class _ReturnDialogState extends State<_ReturnDialog> {
  late final PosReturnService _service = PosReturnService(db: widget.db);
  final _invoiceSearch = TextEditingController();
  final _customerSearch = TextEditingController();
  final _productSearch = TextEditingController();
  final _itemSearch = TextEditingController();
  final _quantities = <String, TextEditingController>{};
  final _productNames = <String, String>{};
  List<LocalSalesInvoice> _invoices = const [];
  Map<String, String> _customerNames = const {};
  Map<String, String> _itemSummary = const {};
  List<LocalSalesInvoiceItem> _items = const [];
  LocalSalesInvoice? _selected;
  String _refundMethod = 'cash';
  bool _busy = false;
  String? _error;
  PosReturnResult? _result;

  @override
  void initState() {
    super.initState();
    _loadInvoices();
    final initial = widget.initialInvoice;
    if (initial != null) {
      _select(initial);
    }
  }

  @override
  void dispose() {
    _invoiceSearch.dispose();
    _customerSearch.dispose();
    _productSearch.dispose();
    _itemSearch.dispose();
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _loadInvoices() async {
    final rows = await searchLocalInvoices(
      widget.db,
      InvoiceSearchCriteria(
        invoiceNumber: _invoiceSearch.text,
        customer: _customerSearch.text,
        product: _productSearch.text,
      ),
    );
    final ids = {
      for (final row in rows)
        if (row.customerId != null) row.customerId!,
    }.toList();
    final names = <String, String>{};
    if (ids.isNotEmpty) {
      final customers = await (widget.db.select(widget.db.localCustomers)
            ..where((c) => c.id.isIn(ids)))
          .get();
      for (final customer in customers) {
        names[customer.id] = customer.name ?? customer.id;
      }
    }
    // A short item summary helps pick the right invoice.
    final itemSummary = <String, String>{};
    if (rows.isNotEmpty) {
      final invoiceIds = rows.map((row) => row.id).toList();
      final itemRows = await (widget.db.select(widget.db.localSalesInvoiceItems)
            ..where((t) => t.invoiceId.isIn(invoiceIds)))
          .get();
      final productIds = {for (final item in itemRows) item.productId}.toList();
      final productNames = <String, String>{};
      if (productIds.isNotEmpty) {
        final products = await (widget.db.select(widget.db.localProducts)
              ..where((p) => p.id.isIn(productIds)))
            .get();
        for (final product in products) {
          productNames[product.id] = product.name;
        }
      }
      final grouped = <String, List<String>>{};
      for (final item in itemRows) {
        grouped
            .putIfAbsent(item.invoiceId, () => [])
            .add(productNames[item.productId] ?? item.productId);
      }
      grouped.forEach((invoiceId, products) {
        final shown = products.take(2).join('، ');
        itemSummary[invoiceId] = products.length > 2
            ? '$shown… (${products.length})'
            : shown;
      });
    }
    if (mounted) {
      setState(() {
        _invoices = rows;
        _customerNames = names;
        _itemSummary = itemSummary;
      });
    }
  }

  Future<void> _select(LocalSalesInvoice invoice) async {
    final items = await (widget.db.select(widget.db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(invoice.id)))
        .get();
    for (final item in items) {
      final product = await (widget.db.select(widget.db.localProducts)
            ..where((t) => t.id.equals(item.productId)))
          .getSingleOrNull();
      if (!mounted) return;
      _productNames[item.productId] = product?.name ?? item.productId;
    }
    if (!mounted) return;
    for (final controller in _quantities.values) {
      controller.dispose();
    }
    _quantities.clear();
    setState(() {
      _selected = invoice;
      _items = items;
      _result = null;
      _error = null;
      _itemSearch.clear();
    });
  }

  int _alreadyReturned(LocalSalesInvoiceItem item) =>
      item.returnedQtyThousandths;

  List<LocalSalesInvoiceItem> get _visibleItems {
    final query = _itemSearch.text.trim();
    if (query.isEmpty) return _items;
    return _items.where((item) {
      final name = _productNames[item.productId] ?? item.productId;
      return name.contains(query);
    }).toList();
  }

  Future<void> _confirm() async {
    final invoice = _selected;
    if (invoice == null) return;
    final lines = <PosReturnLineInput>[];
    for (final item in _items) {
      final qty =
          ((double.tryParse(_quantities[item.id]?.text ?? '') ?? 0) * 1000)
              .round();
      if (qty <= 0) continue;
      lines.add(
        PosReturnLineInput(
          invoiceItemId: item.id,
          productId: item.productId,
          productName: _productNames[item.productId] ?? item.productId,
          quantityThousandths: qty,
        ),
      );
    }
    if (lines.isEmpty) {
      setState(() => _error = 'أدخل كمية للاسترجاع.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final returnNumber =
          await WorkstationDocumentNumbers(widget.db).nextNumber('RET');
      final result = await _service.createReturn(
        PosReturnRequest(
          returnId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          returnNumber: returnNumber,
          originalInvoiceId: invoice.id,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          lines: lines,
          refundPaymentMethod: _refundMethod,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (!mounted) return;
      setState(() {
        _result = result;
        for (final controller in _quantities.values) {
          controller.clear();
        }
      });
      // The document was written: refresh the returned quantities and the
      // invoice list so the screen reflects the new state.
      await _refreshAfterReturn();
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _refreshAfterReturn() async {
    final invoice = _selected;
    if (invoice == null) return;
    final items = await (widget.db.select(widget.db.localSalesInvoiceItems)
          ..where((t) => t.invoiceId.equals(invoice.id)))
        .get();
    await _loadInvoices();
    if (!mounted) return;
    setState(() => _items = items);
  }

  /// Prints the completed return as a complete «مرتجع مبيعات» document.
  Future<void> _printReturn() async {
    final result = _result;
    if (result == null) return;
    final returnRow = await (widget.db.select(widget.db.localSalesReturns)
          ..where((t) => t.id.equals(result.returnId)))
        .getSingleOrNull();
    if (returnRow == null) return;
    final items = await (widget.db.select(widget.db.localSalesReturnItems)
          ..where((t) => t.returnId.equals(result.returnId)))
        .get();
    final products = await widget.db.select(widget.db.localProducts).get();
    final branch = await (widget.db.select(widget.db.localBranches)
          ..where((t) => t.id.equals(widget.branchId)))
        .getSingleOrNull();
    final profile = await (widget.db.select(widget.db.localUserProfiles)
          ..where((t) => t.id.equals(widget.employeeId)))
        .getSingleOrNull();
    if (!mounted) return;
    final invoice = _selected;
    final openNow =
        invoice == null ? null : await openAmountOf(widget.db, invoice);
    if (!mounted) return;
    final customerName = invoice?.customerId == null
        ? 'عميل نقدي'
        : (_customerNames[invoice!.customerId!] ?? invoice.customerId!);
    await showInvoicePrintOptions(
      context,
      invoiceNumber: result.returnNumber,
      preferencesStore: widget.printPreferences,
      buildDocument: (reprintCopy, {bool includeServicesInInvoice = true}) => returnDocument(
        returnRow: returnRow,
        items: items,
        products: {for (final product in products) product.id: product},
        storeName: 'مدير المتجر',
        branchName:
            branch == null ? widget.branchId : '${branch.code} - ${branch.name}',
        employeeName:
            profile?.fullName ?? profile?.username ?? widget.employeeId,
        customerName: customerName,
        originalInvoiceNumber: invoice?.invoiceNumber,
        previousDebtPiasters:
            openNow == null ? null : openNow + result.debtReducedPiasters,
        currentDebtPiasters: openNow,
        reprintCopy: reprintCopy,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final invoice = _selected;
    return AlertDialog(
      title: const Text('استرجاع مبيعات'),
      content: SizedBox(
        width: 640,
        height: 480,
        child: invoice == null
            ? Column(
                children: [
                  TextField(
                    controller: _invoiceSearch,
                    onChanged: (_) => _loadInvoices(),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      labelText: 'رقم الفاتورة',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _customerSearch,
                          onChanged: (_) => _loadInvoices(),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.person_outline),
                            labelText: 'العميل / الهاتف',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: TextField(
                          controller: _productSearch,
                          onChanged: (_) => _loadInvoices(),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.inventory_2_outlined),
                            labelText: 'الصنف',
                            isDense: true,
                            border: OutlineInputBorder(),
                          ),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final row in _invoices)
                          ListTile(
                            leading: const Icon(Icons.receipt_long_outlined),
                            title: Text(row.invoiceNumber),
                            subtitle: Text(
                              '${_formatDate(row.clientCreatedAt)} • '
                              '${formatEgp(row.totalPiasters)}'
                              '${row.customerId != null && _customerNames[row.customerId] != null ? ' • ${_customerNames[row.customerId]}' : ''}'
                              '${_itemSummary[row.id] != null ? '\n${_itemSummary[row.id]}' : ''}',
                            ),
                            onTap: () => _select(row),
                          ),
                      ],
                    ),
                  ),
                ],
              )
            : ListView(
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'فاتورة ${invoice.invoiceNumber}',
                          style: Theme.of(context).textTheme.titleMedium,
                        ),
                      ),
                      TextButton(
                        onPressed: () => setState(() {
                          _selected = null;
                          _items = const [];
                          _result = null;
                          _error = null;
                          _itemSearch.clear();
                        }),
                        child: const Text('تغيير'),
                      ),
                    ],
                  ),
                  TextField(
                    controller: _itemSearch,
                    onChanged: (_) => setState(() {}),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.search),
                      hintText: 'بحث عن صنف في الفاتورة',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final item in _visibleItems)
                    if (item.qtyThousandths - _alreadyReturned(item) > 0)
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Expanded(
                              child: Text(
                                '${_productNames[item.productId] ?? item.productId} • '
                                'تم بيع ${item.qtyThousandths / 1000} • '
                                'تم استرجاع ${_alreadyReturned(item) / 1000}',
                              ),
                            ),
                            SizedBox(
                              width: 120,
                              child: TextField(
                                controller: _quantities.putIfAbsent(
                                  item.id,
                                  () => TextEditingController(),
                                ),
                                keyboardType:
                                    const TextInputType.numberWithOptions(
                                  decimal: true,
                                ),
                                decoration: const InputDecoration(
                                  labelText: 'كمية',
                                  isDense: true,
                                  border: OutlineInputBorder(),
                                ),
                              ),
                            ),
                          ],
                        ),
                      ),
                  DropdownButtonFormField<String>(
                    initialValue: _refundMethod,
                    decoration: const InputDecoration(
                      labelText: 'طريقة الاسترداد',
                      border: OutlineInputBorder(),
                    ),
                    items: const [
                      DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                      DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                      DropdownMenuItem(
                          value: 'instapay', child: Text('إنستاباي')),
                      DropdownMenuItem(
                          value: 'mobile_wallet', child: Text('محفظة')),
                    ],
                    onChanged: (value) =>
                        setState(() => _refundMethod = value ?? 'cash'),
                  ),
                  const SizedBox(height: 8),
                  if (_error != null)
                    Text(
                      _error!,
                      style:
                          TextStyle(color: Theme.of(context).colorScheme.error),
                    ),
                  if (_result != null)
                    Text(
                      'تم الاسترجاع: ${_result!.returnNumber} • '
                      'قيمة ${formatEgp(_result!.totalReturnPiasters)} • '
                      'استرداد ${formatEgp(_result!.cashRefundPiasters)}'
                      '${_result!.debtReducedPiasters > 0 ? ' • خصم من الدين ${formatEgp(_result!.debtReducedPiasters)}' : ''}'
                      '${_result!.flaggedOver14Days ? ' • بعد 14 يوماً (ملاحظة للمالك)' : ''}',
                    ),
                ],
              ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(_result),
          child: const Text('إغلاق'),
        ),
        if (_result != null)
          ElevatedButton.icon(
            onPressed: _busy ? null : _printReturn,
            icon: const Icon(Icons.print_outlined),
            label: const Text('طباعة فاتورة الاسترجاع'),
          ),
        if (invoice != null)
          ElevatedButton(
            onPressed: _busy ? null : _confirm,
            child: _busy
                ? const SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Text('إتمام الاسترجاع'),
          ),
      ],
    );
  }
}
