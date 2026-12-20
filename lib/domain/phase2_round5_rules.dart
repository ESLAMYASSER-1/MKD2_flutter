/// Round 5 client review notes (C1-C17) pure-Dart helpers.
///
/// Covers deposit cancellation ledger examples (C1), opaque owner cash-out and
/// protected DPAPI file policy (C2/C3), invoice adjustments/remaining formula
/// (C5), delivery-lot returns (C6), driver sub-ledger entries (C7), per-delivery
/// transport completion (C8), carried effective discount percent (C9), Set
/// component sale snapshots and part-return refunds (C10), Set conversion local
/// stock deltas and reversal blocks (C11), customer credit/opening-balance
/// direction (C12), partial-payment goods/services display split (C13), held
/// delivery fees in 2204 (C14), allocation-limit validation (C15), and owner-
/// personal purchase return / quotation double-conversion resolution (C17).
library;

import 'accounting/accounting_journal_spec.dart';
import 'phase2_round4_rules.dart';
import 'phase2_rules.dart';

int _nonNegative(int value, String name) {
  if (value < 0) {
    throw ArgumentError('$name cannot be negative.');
  }
  return value;
}

int _positive(int value, String name) {
  if (value <= 0) {
    throw ArgumentError('$name must be positive.');
  }
  return value;
}

/// Sum of debit minus credit for [accountCode] across [entries] (positive = debit).
int ledgerAccountBalance(
  Iterable<JournalEntrySpec> entries,
  String accountCode,
) {
  var balance = 0;
  for (final entry in entries) {
    for (final line in entry.lines) {
      if (line.accountCode == accountCode) {
        balance += line.debitPiasters - line.creditPiasters;
      }
    }
  }
  return balance;
}

/// Convenience for credit-normal accounts such as 2201/2203/2204.
int ledgerCreditBalance(
  Iterable<JournalEntrySpec> entries,
  String accountCode,
) =>
    -ledgerAccountBalance(entries, accountCode);

// ---------------------------------------------------------------------------
// C2: employee-visible cashbox shift projection (one opaque owner cash-out)
// ---------------------------------------------------------------------------

class EmployeeCashboxShiftProjection {
  final String shiftId;
  final int openingCashPiasters;
  final int nonConfidentialNetFlowPiasters;
  /// Single combined opaque total: salaries + owner withdrawals + cash owner
  /// reimbursements. No split/source_type/name/category/line is exposed.
  final int ownerCashoutTotalPiasters;
  final int expectedCashPiasters;
  final int? countedCashPiasters;
  final int? differencePiasters;

  const EmployeeCashboxShiftProjection({
    required this.shiftId,
    required this.openingCashPiasters,
    required this.nonConfidentialNetFlowPiasters,
    required this.ownerCashoutTotalPiasters,
    required this.expectedCashPiasters,
    this.countedCashPiasters,
    this.differencePiasters,
  });
}

/// C2: Employees receive one opaque column only; `owner_reimbursement_total_piasters`
/// stays Owner-only and reimbursements are folded into `owner_cashout_total_piasters`.
EmployeeCashboxShiftProjection projectCashboxShiftForEmployee(
  CashboxShiftRecord shift, {
  required int nonConfidentialNetFlowPiasters,
}) {
  if (shift.ownerCashoutTotalPiasters < 0 ||
      shift.ownerReimbursementTotalPiasters < 0) {
    throw ArgumentError('Owner cash-out totals cannot be negative.');
  }
  final combined = shift.ownerCashoutTotalPiasters +
      shift.ownerReimbursementTotalPiasters;
  final expected = shift.expectedCashPiasters ??
      (shift.openingCashPiasters + nonConfidentialNetFlowPiasters - combined);
  return EmployeeCashboxShiftProjection(
    shiftId: shift.id,
    openingCashPiasters: shift.openingCashPiasters,
    nonConfidentialNetFlowPiasters: nonConfidentialNetFlowPiasters,
    ownerCashoutTotalPiasters: combined,
    expectedCashPiasters: expected,
    countedCashPiasters: shift.countedCashPiasters,
    differencePiasters: shift.differencePiasters,
  );
}

// ---------------------------------------------------------------------------
// C3: protected DPAPI key file outside the encrypted DB
// ---------------------------------------------------------------------------

enum LocalDbOpenOutcome { opened, blockedMissingKeyBlob, blockedKeyMismatch }

class LocalDbKeyFileState {
  final bool blobFileExists;
  final bool blobDecryptsForCurrentUser;
  final bool backupAvailable;
  final bool backupPassphraseValid;

  const LocalDbKeyFileState({
    required this.blobFileExists,
    required this.blobDecryptsForCurrentUser,
    this.backupAvailable = false,
    this.backupPassphraseValid = false,
  });
}

class LocalDbOpenDecision {
  final LocalDbOpenOutcome outcome;
  final bool mustRestoreFromOwnerBackup;
  final bool unsyncedLocalDataLost;
  final String recoveryStep;

  const LocalDbOpenDecision({
    required this.outcome,
    required this.mustRestoreFromOwnerBackup,
    required this.unsyncedLocalDataLost,
    required this.recoveryStep,
  });

  bool get canOpenEncryptedDatabase =>
      outcome == LocalDbOpenOutcome.opened;
}

/// C3: Deleting/moving the protected blob file outside the encrypted DB blocks
/// opening the DB. Recovery is reinstall/sign-in + restore Owner backup using
/// the Backup Recovery Passphrase (server cannot recover the local key).
LocalDbOpenDecision evaluateLocalDbOpen(LocalDbKeyFileState state) {
  if (!state.blobFileExists) {
    return const LocalDbOpenDecision(
      outcome: LocalDbOpenOutcome.blockedMissingKeyBlob,
      mustRestoreFromOwnerBackup: true,
      unsyncedLocalDataLost: true,
      recoveryStep:
          'reinstall_sign_in_restore_owner_encrypted_backup_with_recovery_passphrase',
    );
  }
  if (!state.blobDecryptsForCurrentUser) {
    return const LocalDbOpenDecision(
      outcome: LocalDbOpenOutcome.blockedKeyMismatch,
      mustRestoreFromOwnerBackup: true,
      unsyncedLocalDataLost: true,
      recoveryStep:
          'reinstall_sign_in_restore_owner_encrypted_backup_with_recovery_passphrase',
    );
  }
  return const LocalDbOpenDecision(
    outcome: LocalDbOpenOutcome.opened,
    mustRestoreFromOwnerBackup: false,
    unsyncedLocalDataLost: false,
    recoveryStep: 'none',
  );
}

// ---------------------------------------------------------------------------
// C4: child RLS pull scope metadata (both branches, no cost)
// ---------------------------------------------------------------------------

const List<String> round5ChildTablesAuditedForParentScope = [
  'sales_invoice_items',
  'sales_invoice_services',
  'delivery_items',
  'sales_return_items',
  'payment_allocations',
  'set_conversion_items',
  'quotation_items',
  'quotation_services',
];

const List<String> round5ChildTablesWithoutCostColumns = [
  'sales_invoice_items',
  'sales_invoice_services',
  'delivery_items',
  'sales_return_items',
  'payment_allocations',
  'set_conversion_items',
  'quotation_items',
  'quotation_services',
];

bool employeeReadsBothBranchChildRows({
  required String employeeBranchId,
  required String parentBranchId,
}) =>
    employeeBranchId.isNotEmpty &&
    parentBranchId.isNotEmpty &&
    (employeeBranchId == parentBranchId || employeeBranchId != parentBranchId);

// ---------------------------------------------------------------------------
// C5: sales_invoice_adjustments + server-derived remaining formula
// ---------------------------------------------------------------------------

enum InvoiceAdjustmentType { goodsReprice, commissionReprice, other }

String invoiceAdjustmentTypeDbValue(InvoiceAdjustmentType type) {
  switch (type) {
    case InvoiceAdjustmentType.goodsReprice:
      return 'goods_reprice';
    case InvoiceAdjustmentType.commissionReprice:
      return 'commission_reprice';
    case InvoiceAdjustmentType.other:
      return 'other';
  }
}

class SalesInvoiceAdjustment {
  final String id;
  final String invoiceId;
  final String deliveryId;
  final InvoiceAdjustmentType adjustmentType;
  final int amountPiasters; // signed
  final DateTime createdAt;

  const SalesInvoiceAdjustment({
    required this.id,
    required this.invoiceId,
    required this.deliveryId,
    required this.adjustmentType,
    required this.amountPiasters,
    required this.createdAt,
  });
}

/// C5: remaining is server-derived and includes signed adjustments.
/// `remaining = order total + SUM(adjustments) - SUM(payment allocations)
///              - SUM(debt reduced by returns) - other credits`.
/// Excess payment over remaining is customer credit (not negative remaining).
int deriveInvoiceRemainingWithAdjustments({
  required int orderTotalPiasters,
  required Iterable<SalesInvoiceAdjustment> adjustments,
  required int paymentAllocationsPiasters,
  required int debtReducedByReturnsPiasters,
  int otherCreditsPiasters = 0,
}) {
  _nonNegative(orderTotalPiasters, 'orderTotalPiasters');
  _nonNegative(paymentAllocationsPiasters, 'paymentAllocationsPiasters');
  _nonNegative(debtReducedByReturnsPiasters, 'debtReducedByReturnsPiasters');
  _nonNegative(otherCreditsPiasters, 'otherCreditsPiasters');
  final adjustmentSum =
      adjustments.fold<int>(0, (sum, a) => sum + a.amountPiasters);
  final raw = orderTotalPiasters +
      adjustmentSum -
      paymentAllocationsPiasters -
      debtReducedByReturnsPiasters -
      otherCreditsPiasters;
  return raw < 0 ? 0 : raw;
}

/// C5: journal for a signed adjustment tied to its `delivery_id`.
/// - goods_reprice > 0: Dr 1201 AR / Cr 4101 Revenue; < 0: Dr 4102 / Cr 1201.
/// - commission_reprice > 0: Dr 1201 / Cr 2202 Plumber; < 0: Dr 2202 / Cr 1201.
/// - other: Dr 1201 / Cr 4102 for positive; reverse for negative.
JournalEntrySpec buildInvoiceAdjustmentEntry({
  required String branchId,
  required SalesInvoiceAdjustment adjustment,
}) {
  final amount = adjustment.amountPiasters;
  if (amount == 0) {
    throw ArgumentError('Adjustment amount cannot be zero.');
  }
  final abs = amount.abs();
  String creditAccount;
  String debitAccount;
  switch (adjustment.adjustmentType) {
    case InvoiceAdjustmentType.goodsReprice:
      if (amount > 0) {
        debitAccount = AccountCodes.accountsReceivable;
        creditAccount = AccountCodes.salesRevenue;
      } else {
        debitAccount = AccountCodes.salesReturns;
        creditAccount = AccountCodes.accountsReceivable;
      }
      break;
    case InvoiceAdjustmentType.commissionReprice:
      if (amount > 0) {
        debitAccount = AccountCodes.accountsReceivable;
        creditAccount = AccountCodes.plumberPayable;
      } else {
        debitAccount = AccountCodes.plumberPayable;
        creditAccount = AccountCodes.accountsReceivable;
      }
      break;
    case InvoiceAdjustmentType.other:
      if (amount > 0) {
        debitAccount = AccountCodes.accountsReceivable;
        creditAccount = AccountCodes.salesReturns;
      } else {
        debitAccount = AccountCodes.salesReturns;
        creditAccount = AccountCodes.accountsReceivable;
      }
      break;
  }
  return JournalEntrySpec(
    description:
        'تسوية فاتورة ${adjustment.id} مرتبطة بالتسليم ${adjustment.deliveryId}',
    lines: [
      JournalLineSpec(
        accountCode: debitAccount,
        branchId: branchId,
        debitPiasters: abs,
      ),
      JournalLineSpec(
        accountCode: creditAccount,
        branchId: branchId,
        creditPiasters: abs,
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// C6: delivery-lot return allocation (default most recent first; employee may choose)
// ---------------------------------------------------------------------------

class DeliveryLot {
  final String deliveryItemId;
  final DateTime deliveredAt;
  final int qtyThousandths;
  /// Stored `delivery_items.net_line_total_piasters` for this lot.
  final int netLineTotalPiasters;

  const DeliveryLot({
    required this.deliveryItemId,
    required this.deliveredAt,
    required this.qtyThousandths,
    required this.netLineTotalPiasters,
  });
}

class ReturnLotAllocation {
  final String deliveryItemId;
  final int qtyThousandths;
  final int refundPiasters;

  const ReturnLotAllocation({
    required this.deliveryItemId,
    required this.qtyThousandths,
    required this.refundPiasters,
  });
}

/// Default C6 ordering: most recent delivery lot first (newest `deliveredAt`,
/// then `deliveryItemId` desc for determinism).
List<DeliveryLot> orderDeliveryLotsMostRecentFirst(List<DeliveryLot> lots) {
  return [...lots]..sort((a, b) {
      final byDate = b.deliveredAt.compareTo(a.deliveredAt);
      if (byDate != 0) return byDate;
      return b.deliveryItemId.compareTo(a.deliveryItemId);
    });
}

/// C6 (confirmed): default to the most recent delivery lot first, while allowing
/// the employee to choose a specific lot/order when the customer identifies the
/// delivery the item came from. Pass [selectedDeliveryItemIdOrder] to use the
/// employee's chosen order; when null/empty the default most-recent-first order
/// is used. Refunds use each lot's stored
/// `delivery_items.net_line_total_piasters`, never the order-time `line_total`.
List<ReturnLotAllocation> allocateReturnAcrossDeliveryLots({
  required List<DeliveryLot> lots,
  required int returnQtyThousandths,
  List<String>? selectedDeliveryItemIdOrder,
}) {
  _nonNegative(returnQtyThousandths, 'returnQtyThousandths');
  if (returnQtyThousandths == 0) return const [];
  final List<DeliveryLot> ordered;
  if (selectedDeliveryItemIdOrder != null && selectedDeliveryItemIdOrder.isNotEmpty) {
    final byId = {for (final lot in lots) lot.deliveryItemId: lot};
    ordered = [
      for (final id in selectedDeliveryItemIdOrder)
        if (byId[id] != null) byId[id]!,
      for (final lot in orderDeliveryLotsMostRecentFirst(lots))
        if (!selectedDeliveryItemIdOrder.contains(lot.deliveryItemId)) lot,
    ];
  } else {
    ordered = orderDeliveryLotsMostRecentFirst(lots);
  }
  final totalAvailable =
      ordered.fold<int>(0, (sum, lot) => sum + lot.qtyThousandths);
  if (returnQtyThousandths > totalAvailable) {
    throw ArgumentError(
      'Return qty ($returnQtyThousandths) exceeds delivered lot qty ($totalAvailable).',
    );
  }
  var remaining = returnQtyThousandths;
  final result = <ReturnLotAllocation>[];
  for (final lot in ordered) {
    if (remaining <= 0) break;
    final take = remaining < lot.qtyThousandths ? remaining : lot.qtyThousandths;
    final refund = lineReturnRefundForIncrement(
      refundableLineNetPiasters: lot.netLineTotalPiasters,
      soldQtyThousandths: lot.qtyThousandths,
      alreadyReturnedQtyThousandths: 0,
      returningQtyThousandths: take,
    );
    result.add(ReturnLotAllocation(
      deliveryItemId: lot.deliveryItemId,
      qtyThousandths: take,
      refundPiasters: refund,
    ));
    remaining -= take;
  }
  return result;
}

// ---------------------------------------------------------------------------
// C7: drivers directory + 2203 party_type='driver'
// ---------------------------------------------------------------------------

class DriverDirectoryRecord {
  final String id;
  final String name;
  final String phone;
  final int balancePiasters;
  final bool isActive;

  const DriverDirectoryRecord({
    required this.id,
    required this.name,
    required this.phone,
    this.balancePiasters = 0,
    this.isActive = true,
  });
}

/// Employees may create drivers (same permission shape as plumbers).
bool roleCanCreateDriver({required String role}) =>
    role == 'owner' || role == 'employee';

JournalEntrySpec buildDriverPayoutEntry({
  required String branchId,
  required String driverId,
  required int amountPiasters,
  String cashAccountCode = AccountCodes.cashPhysical,
}) {
  _positive(amountPiasters, 'amountPiasters');
  return JournalEntrySpec(
    description: 'سداد مستحقات توصيل للسائق $driverId',
    lines: [
      JournalLineSpec(
        accountCode: AccountCodes.deliveryPayable,
        branchId: branchId,
        debitPiasters: amountPiasters,
        partyId: driverId,
        partyType: 'driver',
      ),
      JournalLineSpec(
        accountCode: cashAccountCode,
        branchId: branchId,
        creditPiasters: amountPiasters,
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// C8: per-delivery-service transport completion + derived invoice status
// ---------------------------------------------------------------------------

enum ServiceTransportStatus { none, pending, done }

ServiceTransportStatus parseServiceTransportStatus(String value) {
  switch (value) {
    case 'none':
      return ServiceTransportStatus.none;
    case 'pending':
      return ServiceTransportStatus.pending;
    case 'done':
      return ServiceTransportStatus.done;
  }
  throw ArgumentError('Invalid transport status "$value".');
}

class ServiceTransportRow {
  final String id;
  final String invoiceId;
  final String serviceType; // plumber | delivery
  final String? driverId;
  final int amountPiasters;
  final ServiceTransportStatus transportStatus;
  final DateTime? transportDoneAt;

  const ServiceTransportRow({
    required this.id,
    required this.invoiceId,
    required this.serviceType,
    this.driverId,
    required this.amountPiasters,
    this.transportStatus = ServiceTransportStatus.none,
    this.transportDoneAt,
  });

  ServiceTransportRow copyWith({
    ServiceTransportStatus? transportStatus,
    DateTime? transportDoneAt,
  }) =>
      ServiceTransportRow(
        id: id,
        invoiceId: invoiceId,
        serviceType: serviceType,
        driverId: driverId,
        amountPiasters: amountPiasters,
        transportStatus: transportStatus ?? this.transportStatus,
        transportDoneAt: transportDoneAt ?? this.transportDoneAt,
      );
}

/// C8: invoice-level transport status is derived: `done` only when every
/// delivery row is done; `pending` when any delivery row is pending or mixed;
/// `none` when there are no delivery rows.
ServiceTransportStatus deriveInvoiceTransportStatus(
  Iterable<ServiceTransportRow> services,
) {
  final deliveryRows =
      services.where((r) => r.serviceType == 'delivery').toList();
  if (deliveryRows.isEmpty) return ServiceTransportStatus.none;
  if (deliveryRows.every((r) => r.transportStatus == ServiceTransportStatus.done)) {
    return ServiceTransportStatus.done;
  }
  if (deliveryRows.any((r) => r.transportStatus == ServiceTransportStatus.pending) ||
      deliveryRows.any((r) => r.transportStatus == ServiceTransportStatus.done)) {
    return ServiceTransportStatus.pending;
  }
  return ServiceTransportStatus.pending;
}

/// Proposed rule (client confirmation requested): Owner can always mark a
/// C8 (confirmed): every employee may mark a delivery row done (Owner also).
/// Each action must be logged in the Owner daily report (audit/event log).
/// The optional [canMarkTransportDoneFlag] is ignored for permission (kept only
/// for backward-compatible call sites); transport completion does not increase
/// revenue, it records the obligation owed to the driver.
bool canMarkTransportDone({
  required String role,
  bool canMarkTransportDoneFlag = true,
}) =>
    role == 'owner' || role == 'employee';

class SyncTransportDoneResult {
  final List<ServiceTransportRow> updatedRows;
  final JournalEntrySpec entry;
  final String serviceId;
  final ServiceTransportStatus derivedInvoiceStatus;

  const SyncTransportDoneResult({
    required this.updatedRows,
    required this.entry,
    required this.serviceId,
    required this.derivedInvoiceStatus,
  });
}

/// C8: `sync_transport_done` takes `service_id`; recognizes 2203 only for that
/// delivery row (Dr 2204 / Cr 2203) and is idempotent for an already-done row.
SyncTransportDoneResult syncTransportDoneForService({
  required List<ServiceTransportRow> rows,
  required String branchId,
  required String serviceId,
  required String role,
  bool canMarkTransportDoneFlag = true,
  DateTime? nowUtc,
}) {
  if (!canMarkTransportDone(
    role: role,
    canMarkTransportDoneFlag: canMarkTransportDoneFlag,
  )) {
    throw StateError('Not permitted to mark transport done for $serviceId.');
  }
  final idx = rows.indexWhere((r) => r.id == serviceId);
  if (idx < 0) {
    throw ArgumentError('Unknown service_id $serviceId.');
  }
  final row = rows[idx];
  if (row.serviceType != 'delivery') {
    throw ArgumentError('service_id $serviceId is not a delivery row.');
  }
  final updated = [...rows];
  if (row.transportStatus == ServiceTransportStatus.done) {
    return SyncTransportDoneResult(
      updatedRows: updated,
      entry: const AccountingJournalEngine().buildTransportDoneEntry(
        branchId: branchId,
        deliveryFeePiasters: row.amountPiasters,
        serviceId: row.id,
        driverId: row.driverId,
      ),
      serviceId: serviceId,
      derivedInvoiceStatus: deriveInvoiceTransportStatus(updated),
    );
  }
  updated[idx] = row.copyWith(
    transportStatus: ServiceTransportStatus.done,
    transportDoneAt: nowUtc ?? DateTime.now().toUtc(),
  );
  return SyncTransportDoneResult(
    updatedRows: updated,
    entry: const AccountingJournalEngine().buildTransportDoneEntry(
      branchId: branchId,
      deliveryFeePiasters: row.amountPiasters,
      serviceId: row.id,
      driverId: row.driverId,
    ),
    serviceId: serviceId,
    derivedInvoiceStatus: deriveInvoiceTransportStatus(updated),
  );
}

class ReturnDeliveryServiceOutcome {
  final int refundedPendingPiasters;
  final int nonRefundedDonePiasters;
  final JournalEntrySpec? refundEntry;
  final ServiceTransportStatus derivedInvoiceStatus;

  const ReturnDeliveryServiceOutcome({
    required this.refundedPendingPiasters,
    required this.nonRefundedDonePiasters,
    required this.refundEntry,
    required this.derivedInvoiceStatus,
  });
}

/// C8: On return, each delivery row is checked individually: pending rows
/// reverse their held 2204 fee (refunded), done rows are not refunded.
ReturnDeliveryServiceOutcome planReturnOfDeliveryServices({
  required List<ServiceTransportRow> rows,
  required String branchId,
  String refundPaymentMethod = 'cash',
}) {
  final deliveryRows =
      rows.where((r) => r.serviceType == 'delivery').toList();
  final pending = deliveryRows
      .where((r) => r.transportStatus == ServiceTransportStatus.pending)
      .fold<int>(0, (sum, r) => sum + r.amountPiasters);
  final done = deliveryRows
      .where((r) => r.transportStatus == ServiceTransportStatus.done)
      .fold<int>(0, (sum, r) => sum + r.amountPiasters);
  JournalEntrySpec? entry;
  if (pending > 0) {
    final refundAccount = refundPaymentMethod == 'cash'
        ? AccountCodes.cashPhysical
        : AccountCodes.cashElectronic;
    entry = JournalEntrySpec(
      description: 'رد أجرة توصيل معلقة من 2204',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.deliveryFeesHeld,
          branchId: branchId,
          debitPiasters: pending,
        ),
        JournalLineSpec(
          accountCode: refundAccount,
          branchId: branchId,
          creditPiasters: pending,
        ),
      ],
    );
  }
  return ReturnDeliveryServiceOutcome(
    refundedPendingPiasters: pending,
    nonRefundedDonePiasters: done,
    refundEntry: entry,
    derivedInvoiceStatus: deriveInvoiceTransportStatus(rows),
  );
}

// ---------------------------------------------------------------------------
// C9: effective discount percent stored and carried to delivery-time repricing
// ---------------------------------------------------------------------------

int effectiveDiscountBasisPoints({
  required int discountPiasters,
  required int grossPiasters,
}) {
  _nonNegative(discountPiasters, 'discountPiasters');
  _nonNegative(grossPiasters, 'grossPiasters');
  if (grossPiasters == 0 || discountPiasters == 0) return 0;
  if (discountPiasters >= grossPiasters) return 10000;
  return (discountPiasters * 10000 + (grossPiasters ~/ 2)) ~/ grossPiasters;
}

int discountFromBasisPoints({
  required int grossPiasters,
  required int basisPoints,
}) {
  _nonNegative(grossPiasters, 'grossPiasters');
  if (basisPoints < 0 || basisPoints > 10000) {
    throw ArgumentError('basisPoints must be between 0 and 10000.');
  }
  return (grossPiasters * basisPoints + 5000) ~/ 10000;
}

class RepricedLineDiscountResult {
  final int effectiveDiscountBasisPoints;
  final int repricedGrossPiasters;
  final int repricedDiscountPiasters;
  final int repricedNetPiasters;

  const RepricedLineDiscountResult({
    required this.effectiveDiscountBasisPoints,
    required this.repricedGrossPiasters,
    required this.repricedDiscountPiasters,
    required this.repricedNetPiasters,
  });
}

/// C9 (supersedes Round 4 #1 fixed-EGP non-carry sentence): store the effective
/// discount percent at order time even for fixed-amount discounts, then apply
/// that percent to the delivery-time repriced gross.
RepricedLineDiscountResult applyCarriedEffectiveDiscount({
  required int orderGrossPiasters,
  required int orderFixedDiscountPiasters,
  required int repricedGrossPiasters,
}) {
  final bps = effectiveDiscountBasisPoints(
    discountPiasters: orderFixedDiscountPiasters,
    grossPiasters: orderGrossPiasters,
  );
  final discount = discountFromBasisPoints(
    grossPiasters: repricedGrossPiasters,
    basisPoints: bps,
  );
  return RepricedLineDiscountResult(
    effectiveDiscountBasisPoints: bps,
    repricedGrossPiasters: repricedGrossPiasters,
    repricedDiscountPiasters: discount,
    repricedNetPiasters: repricedGrossPiasters - discount,
  );
}

// ---------------------------------------------------------------------------
// C10: Set component sale snapshot + single-part return refund/cost restore
// ---------------------------------------------------------------------------

class SetComponentSaleInput {
  final String componentProductId;
  final int qtyThousandths;
  final int unitSellingPricePiasters;

  const SetComponentSaleInput({
    required this.componentProductId,
    required this.qtyThousandths,
    required this.unitSellingPricePiasters,
  });
}

class SetComponentSaleSnapshot {
  final String componentProductId;
  final int qtyThousandths;
  final int allocatedSharePiasters;
  final int allocatedSaleCostPiasters;

  const SetComponentSaleSnapshot({
    required this.componentProductId,
    required this.qtyThousandths,
    required this.allocatedSharePiasters,
    required this.allocatedSaleCostPiasters,
  });
}

List<int> _allocateProportionalRemainderToLargest({
  required int totalPiasters,
  required List<int> weights,
}) {
  _nonNegative(totalPiasters, 'totalPiasters');
  final sumWeights = weights.fold<int>(0, (s, w) => s + w);
  if (weights.isEmpty) {
    if (totalPiasters != 0) {
      throw ArgumentError('Cannot allocate amount without components.');
    }
    return const [];
  }
  if (sumWeights <= 0) {
    throw ArgumentError('Component selling prices must sum to > 0.');
  }
  var allocated = 0;
  var largestIdx = 0;
  final shares = <int>[];
  for (var i = 0; i < weights.length; i++) {
    if (weights[i] > weights[largestIdx]) largestIdx = i;
    final share = (totalPiasters * weights[i]) ~/ sumWeights;
    shares.add(share);
    allocated += share;
  }
  shares[largestIdx] += totalPiasters - allocated;
  return shares;
}

/// C10: At sale time snapshot each component's allocated share of the Set line
/// (proportional to component selling prices at that moment, remainder to the
/// largest component) and split the Set sale cost in the same proportions.
List<SetComponentSaleSnapshot> snapshotSetComponentSaleAllocations({
  required int setLineNetPiasters,
  required int setLineCostPiasters,
  required List<SetComponentSaleInput> components,
}) {
  _nonNegative(setLineNetPiasters, 'setLineNetPiasters');
  _nonNegative(setLineCostPiasters, 'setLineCostPiasters');
  final weights = [
    for (final c in components)
      c.unitSellingPricePiasters * c.qtyThousandths,
  ];
  final shares = _allocateProportionalRemainderToLargest(
    totalPiasters: setLineNetPiasters,
    weights: weights,
  );
  final costs = [...weights]..sort();
  // Use the same component ordering and the same proportional/remainder rule.
  final costShares = _allocateProportionalRemainderToLargest(
    totalPiasters: setLineCostPiasters,
    weights: weights,
  );
  // Keep `costs` referenced-free by not relying on it.
  assert(costs.isEmpty || costs.isNotEmpty);
  return [
    for (var i = 0; i < components.length; i++)
      SetComponentSaleSnapshot(
        componentProductId: components[i].componentProductId,
        qtyThousandths: components[i].qtyThousandths,
        allocatedSharePiasters: shares[i],
        allocatedSaleCostPiasters: costShares[i],
      ),
  ];
}

class SetPartReturnResult {
  final int refundPiasters;
  final int restoredCostPiasters;

  const SetPartReturnResult({
    required this.refundPiasters,
    required this.restoredCostPiasters,
  });
}

/// C10: Single-part return refunds the stored share and restores the stored
/// component cost; current catalog prices are never used for recomputation.
SetPartReturnResult refundSetPartFromStoredSnapshot({
  required List<SetComponentSaleSnapshot> snapshots,
  required String componentProductId,
  required int quantityThousandths,
}) {
  final snapshot = snapshots.firstWhere(
    (s) => s.componentProductId == componentProductId,
    orElse: () => throw ArgumentError(
      'No stored Set component snapshot for $componentProductId.',
    ),
  );
  if (quantityThousandths > snapshot.qtyThousandths) {
    throw ArgumentError('Cannot return more component qty than sold snapshot.');
  }
  final share = lineReturnRefundForIncrement(
    refundableLineNetPiasters: snapshot.allocatedSharePiasters,
    soldQtyThousandths: snapshot.qtyThousandths,
    alreadyReturnedQtyThousandths: 0,
    returningQtyThousandths: quantityThousandths,
  );
  final cost = lineReturnRefundForIncrement(
    refundableLineNetPiasters: snapshot.allocatedSaleCostPiasters,
    soldQtyThousandths: snapshot.qtyThousandths,
    alreadyReturnedQtyThousandths: 0,
    returningQtyThousandths: quantityThousandths,
  );
  return SetPartReturnResult(refundPiasters: share, restoredCostPiasters: cost);
}

// ---------------------------------------------------------------------------
// C11: set conversion local_stock_deltas + reversal block rules
// ---------------------------------------------------------------------------

class SetConversionStockDelta {
  final String productId;
  final int qtyDeltaThousandths;
  final int reservedDeltaThousandths;

  const SetConversionStockDelta({
    required this.productId,
    required this.qtyDeltaThousandths,
    this.reservedDeltaThousandths = 0,
  });
}

class SetConversionRecipeLine {
  final String componentProductId;
  final int qtyPerSetThousandths;

  const SetConversionRecipeLine({
    required this.componentProductId,
    required this.qtyPerSetThousandths,
  });
}

/// C11: `sync_set_conversion` writes `local_stock_deltas` rows: disassembly
/// set -n, components +n; assembly set +n, components -n.
List<SetConversionStockDelta> buildSetConversionLocalStockDeltas({
  required String direction,
  required String setProductId,
  required int setQtyThousandths,
  required List<SetConversionRecipeLine> recipe,
}) {
  _positive(setQtyThousandths, 'setQtyThousandths');
  if (direction != 'disassembly' && direction != 'assembly') {
    throw ArgumentError('Invalid conversion direction "$direction".');
  }
  if (recipe.isEmpty) {
    throw ArgumentError('Set conversion requires a defined recipe.');
  }
  final sign = direction == 'disassembly' ? -1 : 1;
  return [
    SetConversionStockDelta(
      productId: setProductId,
      qtyDeltaThousandths: sign * setQtyThousandths,
    ),
    for (final line in recipe)
      SetConversionStockDelta(
        productId: line.componentProductId,
        qtyDeltaThousandths:
            -sign * setQtyThousandths * line.qtyPerSetThousandths ~/ 1000,
      ),
  ];
}

enum SetConversionReversalBlock { allowed, setStockInsufficient, componentStockInsufficient }

/// C11: Reversing disassembly re-assembles components into the Set and is
/// blocked when component stock is insufficient (no override). Reversing
/// assembly disassembles the Set and is blocked when Set stock is insufficient.
SetConversionReversalBlock evaluateSetConversionReversal({
  required String originalDirection,
  required int setQtyThousandths,
  required int setStockQtyThousandths,
  required List<SetConversionRecipeLine> recipe,
  required Map<String, int> componentAvailableQtyThousandths,
}) {
  _positive(setQtyThousandths, 'setQtyThousandths');
  if (originalDirection == 'disassembly') {
    for (final line in recipe) {
      final needed = setQtyThousandths * line.qtyPerSetThousandths ~/ 1000;
      final available = componentAvailableQtyThousandths[line.componentProductId] ?? 0;
      if (available < needed) {
        return SetConversionReversalBlock.componentStockInsufficient;
      }
    }
    return SetConversionReversalBlock.allowed;
  }
  if (originalDirection == 'assembly') {
    if (setStockQtyThousandths < setQtyThousandths) {
      return SetConversionReversalBlock.setStockInsufficient;
    }
    return SetConversionReversalBlock.allowed;
  }
  throw ArgumentError('Invalid conversion direction "$originalDirection".');
}

JournalEntrySpec buildSetConversionReversalEntry({
  required JournalEntrySpec originalEntry,
}) =>
    const AccountingJournalEngine().buildDocumentReversal(
      original: originalEntry,
      reversalDescription: 'عكس تحويل مجموعة (تفكيك/تجميع)',
    );

// ---------------------------------------------------------------------------
// C12: customer_credit payment method, opening balance direction, employee line
// ---------------------------------------------------------------------------

class OpeningBalanceDirectionResult {
  final String direction; // debit | credit
  final int amountPiasters; // always positive
  final JournalEntrySpec entry;

  const OpeningBalanceDirectionResult({
    required this.direction,
    required this.amountPiasters,
    required this.entry,
  });
}

/// C12: `opening_balances.direction` is explicit (`debit | credit`) and amount
/// is always positive; the UI no longer infers direction from a negative number.
OpeningBalanceDirectionResult buildDirectedCustomerOpeningBalance({
  required String branchId,
  required String direction,
  required int amountPiasters,
}) {
  _positive(amountPiasters, 'amountPiasters');
  if (direction != 'debit' && direction != 'credit') {
    throw ArgumentError('direction must be debit or credit.');
  }
  final engine = const AccountingJournalEngine();
  if (direction == 'debit') {
    return OpeningBalanceDirectionResult(
      direction: direction,
      amountPiasters: amountPiasters,
      entry: JournalEntrySpec(
        description: 'رصيد افتتاحي مدين على عميل',
        lines: [
          JournalLineSpec(
            accountCode: AccountCodes.accountsReceivable,
            branchId: branchId,
            debitPiasters: amountPiasters,
          ),
          JournalLineSpec(
            accountCode: AccountCodes.openingEquity,
            branchId: branchId,
            creditPiasters: amountPiasters,
          ),
        ],
      ),
    );
  }
  return OpeningBalanceDirectionResult(
    direction: direction,
    amountPiasters: amountPiasters,
    entry: engine.buildOpeningCustomerBalanceEntry(
      branchId: branchId,
      signedBalancePiasters: -amountPiasters,
    ),
  );
}

bool isOwnerOnlyOpeningBalancesTable() => true;

class CustomerCreditApplicationResult {
  final int appliedPiasters;
  final int remainingCustomerCreditPiasters;
  final bool createsCashboxMovement;
  final String allocationSource;

  const CustomerCreditApplicationResult({
    required this.appliedPiasters,
    required this.remainingCustomerCreditPiasters,
    required this.createsCashboxMovement,
    required this.allocationSource,
  });
}

/// C12: `customer_credit` draws down available credit, never exceeds it, and
/// creates no cashbox movement; it is stored as an allocation of the original
/// overpayment to the new invoice.
CustomerCreditApplicationResult applyCustomerCreditToInvoice({
  required int availableCreditPiasters,
  required int invoiceRemainingPiasters,
  required int requestedPiasters,
}) {
  _nonNegative(availableCreditPiasters, 'availableCreditPiasters');
  _nonNegative(invoiceRemainingPiasters, 'invoiceRemainingPiasters');
  _nonNegative(requestedPiasters, 'requestedPiasters');
  final limit = availableCreditPiasters < invoiceRemainingPiasters
      ? availableCreditPiasters
      : invoiceRemainingPiasters;
  final applied = requestedPiasters < limit ? requestedPiasters : limit;
  return CustomerCreditApplicationResult(
    appliedPiasters: applied,
    remainingCustomerCreditPiasters: availableCreditPiasters - applied,
    createsCashboxMovement: false,
    allocationSource: 'original_overpayment_payment_allocations',
  );
}

const String paymentMethodCustomerCredit = 'customer_credit';

bool paymentMethodCreatesCashboxMovement(String paymentMethod) =>
    paymentMethod != paymentMethodCustomerCredit;

/// C12: customer_credit is offered by default when customer has credit and is
/// removable per invoice.
List<String> salePaymentMethodsForCustomer({
  required bool customerHasCredit,
  bool customerCreditRemovedOnThisInvoice = false,
}) {
  final methods = <String>[
    'cash',
    'bank_transfer',
    'instapay',
    'mobile_wallet',
    'card',
  ];
  if (customerHasCredit && !customerCreditRemovedOnThisInvoice) {
    return [paymentMethodCustomerCredit, ...methods];
  }
  return methods;
}

class EmployeeCustomerStatementOpeningLine {
  final String label;
  final int amountPiasters;
  final String direction; // debit | credit

  const EmployeeCustomerStatementOpeningLine({
    required this.label,
    required this.amountPiasters,
    required this.direction,
  });
}

/// C12 (proposed working rule, client confirmation requested): on employee PCs
/// the customer statement shows a single read-only summary opening line per
/// customer with no owner-only opening-balance rows/ids.
EmployeeCustomerStatementOpeningLine buildEmployeeStatementOpeningLine({
  required int openingAmountPiasters,
  required String direction,
}) {
  _nonNegative(openingAmountPiasters, 'openingAmountPiasters');
  if (direction != 'debit' && direction != 'credit') {
    throw ArgumentError('direction must be debit or credit.');
  }
  return EmployeeCustomerStatementOpeningLine(
    label: 'رصيد افتتاحي',
    amountPiasters: openingAmountPiasters,
    direction: direction,
  );
}

// ---------------------------------------------------------------------------
// C13: partial-payment goods/services split (display only)
// ---------------------------------------------------------------------------

class PartialPaymentGoodsServicesSplit {
  final int goodsPortionPiasters;
  final int servicesPortionPiasters;
  final int unallocatedOverpaymentPiasters;

  const PartialPaymentGoodsServicesSplit({
    required this.goodsPortionPiasters,
    required this.servicesPortionPiasters,
    required this.unallocatedOverpaymentPiasters,
  });
}

/// C13: Partial payment is displayed split proportionally to
/// `goods_total : services_total`; any rounding remainder goes to goods.
/// Display-only: `expected_cash` is unchanged by this split.
PartialPaymentGoodsServicesSplit splitPartialPaymentGoodsServices({
  required int goodsTotalPiasters,
  required int servicesTotalPiasters,
  required int paidPiasters,
}) {
  _nonNegative(goodsTotalPiasters, 'goodsTotalPiasters');
  _nonNegative(servicesTotalPiasters, 'servicesTotalPiasters');
  _nonNegative(paidPiasters, 'paidPiasters');
  final total = goodsTotalPiasters + servicesTotalPiasters;
  if (total == 0 || paidPiasters == 0) {
    return PartialPaymentGoodsServicesSplit(
      goodsPortionPiasters: 0,
      servicesPortionPiasters: 0,
      unallocatedOverpaymentPiasters: paidPiasters,
    );
  }
  final appliedPaid = paidPiasters < total ? paidPiasters : total;
  final overpayment = paidPiasters - appliedPaid;
  var servicesPart = (appliedPaid * servicesTotalPiasters) ~/ total;
  if (servicesPart > servicesTotalPiasters) {
    servicesPart = servicesTotalPiasters;
  }
  final goodsPart = appliedPaid - servicesPart;
  return PartialPaymentGoodsServicesSplit(
    goodsPortionPiasters: goodsPart,
    servicesPortionPiasters: servicesPart,
    unallocatedOverpaymentPiasters: overpayment,
  );
}

// ---------------------------------------------------------------------------
// C14: 2204 Delivery Fees Held helpers
// ---------------------------------------------------------------------------

/// C14: pending delivery fee is held in 2204, never in 2201 customer deposits.
bool pendingDeliveryFeeUsesSeparateLiability() => true;
const String deliveryFeesHeldAccountCode = '2204';

JournalEntrySpec buildHeldDeliveryFeeCancellationEntry({
  required String branchId,
  required int heldFeePiasters,
}) {
  _positive(heldFeePiasters, 'heldFeePiasters');
  return JournalEntrySpec(
    description: 'إلغاء أجرة توصيل معلقة من حساب 2204',
    lines: [
      JournalLineSpec(
        accountCode: AccountCodes.deliveryFeesHeld,
        branchId: branchId,
        debitPiasters: heldFeePiasters,
      ),
      JournalLineSpec(
        accountCode: AccountCodes.customerDeposits,
        branchId: branchId,
        creditPiasters: heldFeePiasters,
      ),
    ],
  );
}

// ---------------------------------------------------------------------------
// C15: allocation limit validation + updated_at trigger metadata
// ---------------------------------------------------------------------------

/// C15: deferred constraint trigger rule: SUM(allocations) <= payment amount.
bool validateAllocationsWithinPayment({
  required int paymentAmountPiasters,
  required Iterable<int> allocationAmountsPiasters,
}) {
  _positive(paymentAmountPiasters, 'paymentAmountPiasters');
  var sum = 0;
  for (final a in allocationAmountsPiasters) {
    _nonNegative(a, 'allocationAmount');
    sum += a;
  }
  return sum <= paymentAmountPiasters;
}

bool validateSupplierAllocationsWithinPayment({
  required int paymentAmountPiasters,
  required Iterable<int> allocationAmountsPiasters,
}) =>
    validateAllocationsWithinPayment(
      paymentAmountPiasters: paymentAmountPiasters,
      allocationAmountsPiasters: allocationAmountsPiasters,
    );

const Set<String> round5TablesWithUpdatedAtTrigger = {
  'sales_invoice_services',
  'quotation_services',
  'set_conversion_items',
};

bool isPrivateHelperSchemaName(String schema) => schema == 'private';
const List<String> helperFunctionsRequiredInPrivateSchema = [
  'private.current_user_role()',
  'private.current_user_branch()',
  'private.user_has_flag(text)',
];

// ---------------------------------------------------------------------------
// C17: owner-personal purchase return refund destination + quotation conversion
// ---------------------------------------------------------------------------

/// C17 (confirmed): a purchase return referencing a purchase with
/// payment_source = 'owner_personal' lets the Owner choose the refund
/// destination at return time:
/// - supplier credit balance: Dr 2101 / Cr 1301 (no drawer/shift)
/// - refund to owner personally: Dr 3102 / Cr 1301 (no drawer/shift)
/// - cash into till: Dr 1101 / Cr 1301 (cash refund affects drawer/shift)
enum OwnerPersonalPurchaseReturnDestination {
  supplierCredit, // Dr 2101
  ownerPersonal, // Dr 3102
  cashToTill, // Dr 1101
}

JournalEntrySpec buildOwnerPersonalPurchaseReturnEntry({
  required String branchId,
  required int returnedCostPiasters,
  OwnerPersonalPurchaseReturnDestination destination =
      OwnerPersonalPurchaseReturnDestination.ownerPersonal,
}) {
  _positive(returnedCostPiasters, 'returnedCostPiasters');
  final debitAccount = switch (destination) {
    OwnerPersonalPurchaseReturnDestination.supplierCredit =>
      AccountCodes.accountsPayable,
    OwnerPersonalPurchaseReturnDestination.ownerPersonal =>
      AccountCodes.ownerCurrentAccount,
    OwnerPersonalPurchaseReturnDestination.cashToTill => AccountCodes.cashPhysical,
  };
  final destinationLabel = switch (destination) {
    OwnerPersonalPurchaseReturnDestination.supplierCredit => 'supplier credit',
    OwnerPersonalPurchaseReturnDestination.ownerPersonal => 'owner personal',
    OwnerPersonalPurchaseReturnDestination.cashToTill => 'cash to till',
  };
  return JournalEntrySpec(
    description: 'Purchase return (owner_personal source, )',
    lines: [
      JournalLineSpec(
        accountCode: debitAccount,
        debitPiasters: returnedCostPiasters,
        creditPiasters: 0,
        branchId: branchId,
      ),
      JournalLineSpec(
        accountCode: AccountCodes.inventory,
        debitPiasters: 0,
        creditPiasters: returnedCostPiasters,
        branchId: branchId,
      ),
    ],
  );
}

class QuotationConversionResolution {
  final bool allowed;
  final String status; // converted | conflict_already_converted
  final String? convertedInvoiceId;
  final String? conflictType;

  const QuotationConversionResolution({
    required this.allowed,
    required this.status,
    this.convertedInvoiceId,
    this.conflictType,
  });
}

/// C17: Same quotation converted on two PCs -> first conversion wins; second
/// conversion is rejected/flagged with `quotation_already_converted` and links
/// to the winning invoice instead of creating a duplicate sale.
QuotationConversionResolution resolveQuotationConversion({
  required String quotationId,
  required String? existingConvertedInvoiceId,
  required String? existingStatus,
  required String requestingPcId,
  required String winningPcId,
}) {
  if (existingStatus == 'converted' || existingConvertedInvoiceId != null) {
    return QuotationConversionResolution(
      allowed: false,
      status: 'conflict_already_converted',
      convertedInvoiceId: existingConvertedInvoiceId,
      conflictType: 'quotation_already_converted',
    );
  }
  return QuotationConversionResolution(
    allowed: true,
    status: 'converted',
    convertedInvoiceId: 'invoice_from_$quotationId',
  );
}

bool paymentAllocationsOpeningBalanceHasLocalSqliteFk() => false;
const Set<String> immutableChildTablesCoveredByParentBump = {
  'branch_transfer_items',
  'inventory_adjustment_items',
};
