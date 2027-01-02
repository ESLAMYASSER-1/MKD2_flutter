import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../core/utils/workstation_document_numbers.dart';
import '../../../data/local/phase1_db.dart';
import '../../sales/presentation/invoice_printing.dart';
import '../application/treasury_service.dart';

const Map<String, String> _paymentMethodLabels = {
  'cash': 'نقدي',
  'bank_transfer': 'تحويل بنكي',
  'instapay': 'إنستاباي',
  'mobile_wallet': 'محفظة إلكترونية',
  'card': 'بطاقة',
};

int? _parseEgp(String text) {
  final normalized = text
      .trim()
      .replaceAll(' ج.م', '')
      .replaceAll('٫', '.')
      .replaceAll(',', '.');
  final value = double.tryParse(normalized);
  return value == null ? null : (value * 100).round();
}

String _dateLabel(DateTime? value) {
  if (value == null) return '-';
  final local = value.toLocal();
  return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
      '${local.day.toString().padLeft(2, '0')}';
}

String _dateTimeLabel(DateTime? value) {
  if (value == null) return '-';
  final local = value.toLocal();
  return '${_dateLabel(local)} '
      '${local.hour.toString().padLeft(2, '0')}:'
      '${local.minute.toString().padLeft(2, '0')}';
}

/// Cashbox shift, expenses, transfers, payouts and (Owner only) cash-outs.
class TreasuryPage extends StatefulWidget {
  const TreasuryPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.canExpense = false,
    this.canTransferCashbox = false,
    this.canPayout = false,
    this.printPreferences,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final bool canExpense;
  final bool canTransferCashbox;
  final bool canPayout;
  final PrintPreferencesStore? printPreferences;

  @override
  State<TreasuryPage> createState() => _TreasuryPageState();
}

class _TreasuryPageState extends State<TreasuryPage> {
  late final TreasuryService _service = TreasuryService(db: widget.db);

  LocalCashboxShift? _activeShift;
  TreasuryShiftSummary? _summary;
  List<LocalCashboxShift> _shifts = const [];
  List<LocalCashboxMovement> _movements = const [];
  List<LocalExpenseCategory> _categories = const [];
  List<LocalExpense> _expenses = const [];
  List<LocalCashboxTransfer> _transfers = const [];
  List<LocalPlumber> _plumbers = const [];
  List<LocalDriver> _drivers = const [];
  List<LocalPlumberPayout> _plumberPayouts = const [];
  List<LocalDriverPayout> _driverPayouts = const [];
  List<LocalOwnerWithdrawal> _withdrawals = const [];
  List<LocalOwnerReimbursement> _reimbursements = const [];
  Map<String, String> _userNames = const {};
  String _storeName = 'مدير المتجر';
  String _branchLabel = '';
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final active = await _service.activeShift(widget.branchId);
    final summary = active == null
        ? null
        : await _service.shiftSummary(active.id);
    final results = await Future.wait<Object>([
      _service.shifts(widget.branchId),
      _service.movements(
        branchId: widget.branchId,
        shiftId: active?.id,
        limit: 100,
        ownerView: widget.isOwnerDevice,
      ),
      _service.expenseCategories(ownerView: widget.isOwnerDevice),
      _service.expenses(widget.branchId, ownerView: widget.isOwnerDevice),
      _service.transfers(widget.branchId),
      _service.plumbers(),
      _service.drivers(),
      _service.plumberPayouts(widget.branchId),
      _service.driverPayouts(widget.branchId),
      _service.ownerWithdrawals(
        widget.branchId,
        ownerView: widget.isOwnerDevice,
      ),
      _service.ownerReimbursements(
        widget.branchId,
        ownerView: widget.isOwnerDevice,
      ),
      widget.db.select(widget.db.localUserProfiles).get(),
      widget.db.select(widget.db.localInvoiceSettings).get(),
      widget.db.select(widget.db.localBranches).get(),
    ]);
    if (!mounted) return;
    setState(() {
      _activeShift = active;
      _summary = summary;
      _shifts = results[0] as List<LocalCashboxShift>;
      _movements = results[1] as List<LocalCashboxMovement>;
      _categories = results[2] as List<LocalExpenseCategory>;
      _expenses = results[3] as List<LocalExpense>;
      _transfers = results[4] as List<LocalCashboxTransfer>;
      _plumbers = results[5] as List<LocalPlumber>;
      _drivers = results[6] as List<LocalDriver>;
      _plumberPayouts = results[7] as List<LocalPlumberPayout>;
      _driverPayouts = results[8] as List<LocalDriverPayout>;
      _withdrawals = results[9] as List<LocalOwnerWithdrawal>;
      _reimbursements = results[10] as List<LocalOwnerReimbursement>;
      _userNames = {
        for (final user in results[11] as List<LocalUserProfile>)
          user.id: user.fullName ?? user.username ?? user.id,
      };
      final settings = results[12] as List<LocalInvoiceSetting>;
      final branchSpecific = settings
          .where((row) => row.branchId == widget.branchId)
          .firstOrNull;
      final branchless = settings
          .where((row) => row.branchId == null)
          .firstOrNull;
      _storeName =
          branchSpecific?.storeName ?? branchless?.storeName ?? 'مدير المتجر';
      final branch = (results[13] as List<LocalBranche>)
          .where((row) => row.id == widget.branchId)
          .firstOrNull;
      _branchLabel = branch == null
          ? widget.branchId
          : '${branch.code} - ${branch.name}';
      _loading = false;
    });
  }

  /// Prints an expense / payout / Owner cash voucher through the shared
  /// payment-receipt pipeline (A4, A5, thermal 80/58).
  Future<void> _printVoucher({
    required String title,
    required String partyCaption,
    required String partyName,
    required String number,
    required int amountPiasters,
    required String paymentMethod,
    required DateTime? at,
    required String amountLabel,
    required String signaturePartyLabel,
    int? balanceAfterPiasters,
    String? balanceLabel,
    String footerText = '',
  }) {
    return printPaymentReceipt(
      context,
      preferencesStore: widget.printPreferences,
      data: Phase1PaymentReceiptData(
        storeName: _storeName,
        branchName: _branchLabel,
        receiptNumber: number,
        formattedDate: _dateTimeLabel(at),
        customerName: partyName,
        employeeName: _userNames[widget.employeeId] ?? widget.employeeId,
        amountPiasters: amountPiasters,
        allocatedPiasters: amountPiasters,
        balanceAfterPiasters: balanceAfterPiasters ?? 0,
        paymentMethod: _paymentMethodLabels[paymentMethod] ?? paymentMethod,
        title: title,
        partyCaption: partyCaption,
        amountLabel: amountLabel,
        showAllocated: false,
        showBalance: balanceAfterPiasters != null,
        balanceLabelOverride: balanceLabel,
        signaturePartyLabel: signaturePartyLabel,
        footerText: footerText,
      ),
    );
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  void _showError(Object error) {
    _showMessage(error is Failure ? error.message : 'خطأ: $error');
  }

  // ---------------------------------------------------------------------------
  // Actions
  // ---------------------------------------------------------------------------

  Future<void> _openShift() async {
    final opening = await showDialog<int>(
      context: context,
      builder: (_) => const _OpenShiftDialog(),
    );
    if (opening == null || !mounted) return;
    try {
      await _service.openShift(
        shiftId: const Uuid().v4(),
        branchId: widget.branchId,
        employeeId: widget.employeeId,
        openingCashPiasters: opening,
        openedAt: DateTime.now().toUtc(),
      );
      if (!mounted) return;
      _showMessage('تم فتح الوردية.');
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _closeShift() async {
    final shift = _activeShift;
    final summary = _summary;
    if (shift == null || summary == null) return;
    final draft = await showDialog<_CloseShiftDraft>(
      context: context,
      builder: (_) => _CloseShiftDialog(summary: summary),
    );
    if (draft == null || !mounted) return;
    try {
      final result = await _service.closeShift(
        shiftId: shift.id,
        countedCashPiasters: draft.countedCashPiasters,
        closedBy: widget.employeeId,
        closedAt: DateTime.now().toUtc(),
        isOwnerDevice: widget.isOwnerDevice,
        unsyncedPcsAcknowledged: draft.acknowledged,
      );
      if (!mounted) return;
      _showMessage(
        result.differencePiasters == 0
            ? 'تم إغلاق الوردية بدون فروق.'
            : 'تم إغلاق الوردية • الفرق ${formatEgp(result.differencePiasters)}',
      );
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _closeAllShifts() async {
    final summary = _summary;
    if (summary == null) return;
    final draft = await showDialog<_CloseShiftDraft>(
      context: context,
      builder: (_) => _CloseShiftDialog(summary: summary),
    );
    if (draft == null || !mounted) return;
    try {
      final result = await _service.closeAllShifts(
        branchId: widget.branchId,
        countedCashPiasters: draft.countedCashPiasters,
        closedBy: widget.employeeId,
        closedAt: DateTime.now().toUtc(),
        isOwnerDevice: widget.isOwnerDevice,
        unsyncedPcsAcknowledged: draft.acknowledged,
      );
      if (!mounted) return;
      _showMessage(
        'تم إغلاق كل الورديات'
        '${result.mergedShifts > 0 ? ' (دُمجت ${result.mergedShifts})' : ''}'
        '${result.close.differencePiasters == 0 ? '' : ' • الفرق ${formatEgp(result.close.differencePiasters)}'}',
      );
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _addExpense() async {
    final draft = await showDialog<_ExpenseDraft>(
      context: context,
      builder: (_) => _ExpenseDialog(categories: _categories),
    );
    if (draft == null || !mounted) return;
    try {
      await _service.recordExpense(
        TreasuryExpenseRequest(
          expenseId: const Uuid().v4(),
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          categoryId: draft.categoryId,
          amountPiasters: draft.amountPiasters,
          paymentMethod: draft.paymentMethod,
          notes: draft.notes,
          expenseDate: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
          canExpense: widget.canExpense,
        ),
      );
      if (!mounted) return;
      _showMessage('تم تسجيل المصروف.');
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _addTransfer() async {
    final draft = await showDialog<_TransferDraft>(
      context: context,
      builder: (_) => const _TransferDialog(),
    );
    if (draft == null || !mounted) return;
    try {
      final transferNumber = await WorkstationDocumentNumbers(widget.db)
          .nextNumber('TRF');
      await _service.recordInternalTransfer(
        TreasuryTransferRequest(
          transferId: const Uuid().v4(),
          transferNumber: transferNumber,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          cashToElectronic: draft.cashToElectronic,
          amountPiasters: draft.amountPiasters,
          notes: draft.notes,
          createdAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
          canTransferCashbox: widget.canTransferCashbox,
        ),
      );
      if (!mounted) return;
      _showMessage('تم التحويل.');
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _addPayout(String partyType) async {
    final parties = partyType == 'plumber'
        ? [
            for (final p in _plumbers)
              _PartyOption(
                id: p.id,
                name: p.name ?? p.id,
                balancePiasters: p.balancePiasters,
              ),
          ]
        : [
            for (final d in _drivers)
              _PartyOption(
                id: d.id,
                name: d.name ?? d.id,
                balancePiasters: d.balancePiasters,
              ),
          ];
    if (parties.isEmpty) {
      _showMessage(
        partyType == 'plumber'
            ? 'لا يوجد سباكون مسجلون.'
            : 'لا يوجد سائقون مسجلون.',
      );
      return;
    }
    final draft = await showDialog<_PayoutDraft>(
      context: context,
      builder: (_) => _PayoutDialog(partyType: partyType, parties: parties),
    );
    if (draft == null || !mounted) return;
    try {
      final result = await _service.recordPayout(
        TreasuryPayoutRequest(
          partyType: partyType,
          payoutId: const Uuid().v4(),
          payoutNumber: 'PYT-${DateTime.now().millisecondsSinceEpoch}',
          partyId: draft.partyId,
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          amountPiasters: draft.amountPiasters,
          paymentMethod: draft.paymentMethod,
          notes: draft.notes,
          createdAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
          canPayout: widget.canPayout,
        ),
      );
      if (!mounted) return;
      _showMessage(
        'تم الصرف • رصيد المستحق بعد الصرف '
        '${formatEgp(result.partyBalanceAfterPiasters)}',
      );
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _addOwnerCash({required bool reimbursement}) async {
    final draft = await showDialog<_OwnerCashDraft>(
      context: context,
      builder: (_) => _OwnerCashDialog(reimbursement: reimbursement),
    );
    if (draft == null || !mounted) return;
    final request = TreasuryOwnerCashRequest(
      id: const Uuid().v4(),
      documentNumber: reimbursement
          ? 'RMB-${DateTime.now().millisecondsSinceEpoch}'
          : '',
      branchId: widget.branchId,
      ownerId: widget.employeeId,
      amountPiasters: draft.amountPiasters,
      paymentMethod: draft.paymentMethod,
      notes: draft.notes,
      createdAt: DateTime.now().toUtc(),
      isOwnerDevice: widget.isOwnerDevice,
      isOwner: widget.isOwnerDevice,
    );
    try {
      if (reimbursement) {
        await _service.recordOwnerReimbursement(request);
      } else {
        await _service.recordOwnerWithdrawal(request);
      }
      if (!mounted) return;
      _showMessage(
        reimbursement ? 'تم تسجيل الرد للمالك.' : 'تم تسجيل المسحوبات.',
      );
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  Future<void> _reverseDocument({
    required String documentType,
    required String documentId,
    required String description,
  }) async {
    final reason = await showDialog<String>(
      context: context,
      builder: (_) => _ReversalDialog(description: description),
    );
    if (reason == null || !mounted) return;
    try {
      final result = await _service.reverseDocument(
        TreasuryReversalRequest(
          documentType: documentType,
          documentId: documentId,
          reversalId: const Uuid().v4(),
          branchId: widget.branchId,
          employeeId: widget.employeeId,
          reason: reason,
          createdAt: DateTime.now().toUtc(),
          isOwnerDevice: widget.isOwnerDevice,
          canExpense: widget.canExpense,
          canTransferCashbox: widget.canTransferCashbox,
          canPayout: widget.canPayout,
          isOwner: widget.isOwnerDevice,
        ),
      );
      if (!mounted) return;
      _showMessage(
        'تم عكس المستند.'
        '${result.cashRestoredPiasters == 0 ? '' : ' • نقد أعيد للدرج ${formatEgp(result.cashRestoredPiasters)}'}',
      );
      await _load();
    } catch (error) {
      if (mounted) _showError(error);
    }
  }

  // ---------------------------------------------------------------------------
  // Build
  // ---------------------------------------------------------------------------

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final tabs = <(String, Widget)>[
      ('الوردية', _buildShiftTab(context)),
      ('المصروفات', _buildExpensesTab(context)),
      ('التحويلات', _buildTransfersTab(context)),
      ('المستحقات', _buildPayoutsTab(context)),
      if (widget.isOwnerDevice) ('المالك', _buildOwnerTab(context)),
    ];
    final cashInDrawer = _summary?.expectedCashPiasters;
    return DefaultTabController(
      length: tabs.length,
      child: Column(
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
                      Icons.account_balance_wallet_outlined,
                      color: Colors.white,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'الخزينة',
                          style: theme.textTheme.titleLarge?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          cashInDrawer == null
                              ? 'إدارة الوردية والمصروفات والتحويلات'
                              : 'نقد الدرج: ${formatEgp(cashInDrawer)}',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: Colors.white.withValues(alpha: 0.85),
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'تحديث',
                    icon: const Icon(Icons.refresh, color: Colors.white),
                    onPressed: _loading ? null : _load,
                  ),
                ],
              ),
            ),
          ),
          TabBar(
            isScrollable: true,
            tabAlignment: TabAlignment.start,
            tabs: [for (final tab in tabs) Tab(text: tab.$1)],
          ),
          Expanded(
            child: _loading
                ? const Center(child: CircularProgressIndicator())
                : TabBarView(children: [for (final tab in tabs) tab.$2]),
          ),
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Shift tab
  // ---------------------------------------------------------------------------

  Widget _buildShiftTab(BuildContext context) {
    final theme = Theme.of(context);
    final shift = _activeShift;
    final summary = _summary;
    final ownerSplit =
        (summary?.ownerWithdrawalsCashPiasters ?? 0) +
        (summary?.ownerReimbursementsCashPiasters ?? 0) +
        (summary?.salaryExpensesCashPiasters ?? 0);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Card(
          margin: EdgeInsets.zero,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: shift == null
                ? Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'لا توجد وردية مفتوحة',
                        style: theme.textTheme.titleMedium,
                      ),
                      const SizedBox(height: 4),
                      const Text(
                        'افتح وردية وأدخل النقد الافتتاحي قبل تسجيل أي عملية نقدية.',
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton.icon(
                        onPressed: _openShift,
                        icon: const Icon(Icons.lock_open),
                        label: const Text('فتح وردية'),
                      ),
                    ],
                  )
                : Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Row(
                        children: [
                          Icon(
                            Icons.point_of_sale,
                            color: theme.colorScheme.primary,
                          ),
                          const SizedBox(width: 8),
                          Expanded(
                            child: Text(
                              'وردية مفتوحة',
                              style: theme.textTheme.titleMedium,
                            ),
                          ),
                          Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              OutlinedButton.icon(
                                onPressed: _closeShift,
                                icon: const Icon(Icons.lock_outline),
                                label: const Text('إغلاق الوردية'),
                              ),
                              OutlinedButton.icon(
                                onPressed: _closeAllShifts,
                                icon: const Icon(Icons.lock_reset),
                                label: Text(
                                  'إغلاق كل الورديات'
                                  '${_shifts.where((s) => s.status == 'open').length > 1 ? ' (${_shifts.where((s) => s.status == 'open').length})' : ''}',
                                ),
                              ),
                            ],
                          ),
                        ],
                      ),
                      const SizedBox(height: 4),
                      Text(
                        'فُتحت ${_dateTimeLabel(shift.openedAt)} • '
                        '${_userNames[shift.openedBy] ?? shift.openedBy ?? ''}',
                        style: theme.textTheme.bodySmall,
                      ),
                      const SizedBox(height: 12),
                      Wrap(
                        spacing: 24,
                        runSpacing: 12,
                        children: [
                          _metric(
                            'النقد الافتتاحي',
                            formatEgp(shift.openingCashPiasters),
                          ),
                          _metric(
                            'الوارد النقدي',
                            formatEgp(summary?.cashInPiasters ?? 0),
                            color: Colors.green.shade700,
                          ),
                          _metric(
                            'الصادر النقدي',
                            formatEgp(summary?.cashOutNonOwnerPiasters ?? 0),
                            color: theme.colorScheme.error,
                          ),
                          _metric(
                            'مسحوبات وإدارة المالك',
                            formatEgp(shift.ownerCashoutTotalPiasters),
                          ),
                          _metric(
                            'المتوقع في الدرج',
                            formatEgp(summary?.expectedCashPiasters ?? 0),
                            emphasized: true,
                          ),
                          _metric(
                            'مبيعات بضاعة محصلة',
                            formatEgp(
                              summary?.goodsSalesCollectedPiasters ?? 0,
                            ),
                          ),
                          _metric(
                            'خدمات محصلة',
                            formatEgp(summary?.servicesCollectedPiasters ?? 0),
                          ),
                        ],
                      ),
                      if (widget.isOwnerDevice && ownerSplit > 0) ...[
                        const SizedBox(height: 8),
                        Text(
                          'تفصيل المالك: مسحوبات '
                          '${formatEgp(summary!.ownerWithdrawalsCashPiasters)} • '
                          'رد للمالك '
                          '${formatEgp(summary.ownerReimbursementsCashPiasters)} • '
                          'مرتبات ${formatEgp(summary.salaryExpensesCashPiasters)}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                      if ((summary?.electronicNetByMethod.isNotEmpty ??
                          false)) ...[
                        const SizedBox(height: 8),
                        Text(
                          'الوسائل الإلكترونية: '
                          '${summary!.electronicNetByMethod.entries.map((e) => '${_paymentMethodLabels[e.key] ?? e.key}: ${formatEgp(e.value)}').join(' • ')}',
                          style: theme.textTheme.bodySmall,
                        ),
                      ],
                    ],
                  ),
          ),
        ),
        const SizedBox(height: 16),
        Row(
          children: [
            Text('حركة الخزينة', style: theme.textTheme.titleMedium),
            const Spacer(),
            Text('${_movements.length} حركة', style: theme.textTheme.bodySmall),
          ],
        ),
        const SizedBox(height: 8),
        if (_movements.isEmpty)
          const Padding(
            padding: EdgeInsets.all(24),
            child: Center(child: Text('لا توجد حركات على هذه الوردية.')),
          )
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final movement in _movements)
                  ListTile(
                    dense: true,
                    leading: Icon(
                      movement.direction == 'in'
                          ? Icons.arrow_downward
                          : Icons.arrow_upward,
                      color: movement.direction == 'in'
                          ? Colors.green.shade700
                          : theme.colorScheme.error,
                    ),
                    title: Text(_sourceLabel(movement.sourceType)),
                    subtitle: Text(
                      '${_dateTimeLabel(movement.createdAt)} • '
                      '${_paymentMethodLabels[movement.paymentMethod ?? 'cash'] ?? movement.paymentMethod ?? 'نقدي'}'
                      '${movement.employeeId == null ? '' : ' • ${_userNames[movement.employeeId] ?? movement.employeeId}'}',
                    ),
                    trailing: Text(
                      '${movement.direction == 'in' ? '+' : '-'}'
                      '${formatEgp(movement.amountPiasters)}',
                      style: TextStyle(
                        fontWeight: FontWeight.bold,
                        color: movement.direction == 'in'
                            ? Colors.green.shade700
                            : theme.colorScheme.error,
                      ),
                    ),
                  ),
              ],
            ),
          ),
        if (_shifts.length > 1) ...[
          const SizedBox(height: 16),
          Text('الورديات السابقة', style: theme.textTheme.titleMedium),
          const SizedBox(height: 8),
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final historic in _shifts.skip(1))
                  ListTile(
                    dense: true,
                    leading: Icon(
                      historic.status == 'open'
                          ? Icons.lock_open
                          : Icons.lock_outline,
                    ),
                    title: Text(
                      '${_dateTimeLabel(historic.openedAt)}'
                      '${historic.closedAt == null ? '' : ' ← ${_dateTimeLabel(historic.closedAt)}'}',
                    ),
                    subtitle: Text(
                      'افتتاحي ${formatEgp(historic.openingCashPiasters)}'
                      '${historic.countedCashPiasters == null ? '' : ' • مجرود ${formatEgp(historic.countedCashPiasters!)}'}'
                      '${historic.differencePiasters == null ? '' : ' • فرق ${formatEgp(historic.differencePiasters!)}'}',
                    ),
                    trailing: Text(
                      historic.status == 'open'
                          ? 'مفتوحة'
                          : historic.status == 'merged'
                          ? 'مدمجة'
                          : 'مغلقة',
                    ),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Expenses tab
  // ---------------------------------------------------------------------------

  Widget _buildExpensesTab(BuildContext context) {
    final theme = Theme.of(context);
    final names = {for (final c in _categories) c.id: c.name ?? c.id};
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'المصروفات التشغيلية',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              ElevatedButton.icon(
                onPressed: widget.canExpense ? _addExpense : null,
                icon: const Icon(Icons.add),
                label: const Text('مصروف جديد'),
              ),
            ],
          ),
        ),
        if (!widget.canExpense)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'عرض فقط: تسجيل المصروفات يتطلب صلاحية المصروفات.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        Expanded(
          child: _expenses.isEmpty
              ? const Center(child: Text('لا توجد مصروفات مسجلة.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _expenses.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final expense = _expenses[index];
                    return ListTile(
                      leading: const Icon(Icons.receipt_long_outlined),
                      title: Text(names[expense.categoryId] ?? 'بدون فئة'),
                      subtitle: Text(
                        '${_dateLabel(expense.expenseDate)} • '
                        '${_paymentMethodLabels[expense.paymentMethod] ?? expense.paymentMethod}'
                        '${(expense.notes ?? '').isEmpty ? '' : ' • ${expense.notes}'}'
                        '${expense.status == 'reversed' ? ' • معكوس' : ''}',
                      ),
                      trailing: _trailing(
                        expense.amountPiasters,
                        onPrint: () => _printVoucher(
                          title: 'وصل مصروف',
                          partyCaption: 'الفئة',
                          partyName: names[expense.categoryId] ?? 'بدون فئة',
                          number: _shortNumber(expense.id),
                          amountPiasters: expense.amountPiasters,
                          paymentMethod: expense.paymentMethod,
                          at: expense.expenseDate,
                          amountLabel: 'قيمة المصروف',
                          signaturePartyLabel: 'المستلم',
                        ),
                        onReverse:
                            widget.canExpense && expense.status == 'posted'
                            ? () => _reverseDocument(
                                documentType: 'expense',
                                documentId: expense.id,
                                description:
                                    'عكس مصروف ${formatEgp(expense.amountPiasters)}',
                              )
                            : null,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Transfers tab
  // ---------------------------------------------------------------------------

  Widget _buildTransfersTab(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: Text(
                  'تحويلات الخزينة',
                  style: theme.textTheme.titleMedium,
                ),
              ),
              ElevatedButton.icon(
                onPressed: widget.canTransferCashbox ? _addTransfer : null,
                icon: const Icon(Icons.swap_horiz),
                label: const Text('تحويل جديد'),
              ),
            ],
          ),
        ),
        if (!widget.canTransferCashbox)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(
              'عرض فقط: التحويل يتطلب صلاحية تحويل الخزينة.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        Expanded(
          child: _transfers.isEmpty
              ? const Center(child: Text('لا توجد تحويلات.'))
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _transfers.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final transfer = _transfers[index];
                    return ListTile(
                      leading: const Icon(Icons.swap_horiz),
                      title: Text(transfer.transferNumber ?? transfer.id),
                      subtitle: Text(
                        '${transfer.direction == 'cash_to_electronic' ? 'من النقدي إلى الإلكتروني' : 'من الإلكتروني إلى النقدي'}'
                        ' • ${_dateTimeLabel(transfer.createdAt)}'
                        '${transfer.status == 'reversed' ? ' • معكوس' : ''}',
                      ),
                      trailing: _trailing(
                        transfer.amountPiasters,
                        onPrint: () => _printVoucher(
                          title: 'وصل تحويل خزينة',
                          partyCaption: 'الاتجاه',
                          partyName: transfer.direction == 'cash_to_electronic'
                              ? 'من النقدي إلى الإلكتروني'
                              : 'من الإلكتروني إلى النقدي',
                          number:
                              transfer.transferNumber ??
                              _shortNumber(transfer.id),
                          amountPiasters: transfer.amountPiasters,
                          paymentMethod: transfer.paymentMethod ?? 'cash',
                          at: transfer.createdAt,
                          amountLabel: 'قيمة التحويل',
                          signaturePartyLabel: 'المستلم',
                        ),
                        onReverse:
                            widget.canTransferCashbox &&
                                transfer.status == 'posted'
                            ? () => _reverseDocument(
                                documentType: 'cashbox_transfer',
                                documentId: transfer.id,
                                description:
                                    'عكس تحويل ${formatEgp(transfer.amountPiasters)}',
                              )
                            : null,
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Payouts tab
  // ---------------------------------------------------------------------------

  Widget _buildPayoutsTab(BuildContext context) {
    final theme = Theme.of(context);
    final plumberNames = {for (final p in _plumbers) p.id: p.name ?? p.id};
    final driverNames = {for (final d in _drivers) d.id: d.name ?? d.id};
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text(
                'مستحقات السباكين والسائقين',
                style: theme.textTheme.titleMedium,
              ),
            ),
            OutlinedButton.icon(
              onPressed: widget.canPayout ? () => _addPayout('plumber') : null,
              icon: const Icon(Icons.plumbing),
              label: const Text('صرف لسباك'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: widget.canPayout ? () => _addPayout('driver') : null,
              icon: const Icon(Icons.local_shipping_outlined),
              label: const Text('صرف لسائق'),
            ),
          ],
        ),
        if (!widget.canPayout)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              'عرض فقط: الصرف يتطلب صلاحية الصرف.',
              style: theme.textTheme.bodySmall,
            ),
          ),
        const SizedBox(height: 8),
        Text('أوامر الصرف', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        if (_plumberPayouts.isEmpty && _driverPayouts.isEmpty)
          const Text('لا توجد أوامر صرف.')
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final payout in _plumberPayouts)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.plumbing),
                    title: Text(
                      '${plumberNames[payout.plumberId] ?? payout.plumberId ?? ''} • '
                      '${payout.payoutNumber ?? payout.id}',
                    ),
                    subtitle: Text(
                      '${_dateTimeLabel(payout.createdAt)} • '
                      '${_paymentMethodLabels[payout.paymentMethod ?? 'cash'] ?? payout.paymentMethod}'
                      '${payout.status == 'reversed' ? ' • معكوس' : ''}',
                    ),
                    trailing: _trailing(
                      payout.amountPiasters,
                      onPrint: () => _printVoucher(
                        title: 'وصل صرف مستحقات سباك',
                        partyCaption: 'السباك',
                        partyName:
                            plumberNames[payout.plumberId] ??
                            payout.plumberId ??
                            '',
                        number: payout.payoutNumber ?? _shortNumber(payout.id),
                        amountPiasters: payout.amountPiasters,
                        paymentMethod: payout.paymentMethod ?? 'cash',
                        at: payout.createdAt,
                        amountLabel: 'المبلغ المصروف',
                        signaturePartyLabel: 'السباك',
                        balanceAfterPiasters: _plumbers
                            .where((p) => p.id == payout.plumberId)
                            .firstOrNull
                            ?.balancePiasters,
                        balanceLabel: 'المتبقي للمستحق',
                      ),
                      onReverse: widget.canPayout && payout.status == 'posted'
                          ? () => _reverseDocument(
                              documentType: 'plumber_payout',
                              documentId: payout.id,
                              description:
                                  'عكس صرف سباك ${formatEgp(payout.amountPiasters)}',
                            )
                          : null,
                    ),
                  ),
                for (final payout in _driverPayouts)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.local_shipping_outlined),
                    title: Text(
                      '${driverNames[payout.driverId] ?? payout.driverId ?? ''} • '
                      '${payout.payoutNumber ?? payout.id}',
                    ),
                    subtitle: Text(
                      '${_dateTimeLabel(payout.createdAt)} • '
                      '${_paymentMethodLabels[payout.paymentMethod ?? 'cash'] ?? payout.paymentMethod}'
                      '${payout.status == 'reversed' ? ' • معكوس' : ''}',
                    ),
                    trailing: _trailing(
                      payout.amountPiasters,
                      onPrint: () => _printVoucher(
                        title: 'وصل أجرة سائق',
                        partyCaption: 'السائق',
                        partyName:
                            driverNames[payout.driverId] ??
                            payout.driverId ??
                            '',
                        number: payout.payoutNumber ?? _shortNumber(payout.id),
                        amountPiasters: payout.amountPiasters,
                        paymentMethod: payout.paymentMethod ?? 'cash',
                        at: payout.createdAt,
                        amountLabel: 'المبلغ المصروف',
                        signaturePartyLabel: 'السائق',
                        balanceAfterPiasters: _drivers
                            .where((d) => d.id == payout.driverId)
                            .firstOrNull
                            ?.balancePiasters,
                        balanceLabel: 'المتبقي للمستحق',
                      ),
                      onReverse: widget.canPayout && payout.status == 'posted'
                          ? () => _reverseDocument(
                              documentType: 'driver_payout',
                              documentId: payout.id,
                              description:
                                  'عكس صرف سائق ${formatEgp(payout.amountPiasters)}',
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
        const SizedBox(height: 16),
        Text('أرصدة مستحقة', style: theme.textTheme.titleSmall),
        const SizedBox(height: 8),
        Card(
          margin: EdgeInsets.zero,
          child: Column(
            children: [
              for (final plumber in _plumbers)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.plumbing),
                  title: Text(plumber.name ?? plumber.id),
                  trailing: Text(
                    formatEgp(plumber.balancePiasters),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              for (final driver in _drivers)
                ListTile(
                  dense: true,
                  leading: const Icon(Icons.local_shipping_outlined),
                  title: Text(driver.name ?? driver.id),
                  trailing: Text(
                    formatEgp(driver.balancePiasters),
                    style: const TextStyle(fontWeight: FontWeight.bold),
                  ),
                ),
              if (_plumbers.isEmpty && _drivers.isEmpty)
                const ListTile(title: Text('لا توجد جهات مسجلة.')),
            ],
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Owner tab
  // ---------------------------------------------------------------------------

  Widget _buildOwnerTab(BuildContext context) {
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(16),
      children: [
        Row(
          children: [
            Expanded(
              child: Text('مسحوبات المالك', style: theme.textTheme.titleMedium),
            ),
            OutlinedButton.icon(
              onPressed: () => _addOwnerCash(reimbursement: false),
              icon: const Icon(Icons.call_made),
              label: const Text('تسجيل مسحوبات'),
            ),
            const SizedBox(width: 8),
            OutlinedButton.icon(
              onPressed: () => _addOwnerCash(reimbursement: true),
              icon: const Icon(Icons.call_received),
              label: const Text('رد للمالك'),
            ),
          ],
        ),
        const SizedBox(height: 8),
        if (_withdrawals.isEmpty && _reimbursements.isEmpty)
          const Text('لا توجد مسحوبات أو ردود.')
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final row in _withdrawals)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.call_made),
                    title: const Text('مسحوبات مالك'),
                    subtitle: Text(
                      '${_dateTimeLabel(row.createdAt)} • '
                      '${_paymentMethodLabels[row.paymentMethod ?? 'cash'] ?? row.paymentMethod}'
                      '${(row.notes ?? '').isEmpty ? '' : ' • ${row.notes}'}'
                      '${row.status == 'reversed' ? ' • معكوس' : ''}',
                    ),
                    trailing: _trailing(
                      row.amountPiasters,
                      onPrint: () => _printVoucher(
                        title: 'وصل مسحوبات مالك',
                        partyCaption: 'المالك',
                        partyName:
                            _userNames[widget.employeeId] ?? widget.employeeId,
                        number: _shortNumber(row.id),
                        amountPiasters: row.amountPiasters,
                        paymentMethod: row.paymentMethod ?? 'cash',
                        at: row.createdAt,
                        amountLabel: 'المبلغ المسحوب',
                        signaturePartyLabel: 'المالك',
                      ),
                      onReverse: row.status == 'posted'
                          ? () => _reverseDocument(
                              documentType: 'owner_withdrawal',
                              documentId: row.id,
                              description:
                                  'عكس مسحوبات ${formatEgp(row.amountPiasters)}',
                            )
                          : null,
                    ),
                  ),
                for (final row in _reimbursements)
                  ListTile(
                    dense: true,
                    leading: const Icon(Icons.call_received),
                    title: const Text('رد للمالك'),
                    subtitle: Text(
                      '${_dateTimeLabel(row.clientCreatedAt)} • '
                      '${_paymentMethodLabels[row.paymentMethod ?? 'cash'] ?? row.paymentMethod}'
                      '${(row.notes ?? '').isEmpty ? '' : ' • ${row.notes}'}'
                      '${row.status == 'reversed' ? ' • معكوس' : ''}',
                    ),
                    trailing: _trailing(
                      row.amountPiasters,
                      onPrint: () => _printVoucher(
                        title: 'وصل رد للمالك',
                        partyCaption: 'المالك',
                        partyName:
                            _userNames[widget.employeeId] ?? widget.employeeId,
                        number: row.reimbursementNumber ?? _shortNumber(row.id),
                        amountPiasters: row.amountPiasters,
                        paymentMethod: row.paymentMethod ?? 'cash',
                        at: row.clientCreatedAt,
                        amountLabel: 'المبلغ المردود',
                        signaturePartyLabel: 'المالك',
                      ),
                      onReverse: row.status == 'posted'
                          ? () => _reverseDocument(
                              documentType: 'owner_reimbursement',
                              documentId: row.id,
                              description:
                                  'عكس رد للمالك ${formatEgp(row.amountPiasters)}',
                            )
                          : null,
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Small helpers
  // ---------------------------------------------------------------------------

  String _sourceLabel(String? sourceType) {
    if (!widget.isOwnerDevice &&
        (sourceType == 'owner_withdrawal' ||
            sourceType == 'salary_expense' ||
            sourceType == 'owner_reimbursement')) {
      return 'مسحوبات وإدارة المالك';
    }
    return switch (sourceType) {
      'sale' => 'بيع',
      'purchase' => 'مشتريات',
      'customer_payment' => 'تحصيل عميل',
      'expense' => 'مصروف',
      'salary_expense' => 'مرتبات (خاص)',
      'owner_withdrawal' => 'مسحوبات مالك',
      'owner_reimbursement' => 'رد للمالك',
      'plumber_payout' => 'صرف مستحقات سباك',
      'driver_payout' => 'صرف أجرة سائق',
      'cashbox_transfer' => 'تحويل خزينة',
      _ => sourceType ?? 'حركة',
    };
  }

  Widget _trailing(
    int amount, {
    VoidCallback? onReverse,
    VoidCallback? onPrint,
  }) {
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          formatEgp(amount),
          style: const TextStyle(fontWeight: FontWeight.bold),
        ),
        if (onPrint != null) ...[
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'طباعة الوصل',
            icon: const Icon(Icons.print_outlined),
            onPressed: onPrint,
          ),
        ],
        if (onReverse != null) ...[
          const SizedBox(width: 4),
          IconButton(
            tooltip: 'عكس المستند',
            icon: const Icon(Icons.undo),
            onPressed: onReverse,
          ),
        ],
      ],
    );
  }

  static String _shortNumber(String id) =>
      id.length <= 10 ? id : id.substring(0, 10);

  Widget _metric(
    String label,
    String value, {
    Color? color,
    bool emphasized = false,
  }) {
    final theme = Theme.of(context);
    return SizedBox(
      width: 150,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 2),
          Text(
            value,
            style:
                (emphasized
                        ? theme.textTheme.titleLarge
                        : theme.textTheme.titleMedium)
                    ?.copyWith(color: color, fontWeight: FontWeight.bold),
          ),
        ],
      ),
    );
  }
}

// -----------------------------------------------------------------------------
// Dialog results
// -----------------------------------------------------------------------------

class _CloseShiftDraft {
  final int countedCashPiasters;
  final bool acknowledged;

  const _CloseShiftDraft(this.countedCashPiasters, this.acknowledged);
}

class _ExpenseDraft {
  final String? categoryId;
  final String paymentMethod;
  final int amountPiasters;
  final String notes;

  const _ExpenseDraft({
    required this.categoryId,
    required this.paymentMethod,
    required this.amountPiasters,
    required this.notes,
  });
}

class _TransferDraft {
  final bool cashToElectronic;
  final int amountPiasters;
  final String notes;

  const _TransferDraft({
    required this.cashToElectronic,
    required this.amountPiasters,
    required this.notes,
  });
}

class _PartyOption {
  final String id;
  final String name;
  final int balancePiasters;

  const _PartyOption({
    required this.id,
    required this.name,
    required this.balancePiasters,
  });
}

class _PayoutDraft {
  final String partyId;
  final String paymentMethod;
  final int amountPiasters;
  final String notes;

  const _PayoutDraft({
    required this.partyId,
    required this.paymentMethod,
    required this.amountPiasters,
    required this.notes,
  });
}

class _OwnerCashDraft {
  final String paymentMethod;
  final int amountPiasters;
  final String notes;

  const _OwnerCashDraft({
    required this.paymentMethod,
    required this.amountPiasters,
    required this.notes,
  });
}

// -----------------------------------------------------------------------------
// Dialogs
// -----------------------------------------------------------------------------

class _DialogScaffold extends StatelessWidget {
  const _DialogScaffold({
    required this.title,
    required this.children,
    required this.confirmLabel,
    required this.onConfirm,
    this.error,
    this.width = 420,
  });

  final String title;
  final List<Widget> children;
  final String confirmLabel;
  final VoidCallback onConfirm;
  final String? error;
  final double width;

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: Text(title),
      content: SizedBox(
        width: width,
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              ...children,
              if (error != null) ...[
                const SizedBox(height: 8),
                Text(
                  error!,
                  style: TextStyle(color: Theme.of(context).colorScheme.error),
                ),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(onPressed: onConfirm, child: Text(confirmLabel)),
      ],
    );
  }
}

class _OpenShiftDialog extends StatefulWidget {
  const _OpenShiftDialog();

  @override
  State<_OpenShiftDialog> createState() => _OpenShiftDialogState();
}

class _OpenShiftDialogState extends State<_OpenShiftDialog> {
  final _opening = TextEditingController(text: '0');
  String? _error;

  @override
  void dispose() {
    _opening.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = _parseEgp(_opening.text);
    if (amount == null || amount < 0) {
      setState(() => _error = 'أدخل مبلغاً صحيحاً غير سالب.');
      return;
    }
    Navigator.of(context).pop(amount);
  }

  @override
  Widget build(BuildContext context) {
    return _DialogScaffold(
      title: 'فتح وردية',
      confirmLabel: 'فتح الوردية',
      onConfirm: _confirm,
      error: _error,
      width: 380,
      children: [
        const Text(
          'أدخل النقد الموجود في الدرج عند بداية الوردية. '
          'كل العمليات النقدية تُسجل على هذه الوردية.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _opening,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'النقد الافتتاحي (ج.م)',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

class _CloseShiftDialog extends StatefulWidget {
  const _CloseShiftDialog({required this.summary});

  final TreasuryShiftSummary summary;

  @override
  State<_CloseShiftDialog> createState() => _CloseShiftDialogState();
}

class _CloseShiftDialogState extends State<_CloseShiftDialog> {
  final _counted = TextEditingController();
  var _acknowledged = false;
  String? _error;

  @override
  void dispose() {
    _counted.dispose();
    super.dispose();
  }

  void _confirm() {
    final counted = _parseEgp(_counted.text);
    if (counted == null || counted < 0) {
      setState(() => _error = 'أدخل النقد المجرود فعلياً.');
      return;
    }
    Navigator.of(context).pop(_CloseShiftDraft(counted, _acknowledged));
  }

  @override
  Widget build(BuildContext context) {
    final countedValue = _parseEgp(_counted.text);
    final difference = countedValue == null
        ? null
        : countedValue - widget.summary.expectedCashPiasters;
    return _DialogScaffold(
      title: 'إغلاق الوردية',
      confirmLabel: 'إغلاق الوردية',
      onConfirm: _confirm,
      error: _error,
      children: [
        Row(
          children: [
            const Text('النقد المتوقع في الدرج'),
            const Spacer(),
            Text(
              formatEgp(widget.summary.expectedCashPiasters),
              style: const TextStyle(fontWeight: FontWeight.bold),
            ),
          ],
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _counted,
          autofocus: true,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          onChanged: (_) => setState(() {}),
          decoration: const InputDecoration(
            labelText: 'النقد المجرود فعلياً (ج.م)',
            border: OutlineInputBorder(),
          ),
        ),
        if (difference != null) ...[
          const SizedBox(height: 8),
          Text(
            difference == 0
                ? 'مطابق تماماً.'
                : difference > 0
                ? 'زيادة ${formatEgp(difference)}'
                : 'عجز ${formatEgp(-difference)}',
            style: TextStyle(
              color: difference == 0
                  ? null
                  : (difference > 0
                        ? Colors.green.shade700
                        : Theme.of(context).colorScheme.error),
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
        CheckboxListTile(
          value: _acknowledged,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('تم التنبيه لأجهزة الفرع التي لم تزامن بعد.'),
          onChanged: (value) => setState(() => _acknowledged = value ?? false),
        ),
      ],
    );
  }
}

class _ExpenseDialog extends StatefulWidget {
  const _ExpenseDialog({required this.categories});

  final List<LocalExpenseCategory> categories;

  @override
  State<_ExpenseDialog> createState() => _ExpenseDialogState();
}

class _ExpenseDialogState extends State<_ExpenseDialog> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  String? _categoryId;
  var _method = 'cash';
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = _parseEgp(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'أدخل مبلغاً أكبر من صفر.');
      return;
    }
    Navigator.of(context).pop(
      _ExpenseDraft(
        categoryId: _categoryId,
        paymentMethod: _method,
        amountPiasters: amount,
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _DialogScaffold(
      title: 'مصروف جديد',
      confirmLabel: 'تسجيل',
      onConfirm: _confirm,
      error: _error,
      children: [
        DropdownButtonFormField<String?>(
          initialValue: _categoryId,
          decoration: const InputDecoration(
            labelText: 'الفئة',
            border: OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem<String?>(
              value: null,
              child: Text('بدون فئة'),
            ),
            for (final category in widget.categories)
              DropdownMenuItem<String?>(
                value: category.id,
                child: Text(category.name ?? category.id),
              ),
          ],
          onChanged: (value) => setState(() => _categoryId = value),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'المبلغ (ج.م)',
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
          items: [
            for (final entry in _paymentMethodLabels.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) => _method = value ?? 'cash',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: 'ملاحظات',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

class _TransferDialog extends StatefulWidget {
  const _TransferDialog();

  @override
  State<_TransferDialog> createState() => _TransferDialogState();
}

class _TransferDialogState extends State<_TransferDialog> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  var _cashToElectronic = true;
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = _parseEgp(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'أدخل مبلغاً أكبر من صفر.');
      return;
    }
    Navigator.of(context).pop(
      _TransferDraft(
        cashToElectronic: _cashToElectronic,
        amountPiasters: amount,
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _DialogScaffold(
      title: 'تحويل بين النقدي والحساب الإلكتروني',
      confirmLabel: 'تحويل',
      onConfirm: _confirm,
      error: _error,
      children: [
        DropdownButtonFormField<bool>(
          initialValue: _cashToElectronic,
          decoration: const InputDecoration(
            labelText: 'الاتجاه',
            border: OutlineInputBorder(),
          ),
          items: const [
            DropdownMenuItem(
              value: true,
              child: Text('من النقدي إلى الإلكتروني'),
            ),
            DropdownMenuItem(
              value: false,
              child: Text('من الإلكتروني إلى النقدي'),
            ),
          ],
          onChanged: (value) =>
              setState(() => _cashToElectronic = value ?? true),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'المبلغ (ج.م)',
            border: OutlineInputBorder(),
          ),
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: 'ملاحظات',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

class _PayoutDialog extends StatefulWidget {
  const _PayoutDialog({required this.partyType, required this.parties});

  final String partyType;
  final List<_PartyOption> parties;

  @override
  State<_PayoutDialog> createState() => _PayoutDialogState();
}

class _PayoutDialogState extends State<_PayoutDialog> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  late String _partyId = widget.parties.first.id;
  var _method = 'cash';
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = _parseEgp(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'أدخل مبلغاً أكبر من صفر.');
      return;
    }
    Navigator.of(context).pop(
      _PayoutDraft(
        partyId: _partyId,
        paymentMethod: _method,
        amountPiasters: amount,
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final selected = widget.parties.where((p) => p.id == _partyId).firstOrNull;
    return _DialogScaffold(
      title: widget.partyType == 'plumber'
          ? 'صرف مستحقات سباك'
          : 'صرف أجرة سائق',
      confirmLabel: 'صرف',
      onConfirm: _confirm,
      error: _error,
      children: [
        DropdownButtonFormField<String>(
          initialValue: _partyId,
          decoration: InputDecoration(
            labelText: widget.partyType == 'plumber' ? 'السباك' : 'السائق',
            border: const OutlineInputBorder(),
          ),
          items: [
            for (final party in widget.parties)
              DropdownMenuItem(
                value: party.id,
                child: Text(
                  '${party.name} • مستحق ${formatEgp(party.balancePiasters)}',
                ),
              ),
          ],
          onChanged: (value) => setState(() => _partyId = value ?? _partyId),
        ),
        if (selected != null) ...[
          const SizedBox(height: 4),
          Text('المستحق الحالي: ${formatEgp(selected.balancePiasters)}'),
        ],
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'المبلغ (ج.م)',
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
          items: [
            for (final entry in _paymentMethodLabels.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) => _method = value ?? 'cash',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: 'ملاحظات',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

class _ReversalDialog extends StatefulWidget {
  const _ReversalDialog({required this.description});

  final String description;

  @override
  State<_ReversalDialog> createState() => _ReversalDialogState();
}

class _ReversalDialogState extends State<_ReversalDialog> {
  final _reason = TextEditingController();
  String? _error;

  @override
  void dispose() {
    _reason.dispose();
    super.dispose();
  }

  void _confirm() {
    final reason = _reason.text.trim();
    if (reason.isEmpty) {
      setState(() => _error = 'سبب العكس مطلوب.');
      return;
    }
    Navigator.of(context).pop(reason);
  }

  @override
  Widget build(BuildContext context) {
    return _DialogScaffold(
      title: 'عكس مستند',
      confirmLabel: 'عكس',
      onConfirm: _confirm,
      error: _error,
      children: [
        Text(widget.description),
        const SizedBox(height: 8),
        const Text(
          'سيتم عكس الحركة المالية والقيد المحاسبي، ولا يمكن التراجع عن العكس.',
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _reason,
          autofocus: true,
          decoration: const InputDecoration(
            labelText: 'سبب العكس',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}

class _OwnerCashDialog extends StatefulWidget {
  const _OwnerCashDialog({required this.reimbursement});

  final bool reimbursement;

  @override
  State<_OwnerCashDialog> createState() => _OwnerCashDialogState();
}

class _OwnerCashDialogState extends State<_OwnerCashDialog> {
  final _amount = TextEditingController();
  final _notes = TextEditingController();
  var _method = 'cash';
  String? _error;

  @override
  void dispose() {
    _amount.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _confirm() {
    final amount = _parseEgp(_amount.text);
    if (amount == null || amount <= 0) {
      setState(() => _error = 'أدخل مبلغاً أكبر من صفر.');
      return;
    }
    Navigator.of(context).pop(
      _OwnerCashDraft(
        paymentMethod: _method,
        amountPiasters: amount,
        notes: _notes.text.trim(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return _DialogScaffold(
      title: widget.reimbursement ? 'رد مبلغ للمالك' : 'مسحوبات مالك',
      confirmLabel: 'تسجيل',
      onConfirm: _confirm,
      error: _error,
      children: [
        Text(
          widget.reimbursement
              ? 'الخزينة ترد للمالك مبلغاً دفعه من جيبه (Dr 3102 / Cr الخزينة).'
              : 'مبلغ يسحبه المالك من الخزينة، وليس مصروفاً تشغيلياً (Dr 3201 / Cr الخزينة).',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _amount,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'المبلغ (ج.م)',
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
          items: [
            for (final entry in _paymentMethodLabels.entries)
              DropdownMenuItem(value: entry.key, child: Text(entry.value)),
          ],
          onChanged: (value) => _method = value ?? 'cash',
        ),
        const SizedBox(height: 8),
        TextField(
          controller: _notes,
          decoration: const InputDecoration(
            labelText: 'ملاحظات',
            border: OutlineInputBorder(),
          ),
        ),
      ],
    );
  }
}
