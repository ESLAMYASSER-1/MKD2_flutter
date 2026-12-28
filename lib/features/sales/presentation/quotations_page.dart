import 'package:drift/drift.dart' show OrderingTerm;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/utils/discount_calc.dart';
import '../../../core/utils/workstation_document_numbers.dart';
import '../../../core/widgets/discount_input.dart';
import '../../../data/local/phase1_db.dart';
import '../application/quotation_service.dart';

/// Quotations (عروض الأسعار): list/search/filter, create, convert to invoice
/// and cancel. Opened from the POS screen as a full page.
class QuotationsPage extends StatefulWidget {
  const QuotationsPage({
    super.key,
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
  State<QuotationsPage> createState() => _QuotationsPageState();
}

class _QuotationsPageState extends State<QuotationsPage> {
  final _search = TextEditingController();
  late final QuotationService _service = QuotationService(db: widget.db);
  List<LocalQuotation> _rows = const [];
  List<LocalProduct> _products = const [];
  List<LocalCustomer> _customers = const [];
  String _status = '';
  bool _loading = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadLookups();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _loadLookups() async {
    final products =
        await (widget.db.select(widget.db.localProducts)
              ..where((t) => t.isActive.equals(true))
              ..orderBy([(t) => OrderingTerm.asc(t.name)]))
            .get();
    final customers = await (widget.db.select(
      widget.db.localCustomers,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    if (!mounted) return;
    setState(() {
      _products = products;
      _customers = customers;
    });
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final rows = await _service.listQuotations(
        query: _search.text,
        status: _status.isEmpty ? null : _status,
      );
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } on Failure catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.message;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  LocalCustomer? _customer(String? id) {
    if (id == null) return null;
    for (final customer in _customers) {
      if (customer.id == id) return customer;
    }
    return null;
  }

  String _partyLabel(LocalQuotation quotation) {
    if (quotation.customerId != null) {
      return _customer(quotation.customerId)?.name ?? quotation.customerId!;
    }
    final name = quotation.walkInName?.trim() ?? '';
    final phone = quotation.walkInPhone?.trim() ?? '';
    if (name.isEmpty && phone.isEmpty) return 'عميل نقدي';
    return [name, if (phone.isNotEmpty) phone].join(' • ');
  }

  static String _statusLabel(String status) => switch (status) {
    'open' => 'مفتوح',
    'converted' => 'محوّل',
    'cancelled' => 'ملغي',
    _ => status,
  };

  static String _dateLabel(DateTime? value) =>
      value == null ? '' : value.toLocal().toString().split('.').first;

  Future<void> _create() async {
    final created = await showDialog<bool>(
      context: context,
      builder: (_) => _QuotationEditorDialog(
        service: _service,
        products: _products,
        customers: _customers,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
      ),
    );
    if (created == true && mounted) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم حفظ عرض السعر.')));
    }
  }

  Future<void> _convert(LocalQuotation quotation) async {
    final outcome = await showDialog<QuotationConversionOutcome>(
      context: context,
      builder: (_) => _ConvertQuotationDialog(
        service: _service,
        quotation: quotation,
        partyLabel: _partyLabel(quotation),
        isOwnerDevice: widget.isOwnerDevice,
      ),
    );
    if (outcome == null || !mounted) return;
    await _load();
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تم تحويل عرض السعر إلى فاتورة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('رقم الفاتورة: ${outcome.invoiceNumber}'),
            Text('الإجمالي: ${formatEgp(outcome.totalPiasters)}'),
            Text('المدفوع: ${formatEgp(outcome.paidPiasters)}'),
            Text('المتبقي: ${formatEgp(outcome.remainingPiasters)}'),
            if (outcome.changePiasters > 0)
              Text('الباقي للعميل: ${formatEgp(outcome.changePiasters)}'),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
  }

  Future<void> _cancel(LocalQuotation quotation) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('إلغاء عرض السعر؟'),
        content: Text(
          'سيتم إلغاء العرض ${quotation.quoteNumber ?? quotation.id} '
          'ولا يمكن تحويله بعد ذلك.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('رجوع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('إلغاء العرض'),
          ),
        ],
      ),
    );
    if (confirmed != true || !mounted) return;
    try {
      await _service.cancelQuotation(quotation.id);
      if (!mounted) return;
      await _load();
    } on Failure catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('عروض الأسعار'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            icon: const Icon(Icons.refresh),
            onPressed: _load,
          ),
        ],
      ),
      body: Column(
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
                      Icons.request_quote_outlined,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'عروض الأسعار',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'إجمالي العروض: ${_rows.length}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _create,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: scheme.primary,
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('عرض سعر جديد'),
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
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
                      hintText: 'بحث برقم العرض أو اسم العميل أو الهاتف',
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
                const SizedBox(width: 12),
                SizedBox(
                  width: 180,
                  child: DropdownButtonFormField<String>(
                    initialValue: _status,
                    decoration: InputDecoration(
                      labelText: 'الحالة',
                      filled: true,
                      fillColor: scheme.surfaceContainerLow,
                      border: OutlineInputBorder(
                        borderRadius: BorderRadius.circular(12),
                      ),
                    ),
                    items: const [
                      DropdownMenuItem(value: '', child: Text('الكل')),
                      DropdownMenuItem(value: 'open', child: Text('مفتوح')),
                      DropdownMenuItem(
                        value: 'converted',
                        child: Text('محوّل'),
                      ),
                      DropdownMenuItem(value: 'cancelled', child: Text('ملغي')),
                    ],
                    onChanged: (value) {
                      setState(() => _status = value ?? '');
                      _load();
                    },
                  ),
                ),
              ],
            ),
          ),
          if (_error != null)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: Text(
                _error!,
                style: TextStyle(color: theme.colorScheme.error),
              ),
            ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.request_quote_outlined,
                          size: 40,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          (_search.text.trim().isEmpty && _status.isEmpty)
                              ? 'لا توجد عروض أسعار بعد.'
                              : 'لا توجد عروض أسعار مطابقة.',
                          style: theme.textTheme.titleSmall,
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    itemCount: _rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = _rows[index];
                      final isOpen = row.status == 'open';
                      return ListTile(
                        leading: Icon(
                          row.status == 'converted'
                              ? Icons.receipt_long_outlined
                              : row.status == 'cancelled'
                              ? Icons.block_outlined
                              : Icons.request_quote_outlined,
                          color: row.status == 'cancelled'
                              ? theme.colorScheme.error
                              : null,
                        ),
                        title: Text(
                          '${row.quoteNumber ?? row.id} • ${_partyLabel(row)}',
                        ),
                        subtitle: Text(
                          '${_statusLabel(row.status)} • '
                          'الإجمالي ${formatEgp(row.totalPiasters)}'
                          '${row.validUntil == null ? '' : ' • صالح حتى ${_dateLabel(row.validUntil)}'}',
                        ),
                        trailing: Row(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            if (isOpen)
                              IconButton(
                                tooltip: 'تحويل إلى فاتورة',
                                icon: const Icon(Icons.sync_alt),
                                onPressed: () => _convert(row),
                              ),
                            if (isOpen)
                              IconButton(
                                tooltip: 'إلغاء العرض',
                                icon: const Icon(Icons.cancel_outlined),
                                onPressed: () => _cancel(row),
                              ),
                          ],
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }
}

/// Create dialog: product search, qty/price per line, customer or walk-in,
/// contractor pricing, discount and validity.
class _QuotationEditorDialog extends StatefulWidget {
  const _QuotationEditorDialog({
    required this.service,
    required this.products,
    required this.customers,
    required this.branchId,
    required this.employeeId,
  });

  final QuotationService service;
  final List<LocalProduct> products;
  final List<LocalCustomer> customers;
  final String branchId;
  final String employeeId;

  @override
  State<_QuotationEditorDialog> createState() => _QuotationEditorDialogState();
}

class _QuotationEditorDialogState extends State<_QuotationEditorDialog> {
  final _productSearch = TextEditingController();
  final _walkInName = TextEditingController();
  final _walkInPhone = TextEditingController();
  final _discount = TextEditingController();
  DiscountMode _discountMode = DiscountMode.cash;
  final _validity = TextEditingController(text: '14');
  final _lines = <_DraftQuotationLine>[];
  String? _customerId;
  bool _contractor = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _productSearch.dispose();
    _walkInName.dispose();
    _walkInPhone.dispose();
    _discount.dispose();
    _validity.dispose();
    for (final line in _lines) {
      line.dispose();
    }
    super.dispose();
  }

  static int _egpToPiasters(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }

  int get _subtotal {
    var sum = 0;
    for (final line in _lines) {
      final qty = ((double.tryParse(line.qty.text.trim()) ?? 0) * 1000).round();
      final price = _egpToPiasters(line.price.text);
      if (qty <= 0 || price < 0) continue;
      sum += (qty * price + 500) ~/ 1000;
    }
    return sum;
  }

  int get _discountPiasters => resolveDiscountPiasters(
    text: _discount.text,
    mode: _discountMode,
    basePiasters: _subtotal,
  );

  int get _total {
    final afterDiscount = _subtotal - _discountPiasters;
    return afterDiscount < 0 ? 0 : afterDiscount;
  }

  void _addProduct(LocalProduct product) {
    setState(() {
      _lines.add(
        _DraftQuotationLine(
          product: product,
          pricePiasters: _contractor && product.contractorPricePiasters > 0
              ? product.contractorPricePiasters
              : product.sellingPricePiasters,
        ),
      );
    });
  }

  void _removeLine(int index) {
    setState(() {
      _lines.removeAt(index).dispose();
    });
  }

  void _toggleContractor(bool value) {
    setState(() {
      _contractor = value;
      for (final line in _lines) {
        final price = value && line.product.contractorPricePiasters > 0
            ? line.product.contractorPricePiasters
            : line.product.sellingPricePiasters;
        line.price.text = (price / 100).toStringAsFixed(2);
      }
    });
  }

  Future<void> _save() async {
    if (_lines.isEmpty) {
      setState(() => _error = 'أضف صنفاً واحداً على الأقل.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final quoteNumber = await WorkstationDocumentNumbers(widget.service.db)
          .nextNumber('QT');
      await widget.service.createQuotation(
        QuotationRequest(
          quotationId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          quoteNumber: quoteNumber,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          customerId: _customerId,
          walkInName: _customerId == null ? _walkInName.text.trim() : null,
          walkInPhone: _customerId == null ? _walkInPhone.text.trim() : null,
          isContractorPrice: _contractor,
          discountPiasters: _discountPiasters,
          validityDays: int.tryParse(_validity.text.trim()) ?? 14,
          lines: [
            for (final line in _lines)
              QuotationLineInput(
                productId: line.product.id,
                quantityThousandths:
                    ((double.tryParse(line.qty.text.trim()) ?? 0) * 1000)
                        .round(),
                unitPricePiasters: _egpToPiasters(line.price.text),
              ),
          ],
          clientCreatedAt: DateTime.now().toUtc(),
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
    final filtered = query.isEmpty
        ? widget.products
        : widget.products
              .where(
                (product) =>
                    product.name.contains(query) ||
                    product.code.contains(query),
              )
              .toList();
    return AlertDialog(
      title: const Text('عرض سعر جديد'),
      content: SizedBox(
        width: 860,
        height: 560,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: DropdownButtonFormField<String>(
                    initialValue: _customerId ?? '',
                    decoration: const InputDecoration(
                      labelText: 'العميل',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      const DropdownMenuItem(
                        value: '',
                        child: Text('بدون عميل (نقدي / زائر)'),
                      ),
                      for (final customer in widget.customers)
                        DropdownMenuItem(
                          value: customer.id,
                          child: Text(customer.name ?? customer.id),
                        ),
                    ],
                    onChanged: (value) => setState(
                      () => _customerId = value == null || value.isEmpty
                          ? null
                          : value,
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _walkInName,
                    enabled: _customerId == null,
                    decoration: const InputDecoration(
                      labelText: 'اسم الزائر',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: TextField(
                    controller: _walkInPhone,
                    enabled: _customerId == null,
                    decoration: const InputDecoration(
                      labelText: 'هاتف الزائر',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 3,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text('الأصناف', style: theme.textTheme.titleSmall),
                        Expanded(
                          child: _lines.isEmpty
                              ? const Center(
                                  child: Text(
                                    'أضف أصنافاً من القائمة المجاورة.',
                                  ),
                                )
                              : ListView.separated(
                                  itemCount: _lines.length,
                                  separatorBuilder: (_, _) =>
                                      const Divider(height: 1),
                                  itemBuilder: (context, index) {
                                    final line = _lines[index];
                                    return Padding(
                                      padding: const EdgeInsets.symmetric(
                                        vertical: 4,
                                      ),
                                      child: Row(
                                        children: [
                                          Expanded(
                                            flex: 3,
                                            child: Text(line.product.name),
                                          ),
                                          Expanded(
                                            child: TextField(
                                              controller: line.qty,
                                              keyboardType:
                                                  const TextInputType.numberWithOptions(
                                                    decimal: true,
                                                  ),
                                              decoration: const InputDecoration(
                                                labelText: 'الكمية',
                                                isDense: true,
                                              ),
                                              onChanged: (_) => setState(() {}),
                                            ),
                                          ),
                                          const SizedBox(width: 8),
                                          Expanded(
                                            child: TextField(
                                              controller: line.price,
                                              keyboardType:
                                                  const TextInputType.numberWithOptions(
                                                    decimal: true,
                                                  ),
                                              decoration: const InputDecoration(
                                                labelText: 'السعر (جنيه)',
                                                isDense: true,
                                              ),
                                              onChanged: (_) => setState(() {}),
                                            ),
                                          ),
                                          IconButton(
                                            tooltip: 'حذف الصنف',
                                            icon: const Icon(
                                              Icons.delete_outline,
                                            ),
                                            onPressed: () => _removeLine(index),
                                          ),
                                        ],
                                      ),
                                    );
                                  },
                                ),
                        ),
                      ],
                    ),
                  ),
                  const VerticalDivider(width: 24),
                  Expanded(
                    flex: 2,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        TextField(
                          controller: _productSearch,
                          onChanged: (_) => setState(() {}),
                          decoration: const InputDecoration(
                            prefixIcon: Icon(Icons.search),
                            hintText: 'بحث عن منتج',
                            border: OutlineInputBorder(),
                            isDense: true,
                          ),
                        ),
                        const SizedBox(height: 8),
                        Expanded(
                          child: ListView.builder(
                            itemCount: filtered.length,
                            itemBuilder: (context, index) {
                              final product = filtered[index];
                              return ListTile(
                                dense: true,
                                title: Text(product.name),
                                subtitle: Text(
                                  '${product.code} • '
                                  '${formatEgp(product.sellingPricePiasters)}',
                                ),
                                trailing: IconButton(
                                  icon: const Icon(Icons.add),
                                  onPressed: () => _addProduct(product),
                                ),
                              );
                            },
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const Divider(),
            Row(
              children: [
                Checkbox(
                  value: _contractor,
                  onChanged: (value) => _toggleContractor(value ?? false),
                ),
                const Text('سعر مقاول'),
                const SizedBox(width: 16),
                SizedBox(
                  width: 260,
                  child: DiscountInput(
                    controller: _discount,
                    mode: _discountMode,
                    outlined: false,
                    onModeChanged: (mode) =>
                        setState(() => _discountMode = mode),
                    onChanged: (_) => setState(() {}),
                  ),
                ),
                const SizedBox(width: 16),
                SizedBox(
                  width: 110,
                  child: TextField(
                    controller: _validity,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'صلاحية (أيام)',
                      isDense: true,
                    ),
                  ),
                ),
                const Spacer(),
                Text(
                  'الإجمالي: ${formatEgp(_total)}',
                  style: theme.textTheme.titleMedium,
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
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
          onPressed: _busy ? null : _save,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('حفظ العرض'),
        ),
      ],
    );
  }
}

class _DraftQuotationLine {
  _DraftQuotationLine({required this.product, required int pricePiasters})
    : qty = TextEditingController(text: '1'),
      price = TextEditingController(
        text: (pricePiasters / 100).toStringAsFixed(2),
      );

  final LocalProduct product;
  final TextEditingController qty;
  final TextEditingController price;

  void dispose() {
    qty.dispose();
    price.dispose();
  }
}

/// Convert dialog: paid amount + payment method. The service re-prices at
/// current catalog prices and writes the invoice through POS checkout.
class _ConvertQuotationDialog extends StatefulWidget {
  const _ConvertQuotationDialog({
    required this.service,
    required this.quotation,
    required this.partyLabel,
    required this.isOwnerDevice,
  });

  final QuotationService service;
  final LocalQuotation quotation;
  final String partyLabel;
  final bool isOwnerDevice;

  @override
  State<_ConvertQuotationDialog> createState() =>
      _ConvertQuotationDialogState();
}

class _ConvertQuotationDialogState extends State<_ConvertQuotationDialog> {
  late final TextEditingController _paid = TextEditingController(
    text: (widget.quotation.totalPiasters / 100).toStringAsFixed(2),
  );
  String _paymentMethod = 'cash';
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _paid.dispose();
    super.dispose();
  }

  static int _egpToPiasters(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }

  Future<void> _convert() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final outcome = await widget.service.convertToInvoice(
        widget.quotation.id,
        paidPiasters: _egpToPiasters(_paid.text),
        paymentMethod: _paymentMethod,
        isOwnerDevice: widget.isOwnerDevice,
      );
      if (mounted) Navigator.of(context).pop(outcome);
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
      title: const Text('تحويل عرض السعر إلى فاتورة'),
      content: SizedBox(
        width: 440,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              '${widget.quotation.quoteNumber ?? widget.quotation.id} • '
              '${widget.partyLabel}',
            ),
            Text(
              'إجمالي العرض: ${formatEgp(widget.quotation.totalPiasters)}',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 4),
            Text(
              'سيتم احتساب الأسعار الحالية من قائمة المنتجات، وليس أسعار العرض.',
              style: theme.textTheme.bodySmall,
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _paid,
              keyboardType: const TextInputType.numberWithOptions(
                decimal: true,
              ),
              decoration: const InputDecoration(
                labelText: 'المدفوع (جنيه)',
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
              onChanged: (value) =>
                  setState(() => _paymentMethod = value ?? 'cash'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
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
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('تحويل'),
        ),
      ],
    );
  }
}
