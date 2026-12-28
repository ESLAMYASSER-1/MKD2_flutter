import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../application/installment_service.dart';
import '../application/invoice_balance_ledger.dart';

/// Installment plans of the branch: pending rows (overdue highlighted) and a
/// plan dialog over an invoice's remaining amount. Collections are allocated
/// into the plan by the normal customer collection flow.
class InstallmentsPage extends StatefulWidget {
  const InstallmentsPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;

  @override
  State<InstallmentsPage> createState() => _InstallmentsPageState();
}

class _InstallmentsPageState extends State<InstallmentsPage> {
  late final InstallmentService _service = InstallmentService(db: widget.db);
  List<LocalInstallmentSchedule> _rows = const [];
  Map<String, String> _customerNames = const {};
  Map<String, String> _invoiceNumbers = const {};
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final rows = await _service.pendingForBranch(widget.branchId);
    final customers = await widget.db.select(widget.db.localCustomers).get();
    final invoices = await widget.db.select(widget.db.localSalesInvoices).get();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _customerNames = {
        for (final customer in customers)
          customer.id: customer.name ?? customer.id,
      };
      _invoiceNumbers = {
        for (final invoice in invoices) invoice.id: invoice.invoiceNumber,
      };
      _loading = false;
    });
  }

  Future<void> _createPlan() async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _InstallmentPlanDialog(
        db: widget.db,
        branchId: widget.branchId,
        employeeId: widget.employeeId,
      ),
    );
    if (saved == true && mounted) {
      await _load();
      if (!mounted) return;
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('تم إنشاء خطة الأقساط.')));
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now().toUtc();
    final overdueCount = _rows
        .where(
          (row) =>
              row.dueDate != null &&
              row.dueDate!.isBefore(now) &&
              InstallmentService.remainingOf(row) > 0,
        )
        .length;
    return Scaffold(
      appBar: AppBar(title: const Text('الأقساط')),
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
                      Icons.calendar_month_outlined,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'خطط الأقساط',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'مستحق: ${_rows.length} • متأخر: $overdueCount',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _createPlan,
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: scheme.primary,
                    ),
                    icon: const Icon(Icons.add),
                    label: const Text('خطة أقساط'),
                  ),
                  const SizedBox(width: 4),
                  IconButton(
                    tooltip: 'تحديث',
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    onPressed: _loading ? null : _load,
                  ),
                ],
              ),
            ),
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'التحصيل من شاشة «تحصيل» يوزع تلقائياً على أقساط الفاتورة بالأقدم أولاً.',
              style: theme.textTheme.bodySmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
          const SizedBox(height: 8),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : _rows.isEmpty
                ? Center(
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(
                          Icons.event_available_outlined,
                          size: 40,
                          color: scheme.onSurfaceVariant,
                        ),
                        const SizedBox(height: 10),
                        Text(
                          'لا توجد أقساط مستحقة.',
                          style: theme.textTheme.titleSmall,
                        ),
                      ],
                    ),
                  )
                : ListView.separated(
                    padding: const EdgeInsets.all(16),
                    itemCount: _rows.length,
                    separatorBuilder: (_, _) => const Divider(height: 1),
                    itemBuilder: (context, index) {
                      final row = _rows[index];
                      final overdue =
                          row.dueDate != null &&
                          row.dueDate!.isBefore(now) &&
                          InstallmentService.remainingOf(row) > 0;
                      return ListTile(
                        leading: Icon(
                          overdue
                              ? Icons.event_busy_outlined
                              : Icons.event_available_outlined,
                          color: overdue ? theme.colorScheme.error : null,
                        ),
                        title: Text(
                          '${_customerNames[row.customerId] ?? row.customerId ?? ''} • '
                          '${row.invoiceId == null ? '' : _invoiceNumbers[row.invoiceId] ?? row.invoiceId}',
                        ),
                        subtitle: Text(
                          'قسط ${row.installmentNo} • '
                          'استحقاق ${_dateLabel(row.dueDate)}'
                          '${overdue ? ' • متأخر' : ''}',
                        ),
                        trailing: Column(
                          mainAxisAlignment: MainAxisAlignment.center,
                          crossAxisAlignment: CrossAxisAlignment.end,
                          children: [
                            Text(
                              formatEgp(InstallmentService.remainingOf(row)),
                              style: const TextStyle(
                                fontWeight: FontWeight.bold,
                              ),
                            ),
                            Text(
                              'من ${formatEgp(row.amountPiasters)}',
                              style: theme.textTheme.bodySmall,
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

  static String _dateLabel(DateTime? value) {
    if (value == null) return '-';
    final local = value.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}

class _InstallmentPlanDialog extends StatefulWidget {
  const _InstallmentPlanDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;

  @override
  State<_InstallmentPlanDialog> createState() => _InstallmentPlanDialogState();
}

class _InstallmentPlanDialogState extends State<_InstallmentPlanDialog> {
  final _count = TextEditingController(text: '3');
  List<LocalCustomer> _customers = const [];
  List<LocalSalesInvoice> _invoices = const [];
  String? _customerId;
  String? _invoiceId;
  DateTime _firstDue = DateTime.now().add(const Duration(days: 30));
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _loadCustomers();
  }

  @override
  void dispose() {
    _count.dispose();
    super.dispose();
  }

  Future<void> _loadCustomers() async {
    final customers = await widget.db.select(widget.db.localCustomers).get();
    if (!mounted) return;
    setState(() => _customers = customers);
  }

  Future<void> _loadInvoices(String? customerId) async {
    setState(() {
      _customerId = customerId;
      _invoiceId = null;
      _invoices = const [];
    });
    if (customerId == null) return;
    final all =
        await (widget.db.select(widget.db.localSalesInvoices)..where(
              (t) =>
                  t.customerId.equals(customerId) & t.status.equals('posted'),
            ))
            .get();
    final invoices = <LocalSalesInvoice>[];
    for (final invoice in all) {
      if (await openAmountOf(widget.db, invoice) > 0) invoices.add(invoice);
    }
    if (!mounted) return;
    setState(() {
      _invoices = invoices;
      _invoiceId = invoices.isEmpty ? null : invoices.first.id;
    });
  }

  Future<void> _pickDueDate() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _firstDue,
      firstDate: DateTime(2024),
      lastDate: DateTime(2035),
    );
    if (picked != null) setState(() => _firstDue = picked);
  }

  Future<void> _save() async {
    if (_invoiceId == null || _customerId == null) {
      setState(() => _error = 'اختر العميل والفاتورة.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      await InstallmentService(db: widget.db).createPlan(
        InstallmentPlanRequest(
          invoiceId: _invoiceId!,
          customerId: _customerId!,
          branchId: widget.branchId,
          count: int.tryParse(_count.text.trim()) ?? 0,
          firstDueDate: _firstDue,
          employeeId: widget.employeeId,
          createdAt: DateTime.now().toUtc(),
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
    final selectedInvoice = _invoices
        .where((invoice) => invoice.id == _invoiceId)
        .firstOrNull;
    return AlertDialog(
      title: const Text('خطة أقساط'),
      content: SizedBox(
        width: 440,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              DropdownButtonFormField<String>(
                key: const ValueKey('plan-customer'),
                initialValue: _customerId,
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
                onChanged: _loadInvoices,
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                key: const ValueKey('plan-invoice'),
                initialValue: _invoiceId,
                decoration: const InputDecoration(
                  labelText: 'الفاتورة (بها متبقٍ)',
                  border: OutlineInputBorder(),
                ),
                items: [
                  for (final invoice in _invoices)
                    DropdownMenuItem(
                      value: invoice.id,
                      child: Text(
                        '${invoice.invoiceNumber} • '
                        '${formatEgp(invoice.remainingPiasters)}',
                      ),
                    ),
                ],
                onChanged: (value) => setState(() => _invoiceId = value),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _count,
                      keyboardType: TextInputType.number,
                      decoration: const InputDecoration(
                        labelText: 'عدد الأقساط',
                        border: OutlineInputBorder(),
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: OutlinedButton.icon(
                      onPressed: _pickDueDate,
                      icon: const Icon(Icons.event_outlined),
                      label: Text(
                        'أول استحقاق ${_firstDue.year}-'
                        '${_firstDue.month.toString().padLeft(2, '0')}-'
                        '${_firstDue.day.toString().padLeft(2, '0')}',
                      ),
                    ),
                  ),
                ],
              ),
              if (selectedInvoice != null) ...[
                const SizedBox(height: 8),
                Text(
                  'سيتم تقسيط ${formatEgp(selectedInvoice.remainingPiasters)}',
                  style: Theme.of(context).textTheme.titleMedium,
                ),
              ],
              if (_error != null) ...[
                const SizedBox(height: 8),
                Text(
                  _error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: _busy ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _busy ? null : _save,
          child: const Text('إنشاء'),
        ),
      ],
    );
  }
}
