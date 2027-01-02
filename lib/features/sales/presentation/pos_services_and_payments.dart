import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../core/utils/workstation_document_numbers.dart';
import '../../../data/local/phase1_db.dart';
import '../application/pos_checkout_service.dart';
import '../application/pos_credit_payment_service.dart';
import 'customer_picker.dart';
import 'invoice_printing.dart';

int _egpToPiasters(String text) {
  final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
  final value = double.tryParse(normalized);
  return value == null ? 0 : (value * 100).round();
}

// ---------------------------------------------------------------------------
// Plumber / driver services on the sale
// ---------------------------------------------------------------------------
Future<PosSaleServices?> showPosServicesDialog(
  BuildContext context, {
  required Phase1Database db,
  PosSaleServices initial = const PosSaleServices(),
}) =>
    showDialog<PosSaleServices>(
      context: context,
      builder: (_) => _ServicesDialog(db: db, initial: initial),
    );

class _ServicesDialog extends StatefulWidget {
  const _ServicesDialog({required this.db, required this.initial});

  final Phase1Database db;
  final PosSaleServices initial;

  @override
  State<_ServicesDialog> createState() => _ServicesDialogState();
}

class _ServicesDialogState extends State<_ServicesDialog> {
  final _commission = TextEditingController();
  final _deliveryFee = TextEditingController();
  List<LocalPlumber> _plumbers = const [];
  List<LocalDriver> _drivers = const [];
  String? _plumberId;
  String? _driverId;
  String _transportStatus = 'none';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _plumberId = widget.initial.plumberId;
    _driverId = widget.initial.driverId;
    _transportStatus = widget.initial.transportStatus;
    if (widget.initial.plumberCommissionPiasters > 0) {
      _commission.text =
          (widget.initial.plumberCommissionPiasters / 100).toString();
    }
    if (widget.initial.deliveryFeePiasters > 0) {
      _deliveryFee.text =
          (widget.initial.deliveryFeePiasters / 100).toString();
    }
    _load();
  }

  @override
  void dispose() {
    _commission.dispose();
    _deliveryFee.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final plumbers = await widget.db.select(widget.db.localPlumbers).get();
    final drivers = await widget.db.select(widget.db.localDrivers).get();
    if (!mounted) return;
    setState(() {
      _plumbers = plumbers.where((p) => p.isActive).toList();
      _drivers = drivers.where((d) => d.isActive).toList();
      _loading = false;
    });
  }

  String _plumberName() {
    for (final plumber in _plumbers) {
      if (plumber.id == _plumberId) return plumber.name ?? '';
    }
    return '';
  }

  String _driverName() {
    for (final driver in _drivers) {
      if (driver.id == _driverId) return driver.name ?? '';
    }
    return '';
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('خدمات الفاتورة (سباك / توصيل)'),
      content: SizedBox(
        width: 440,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text('السباك', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: _plumbers.any((p) => p.id == _plumberId)
                          ? _plumberId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'السباك',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('بدون'),
                        ),
                        for (final plumber in _plumbers)
                          DropdownMenuItem<String?>(
                            value: plumber.id,
                            child: Text(plumber.name ?? plumber.id),
                          ),
                      ],
                      onChanged: (value) => setState(() => _plumberId = value),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _commission,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'عمولة السباك (جنيه)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const Divider(height: 24),
                    Text('التوصيل', style: TextStyle(fontWeight: FontWeight.bold)),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String?>(
                      initialValue: _drivers.any((d) => d.id == _driverId)
                          ? _driverId
                          : null,
                      decoration: const InputDecoration(
                        labelText: 'السائق',
                        border: OutlineInputBorder(),
                      ),
                      items: [
                        const DropdownMenuItem<String?>(
                          value: null,
                          child: Text('بدون'),
                        ),
                        for (final driver in _drivers)
                          DropdownMenuItem<String?>(
                            value: driver.id,
                            child: Text(driver.name ?? driver.id),
                          ),
                      ],
                      onChanged: (value) => setState(() => _driverId = value),
                    ),
                    const SizedBox(height: 8),
                    TextField(
                      controller: _deliveryFee,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      decoration: const InputDecoration(
                        labelText: 'قيمة التوصيل (جنيه)',
                        border: OutlineInputBorder(),
                      ),
                    ),
                    const SizedBox(height: 8),
                    DropdownButtonFormField<String>(
                      initialValue: _transportStatus,
                      decoration: const InputDecoration(
                        labelText: 'حالة التوصيل',
                        border: OutlineInputBorder(),
                      ),
                      items: const [
                        DropdownMenuItem(value: 'none', child: Text('بدون توصيل')),
                        DropdownMenuItem(value: 'pending', child: Text('قيد التوصيل')),
                        DropdownMenuItem(value: 'done', child: Text('تم التوصيل')),
                      ],
                      onChanged: (value) =>
                          setState(() => _transportStatus = value ?? 'none'),
                    ),
                  ],
                ),
              ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: () => Navigator.of(context).pop(
            PosSaleServices(
              plumberId: _plumberId,
              plumberName: _plumberName(),
              plumberCommissionPiasters: _egpToPiasters(_commission.text),
              driverId: _driverId,
              driverName: _driverName(),
              deliveryFeePiasters: _egpToPiasters(_deliveryFee.text),
              transportStatus:
                  _driverId == null ? 'none' : _transportStatus,
            ),
          ),
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Customer credit payment
// ---------------------------------------------------------------------------
Future<PosCreditPaymentResult?> showCreditPaymentDialog(
  BuildContext context, {
  required Phase1Database db,
  required String branchId,
  required String employeeId,
  required bool isOwnerDevice,
  String? initialCustomerId,
  PrintPreferencesStore? printPreferences,
}) =>
    showDialog<PosCreditPaymentResult>(
      context: context,
      builder: (_) => _CreditPaymentDialog(
        db: db,
        branchId: branchId,
        employeeId: employeeId,
        isOwnerDevice: isOwnerDevice,
        initialCustomerId: initialCustomerId,
        printPreferences: printPreferences,
      ),
    );

class _CreditPaymentDialog extends StatefulWidget {
  const _CreditPaymentDialog({
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.initialCustomerId,
    this.printPreferences,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final String? initialCustomerId;
  final PrintPreferencesStore? printPreferences;

  @override
  State<_CreditPaymentDialog> createState() => _CreditPaymentDialogState();
}

class _CreditPaymentDialogState extends State<_CreditPaymentDialog> {
  final _amount = TextEditingController();
  List<LocalCustomer> _customers = const [];
  Map<String, int> _outstanding = const {};
  LocalCustomer? _customer;
  String _method = 'cash';
  bool _loading = true;
  bool _busy = false;
  String? _error;
  PosCreditPaymentResult? _result;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _amount.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await widget.db.select(widget.db.localCustomers).get();
    final invoices = await (widget.db.select(widget.db.localSalesInvoices)
          ..where((t) =>
              t.customerId.isNotNull() &
              t.remainingPiasters.isBiggerThanValue(0) &
              t.status.equals('posted')))
        .get();
    final outstanding = <String, int>{};
    for (final invoice in invoices) {
      outstanding.update(
        invoice.customerId!,
        (value) => value + invoice.remainingPiasters,
        ifAbsent: () => invoice.remainingPiasters,
      );
    }
    if (!mounted) return;
    setState(() {
      _customers = rows;
      _outstanding = outstanding;
      for (final customer in rows) {
        if (customer.id == widget.initialCustomerId) {
          _customer = customer;
          break;
        }
      }
      _loading = false;
    });
  }

  Future<void> _pickCustomer() async {
    final picked = await pickCustomer(
      context,
      customers: _customers,
      selectedId: _customer?.id,
    );
    if (picked == null || picked.createNew) return;
    LocalCustomer? selected;
    for (final customer in _customers) {
      if (customer.id == picked.customerId) {
        selected = customer;
        break;
      }
    }
    if (!mounted) return;
    setState(() => _customer = selected);
  }

  Future<void> _confirm() async {
    if (_busy || _result != null) return;
    final customer = _customer;
    if (customer == null) {
      setState(() => _error = 'اختر العميل.');
      return;
    }
    final amountPiasters = _egpToPiasters(_amount.text);
    if (amountPiasters <= 0) {
      setState(() => _error = 'أدخل مبلغاً أكبر من صفر.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final receiptNumber =
          await WorkstationDocumentNumbers(widget.db).nextNumber('PAY');
      final result = await PosCreditPaymentService(db: widget.db).pay(
        PosCreditPaymentRequest(
          paymentId: const Uuid().v4(),
          clientTxUuid: const Uuid().v4(),
          receiptNumber: receiptNumber,
          customerId: customer.id,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          amountPiasters: amountPiasters,
          paymentMethod: _method,
          clientCreatedAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
        ),
      );
      if (mounted) setState(() => _result = result);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _printReceipt() async {
    final result = _result;
    final customer = _customer;
    if (result == null || customer == null) return;
    final branch = await (widget.db.select(widget.db.localBranches)
          ..where((t) => t.id.equals(widget.branchId)))
        .getSingleOrNull();
    final profile = await (widget.db.select(widget.db.localUserProfiles)
          ..where((t) => t.id.equals(widget.employeeId)))
        .getSingleOrNull();
    if (!mounted) return;
    await printPaymentReceipt(
      context,
      data: Phase1PaymentReceiptData(
        storeName: 'مدير المتجر',
        branchName:
            branch == null ? widget.branchId : '${branch.code} - ${branch.name}',
        receiptNumber: result.receiptNumber,
        formattedDate: DateTime.now().toString().split('.').first,
        customerName: customer.name ?? customer.id,
        employeeName:
            profile?.fullName ?? profile?.username ?? widget.employeeId,
        amountPiasters: result.amountPiasters,
        allocatedPiasters: result.allocatedPiasters,
        balanceAfterPiasters: result.customerBalanceAfterPiasters,
        paymentMethod: result.paymentMethod,
      ),
      preferencesStore: widget.printPreferences,
    );
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('تحصيل من عميل'),
      content: SizedBox(
        width: 420,
        child: _loading
            ? const Center(child: CircularProgressIndicator())
            : Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  OutlinedButton.icon(
                    onPressed: _pickCustomer,
                    icon: const Icon(Icons.person_outline),
                    label: Text(
                      'العميل: ${_customer?.name ?? _customer?.id ?? 'غير محدد'}',
                      overflow: TextOverflow.ellipsis,
                    ),
                  ),
                  if (_customer != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'المتبقي على الفواتير: '
                        '${formatEgp(_outstanding[_customer!.id] ?? _customer!.balancePiasters)}',
                      ),
                    ),
                  const SizedBox(height: 8),
                  TextField(
                    controller: _amount,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'المبلغ (جنيه)',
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
                      DropdownMenuItem(
                          value: 'instapay', child: Text('إنستاباي')),
                      DropdownMenuItem(
                          value: 'mobile_wallet', child: Text('محفظة')),
                    ],
                    onChanged: (value) =>
                        setState(() => _method = value ?? 'cash'),
                  ),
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
                  if (_result != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 8),
                      child: Text(
                        'تم التحصيل ${formatEgp(_result!.amountPiasters)} • '
                        'موزع على الفواتير ${formatEgp(_result!.allocatedPiasters)} • '
                        '${_result!.customerBalanceAfterPiasters < 0 ? 'رصيد دائن للعميل ${formatEgp(-_result!.customerBalanceAfterPiasters)}' : 'رصيد متبقٍ على العميل ${formatEgp(_result!.customerBalanceAfterPiasters)}'}',
                      ),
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
            onPressed: _printReceipt,
            icon: const Icon(Icons.print),
            label: const Text('طباعة الوصل'),
          ),
        ElevatedButton(
          onPressed: (_busy || _result != null) ? null : _confirm,
          child: _busy
              ? const SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(strokeWidth: 2),
                )
              : const Text('تحصيل'),
        ),
      ],
    );
  }
}
