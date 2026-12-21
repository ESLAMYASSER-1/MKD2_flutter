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
  late final SupplierDirectoryService _service =
      SupplierDirectoryService(db: widget.db);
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
    final branch = await (widget.db.select(widget.db.localBranches)
          ..where((t) => t.id.equals(widget.branchId)))
        .getSingleOrNull();
    final profile = await (widget.db.select(widget.db.localUserProfiles)
          ..where((t) => t.id.equals(widget.employeeId)))
        .getSingleOrNull();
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
      builder: (_) => _SupplierEditorDialog(
        service: _service,
        supplier: supplier,
      ),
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
  }) =>
      printPaymentReceipt(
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
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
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
                    DropdownMenuItem(value: 'instapay', child: Text('إنستاباي')),
                    DropdownMenuItem(value: 'mobile_wallet', child: Text('محفظة')),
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
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(error.message)),
      );
    } finally {
      amount.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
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
                    hintText: 'بحث باسم المورد أو الهاتف',
                    border: OutlineInputBorder(),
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

  Widget _buildList(BuildContext context) {
    if (_suppliers.isEmpty) {
      return const Center(child: Text('لا يوجد موردون مطابقون.'));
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
            style: TextStyle(
              color: shown > 0 ? Colors.red : null,
            ),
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
          const Padding(padding: EdgeInsets.all(8), child: Text('لا توجد مشتريات.'))
        else
          for (final purchase in _purchases)
            Builder(
              builder: (context) {
                final open = purchase.totalPiasters -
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
                          style:
                              const TextStyle(color: Colors.red, fontSize: 12),
                        ),
                    ],
                  ),
                );
              },
            ),
        const Divider(height: 24),
        Text('المدفوعات للمورد', style: theme.textTheme.titleMedium),
        if (_payments.isEmpty)
          const Padding(padding: EdgeInsets.all(8), child: Text('لا توجد مدفوعات.'))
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

class _SupplierEditorDialog extends StatefulWidget {  const _SupplierEditorDialog({required this.service, this.supplier});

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
            children: [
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
              if (widget.supplier == null) ...[
                const SizedBox(height: 8),
                TextField(
                  controller: _openingBalance,
                  keyboardType:
                      const TextInputType.numberWithOptions(decimal: true),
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
