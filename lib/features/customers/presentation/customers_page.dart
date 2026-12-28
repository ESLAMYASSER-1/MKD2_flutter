import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../data/local/phase1_db.dart';
import '../../sales/application/invoice_balance_ledger.dart';
import '../../sales/presentation/invoice_actions.dart';
import '../../sales/presentation/invoice_printing.dart';
import '../../sales/presentation/pos_returns_deposits.dart';
import '../../sales/presentation/pos_services_and_payments.dart';
import '../application/customer_directory_service.dart';

/// Master-detail customer directory: search, balances, history and payments.
class CustomersPage extends StatefulWidget {
  const CustomersPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.canCancelInvoice = false,
    this.printPreferences,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final bool canCancelInvoice;
  final PrintPreferencesStore? printPreferences;

  @override
  State<CustomersPage> createState() => _CustomersPageState();
}

class _CustomersPageState extends State<CustomersPage> {
  final _search = TextEditingController();
  late final CustomerDirectoryService _service = CustomerDirectoryService(
    db: widget.db,
  );
  List<LocalCustomer> _customers = const [];
  Map<String, int> _outstanding = const {};
  LocalCustomer? _selected;
  int _selectedOutstanding = 0;
  List<LocalSalesInvoice> _invoices = const [];
  Map<String, int> _openById = const {};
  List<LocalSalesReturn> _returns = const [];
  List<LocalSalesPayment> _payments = const [];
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

  String get _branchName => _branchLabel ?? widget.branchId;
  String get _employeeName => _employeeLabel ?? widget.employeeId;

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await _service.search(_search.text);
    final outstanding = await _service.outstandingByCustomer();
    if (!mounted) return;
    setState(() {
      _customers = rows;
      _outstanding = outstanding;
      _loading = false;
    });
  }

  Future<void> _select(LocalCustomer customer) async {
    setState(() => _selected = customer);
    await _loadHistory(customer);
  }

  Future<void> _loadHistory(LocalCustomer customer) async {
    final invoices = await _service.invoicesFor(customer.id);
    final returns = await _service.returnsFor(customer.id);
    final payments = await _service.paymentsFor(customer.id);
    final fresh = await _service.byId(customer.id);
    final outstanding = await _service.outstandingFor(customer.id);
    final openById = <String, int>{
      for (final invoice in invoices)
        invoice.id: await openAmountOf(widget.db, invoice),
    };
    if (!mounted) return;
    setState(() {
      _selected = fresh;
      _selectedOutstanding = outstanding;
      _invoices = invoices;
      _openById = openById;
      _returns = returns;
      _payments = payments;
    });
  }

  Future<void> _edit([LocalCustomer? customer]) async {
    final saved = await showDialog<LocalCustomer>(
      context: context,
      builder: (_) =>
          _CustomerEditorDialog(service: _service, customer: customer),
    );
    if (saved == null || !mounted) return;
    await _load();
    await _select(saved);
  }

  Future<void> _collectPayment() async {
    final customer = _selected;
    if (customer == null) return;
    final result = await showCreditPaymentDialog(
      context,
      db: widget.db,
      branchId: widget.branchId,
      employeeId: widget.employeeId,
      isOwnerDevice: widget.isOwnerDevice,
      initialCustomerId: customer.id,
      printPreferences: widget.printPreferences,
    );
    if (result == null || !mounted) return;
    await _load();
    await _loadHistory(customer);
  }

  Future<void> _openInvoice(LocalSalesInvoice invoice) async {
    final items = await (widget.db.select(
      widget.db.localSalesInvoiceItems,
    )..where((t) => t.invoiceId.equals(invoice.id))).get();
    final products = await widget.db.select(widget.db.localProducts).get();
    final productById = {for (final product in products) product.id: product};
    final customer = invoice.customerId == null
        ? null
        : await _service.byId(invoice.customerId!);
    final outstanding = invoice.customerId == null
        ? null
        : await _service.outstandingFor(invoice.customerId!);
    if (!mounted) return;
    final action = await showDialog<String>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('فاتورة ${invoice.invoiceNumber}'),
        content: SizedBox(
          width: 560,
          height: 420,
          child: ListView(
            children: [
              Text('العميل: ${customer?.name ?? 'عميل نقدي'}'),
              Text(
                'التاريخ: '
                '${invoice.clientCreatedAt.toString().split('.').first}',
              ),
              Text('الحالة: ${invoice.status}'),
              Text(
                'الإجمالي ${formatEgp(invoice.totalPiasters)} • '
                'المدفوع عند البيع ${formatEgp(invoice.paidPiasters)} • '
                'المتبقي ${formatEgp(_openById[invoice.id] ?? invoice.remainingPiasters)}',
              ),
              if (outstanding != null)
                Text('المتبقي على العميل: ${formatEgp(outstanding)}'),
              const Divider(),
              for (final item in items)
                ListTile(
                  dense: true,
                  title: Text(
                    productById[item.productId]?.name ?? item.productId,
                  ),
                  subtitle: Text(
                    '${item.qtyThousandths / 1000} × '
                    '${formatEgp(item.unitPricePiasters)}',
                  ),
                  trailing: Text(formatEgp(item.lineTotalPiasters)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
          TextButton.icon(
            onPressed: () => Navigator.of(context).pop('return'),
            icon: const Icon(Icons.assignment_return_outlined),
            label: const Text('استرجاع'),
          ),
          if (widget.canCancelInvoice && invoice.status == 'posted')
            TextButton.icon(
              onPressed: () => Navigator.of(context).pop('cancel'),
              icon: const Icon(Icons.cancel_outlined),
              label: const Text('إلغاء'),
            ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(context).pop('print'),
            icon: const Icon(Icons.print),
            label: const Text('طباعة'),
          ),
        ],
      ),
    );
    if (!mounted || action == null) return;
    switch (action) {
      case 'print':
        await printInvoiceDocument(
          context,
          db: widget.db,
          invoice: invoice,
          items: items,
          products: productById,
          storeName: 'مدير المتجر',
          branchName: _branchName,
          employeeName: _employeeName,
          customerName: customer?.name ?? 'عميل نقدي',
          customerBalancePiasters: customer?.balancePiasters,
          preferencesStore: widget.printPreferences,
        );
      case 'return':
        await showReturnDialog(
          context,
          db: widget.db,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          isOwnerDevice: widget.isOwnerDevice,
          initialInvoice: invoice,
          printPreferences: widget.printPreferences,
        );
        if (customer != null && mounted) {
          await _load();
          await _loadHistory(customer);
        }
      case 'cancel':
        final cancelled = await showCancelInvoiceDialog(
          context,
          db: widget.db,
          invoice: invoice,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          isOwnerDevice: widget.isOwnerDevice,
          canCancelInvoice: widget.canCancelInvoice,
        );
        if (cancelled && customer != null && mounted) {
          await _load();
          await _loadHistory(customer);
        }
    }
  }

  Future<void> _openReturn(LocalSalesReturn returnRow) async {
    final items = await (widget.db.select(
      widget.db.localSalesReturnItems,
    )..where((t) => t.returnId.equals(returnRow.id))).get();
    final products = await widget.db.select(widget.db.localProducts).get();
    final productById = {for (final product in products) product.id: product};
    LocalSalesInvoice? invoice;
    if (returnRow.originalInvoiceId != null) {
      invoice =
          await (widget.db.select(widget.db.localSalesInvoices)
                ..where((t) => t.id.equals(returnRow.originalInvoiceId!)))
              .getSingleOrNull();
    }
    LocalCustomer? customer;
    if (invoice?.customerId != null) {
      customer = await _service.byId(invoice!.customerId!);
    }
    if (!mounted) return;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text('مرتجع ${returnRow.returnNumber ?? returnRow.id}'),
        content: SizedBox(
          width: 520,
          height: 380,
          child: ListView(
            children: [
              Text('العميل: ${customer?.name ?? 'عميل نقدي'}'),
              Text(
                'التاريخ: '
                '${returnRow.clientCreatedAt?.toString().split('.').first ?? ''}',
              ),
              Text('الحالة: ${returnRow.status}'),
              Text(
                'الإجمالي ${formatEgp(returnRow.totalReturnPiasters)} • '
                'استرداد نقدي ${formatEgp(returnRow.cashRefundPiasters)} • '
                'خصم من الدين ${formatEgp(returnRow.debtReducedPiasters)}',
              ),
              const Divider(),
              for (final item in items)
                ListTile(
                  dense: true,
                  title: Text(
                    item.productId == null
                        ? ''
                        : (productById[item.productId]?.name ??
                              item.productId!),
                  ),
                  subtitle: Text('الكمية: ${item.quantityThousandths / 1000}'),
                  trailing: Text(formatEgp(item.netUnitRefundPiasters)),
                ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
          ElevatedButton.icon(
            onPressed: () {
              Navigator.of(context).pop();
              _printReturn(returnRow, items, productById, customer);
            },
            icon: const Icon(Icons.print),
            label: const Text('طباعة'),
          ),
        ],
      ),
    );
  }

  Future<void> _printReturn(
    LocalSalesReturn returnRow,
    List<LocalSalesReturnItem> items,
    Map<String, LocalProduct> productById,
    LocalCustomer? customer,
  ) async {
    final original = _invoices
        .where((invoice) => invoice.id == returnRow.originalInvoiceId)
        .firstOrNull;
    final openNow = original == null
        ? null
        : await openAmountOf(widget.db, original);
    if (!mounted) return;
    await showInvoicePrintOptions(
      context,
      invoiceNumber: returnRow.returnNumber ?? returnRow.id,
      preferencesStore: widget.printPreferences,
      buildDocument: (reprintCopy, {bool includeServicesInInvoice = true}) =>
          returnDocument(
            returnRow: returnRow,
            items: items,
            products: productById,
            storeName: 'مدير المتجر',
            branchName: _branchName,
            employeeName: _employeeName,
            customerName: customer?.name ?? 'عميل نقدي',
            originalInvoiceNumber: original?.invoiceNumber,
            customerBalancePiasters: _selectedOutstanding,
            previousDebtPiasters: openNow == null
                ? null
                : openNow + returnRow.debtReducedPiasters,
            currentDebtPiasters: openNow,
            reprintCopy: reprintCopy,
          ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final debtorsCount = _outstanding.values.where((value) => value > 0).length;
    final contractors = _customers.where((c) => c.isContractor).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: _DirectoryHeader(
            total: _customers.length,
            outstanding: debtorsCount,
            contractors: contractors,
          ),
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
                    hintText: 'بحث بالاسم أو الهاتف',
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
              ElevatedButton.icon(
                onPressed: () => _edit(),
                icon: const Icon(Icons.person_add_alt),
                label: const Text('عميل جديد'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 380, child: _buildList(context)),
                    const VerticalDivider(width: 1),
                    Expanded(child: _buildDetail(context)),
                  ],
                ),
        ),
      ],
    );
  }

  void _clearSearchAndFilters() {
    _search.clear();
    setState(() {});
    _load();
  }

  /// A negative stored balance is a credit for the customer, shown without a
  /// misleading minus sign.
  static String _balanceText(int value) =>
      value < 0 ? 'دائن ${formatEgp(-value)}' : formatEgp(value);

  Widget _buildList(BuildContext context) {
    if (_customers.isEmpty) {
      final hasQuery = _search.text.trim().isNotEmpty;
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
                    hasQuery ? Icons.search_off_rounded : Icons.person_outline,
                    size: 34,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  hasQuery ? 'لا توجد عملاء مطابقة.' : 'لا توجد عملاء بعد.',
                  style: Theme.of(context).textTheme.titleMedium
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                if (hasQuery)
                  OutlinedButton.icon(
                    onPressed: _clearSearchAndFilters,
                    icon: const Icon(Icons.filter_alt_off_rounded),
                    label: const Text('مسح البحث'),
                  ),
              ],
            ),
          ),
        ),
      );
    }
    return ListView.separated(
      itemCount: _customers.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final customer = _customers[index];
        final selected = customer.id == _selected?.id;
        final outstanding = _outstanding[customer.id] ?? 0;
        return ListTile(
          selected: selected,
          leading: Icon(
            customer.isContractor
                ? Icons.engineering_outlined
                : Icons.person_outline,
          ),
          title: Text(customer.name ?? customer.id),
          subtitle: Text(customer.phone ?? ''),
          trailing: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            crossAxisAlignment: CrossAxisAlignment.end,
            children: [
              if (outstanding > 0)
                Text(
                  'عليه ${formatEgp(outstanding)}',
                  style: const TextStyle(color: Colors.red),
                ),
              if (customer.balancePiasters != 0)
                Text(_balanceText(customer.balancePiasters)),
              if (outstanding <= 0 && customer.balancePiasters == 0)
                Text(formatEgp(0)),
            ],
          ),
          onTap: () => _select(customer),
        );
      },
    );
  }

  Future<void> _printPayment(LocalSalesPayment payment) async {
    final customer = _selected;
    if (customer == null) return;
    final allocations = await (widget.db.select(
      widget.db.localPaymentAllocations,
    )..where((t) => t.paymentId.equals(payment.id))).get();
    final allocated = allocations.fold<int>(
      0,
      (sum, row) => sum + row.amountPiasters,
    );
    if (!mounted) return;
    await printPaymentReceipt(
      context,
      data: Phase1PaymentReceiptData(
        storeName: 'مدير المتجر',
        branchName: _branchLabel ?? widget.branchId,
        receiptNumber: payment.receiptNumber ?? payment.id,
        formattedDate:
            payment.clientCreatedAt?.toString().split('.').first ?? '',
        customerName: customer.name ?? customer.id,
        employeeName: _employeeLabel ?? widget.employeeId,
        amountPiasters: payment.amountPiasters,
        allocatedPiasters: allocated,
        balanceAfterPiasters: customer.balancePiasters,
        paymentMethod: payment.paymentMethod ?? 'cash',
      ),
      preferencesStore: widget.printPreferences,
    );
  }

  Widget _buildDetail(BuildContext context) {
    final customer = _selected;
    if (customer == null) {
      return const Center(child: Text('اختر عميلاً من القائمة.'));
    }
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                customer.name ?? customer.id,
                style: theme.textTheme.titleLarge,
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _edit(customer),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تعديل'),
            ),
            const SizedBox(width: 8),
            ElevatedButton.icon(
              onPressed: _collectPayment,
              icon: const Icon(Icons.price_check),
              label: const Text('تحصيل'),
            ),
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '${customer.phone ?? ''}${(customer.address ?? '').isEmpty ? '' : ' • ${customer.address}'}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _Metric(
              label: 'المتبقي على الفواتير',
              value: formatEgp(_selectedOutstanding),
              danger: _selectedOutstanding > 0,
            ),
            const SizedBox(width: 12),
            _Metric(
              label: 'الرصيد المسجل',
              value: _balanceText(customer.balancePiasters),
              danger: customer.balancePiasters > 0,
            ),
            const SizedBox(width: 12),
            _Metric(
              label: 'حد الائتمان',
              value: formatEgp(customer.creditLimitPiasters),
            ),
            const SizedBox(width: 12),
            _Metric(
              label: 'النوع',
              value: customer.isContractor ? 'مقاول' : 'عميل',
            ),
          ],
        ),
        if ((customer.notes ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('ملاحظات: ${customer.notes}'),
        ],
        const Divider(height: 24),
        Text('آخر الفواتير', style: theme.textTheme.titleMedium),
        if (_invoices.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('لا توجد فواتير.'),
          )
        else
          for (final invoice in _invoices)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.receipt_long_outlined),
              title: Text(invoice.invoiceNumber),
              subtitle: Text(
                '${invoice.clientCreatedAt.toString().split('.').first} • '
                '${invoice.status}',
              ),
              trailing: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                crossAxisAlignment: CrossAxisAlignment.end,
                children: [
                  Text(formatEgp(invoice.totalPiasters)),
                  if ((_openById[invoice.id] ?? invoice.remainingPiasters) > 0)
                    Text(
                      'متبقي ${formatEgp(_openById[invoice.id] ?? invoice.remainingPiasters)}',
                      style: const TextStyle(color: Colors.red, fontSize: 12),
                    ),
                ],
              ),
              onTap: () => _openInvoice(invoice),
            ),
        const Divider(height: 24),
        Text('المرتجعات', style: theme.textTheme.titleMedium),
        if (_returns.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('لا توجد مرتجعات.'),
          )
        else
          for (final returnRow in _returns)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.assignment_return_outlined),
              title: Text(returnRow.returnNumber ?? returnRow.id),
              subtitle: Text(
                '${returnRow.clientCreatedAt?.toString().split('.').first ?? ''} • '
                '${returnRow.status}',
              ),
              trailing: Text(formatEgp(returnRow.totalReturnPiasters)),
              onTap: () => _openReturn(returnRow),
            ),
        const Divider(height: 24),
        Text('المدفوعات', style: theme.textTheme.titleMedium),
        if (_payments.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('لا توجد مدفوعات.'),
          )
        else
          for (final payment in _payments)
            ListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.payments_outlined),
              title: Text(payment.receiptNumber ?? payment.id),
              subtitle: Text(
                '${payment.clientCreatedAt?.toString().split('.').first ?? ''} • '
                '${payment.paymentMethod ?? ''}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatEgp(payment.amountPiasters)),
                  IconButton(
                    tooltip: 'طباعة الإيصال',
                    icon: const Icon(Icons.print_outlined),
                    onPressed: () => _printPayment(payment),
                  ),
                ],
              ),
            ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Header and stat pills
// ---------------------------------------------------------------------------

class _DirectoryHeader extends StatelessWidget {
  const _DirectoryHeader({
    required this.total,
    required this.outstanding,
    required this.contractors,
  });

  final int total;
  final int outstanding;
  final int contractors;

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
                  Icons.people_outlined,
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
                      'دليل العملاء',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'العملاء، الأرصدة، والسجل',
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
                label: 'العملاء: $total',
                icon: Icons.people_outlined,
              ),
              _HeroStatPill(
                label: 'المدينون: $outstanding',
                icon: Icons.warning_amber_rounded,
                highlight: outstanding > 0,
              ),
              _HeroStatPill(
                label: 'مقاولون: $contractors',
                icon: Icons.engineering_outlined,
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

class _Metric extends StatelessWidget {
  const _Metric({
    required this.label,
    required this.value,
    this.danger = false,
  });

  final String label;
  final String value;
  final bool danger;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          Text(
            value,
            style: theme.textTheme.titleSmall?.copyWith(
              color: danger ? Colors.red : null,
            ),
          ),
        ],
      ),
    );
  }
}

class _CustomerEditorDialog extends StatefulWidget {
  const _CustomerEditorDialog({required this.service, this.customer});

  final CustomerDirectoryService service;
  final LocalCustomer? customer;

  @override
  State<_CustomerEditorDialog> createState() => _CustomerEditorDialogState();
}

class _CustomerEditorDialogState extends State<_CustomerEditorDialog> {
  late final _name = TextEditingController(text: widget.customer?.name);
  late final _phone = TextEditingController(text: widget.customer?.phone);
  late final _address = TextEditingController(text: widget.customer?.address);
  late final _notes = TextEditingController(text: widget.customer?.notes);
  late final _creditLimit = TextEditingController(
    text: (widget.customer?.creditLimitPiasters ?? 0) == 0
        ? ''
        : ((widget.customer!.creditLimitPiasters) / 100).toString(),
  );
  final _openingBalance = TextEditingController();
  late bool _isContractor = widget.customer?.isContractor ?? false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _notes.dispose();
    _creditLimit.dispose();
    _openingBalance.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final saved = await widget.service.save(
        CustomerDraft(
          id: widget.customer?.id,
          name: _name.text,
          phone: _phone.text,
          address: _address.text,
          notes: _notes.text,
          creditLimitPiasters: _egpToPiasters(_creditLimit.text),
          isContractor: _isContractor,
          openingBalancePiasters: _egpToPiasters(_openingBalance.text),
        ),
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

  static int _egpToPiasters(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(widget.customer == null ? 'عميل جديد' : 'تعديل عميل'),
      content: SizedBox(
        width: 420,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const _EditorSectionTitle(
                icon: Icons.badge_outlined,
                title: 'البيانات الأساسية',
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _name,
                decoration: const InputDecoration(
                  labelText: 'الاسم',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _phone,
                keyboardType: TextInputType.phone,
                decoration: const InputDecoration(
                  labelText: 'الهاتف',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _address,
                decoration: const InputDecoration(
                  labelText: 'العنوان',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              const _EditorSectionTitle(
                icon: Icons.payments_outlined,
                title: 'بيانات مالية',
              ),
              const SizedBox(height: 8),
              TextField(
                controller: _creditLimit,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                decoration: const InputDecoration(
                  labelText: 'حد الائتمان (جنيه)',
                  border: OutlineInputBorder(),
                ),
              ),
              if (widget.customer == null) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _openingBalance,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'رصيد افتتاحي مدين (جنيه)',
                    helperText: 'مديونية سابقة على العميل تُسجَّل عند إنشائه',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              const SizedBox(height: 8),
              SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('مقاول'),
                value: _isContractor,
                onChanged: (value) => setState(() => _isContractor = value),
              ),
              if (_error != null)
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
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
          onPressed: _busy ? null : _save,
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
