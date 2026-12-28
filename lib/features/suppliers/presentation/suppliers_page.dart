import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../data/local/phase1_db.dart';
import '../../purchases/application/supplier_payment_service.dart';
import '../../sales/presentation/invoice_printing.dart';
import '../application/supplier_directory_service.dart';

/// Master-detail supplier directory.
class SuppliersPage extends StatefulWidget {
  const SuppliersPage({
    super.key,
    required this.db,
    this.branchId = '',
    this.employeeId = '',
    this.isOwnerDevice = false,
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
  State<SuppliersPage> createState() => _SuppliersPageState();
}

class _SuppliersPageState extends State<SuppliersPage> {
  final _search = TextEditingController();
  late final SupplierDirectoryService _service = SupplierDirectoryService(
    db: widget.db,
  );
  List<LocalSupplier> _suppliers = const [];
  Map<String, int> _outstanding = const {};
  LocalSupplier? _selected;
  List<LocalSupplierPayment> _payments = const [];
  List<LocalPurchase> _purchases = const [];
  Map<String, int> _allocated = const {};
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
    final rows = await _service.search(_search.text);
    final outstanding = await _service.outstandingBySupplier();
    if (!mounted) return;
    setState(() {
      _suppliers = rows;
      _outstanding = outstanding;
      _loading = false;
    });
  }

  Future<void> _select(LocalSupplier supplier) async {
    final payments = await _service.paymentsFor(supplier.id);
    final purchases = await _service.purchasesFor(supplier.id);
    final allocated = await _service.allocatedByPurchase();
    final fresh = await _service.byId(supplier.id);
    if (!mounted) return;
    setState(() {
      _selected = fresh;
      _payments = payments;
      _purchases = purchases;
      _allocated = allocated;
    });
  }

  Future<void> _edit([LocalSupplier? supplier]) async {
    final saved = await showDialog<LocalSupplier>(
      context: context,
      builder: (_) =>
          _SupplierEditorDialog(service: _service, supplier: supplier),
    );
    if (saved == null || !mounted) return;
    await _load();
    await _select(saved);
  }

  static String _balanceText(int value) =>
      value < 0 ? 'له ${formatEgp(-value)}' : formatEgp(value);

  static int _egp(String text) {
    final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
    final value = double.tryParse(normalized);
    return value == null ? 0 : (value * 100).round();
  }

  Future<void> _printSupplierReceipt({
    required String receiptNumber,
    required String partyName,
    required int amountPiasters,
    required int allocatedPiasters,
    required String method,
    required DateTime date,
    required int balanceAfterPiasters,
  }) => printPaymentReceipt(
    context,
    data: Phase1PaymentReceiptData(
      storeName: 'مدير المتجر',
      branchName: _branchLabel ?? widget.branchId,
      receiptNumber: receiptNumber,
      formattedDate: date.toString().split('.').first,
      customerName: partyName,
      employeeName: _employeeLabel ?? widget.employeeId,
      amountPiasters: amountPiasters,
      allocatedPiasters: allocatedPiasters,
      balanceAfterPiasters: balanceAfterPiasters,
      paymentMethod: method,
      title: 'وصل دفعة مورد',
      partyCaption: 'المورد',
    ),
    preferencesStore: widget.printPreferences,
  );

  Future<void> _pay() async {
    final supplier = _selected;
    if (supplier == null) return;
    final amount = TextEditingController();
    var method = 'cash';
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: Text('دفعة للمورد ${supplier.name ?? supplier.id}'),
          content: SizedBox(
            width: 380,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TextField(
                  controller: amount,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'المبلغ (جنيه)',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                DropdownButtonFormField<String>(
                  initialValue: method,
                  decoration: const InputDecoration(
                    labelText: 'طريقة الدفع',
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
                      setDialogState(() => method = value ?? 'cash'),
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
              child: const Text('دفع'),
            ),
          ],
        ),
      ),
    );
    if (confirmed != true || !mounted) {
      amount.dispose();
      return;
    }
    try {
      final paymentNumber = 'SPAY-${DateTime.now().millisecondsSinceEpoch}';
      final result = await SupplierPaymentService(db: widget.db).pay(
        SupplierPaymentRequest(
          paymentId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          paymentNumber: paymentNumber,
          supplierId: supplier.id,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          amountPiasters: _egp(amount.text),
          paymentMethod: method,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (!mounted) return;
      await _load();
      await _select(supplier);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          content: Text(
            'تم دفع ${formatEgp(result.amountPiasters)} • '
            'موزع على المشتريات ${formatEgp(result.allocatedPiasters)}',
          ),
        ),
      );
      final printReceipt = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تم الدفع'),
          content: Text(
            'تم دفع ${formatEgp(result.amountPiasters)} للمورد '
            '${supplier.name ?? supplier.id}.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(false),
              child: const Text('إغلاق'),
            ),
            ElevatedButton.icon(
              onPressed: () => Navigator.of(context).pop(true),
              icon: const Icon(Icons.print),
              label: const Text('طباعة الوصل'),
            ),
          ],
        ),
      );
      if (printReceipt == true && mounted) {
        await _printSupplierReceipt(
          receiptNumber: paymentNumber,
          partyName: supplier.name ?? supplier.id,
          amountPiasters: result.amountPiasters,
          allocatedPiasters: result.allocatedPiasters,
          method: method,
          date: DateTime.now(),
          balanceAfterPiasters: _outstanding[supplier.id] ?? 0,
        );
      }
    } on Failure catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(error.message)));
    } finally {
      amount.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final debtorsCount = _outstanding.values.where((value) => value > 0).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: _DirectoryHeader(
            total: _suppliers.length,
            outstanding: debtorsCount,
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
                    hintText: 'بحث باسم المورد أو الهاتف',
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
                icon: const Icon(Icons.add_business_outlined),
                label: const Text('مورد جديد'),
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

  Widget _buildList(BuildContext context) {
    if (_suppliers.isEmpty) {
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
                    hasQuery
                        ? Icons.search_off_rounded
                        : Icons.local_shipping_outlined,
                    size: 34,
                    color: Theme.of(context).colorScheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 14),
                Text(
                  hasQuery ? 'لا توجد موردون مطابقة.' : 'لا توجد موردون بعد.',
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
      itemCount: _suppliers.length,
      separatorBuilder: (_, _) => const Divider(height: 1),
      itemBuilder: (context, index) {
        final supplier = _suppliers[index];
        final outstanding = _outstanding[supplier.id] ?? 0;
        final shown = outstanding > 0 ? outstanding : supplier.balancePiasters;
        return ListTile(
          selected: supplier.id == _selected?.id,
          leading: const Icon(Icons.local_shipping_outlined),
          title: Text(supplier.name ?? supplier.id),
          subtitle: Text(supplier.phone ?? ''),
          trailing: Text(
            outstanding > 0 ? 'مستحق ${formatEgp(shown)}' : _balanceText(shown),
            style: TextStyle(color: shown > 0 ? Colors.red : null),
          ),
          onTap: () => _select(supplier),
        );
      },
    );
  }

  Widget _buildDetail(BuildContext context) {
    final supplier = _selected;
    if (supplier == null) {
      return const Center(child: Text('اختر مورداً من القائمة.'));
    }
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                supplier.name ?? supplier.id,
                style: theme.textTheme.titleLarge,
              ),
            ),
            OutlinedButton.icon(
              onPressed: () => _edit(supplier),
              icon: const Icon(Icons.edit_outlined),
              label: const Text('تعديل'),
            ),
            if (widget.canPurchase) ...[
              const SizedBox(width: 8),
              ElevatedButton.icon(
                onPressed: _pay,
                icon: const Icon(Icons.payments_outlined),
                label: const Text('دفعة للمورد'),
              ),
            ],
          ],
        ),
        const SizedBox(height: 4),
        Text(
          '${supplier.phone ?? ''}${(supplier.address ?? '').isEmpty ? '' : ' • ${supplier.address}'}',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            _MetricBox(
              label: 'المتبقي على المشتريات',
              value: formatEgp(_outstanding[supplier.id] ?? 0),
              danger: (_outstanding[supplier.id] ?? 0) > 0,
            ),
            const SizedBox(width: 8),
            _MetricBox(
              label: 'الرصيد المسجل',
              value: _balanceText(supplier.balancePiasters),
              danger: supplier.balancePiasters > 0,
            ),
          ],
        ),
        if ((supplier.notes ?? '').isNotEmpty) ...[
          const SizedBox(height: 8),
          Text('ملاحظات: ${supplier.notes}'),
        ],
        const Divider(height: 24),
        Text('المشتريات', style: theme.textTheme.titleMedium),
        if (_purchases.isEmpty)
          const Padding(
            padding: EdgeInsets.all(8),
            child: Text('لا توجد مشتريات.'),
          )
        else
          for (final purchase in _purchases)
            Builder(
              builder: (context) {
                final open =
                    purchase.totalPiasters -
                    purchase.paidPiasters -
                    (_allocated[purchase.id] ?? 0);
                return ListTile(
                  dense: true,
                  contentPadding: EdgeInsets.zero,
                  leading: const Icon(Icons.local_shipping_outlined),
                  title: Text(purchase.purchaseNumber ?? purchase.id),
                  subtitle: Text(
                    '${purchase.clientCreatedAt?.toString().split('.').first ?? ''} • '
                    'مدفوع ${formatEgp(purchase.paidPiasters)}',
                  ),
                  trailing: Column(
                    mainAxisAlignment: MainAxisAlignment.center,
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text('إجمالي ${formatEgp(purchase.totalPiasters)}'),
                      if (open > 0)
                        Text(
                          'متبقٍ ${formatEgp(open)}',
                          style: const TextStyle(
                            color: Colors.red,
                            fontSize: 12,
                          ),
                        ),
                    ],
                  ),
                );
              },
            ),
        const Divider(height: 24),
        Text('المدفوعات للمورد', style: theme.textTheme.titleMedium),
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
              title: Text(payment.paymentNumber ?? payment.id),
              subtitle: Text(
                '${payment.clientCreatedAt?.toString().split('.').first ?? ''} • '
                '${payment.paymentMethod ?? ''}',
              ),
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(formatEgp(payment.amountPiasters)),
                  IconButton(
                    tooltip: 'طباعة الوصل',
                    icon: const Icon(Icons.print_outlined),
                    onPressed: () => _printSupplierReceipt(
                      receiptNumber: payment.paymentNumber ?? payment.id,
                      partyName: supplier.name ?? supplier.id,
                      amountPiasters: payment.amountPiasters,
                      allocatedPiasters: payment.amountPiasters,
                      method: payment.paymentMethod ?? 'cash',
                      date: payment.clientCreatedAt ?? DateTime.now(),
                      balanceAfterPiasters: _outstanding[supplier.id] ?? 0,
                    ),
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
  const _DirectoryHeader({required this.total, required this.outstanding});

  final int total;
  final int outstanding;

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
                  Icons.local_shipping_outlined,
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
                      'دليل الموردين',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'الموردون، الأرصدة، والمشتريات',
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
                label: 'الموردون: $total',
                icon: Icons.local_shipping_outlined,
              ),
              _HeroStatPill(
                label: 'المدينون: $outstanding',
                icon: Icons.warning_amber_rounded,
                highlight: outstanding > 0,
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

class _MetricBox extends StatelessWidget {
  const _MetricBox({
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

class _SupplierEditorDialog extends StatefulWidget {
  const _SupplierEditorDialog({required this.service, this.supplier});

  final SupplierDirectoryService service;
  final LocalSupplier? supplier;

  @override
  State<_SupplierEditorDialog> createState() => _SupplierEditorDialogState();
}

class _SupplierEditorDialogState extends State<_SupplierEditorDialog> {
  late final _name = TextEditingController(text: widget.supplier?.name);
  late final _phone = TextEditingController(text: widget.supplier?.phone);
  late final _address = TextEditingController(text: widget.supplier?.address);
  late final _notes = TextEditingController(text: widget.supplier?.notes);
  final _openingBalance = TextEditingController();
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _address.dispose();
    _notes.dispose();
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
        SupplierDraft(
          id: widget.supplier?.id,
          name: _name.text,
          phone: _phone.text,
          address: _address.text,
          notes: _notes.text,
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
      title: Text(widget.supplier == null ? 'مورد جديد' : 'تعديل مورد'),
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
              if (widget.supplier == null) ...[
                TextField(
                  controller: _openingBalance,
                  keyboardType: const TextInputType.numberWithOptions(
                    decimal: true,
                  ),
                  decoration: const InputDecoration(
                    labelText: 'رصيد افتتاحي (جنيه)',
                    helperText: 'موجب إذا كان المستحق للمورد',
                    border: OutlineInputBorder(),
                  ),
                ),
              ],
              if (_error != null)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: Text(
                    _error!,
                    style: TextStyle(
                      color: Theme.of(context).colorScheme.error,
                    ),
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
