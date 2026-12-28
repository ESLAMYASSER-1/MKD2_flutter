import 'package:drift/drift.dart' show OrderingTerm;
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';
import '../application/opening_balance_service.dart';

const Map<String, String> _entityTypeLabels = {
  'inventory': 'مخزون',
  'cashbox': 'خزينة',
  'customer': 'عميل',
  'supplier': 'مورد',
  'plumber': 'سباك',
};

const Map<String, String> _accountLabels = {
  '1101': 'خزينة نقدية',
  '1102': 'خزينة إلكترونية',
  '1201': 'ذمم العملاء',
  '1301': 'المخزون',
  '2101': 'ذمم الموردين',
  '2202': 'مستحقات السباكين',
  '3101': 'رأس المال / أرصدة افتتاحية',
};

const Map<String, String> _paymentMethodLabels = {
  'cash': 'نقدي (1101)',
  'bank_transfer': 'تحويل بنكي (1102)',
  'instapay': 'إنستاباي (1102)',
  'mobile_wallet': 'محفظة إلكترونية (1102)',
  'card': 'بطاقة (1102)',
};

int? _parseEgp(String text) {
  final value = double.tryParse(
    text.trim().replaceAll(',', '').replaceAll(' ج.م', ''),
  );
  return value == null ? null : (value * 100).round();
}

int? _parseQuantityThousandths(String text) {
  final value = double.tryParse(text.trim().replaceAll(',', ''));
  return value == null ? null : (value * 1000).round();
}

String _dateLabel(DateTime? value) {
  if (value == null) return '-';
  final local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

IconData _iconFor(String entityType) => switch (entityType) {
  'inventory' => Icons.inventory_2_outlined,
  'cashbox' => Icons.account_balance_wallet_outlined,
  'customer' => Icons.person_outline,
  'supplier' => Icons.local_shipping_outlined,
  'plumber' => Icons.plumbing_outlined,
  _ => Icons.receipt_long_outlined,
};

/// Owner-only opening balances (3101) entry with a live journal preview and
/// the list of posted balances for the selected branch.
class OpeningBalancesPage extends StatefulWidget {
  const OpeningBalancesPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwner,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwner;

  @override
  State<OpeningBalancesPage> createState() => _OpeningBalancesPageState();
}

class _OpeningBalancesPageState extends State<OpeningBalancesPage> {
  late final OpeningBalanceService _service = OpeningBalanceService(
    db: widget.db,
  );

  final _amount = TextEditingController();
  final _quantity = TextEditingController();
  final _unitCost = TextEditingController();

  String _entityType = 'inventory';
  String _direction = 'debit';
  String _paymentMethod = 'cash';
  String? _productId;
  String? _customerId;
  String? _supplierId;
  String? _plumberId;

  List<LocalProduct> _products = const [];
  List<LocalCustomer> _customers = const [];
  List<LocalSupplier> _suppliers = const [];
  List<LocalPlumber> _plumbers = const [];
  List<LocalOpeningBalance> _posted = const [];
  String _branchLabel = '';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    _quantity.dispose();
    _unitCost.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final products = await (widget.db.select(
      widget.db.localProducts,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    final customers = await (widget.db.select(
      widget.db.localCustomers,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    final suppliers = await (widget.db.select(
      widget.db.localSuppliers,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    final plumbers = await (widget.db.select(
      widget.db.localPlumbers,
    )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();
    final branch = await (widget.db.select(
      widget.db.localBranches,
    )..where((t) => t.id.equals(widget.branchId))).getSingleOrNull();
    final posted = await _service.list(branchId: widget.branchId);
    if (!mounted) return;
    String? keep(String? id, Iterable<String> ids) =>
        id != null && ids.contains(id) ? id : null;
    setState(() {
      _branchLabel = branch == null
          ? widget.branchId
          : '${branch.code} - ${branch.name}';
      _products = products;
      _customers = customers;
      _suppliers = suppliers;
      _plumbers = plumbers;
      _posted = posted;
      _productId = keep(_productId, products.map((e) => e.id));
      _customerId = keep(_customerId, customers.map((e) => e.id));
      _supplierId = keep(_supplierId, suppliers.map((e) => e.id));
      _plumberId = keep(_plumberId, plumbers.map((e) => e.id));
      _loading = false;
    });
  }

  OpeningBalanceRequest? _buildRequest() {
    final branchId = widget.branchId;
    final createdBy = widget.employeeId;
    final isOwner = widget.isOwner;
    switch (_entityType) {
      case 'inventory':
        final productId = _productId;
        final quantity = _parseQuantityThousandths(_quantity.text);
        final unitCost = _parseEgp(_unitCost.text);
        if (productId == null || quantity == null || unitCost == null) {
          return null;
        }
        return InventoryOpeningBalanceRequest(
          productId: productId,
          quantityThousandths: quantity,
          unitCostPiasters: unitCost,
          branchId: branchId,
          createdBy: createdBy,
          isOwner: isOwner,
        );
      case 'cashbox':
        final amount = _parseEgp(_amount.text);
        if (amount == null) return null;
        return CashboxOpeningBalanceRequest(
          amountPiasters: amount,
          paymentMethod: _paymentMethod,
          branchId: branchId,
          createdBy: createdBy,
          isOwner: isOwner,
        );
      case 'customer':
        final customerId = _customerId;
        final amount = _parseEgp(_amount.text);
        if (customerId == null || amount == null) return null;
        return CustomerOpeningBalanceRequest(
          customerId: customerId,
          direction: _direction,
          amountPiasters: amount,
          branchId: branchId,
          createdBy: createdBy,
          isOwner: isOwner,
        );
      case 'supplier':
        final supplierId = _supplierId;
        final amount = _parseEgp(_amount.text);
        if (supplierId == null || amount == null) return null;
        return SupplierOpeningBalanceRequest(
          supplierId: supplierId,
          direction: _direction,
          amountPiasters: amount,
          branchId: branchId,
          createdBy: createdBy,
          isOwner: isOwner,
        );
      case 'plumber':
        final plumberId = _plumberId;
        final amount = _parseEgp(_amount.text);
        if (plumberId == null || amount == null) return null;
        return PlumberOpeningBalanceRequest(
          plumberId: plumberId,
          amountPiasters: amount,
          branchId: branchId,
          createdBy: createdBy,
          isOwner: isOwner,
        );
    }
    return null;
  }

  Future<void> _save() async {
    final request = _buildRequest();
    if (request == null) {
      setState(() => _error = 'أكمل البيانات المطلوبة أولاً.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await _service.post(request);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم ترحيل الرصيد الافتتاحي.')),
      );
      _amount.clear();
      _quantity.clear();
      _unitCost.clear();
      await _load();
    } on Failure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = 'خطأ: $error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!widget.isOwner) {
      return Scaffold(
        appBar: AppBar(title: const Text('الأرصدة الافتتاحية')),
        body: const Center(
          child: Text('شاشة الأرصدة الافتتاحية خاصة بالمالك فقط.'),
        ),
      );
    }
    if (_loading) {
      return Scaffold(
        appBar: AppBar(title: const Text('الأرصدة الافتتاحية')),
        body: const Center(child: CircularProgressIndicator()),
      );
    }

    final request = _buildRequest();
    JournalEntrySpec? preview;
    String? previewError;
    if (request != null) {
      try {
        preview = _service.previewJournal(request);
      } on Failure catch (error) {
        previewError = error.message;
      }
    }

    final scheme = theme.colorScheme;
    return Scaffold(
      appBar: AppBar(
        title: const Text('الأرصدة الافتتاحية'),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(16, 12, 16, 0),
            child: Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(16),
                gradient: LinearGradient(
                  begin: AlignmentDirectional.topStart,
                  end: AlignmentDirectional.bottomEnd,
                  colors: [scheme.primary, const Color(0xFF0A5C4B)],
                ),
              ),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: const Icon(
                      Icons.account_balance_outlined,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'أرصدة بداية التشغيل',
                          style: theme.textTheme.titleMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        Text(
                          'فرع ${_branchLabel.isEmpty ? widget.branchId : _branchLabel} • ترحيل أرصدة البداية بحذر',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    flex: 3,
                    child: _entryPanel(theme, preview, previewError),
                  ),
                  const SizedBox(width: 16),
                  Expanded(flex: 2, child: _postedPanel(theme)),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _entryPanel(
    ThemeData theme,
    JournalEntrySpec? preview,
    String? previewError,
  ) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text('إضافة رصيد افتتاحي', style: theme.textTheme.titleMedium),
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: _entityType,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'النوع',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final entry in _entityTypeLabels.entries)
                    DropdownMenuItem(
                      value: entry.key,
                      child: Text(entry.value),
                    ),
                ],
                onChanged: (value) => setState(() {
                  _entityType = value ?? 'inventory';
                  _error = null;
                }),
              ),
              const SizedBox(height: 12),
              KeyedSubtree(
                key: ValueKey(_entityType),
                child: _typeFields(theme),
              ),
              const SizedBox(height: 12),
              _previewPanel(theme, preview, previewError),
              const SizedBox(height: 12),
              if (_error != null) ...[
                Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
                const SizedBox(height: 8),
              ],
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: ElevatedButton.icon(
                  onPressed: _busy ? null : _save,
                  icon: _busy
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Icon(Icons.save_outlined),
                  label: const Text('ترحيل الرصيد الافتتاحي'),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _typeFields(ThemeData theme) {
    switch (_entityType) {
      case 'inventory':
        final quantity = _parseQuantityThousandths(_quantity.text);
        final unitCost = _parseEgp(_unitCost.text);
        final value = quantity != null && unitCost != null
            ? roundHalfUpThousandths(quantity, unitCost)
            : null;
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _productId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'المنتج',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final product in _products)
                  DropdownMenuItem(
                    value: product.id,
                    child: Text('${product.name} (${product.code})'),
                  ),
              ],
              onChanged: (value) => setState(() => _productId = value),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _quantity,
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'الكمية',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _unitCost,
                    onChanged: (_) => setState(() {}),
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: const InputDecoration(
                      labelText: 'تكلفة الوحدة (ج.م)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            if (value != null) ...[
              const SizedBox(height: 8),
              Text(
                'قيمة المخزون: ${formatEgp(value)}',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ],
        );
      case 'cashbox':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _paymentMethod,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'طريقة الدفع',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final entry in _paymentMethodLabels.entries)
                  DropdownMenuItem(value: entry.key, child: Text(entry.value)),
              ],
              onChanged: (value) =>
                  setState(() => _paymentMethod = value ?? 'cash'),
            ),
            const SizedBox(height: 8),
            _amountField(),
            const SizedBox(height: 4),
            Text(
              'النقدي يرحّل على 1101، والإلكتروني على 1102 مقابل 3101.',
              style: theme.textTheme.bodySmall,
            ),
          ],
        );
      case 'customer':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _customerId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'العميل',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final customer in _customers)
                  DropdownMenuItem(
                    value: customer.id,
                    child: Text(customer.name ?? customer.id),
                  ),
              ],
              onChanged: (value) => setState(() => _customerId = value),
            ),
            const SizedBox(height: 8),
            _directionField(theme, customer: true),
            const SizedBox(height: 8),
            _amountField(),
          ],
        );
      case 'supplier':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _supplierId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'المورد',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final supplier in _suppliers)
                  DropdownMenuItem(
                    value: supplier.id,
                    child: Text(supplier.name ?? supplier.id),
                  ),
              ],
              onChanged: (value) => setState(() => _supplierId = value),
            ),
            const SizedBox(height: 8),
            _directionField(theme, customer: false),
            const SizedBox(height: 8),
            _amountField(),
          ],
        );
      case 'plumber':
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            DropdownButtonFormField<String>(
              initialValue: _plumberId,
              isExpanded: true,
              decoration: const InputDecoration(
                labelText: 'السباك',
                border: OutlineInputBorder(),
              ),
              items: [
                for (final plumber in _plumbers)
                  DropdownMenuItem(
                    value: plumber.id,
                    child: Text(plumber.name ?? plumber.id),
                  ),
              ],
              onChanged: (value) => setState(() => _plumberId = value),
            ),
            const SizedBox(height: 8),
            _amountField(),
            const SizedBox(height: 4),
            Text(
              'المتجر مدين للسباك بهذا المبلغ (Dr 3101 / Cr 2202).',
              style: theme.textTheme.bodySmall,
            ),
          ],
        );
    }
    return const SizedBox.shrink();
  }

  Widget _directionField(ThemeData theme, {required bool customer}) {
    final explanation = customer
        ? (_direction == 'debit'
              ? 'مدين: العميل مدين للمتجر (Dr 1201 / Cr 3101)'
              : 'دائن: للعميل رصيد لدى المتجر (Dr 3101 / Cr 1201)')
        : (_direction == 'credit'
              ? 'دائن: المتجر مدين للمورد (Dr 3101 / Cr 2101)'
              : 'مدين: للمتجر رصيد لدى المورد (Dr 2101 / Cr 3101)');
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _direction,
          decoration: const InputDecoration(
            labelText: 'الاتجاه',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(value: 'debit', child: Text('مدين')),
            DropdownMenuItem(value: 'credit', child: Text('دائن')),
          ],
          onChanged: (value) => setState(() => _direction = value ?? 'debit'),
        ),
        const SizedBox(height: 4),
        Text(explanation, style: theme.textTheme.bodySmall),
      ],
    );
  }

  Widget _amountField() {
    return TextField(
      controller: _amount,
      onChanged: (_) => setState(() {}),
      keyboardType: const TextInputType.numberWithOptions(decimal: true),
      decoration: const InputDecoration(
        labelText: 'المبلغ (ج.م)',
        border: OutlineInputBorder(),
      ),
    );
  }

  Widget _previewPanel(
    ThemeData theme,
    JournalEntrySpec? preview,
    String? previewError,
  ) {
    return Container(
      decoration: BoxDecoration(
        border: Border.all(color: theme.colorScheme.outlineVariant),
        borderRadius: BorderRadius.circular(12),
      ),
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('معاينة القيد', style: theme.textTheme.titleSmall),
          const SizedBox(height: 8),
          if (previewError != null)
            Text(previewError, style: TextStyle(color: theme.colorScheme.error))
          else if (preview == null)
            Text('أكمل البيانات لعرض القيد.', style: theme.textTheme.bodySmall)
          else ...[
            Text(preview.description, style: theme.textTheme.bodySmall),
            const SizedBox(height: 8),
            Row(
              children: [
                const Expanded(child: Text('الحساب')),
                SizedBox(
                  width: 90,
                  child: Text(
                    'مدين',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    'دائن',
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
            const Divider(),
            for (final line in preview.lines)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 2),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        '${line.accountCode} • '
                        '${_accountLabels[line.accountCode] ?? ''}',
                      ),
                    ),
                    SizedBox(
                      width: 90,
                      child: Text(
                        line.debitPiasters > 0
                            ? formatEgp(line.debitPiasters)
                            : '',
                        textAlign: TextAlign.end,
                      ),
                    ),
                    SizedBox(
                      width: 90,
                      child: Text(
                        line.creditPiasters > 0
                            ? formatEgp(line.creditPiasters)
                            : '',
                        textAlign: TextAlign.end,
                      ),
                    ),
                  ],
                ),
              ),
            const Divider(),
            Row(
              children: [
                Expanded(
                  child: Text(
                    preview.isBalanced ? 'متوازن' : 'غير متوازن',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: preview.isBalanced
                          ? theme.colorScheme.primary
                          : theme.colorScheme.error,
                    ),
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    formatEgp(preview.totalDebit),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
                SizedBox(
                  width: 90,
                  child: Text(
                    formatEgp(preview.totalCredit),
                    textAlign: TextAlign.end,
                    style: theme.textTheme.bodySmall,
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  Widget _postedPanel(ThemeData theme) {
    return Card(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsets.all(16),
            child: Text('الأرصدة المرحّلة', style: theme.textTheme.titleMedium),
          ),
          Expanded(
            child: _posted.isEmpty
                ? const Center(child: Text('لا توجد أرصدة افتتاحية بعد.'))
                : ListView.separated(
                    itemCount: _posted.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = _posted[index];
                      return ListTile(
                        dense: true,
                        leading: Icon(_iconFor(row.entityType)),
                        title: Text(
                          '${_entityTypeLabels[row.entityType] ?? row.entityType}'
                          ' • ${_entityLabel(row)}',
                        ),
                        subtitle: Text(
                          '${row.direction == 'debit' ? 'مدين' : 'دائن'}'
                          ' • ${_dateLabel(row.createdAt)}',
                        ),
                        trailing: Text(
                          formatEgp(row.amountPiasters),
                          style: theme.textTheme.titleSmall,
                        ),
                      );
                    },
                  ),
          ),
        ],
      ),
    );
  }

  String _entityLabel(LocalOpeningBalance row) {
    final id = row.entityId;
    if (id == null) return _entityTypeLabels[row.entityType] ?? '-';
    switch (row.entityType) {
      case 'inventory':
        return _products
                .where((e) => e.id == id)
                .map((e) => e.name)
                .firstOrNull ??
            id;
      case 'customer':
        return _customers
                .where((e) => e.id == id)
                .map((e) => e.name ?? e.id)
                .firstOrNull ??
            id;
      case 'supplier':
        return _suppliers
                .where((e) => e.id == id)
                .map((e) => e.name ?? e.id)
                .firstOrNull ??
            id;
      case 'plumber':
        return _plumbers
                .where((e) => e.id == id)
                .map((e) => e.name ?? e.id)
                .firstOrNull ??
            id;
      default:
        return id;
    }
  }
}
