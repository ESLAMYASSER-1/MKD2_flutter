/// Pure-Dart domain models and rules introduced in the Phase 2 design reviews.
library;

import 'dart:math';

import 'accounting/accounting_journal_spec.dart';

/// Round 4 #6: Standard conflict types on `sync_conflicts` including rejected operations & clock skew.
class SyncConflictTypes {
  static const stockShortage = 'stock_shortage';
  static const creditLimit = 'credit_limit_exceeded';
  static const duplicateReturn = 'duplicate_return';
  static const duplicateReturnCashPaid = 'duplicate_return_cash_paid';
  static const unavailableTransfer = 'unavailable_transfer';
  static const deactivatedUser = 'deactivated_user';
  static const totalsMismatch = 'totals_mismatch';
  static const belowCost = 'below_cost';
  static const latePeriod = 'late_period';
  static const offlineShiftMerged = 'offline_shift_merged';
  static const shiftPostCloseOwnerCashout = 'shift_post_close_owner_cashout';
  static const timeUnverifiedRecords = 'time_unverified_records';
  static const rejectedOperation = 'rejected_operation';
  static const clockSkew = 'clock_skew';
  static const dependencyVoided = 'dependency_voided';
  static const quotationAlreadyConverted = 'quotation_already_converted';

  static const all = {
    stockShortage,
    creditLimit,
    duplicateReturn,
    duplicateReturnCashPaid,
    unavailableTransfer,
    deactivatedUser,
    totalsMismatch,
    belowCost,
    latePeriod,
    offlineShiftMerged,
    shiftPostCloseOwnerCashout,
    timeUnverifiedRecords,
    rejectedOperation,
    clockSkew,
    dependencyVoided,
    quotationAlreadyConverted,
  };
}

/// Rule 1: Line-scoped uniqueness key for stock_movements.
class StockMovementKey {
  final String clientTxUuid;
  final String documentLineId;
  final String productId;
  final String movementType;

  const StockMovementKey({
    required this.clientTxUuid,
    required this.documentLineId,
    required this.productId,
    required this.movementType,
  });

  @override
  bool operator ==(Object other) =>
      other is StockMovementKey &&
      other.clientTxUuid == clientTxUuid &&
      other.documentLineId == documentLineId &&
      other.productId == productId &&
      other.movementType == movementType;

  @override
  int get hashCode =>
      Object.hash(clientTxUuid, documentLineId, productId, movementType);
}

class StockMovementRecord {
  final String id;
  final StockMovementKey key;
  final String branchId;
  final int deltaQtyThousandths;

  const StockMovementRecord({
    required this.id,
    required this.key,
    required this.branchId,
    required this.deltaQtyThousandths,
  });
}

/// Rule 2: Strict sync table classification enforcing cost/WAC confidentiality.
enum SyncRoleScope { employee, purchaserEmployee, owner }

class SyncTableCatalog {
  static const allDevicesTables = <String>{
    'invoice_settings',
    'branches',
    'workstation_counters',
    'user_profiles',
    'products',
    'product_set_components',
    'branch_stock',
    'customers',
    'suppliers',
    'plumbers',
    'quotations',
    'quotation_items',
    'sales_invoices',
    'sales_invoice_items',
    'deliveries',
    'delivery_items',
    'sales_payments',
    'payment_allocations',
    'installment_schedules',
    'sales_returns',
    'sales_return_items',
    'branch_transfers',
    'branch_transfer_items',
    'inventory_adjustments',
    'inventory_adjustment_items',
    'cashbox_shifts',
    'cashbox_movements',
    'cashbox_transfers',
    'plumber_payouts',
    'driver_payouts',
    'expense_categories',
    'expenses',
    'archive_deletion_markers',
    'sales_invoice_services',
    'quotation_services',
    'set_conversions',
    'set_conversion_items',
  };

  /// Round 3 #1: Every incrementally pulled child/join table carries its own `sync_seq`
  /// and is pulled by a per-table cursor (in addition to all parent document tables).
  static const incrementalChildTablesWithOwnSyncSeq = <String>{
    'user_profiles',
    'branches',
    'expense_categories',
    'product_set_components',
    'sales_invoice_items',
    'delivery_items',
    'sales_return_items',
    'purchase_items',
    'quotation_items',
    'sales_invoice_services',
    'quotation_services',
    'set_conversion_items',
    'payment_allocations',
    'opening_balances',
  };

  static const purchaserOnlyTables = <String>{
    'product_costs',
    'purchases',
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'supplier_payments',
    'supplier_payment_allocations',
  };

  static const ownerOnlyCostAndFinanceTables = <String>{
    'branch_stock_costs',
    'sales_invoice_item_costs',
    'stock_movements',
    'stock_movement_costs',
    'inventory_adjustment_item_costs',
    'branch_transfer_item_costs',
    'sales_return_item_costs',
    'accounts',
    'accounting_periods',
    'fiscal_year_closings',
    'journal_entries',
    'journal_lines',
    'owner_withdrawals',
    'owner_reimbursements',
    'price_history',
    'set_conversion_item_costs',
    'opening_balances',
    'archive_logs',
    'sync_conflicts',
    'audit_log',
  };

  static Set<String> tablesForScope(SyncRoleScope scope) {
    switch (scope) {
      case SyncRoleScope.employee:
        return Set<String>.unmodifiable(allDevicesTables);
      case SyncRoleScope.purchaserEmployee:
        return Set<String>.unmodifiable({
          ...allDevicesTables,
          ...purchaserOnlyTables,
        });
      case SyncRoleScope.owner:
        return Set<String>.unmodifiable({
          ...allDevicesTables,
          ...purchaserOnlyTables,
          ...ownerOnlyCostAndFinanceTables,
        });
    }
  }
}

/// Round 3 #1: Pure-Dart model of the per-table `sync_seq` trigger behavior.
/// Each table row gets its own monotonically increasing `sync_seq` on insert/update.
/// A child update bumps that child row; if it changes parent summary fields the parent
/// row is updated too so the parent's `sync_seq` also advances. Clients keep one cursor
/// per table and pull rows with `syncSeq > cursor`.
class SyncTableRowRecord {
  final String tableName;
  final String id;
  final Map<String, Object?> fields;
  final int syncSeq;
  final int version;

  const SyncTableRowRecord({
    required this.tableName,
    required this.id,
    required this.fields,
    required this.syncSeq,
    required this.version,
  });
}

class SyncSeqRegistry {
  int _nextSeq;
  final Map<String, Map<String, SyncTableRowRecord>> _tables = {};

  SyncSeqRegistry({int startingSeq = 100}) : _nextSeq = startingSeq;

  int get currentSeq => _nextSeq;

  SyncTableRowRecord upsert({
    required String tableName,
    required String id,
    Map<String, Object?> fields = const {},
    bool bumpParent = false,
    String? parentTable,
    String? parentId,
    Map<String, Object?>? parentFields,
  }) {
    final own = _upsertOne(tableName: tableName, id: id, fields: fields);
    if (bumpParent) {
      if (parentTable == null || parentId == null) {
        throw ArgumentError('bumpParent requires parentTable and parentId.');
      }
      _upsertOne(
        tableName: parentTable,
        id: parentId,
        fields: parentFields ?? const {},
      );
    }
    return own;
  }

  SyncTableRowRecord _upsertOne({
    required String tableName,
    required String id,
    Map<String, Object?> fields = const {},
  }) {
    final table = _tables.putIfAbsent(tableName, () => {});
    final existing = table[id];
    _nextSeq++;
    final next = SyncTableRowRecord(
      tableName: tableName,
      id: id,
      fields: existing == null
          ? Map<String, Object?>.unmodifiable(fields)
          : Map<String, Object?>.unmodifiable({
              ...existing.fields,
              ...fields,
            }),
      syncSeq: _nextSeq,
      version: (existing?.version ?? 0) + 1,
    );
    table[id] = next;
    return next;
  }

  List<SyncTableRowRecord> pull({
    required String tableName,
    required int afterSyncSeq,
  }) {
    final rows = (_tables[tableName] ?? const <String, SyncTableRowRecord>{})
        .values
        .where((r) => r.syncSeq > afterSyncSeq)
        .toList()
      ..sort((a, b) => a.syncSeq.compareTo(b.syncSeq));
    return rows;
  }
}

/// Round 3 #2: Employees may create customers/plumbers; only the Owner edits protected fields.
bool canCreateCustomersOrPlumbers() => true;

bool canEditProtectedCustomerFields({required bool isOwner}) => isOwner;

/// Round 3 #2: Plumber/driver payouts require Owner or explicit `can_payout` (default off).
bool canPayout({required bool isOwner, required bool canPayout}) =>
    isOwner || canPayout;

class InvoiceLineOwnerReportInput {
  final String lineId;
  final String productId;
  final bool manualPriceOverride;
  final int? listUnitPricePiasters;
  final int unitPricePiasters;
  final int quantityThousandths;

  const InvoiceLineOwnerReportInput({
    required this.lineId,
    required this.productId,
    required this.manualPriceOverride,
    this.listUnitPricePiasters,
    required this.unitPricePiasters,
    required this.quantityThousandths,
  });
}

class InvoiceOwnerReportInput {
  final String invoiceId;
  final String employeeId;
  final int plumberCommissionPiasters;
  final List<InvoiceLineOwnerReportInput> lines;

  const InvoiceOwnerReportInput({
    required this.invoiceId,
    required this.employeeId,
    this.plumberCommissionPiasters = 0,
    this.lines = const [],
  });
}

class ManualPriceOverrideReportRow {
  final String invoiceId;
  final String employeeId;
  final String lineId;
  final String productId;
  final int listUnitPricePiasters;
  final int overriddenUnitPricePiasters;
  final int quantityThousandths;

  const ManualPriceOverrideReportRow({
    required this.invoiceId,
    required this.employeeId,
    required this.lineId,
    required this.productId,
    required this.listUnitPricePiasters,
    required this.overriddenUnitPricePiasters,
    required this.quantityThousandths,
  });
}

class DailyOwnerReportFlags {
  final int commissionThresholdPiasters;
  final List<String> highCommissionInvoiceIds;
  final List<ManualPriceOverrideReportRow> manualPriceOverrideLines;
  final bool exposesCostOrWac;

  const DailyOwnerReportFlags({
    required this.commissionThresholdPiasters,
    required this.highCommissionInvoiceIds,
    required this.manualPriceOverrideLines,
    this.exposesCostOrWac = false,
  });
}

/// Round 3 #2: Daily Owner report lists invoices above the configurable commission
/// threshold and every line with a manual price override (never exposes cost/WAC).
DailyOwnerReportFlags buildDailyOwnerReportFlags({
  required List<InvoiceOwnerReportInput> invoices,
  int commissionThresholdPiasters = 50000,
}) {
  if (commissionThresholdPiasters < 0) {
    throw ArgumentError('Commission threshold cannot be negative.');
  }
  final highCommission = <String>[];
  final overrides = <ManualPriceOverrideReportRow>[];
  for (final invoice in invoices) {
    if (invoice.plumberCommissionPiasters > commissionThresholdPiasters) {
      highCommission.add(invoice.invoiceId);
    }
    for (final line in invoice.lines) {
      if (line.manualPriceOverride) {
        overrides.add(ManualPriceOverrideReportRow(
          invoiceId: invoice.invoiceId,
          employeeId: invoice.employeeId,
          lineId: line.lineId,
          productId: line.productId,
          listUnitPricePiasters:
              line.listUnitPricePiasters ?? line.unitPricePiasters,
          overriddenUnitPricePiasters: line.unitPricePiasters,
          quantityThousandths: line.quantityThousandths,
        ));
      }
    }
  }
  return DailyOwnerReportFlags(
    commissionThresholdPiasters: commissionThresholdPiasters,
    highCommissionInvoiceIds: highCommission,
    manualPriceOverrideLines: overrides,
  );
}

/// Round 3 #3: Deposit reservation invariant helper over open deposit lines.
class DepositReservationLine {
  final String branchId;
  final String productId;
  final int quantityThousandths;
  final int deliveredQtyThousandths;
  final int cancelledQtyThousandths;
  final bool isOpenDepositLine;

  const DepositReservationLine({
    required this.branchId,
    required this.productId,
    required this.quantityThousandths,
    this.deliveredQtyThousandths = 0,
    this.cancelledQtyThousandths = 0,
    this.isOpenDepositLine = true,
  });

  int get remainingReservedQtyThousandths =>
      quantityThousandths - deliveredQtyThousandths - cancelledQtyThousandths;
}

int computeDepositReservedQty({
  required List<DepositReservationLine> lines,
  required String branchId,
  required String productId,
}) {
  return lines
      .where((l) =>
          l.isOpenDepositLine &&
          l.branchId == branchId &&
          l.productId == productId)
      .fold<int>(0, (sum, l) => sum + l.remainingReservedQtyThousandths);
}

bool isDepositReservationInvariantHeld({
  required int branchStockReservedQtyThousandths,
  required List<DepositReservationLine> lines,
  required String branchId,
  required String productId,
}) =>
    branchStockReservedQtyThousandths ==
    computeDepositReservedQty(
      lines: lines,
      branchId: branchId,
      productId: productId,
    );

/// Round 3 #3: Daily sync audit helper that includes the deposit reservation invariant
/// alongside `findDailyRecordCountMismatches`.
Map<String, (int booked, int derived)> findDepositReservationAuditMismatches({
  required Map<(String branchId, String productId), int> branchStockReservedQty,
  required List<DepositReservationLine> depositLines,
}) {
  final keys = <(String, String)>{
    ...branchStockReservedQty.keys,
    for (final l in depositLines)
      if (l.isOpenDepositLine) (l.branchId, l.productId),
  };
  final mismatches = <String, (int, int)>{};
  for (final key in keys) {
    final booked = branchStockReservedQty[key] ?? 0;
    final derived = computeDepositReservedQty(
      lines: depositLines,
      branchId: key.$1,
      productId: key.$2,
    );
    if (booked != derived) {
      mismatches['${key.$1}:${key.$2}'] = (booked, derived);
    }
  }
  return mismatches;
}

/// Rule 3: Per-line source branch on sales invoices.
class LineFulfillmentInput {
  final String lineId;
  final String productId;
  final String sourceBranchId;
  final int qtyThousandths;
  final int netLineRevenuePiasters;

  const LineFulfillmentInput({
    required this.lineId,
    required this.productId,
    required this.sourceBranchId,
    required this.qtyThousandths,
    required this.netLineRevenuePiasters,
  });
}

class MixedBranchInvoiceCogsResult {
  final Map<String, int> lineCogsPiasters;
  final int totalCogsPiasters;
  final Map<String, BranchInventoryState> updatedBranchStates;

  const MixedBranchInvoiceCogsResult({
    required this.lineCogsPiasters,
    required this.totalCogsPiasters,
    required this.updatedBranchStates,
  });
}

MixedBranchInvoiceCogsResult computeMixedBranchInvoiceCogs({
  required String invoicingBranchId,
  required List<LineFulfillmentInput> lines,
  required Map<(String branchId, String productId), BranchInventoryState>
      stockStates,
}) {
  final updated =
      Map<(String, String), BranchInventoryState>.from(stockStates);
  final lineCogs = <String, int>{};
  var totalCogs = 0;

  for (final line in lines) {
    final key = (line.sourceBranchId, line.productId);
    final srcState = updated[key] ??
        const BranchInventoryState(quantityThousandths: 0, wacPiasters: 0);
    // Exact source branch WAC used; invoicing branch WAC is untouched for cross-branch lines.
    final cost = roundHalfUpThousandths(line.qtyThousandths, srcState.wacPiasters);
    lineCogs[line.lineId] = cost;
    totalCogs += cost;
    updated[key] = BranchInventoryState(
      quantityThousandths: srcState.quantityThousandths - line.qtyThousandths,
      wacPiasters: srcState.wacPiasters,
    );
  }

  return MixedBranchInvoiceCogsResult(
    lineCogsPiasters: lineCogs,
    totalCogsPiasters: totalCogs,
    updatedBranchStates: {
      for (final entry in updated.entries)
        '${entry.key.$1}:${entry.key.$2}': entry.value,
    },
  );
}

/// Rule 4: Offline cashbox shift merging when two PCs open shifts offline.
enum ShiftStatus { open, closed, merged }

class CashboxShiftRecord {
  final String id;
  final String clientTxUuid;
  final String branchId;
  final String openedBy;
  final DateTime openedAt;
  final int openingCashPiasters;
  final ShiftStatus status;
  final String? mergedIntoShiftId;
  final int ownerCashoutTotalPiasters;

  /// Round 4 #12: cash owner reimbursements from the drawer (separate from
  /// owner withdrawals; included in expected_cash, never posted to 3201).
  final int ownerReimbursementTotalPiasters;
  final int? countedCashPiasters;
  final int? expectedCashPiasters;
  final int? differencePiasters;

  const CashboxShiftRecord({
    required this.id,
    required this.clientTxUuid,
    required this.branchId,
    required this.openedBy,
    required this.openedAt,
    required this.openingCashPiasters,
    required this.status,
    this.mergedIntoShiftId,
    this.ownerCashoutTotalPiasters = 0,
    this.ownerReimbursementTotalPiasters = 0,
    this.countedCashPiasters,
    this.expectedCashPiasters,
    this.differencePiasters,
  });

  CashboxShiftRecord copyWith({
    ShiftStatus? status,
    String? mergedIntoShiftId,
    int? ownerCashoutTotalPiasters,
    int? ownerReimbursementTotalPiasters,
    int? countedCashPiasters,
    int? expectedCashPiasters,
    int? differencePiasters,
  }) =>
      CashboxShiftRecord(
        id: id,
        clientTxUuid: clientTxUuid,
        branchId: branchId,
        openedBy: openedBy,
        openedAt: openedAt,
        openingCashPiasters: openingCashPiasters,
        status: status ?? this.status,
        mergedIntoShiftId: mergedIntoShiftId ?? this.mergedIntoShiftId,
        ownerCashoutTotalPiasters:
            ownerCashoutTotalPiasters ?? this.ownerCashoutTotalPiasters,
        ownerReimbursementTotalPiasters: ownerReimbursementTotalPiasters ??
            this.ownerReimbursementTotalPiasters,
        countedCashPiasters: countedCashPiasters ?? this.countedCashPiasters,
        expectedCashPiasters: expectedCashPiasters ?? this.expectedCashPiasters,
        differencePiasters: differencePiasters ?? this.differencePiasters,
      );
}

class EmployeeShiftSummary {
  final String shiftId;
  final int openingCashPiasters;
  final int nonConfidentialNetFlowPiasters;

  /// Single opaque aggregate of cash owner withdrawals + cash confidential salaries.
  /// Contains ZERO names, categories, or itemized lines.
  final int ownerCashoutTotalPiasters;
  final String ownerCashoutDisplayLabel;
  final int expectedCashPiasters;
  final int? countedCashPiasters;
  final int? differencePiasters;

  const EmployeeShiftSummary({
    required this.shiftId,
    required this.openingCashPiasters,
    required this.nonConfidentialNetFlowPiasters,
    required this.ownerCashoutTotalPiasters,
    this.ownerCashoutDisplayLabel = 'Owner cash-out',
    required this.expectedCashPiasters,
    this.countedCashPiasters,
    this.differencePiasters,
  });
}

class CashboxMovementRecord {
  final String id;
  final String branchId;
  final String shiftId;
  final String? originalLocalShiftId;
  final int amountPiasters;

  const CashboxMovementRecord({
    required this.id,
    required this.branchId,
    required this.shiftId,
    this.originalLocalShiftId,
    required this.amountPiasters,
  });
}

class OfflineShiftSyncResult {
  final CashboxShiftRecord canonicalShift;
  final CashboxShiftRecord storedShift;
  final bool wasMerged;
  final String? ownerAlertType;

  const OfflineShiftSyncResult({
    required this.canonicalShift,
    required this.storedShift,
    required this.wasMerged,
    this.ownerAlertType,
  });
}

class OfflineShiftCoordinator {
  final Map<String, CashboxShiftRecord> shiftsById = {};
  final List<CashboxMovementRecord> movements = [];
  final List<String> ownerAlerts = [];

  OfflineShiftSyncResult syncShiftOpen(CashboxShiftRecord incoming) {
    final existingIdempotent = shiftsById.values
        .where((s) => s.clientTxUuid == incoming.clientTxUuid)
        .firstOrNull;
    if (existingIdempotent != null) {
      final canonical = existingIdempotent.mergedIntoShiftId != null
          ? shiftsById[existingIdempotent.mergedIntoShiftId]!
          : existingIdempotent;
      return OfflineShiftSyncResult(
        canonicalShift: canonical,
        storedShift: existingIdempotent,
        wasMerged: existingIdempotent.status == ShiftStatus.merged,
      );
    }

    final activeOpen = shiftsById.values
        .where((s) => s.branchId == incoming.branchId && s.status == ShiftStatus.open)
        .firstOrNull;

    if (activeOpen == null) {
      final opened = CashboxShiftRecord(
        id: incoming.id,
        clientTxUuid: incoming.clientTxUuid,
        branchId: incoming.branchId,
        openedBy: incoming.openedBy,
        openedAt: incoming.openedAt,
        openingCashPiasters: incoming.openingCashPiasters,
        status: ShiftStatus.open,
      );
      shiftsById[opened.id] = opened;
      return OfflineShiftSyncResult(
        canonicalShift: opened,
        storedShift: opened,
        wasMerged: false,
      );
    }

    // Second offline shift merges into the first open shift. Transfer any
    // movements already recorded against the incoming shift to the canonical
    // shift so zero movements are lost.
    final merged = CashboxShiftRecord(
      id: incoming.id,
      clientTxUuid: incoming.clientTxUuid,
      branchId: incoming.branchId,
      openedBy: incoming.openedBy,
      openedAt: incoming.openedAt,
      openingCashPiasters: incoming.openingCashPiasters,
      status: ShiftStatus.merged,
      mergedIntoShiftId: activeOpen.id,
    );
    shiftsById[merged.id] = merged;
    for (var i = 0; i < movements.length; i++) {
      final m = movements[i];
      if (m.shiftId == incoming.id) {
        movements[i] = CashboxMovementRecord(
          id: m.id,
          branchId: m.branchId,
          shiftId: activeOpen.id,
          originalLocalShiftId: m.originalLocalShiftId ?? incoming.id,
          amountPiasters: m.amountPiasters,
        );
      }
    }
    ownerAlerts.add(
      'offline_shift_merged:branch=${incoming.branchId}:merged=${merged.id}:into=${activeOpen.id}',
    );

    return OfflineShiftSyncResult(
      canonicalShift: activeOpen,
      storedShift: merged,
      wasMerged: true,
      ownerAlertType: 'offline_shift_merged',
    );
  }

  void syncMovement(CashboxMovementRecord movement) {
    final shift = shiftsById[movement.shiftId];
    final targetShiftId =
        shift?.mergedIntoShiftId ?? movement.shiftId;
    movements.add(
      CashboxMovementRecord(
        id: movement.id,
        branchId: movement.branchId,
        shiftId: targetShiftId,
        originalLocalShiftId:
            targetShiftId != movement.shiftId ? movement.shiftId : null,
        amountPiasters: movement.amountPiasters,
      ),
    );
  }

  /// Round 3 #11: Records confidential cash salary or owner withdrawal against the branch shift.
  /// Employee PCs receive ONLY `ownerCashoutTotalPiasters` with zero names/categories/lines.
  /// If it arrives after shift close, recalculates expected cash & difference and alerts the Owner.
  void recordConfidentialOwnerCashout({
    required String shiftId,
    required int cashAmountPiasters,
  }) {
    final current = shiftsById[shiftId];
    if (current == null) {
      throw StateError('Unknown shift $shiftId');
    }
    final canonicalId = current.mergedIntoShiftId ?? current.id;
    final shift = shiftsById[canonicalId]!;
    final updatedCashout = shift.ownerCashoutTotalPiasters + cashAmountPiasters;

    if (shift.status == ShiftStatus.closed && shift.countedCashPiasters != null) {
      final nonConfFlow = _nonConfidentialFlow(shift.id);
      final newExpected = shift.openingCashPiasters +
          nonConfFlow -
          updatedCashout -
          shift.ownerReimbursementTotalPiasters;
      final newDiff = shift.countedCashPiasters! - newExpected;
      shiftsById[shift.id] = shift.copyWith(
        ownerCashoutTotalPiasters: updatedCashout,
        expectedCashPiasters: newExpected,
        differencePiasters: newDiff,
      );
      ownerAlerts.add(
        'post_close_owner_cashout_recalculated:shift=${shift.id}:cashout=$updatedCashout:diff=$newDiff',
      );
    } else {
      shiftsById[shift.id] =
          shift.copyWith(ownerCashoutTotalPiasters: updatedCashout);
    }
  }

  /// Round 3 #12: Owner cash-out attaches to the branch's open shift at entry time;
  /// if no shift is open, the entry is blocked with "open a shift first".
  String recordOwnerCashoutForBranch({
    required String branchId,
    required int cashAmountPiasters,
  }) {
    final openShift = shiftsById.values
        .where((s) =>
            s.branchId == branchId && s.status == ShiftStatus.open)
        .firstOrNull;
    if (openShift == null) {
      throw StateError('open a shift first');
    }
    recordConfidentialOwnerCashout(
      shiftId: openShift.id,
      cashAmountPiasters: cashAmountPiasters,
    );
    return openShift.id;
  }

  /// Round 4 #12: Records a cash owner reimbursement (`Dr 3102 / Cr 1101`),
  /// separate from owner withdrawals (`3201`). Included in opaque
  /// `owner_reimbursement_total_piasters` used for expected_cash.
  void recordConfidentialOwnerReimbursement({
    required String shiftId,
    required int cashAmountPiasters,
  }) {
    final current = shiftsById[shiftId];
    if (current == null) {
      throw StateError('Unknown shift $shiftId');
    }
    final canonicalId = current.mergedIntoShiftId ?? current.id;
    final shift = shiftsById[canonicalId]!;
    final updatedReimbursement =
        shift.ownerReimbursementTotalPiasters + cashAmountPiasters;

    if (shift.status == ShiftStatus.closed && shift.countedCashPiasters != null) {
      final nonConfFlow = _nonConfidentialFlow(shift.id);
      final newExpected = shift.openingCashPiasters +
          nonConfFlow -
          shift.ownerCashoutTotalPiasters -
          updatedReimbursement;
      final newDiff = shift.countedCashPiasters! - newExpected;
      shiftsById[shift.id] = shift.copyWith(
        ownerReimbursementTotalPiasters: updatedReimbursement,
        expectedCashPiasters: newExpected,
        differencePiasters: newDiff,
      );
      ownerAlerts.add(
        'post_close_owner_reimbursement_recalculated:shift=${shift.id}:reimbursement=$updatedReimbursement:diff=$newDiff',
      );
    } else {
      shiftsById[shift.id] = shift.copyWith(
        ownerReimbursementTotalPiasters: updatedReimbursement,
      );
    }
  }

  /// Round 4 #12: Cash owner reimbursement attaches to the branch's open shift
  /// at entry time (owner-only; blocked with "open a shift first" when none).
  String recordOwnerReimbursementForBranch({
    required String branchId,
    required int cashAmountPiasters,
  }) {
    final openShift = shiftsById.values
        .where((s) =>
            s.branchId == branchId && s.status == ShiftStatus.open)
        .firstOrNull;
    if (openShift == null) {
      throw StateError('open a shift first');
    }
    recordConfidentialOwnerReimbursement(
      shiftId: openShift.id,
      cashAmountPiasters: cashAmountPiasters,
    );
    return openShift.id;
  }

  CashboxShiftRecord closeShift({
    required String shiftId,
    required int countedCashPiasters,
  }) {
    final shift = shiftsById[shiftId]!;
    final nonConfFlow = _nonConfidentialFlow(shiftId);
    final expected = shift.openingCashPiasters +
        nonConfFlow -
        shift.ownerCashoutTotalPiasters -
        shift.ownerReimbursementTotalPiasters;
    final closed = shift.copyWith(
      status: ShiftStatus.closed,
      countedCashPiasters: countedCashPiasters,
      expectedCashPiasters: expected,
      differencePiasters: countedCashPiasters - expected,
    );
    shiftsById[shiftId] = closed;
    return closed;
  }

  EmployeeShiftSummary employeeViewForShift(String shiftId) {
    final shift = shiftsById[shiftId]!;
    final nonConfFlow = _nonConfidentialFlow(shiftId);
    // Round 4 #12: owner reimbursements are included in expected_cash and
    // exposed to employees only inside the single opaque "Owner cash-out"
    // aggregate (never as a separate itemized line).
    final opaqueOwnerOutflow = shift.ownerCashoutTotalPiasters +
        shift.ownerReimbursementTotalPiasters;
    final expected =
        shift.openingCashPiasters + nonConfFlow - opaqueOwnerOutflow;
    return EmployeeShiftSummary(
      shiftId: shift.id,
      openingCashPiasters: shift.openingCashPiasters,
      nonConfidentialNetFlowPiasters: nonConfFlow,
      ownerCashoutTotalPiasters: opaqueOwnerOutflow,
      expectedCashPiasters: shift.expectedCashPiasters ?? expected,
      countedCashPiasters: shift.countedCashPiasters,
      differencePiasters: shift.differencePiasters,
    );
  }

  int _nonConfidentialFlow(String shiftId) => movements
      .where((m) => m.shiftId == shiftId)
      .fold<int>(0, (sum, m) => sum + m.amountPiasters);
}

/// Rules 6 & 7: Per-line warranty starting on the first delivery date + delivery records.
class InvoiceLineWarrantyState {
  final String lineId;
  final String productId;
  final int orderedQtyThousandths;
  final int deliveredQtyThousandths;
  final int cancelledQtyThousandths;
  final int warrantyMonths;
  final DateTime? warrantyStartDate;
  final DateTime? warrantyEndDate;

  const InvoiceLineWarrantyState({
    required this.lineId,
    required this.productId,
    required this.orderedQtyThousandths,
    this.deliveredQtyThousandths = 0,
    this.cancelledQtyThousandths = 0,
    required this.warrantyMonths,
    this.warrantyStartDate,
    this.warrantyEndDate,
  });

  int get remainingReservedQtyThousandths =>
      orderedQtyThousandths - deliveredQtyThousandths - cancelledQtyThousandths;
}

class DeliveryLineInput {
  final String invoiceItemId;
  final String productId;
  final int qtyThousandths;

  const DeliveryLineInput({
    required this.invoiceItemId,
    required this.productId,
    required this.qtyThousandths,
  });
}

class DeliveryDocumentRecord {
  final String id;
  final String invoiceId;
  final String branchId;
  final String employeeId;
  final DateTime deliveryDate;
  final List<DeliveryLineInput> lines;

  const DeliveryDocumentRecord({
    required this.id,
    required this.invoiceId,
    required this.branchId,
    required this.employeeId,
    required this.deliveryDate,
    required this.lines,
  });
}

DateTime addCalendarMonths(DateTime date, int months) {
  final totalMonths = (date.year * 12 + (date.month - 1)) + months;
  final targetYear = totalMonths ~/ 12;
  final targetMonth = (totalMonths % 12) + 1;
  final daysInTargetMonth = DateTime.utc(targetYear, targetMonth + 1, 0).day;
  final clampedDay = date.day <= daysInTargetMonth ? date.day : daysInTargetMonth;
  return DateTime.utc(targetYear, targetMonth, clampedDay);
}

Map<String, InvoiceLineWarrantyState> applyDeliveryToInvoiceLines({
  required Map<String, InvoiceLineWarrantyState> currentLines,
  required DeliveryDocumentRecord delivery,
}) {
  final next = Map<String, InvoiceLineWarrantyState>.from(currentLines);
  final deliveryDay = DateTime.utc(
    delivery.deliveryDate.year,
    delivery.deliveryDate.month,
    delivery.deliveryDate.day,
  );

  for (final dLine in delivery.lines) {
    final existing = next[dLine.invoiceItemId];
    if (existing == null) {
      throw StateError('Unknown invoice item ${dLine.invoiceItemId}');
    }
    final newDelivered = existing.deliveredQtyThousandths + dLine.qtyThousandths;
    if (newDelivered + existing.cancelledQtyThousandths >
        existing.orderedQtyThousandths) {
      throw StateError(
        'Delivered + cancelled quantity exceeds ordered quantity for ${existing.lineId}',
      );
    }

    // Warranty starts on the FIRST delivery date of that line and never resets on later partial deliveries.
    final start = existing.warrantyStartDate ??
        (existing.warrantyMonths > 0 ? deliveryDay : null);
    final end = existing.warrantyEndDate ??
        (existing.warrantyMonths > 0 && start != null
            ? addCalendarMonths(start, existing.warrantyMonths)
            : null);

    next[dLine.invoiceItemId] = InvoiceLineWarrantyState(
      lineId: existing.lineId,
      productId: existing.productId,
      orderedQtyThousandths: existing.orderedQtyThousandths,
      deliveredQtyThousandths: newDelivered,
      cancelledQtyThousandths: existing.cancelledQtyThousandths,
      warrantyMonths: existing.warrantyMonths,
      warrantyStartDate: start,
      warrantyEndDate: end,
    );
  }
  return next;
}

/// Round 3 #3: Cancels undelivered deposit quantities into `sales_invoice_items.cancelled_qty`
/// and returns the quantities released back from `branch_stock.reserved_qty`.
class DepositLineCancellationResult {
  final Map<String, InvoiceLineWarrantyState> updatedLines;
  final int releasedReservedQtyThousandths;

  const DepositLineCancellationResult({
    required this.updatedLines,
    required this.releasedReservedQtyThousandths,
  });
}

DepositLineCancellationResult cancelUndeliveredDepositLines({
  required Map<String, InvoiceLineWarrantyState> currentLines,
  required Map<String, int> cancelledQtyByInvoiceItemId,
}) {
  final next = Map<String, InvoiceLineWarrantyState>.from(currentLines);
  var released = 0;
  for (final entry in cancelledQtyByInvoiceItemId.entries) {
    final existing = next[entry.key];
    if (existing == null) {
      throw StateError('Unknown invoice item ${entry.key}');
    }
    final cancelQty = entry.value;
    if (cancelQty < 0) {
      throw ArgumentError('Cancelled quantity cannot be negative.');
    }
    if (cancelQty > existing.remainingReservedQtyThousandths) {
      throw StateError(
        'Cannot cancel $cancelQty; only ${existing.remainingReservedQtyThousandths} undelivered quantity remains for ${existing.lineId}.',
      );
    }
    released += cancelQty;
    next[entry.key] = InvoiceLineWarrantyState(
      lineId: existing.lineId,
      productId: existing.productId,
      orderedQtyThousandths: existing.orderedQtyThousandths,
      deliveredQtyThousandths: existing.deliveredQtyThousandths,
      cancelledQtyThousandths: existing.cancelledQtyThousandths + cancelQty,
      warrantyMonths: existing.warrantyMonths,
      warrantyStartDate: existing.warrantyStartDate,
      warrantyEndDate: existing.warrantyEndDate,
    );
  }
  return DepositLineCancellationResult(
    updatedLines: next,
    releasedReservedQtyThousandths: released,
  );
}

/// Round 3 #8: An immediate standard sale with a driver starts per-line warranty on the
/// SALE date (not on transport completion and not on a later delivery record).
Map<String, InvoiceLineWarrantyState> initializeImmediateSaleWarranty({
  required Map<String, InvoiceLineWarrantyState> currentLines,
  required DateTime saleDateUtc,
  required bool hasDriver,
}) {
  if (!hasDriver) return Map<String, InvoiceLineWarrantyState>.from(currentLines);
  final saleDay = DateTime.utc(saleDateUtc.year, saleDateUtc.month, saleDateUtc.day);
  final next = <String, InvoiceLineWarrantyState>{};
  for (final entry in currentLines.entries) {
    final l = entry.value;
    final start = l.warrantyStartDate ??
        (l.warrantyMonths > 0 ? saleDay : null);
    final end = l.warrantyEndDate ??
        (l.warrantyMonths > 0 && start != null
            ? addCalendarMonths(start, l.warrantyMonths)
            : null);
    next[entry.key] = InvoiceLineWarrantyState(
      lineId: l.lineId,
      productId: l.productId,
      orderedQtyThousandths: l.orderedQtyThousandths,
      deliveredQtyThousandths: l.deliveredQtyThousandths,
      cancelledQtyThousandths: l.cancelledQtyThousandths,
      warrantyMonths: l.warrantyMonths,
      warrantyStartDate: start,
      warrantyEndDate: end,
    );
  }
  return next;
}

/// Part 4 Rule 1: Non-blocking outbox queue (quarantines rejected ops, holds dependents, keeps pushing independents).
enum OutboxStatus {
  pending,
  synced,
  rejectedReview,
  heldDependency,
  voidedDependency,
}

enum PushAttemptOutcome { committed, transientError, permanentRejection }

class OutboxEntry {
  final String id;
  final String clientTxUuid;
  final String? dependsOnTxUuid;
  final String eventType;
  final OutboxStatus status;
  final int retryCount;
  final String? errorReason;

  const OutboxEntry({
    required this.id,
    required this.clientTxUuid,
    this.dependsOnTxUuid,
    required this.eventType,
    this.status = OutboxStatus.pending,
    this.retryCount = 0,
    this.errorReason,
  });

  OutboxEntry copyWith({
    OutboxStatus? status,
    int? retryCount,
    String? errorReason,
  }) =>
      OutboxEntry(
        id: id,
        clientTxUuid: clientTxUuid,
        dependsOnTxUuid: dependsOnTxUuid,
        eventType: eventType,
        status: status ?? this.status,
        retryCount: retryCount ?? this.retryCount,
        errorReason: errorReason ?? this.errorReason,
      );
}

class OutboxProcessReport {
  final List<OutboxEntry> entries;
  final List<String> ownerReviewListTxUuids;
  final int syncedCount;

  const OutboxProcessReport({
    required this.entries,
    required this.ownerReviewListTxUuids,
    required this.syncedCount,
  });
}

OutboxProcessReport processOutboxQueue({
  required List<OutboxEntry> queue,
  required PushAttemptOutcome Function(OutboxEntry entry) pushFn,
}) {
  final updated = List<OutboxEntry>.from(queue);
  final blockedOrHeldTxUuids = <String>{
    for (final e in updated)
      if (e.status == OutboxStatus.rejectedReview ||
          e.status == OutboxStatus.heldDependency)
        e.clientTxUuid,
  };
  final ownerReview = <String>[];
  var synced = 0;

  for (var i = 0; i < updated.length; i++) {
    final entry = updated[i];
    if (entry.status != OutboxStatus.pending) continue;

    if (entry.dependsOnTxUuid != null &&
        blockedOrHeldTxUuids.contains(entry.dependsOnTxUuid)) {
      updated[i] = entry.copyWith(status: OutboxStatus.heldDependency);
      blockedOrHeldTxUuids.add(entry.clientTxUuid);
      continue;
    }

    final outcome = pushFn(entry);
    switch (outcome) {
      case PushAttemptOutcome.committed:
        updated[i] = entry.copyWith(status: OutboxStatus.synced);
        synced++;
      case PushAttemptOutcome.transientError:
        updated[i] = entry.copyWith(
          status: OutboxStatus.pending,
          retryCount: entry.retryCount + 1,
        );
      case PushAttemptOutcome.permanentRejection:
        updated[i] = entry.copyWith(
          status: OutboxStatus.rejectedReview,
          errorReason: 'server_rejected',
        );
        blockedOrHeldTxUuids.add(entry.clientTxUuid);
        ownerReview.add(entry.clientTxUuid);
    }
  }

  return OutboxProcessReport(
    entries: updated,
    ownerReviewListTxUuids: ownerReview,
    syncedCount: synced,
  );
}

/// Round 3 #12: When the Owner voids a rejected dependency, every held dependent
/// (directly or transitively) becomes `voided_dependency` and is never auto-pushed.
/// A `dependency_voided` conflict is recorded for audit; physical stock deltas stay
/// unconfirmed and are surfaced for Owner reconciliation (never silently dropped).
class DependencyVoidResult {
  final List<OutboxEntry> entries;
  final String conflictType;
  final List<String> voidedTxUuids;
  final bool retainPhysicalStockDeltasForReconciliation;

  const DependencyVoidResult({
    required this.entries,
    required this.conflictType,
    required this.voidedTxUuids,
    required this.retainPhysicalStockDeltasForReconciliation,
  });
}

DependencyVoidResult voidRejectedDependency({
  required List<OutboxEntry> queue,
  required String rejectedTxUuid,
}) {
  final updated = List<OutboxEntry>.from(queue);
  final blockedTxUuids = <String>{rejectedTxUuid};
  final voided = <String>[];
  var changed = true;
  while (changed) {
    changed = false;
    for (var i = 0; i < updated.length; i++) {
      final entry = updated[i];
      if (entry.status == OutboxStatus.heldDependency &&
          entry.dependsOnTxUuid != null &&
          blockedTxUuids.contains(entry.dependsOnTxUuid)) {
        updated[i] = entry.copyWith(
          status: OutboxStatus.voidedDependency,
          errorReason: 'dependency_voided',
        );
        blockedTxUuids.add(entry.clientTxUuid);
        voided.add(entry.clientTxUuid);
        changed = true;
      }
    }
  }
  return DependencyVoidResult(
    entries: updated,
    conflictType: SyncConflictTypes.dependencyVoided,
    voidedTxUuids: voided,
    retainPhysicalStockDeltasForReconciliation: true,
  );
}

/// Blocker 2: Commit-serialized sync_seq assignment (on both INSERT and UPDATE).
/// Prevents T1/T2 interleaving from exposing a higher sync_seq before an earlier tx commits.
class SyncRowRecord {
  final String id;
  final String payload;
  final int syncSeq;
  final int version;

  const SyncRowRecord({
    required this.id,
    required this.payload,
    required this.syncSeq,
    required this.version,
  });
}

class PendingWriteTx {
  final String txId;
  final String rowId;
  final String payload;
  final bool isUpdate;

  const PendingWriteTx({
    required this.txId,
    required this.rowId,
    required this.payload,
    required this.isUpdate,
  });
}

class CommitSerializedSyncStore {
  int _nextSeq = 100;
  final Map<String, SyncRowRecord> _committed = {};

  /// Round 3 #3: Every write RPC acquires `pg_advisory_xact_lock('global_sync_seq')` at the
  /// very START of the RPC BEFORE acquiring row locks (`FOR UPDATE`), eliminating AB-BA deadlocks
  /// while guaranteeing commit_order == sync_seq order.
  final List<String> lockAcquisitionTrace = [];
  bool _advisoryLockHeld = false;
  final Set<String> _rowLocksHeld = {};

  SyncRowRecord commitWrite(PendingWriteTx tx, {List<String> rowKeys = const []}) {
    // Step 1: Global advisory lock MUST precede any row lock.
    if (_rowLocksHeld.isNotEmpty) {
      throw StateError('AB-BA deadlock hazard: row lock held before advisory lock');
    }
    _advisoryLockHeld = true;
    lockAcquisitionTrace.add('${tx.txId}:acquire_advisory_lock');
    try {
      for (final key in rowKeys) {
        if (!_advisoryLockHeld) {
          throw StateError('Row lock attempted without global advisory lock');
        }
        _rowLocksHeld.add(key);
        lockAcquisitionTrace.add('${tx.txId}:row_lock:$key');
      }
      final existing = _committed[tx.rowId];
      if (tx.isUpdate && existing == null) {
        throw StateError('Cannot update missing row ${tx.rowId}');
      }
      _nextSeq++;
      final record = SyncRowRecord(
        id: tx.rowId,
        payload: tx.payload,
        syncSeq: _nextSeq,
        version: (existing?.version ?? 0) + 1,
      );
      _committed[tx.rowId] = record;
      lockAcquisitionTrace.add('${tx.txId}:commit_seq:${record.syncSeq}');
      return record;
    } finally {
      _rowLocksHeld.clear();
      _advisoryLockHeld = false;
    }
  }

  List<SyncRowRecord> pullAfter(int cursor) {
    final rows = _committed.values.where((r) => r.syncSeq > cursor).toList()
      ..sort((a, b) => a.syncSeq.compareTo(b.syncSeq));
    return rows;
  }
}

Map<String, (int local, int server)> findDailyRecordCountMismatches({
  required Map<String, int> localCounts,
  required Map<String, int> serverCounts,
}) {
  final mismatches = <String, (int, int)>{};
  final allTables = {...localCounts.keys, ...serverCounts.keys};
  for (final table in allTables) {
    final l = localCounts[table] ?? 0;
    final s = serverCounts[table] ?? 0;
    if (l != s) {
      mismatches[table] = (l, s);
    }
  }
  return mismatches;
}

/// Blocker 5: Restore recreates auth accounts with same UUID, email, and temp password.
class UserProfileBackupRecord {
  final String id;
  final String email;
  final String fullName;
  final String role;
  final String branchId;
  final bool isActive;

  const UserProfileBackupRecord({
    required this.id,
    required this.email,
    required this.fullName,
    required this.role,
    required this.branchId,
    required this.isActive,
  });
}

class RestoredAuthAccount {
  final String id;
  final String email;
  final String tempPassword;
  final bool mustChangePassword;

  const RestoredAuthAccount({
    required this.id,
    required this.email,
    required this.tempPassword,
    this.mustChangePassword = true,
  });
}

class EmptyProjectAuthStore {
  final Map<String, RestoredAuthAccount> accountsById = {};
  final Map<String, String> idByEmail = {};

  void restoreUsersFromBackup(
    List<UserProfileBackupRecord> profiles, {
    required String Function(UserProfileBackupRecord profile) tempPasswordGen,
  }) {
    for (final p in profiles) {
      if (p.email.trim().isEmpty) {
        throw StateError('Missing email for user ${p.id}');
      }
      final tempPass = tempPasswordGen(p);
      accountsById[p.id] = RestoredAuthAccount(
        id: p.id,
        email: p.email,
        tempPassword: tempPass,
      );
      idByEmail[p.email] = p.id;
    }
  }

  String? signIn(String email, String password) {
    final uid = idByEmail[email];
    if (uid == null) return null;
    final acc = accountsById[uid];
    if (acc == null || acc.tempPassword != password) return null;
    return acc.id;
  }
}

/// Blocker 6, Round 3 #4 & Security 17: Role-aware pull filtering.
/// Owner gets everything; Employee gets last 2 years + any invoice regardless of age matching
/// real schema columns: remainingPiasters > 0 (after later payments), status IN ('pending_delivery','partially_delivered'),
/// or unpaid installment_schedules (status IN ('pending','partial')).
class SyncSalesDocMeta {
  final String id;
  final DateTime serverCreatedAtUtc;
  final String status;
  final int remainingPiasters;
  final bool hasUnpaidInstallments;

  /// Explicit open-document override used by some tests/rules (e.g., open deposit
  /// even when local summary fields were not changed). When null, open state is
  /// derived from the real schema columns below.
  final bool? isOpen;

  const SyncSalesDocMeta({
    required this.id,
    required this.serverCreatedAtUtc,
    this.status = 'posted',
    this.remainingPiasters = 0,
    this.hasUnpaidInstallments = false,
    this.isOpen,
  });

  bool get isRequiredOpenPullDoc =>
      isOpen ??
      (remainingPiasters > 0 ||
          status == 'pending_delivery' ||
          status == 'partially_delivered' ||
          hasUnpaidInstallments);
}

List<SyncSalesDocMeta> filterSalesDocsForPull({
  required List<SyncSalesDocMeta> serverDocs,
  required SyncRoleScope scope,
  required DateTime nowUtc,
}) {
  if (scope == SyncRoleScope.owner) {
    return List<SyncSalesDocMeta>.from(serverDocs); // Owner holds everything on server.
  }
  // Clamp to last day of month so Feb 29 -> Feb 28 in non-leap years.
  final cutoffYear = nowUtc.year - 2;
  final cutoffMonth = nowUtc.month;
  final cutoffDay = DateTime.utc(cutoffYear, cutoffMonth + 1, 0).day;
  final twoYearsAgo = DateTime.utc(cutoffYear, cutoffMonth, cutoffDay);
  return serverDocs
      .where(
        (d) =>
            !d.serverCreatedAtUtc.isBefore(twoYearsAgo) ||
            d.isRequiredOpenPullDoc,
      )
      .toList();
}

/// Round 3 #12: Pull rule for `sales_payments` with no invoice (`invoice_id IS NULL`).
/// Employees pull an orphan payment when it is within the 2-year cutoff OR the customer
/// has a non-zero balance / an open invoice in their pull scope; Owner pulls all.
class SyncPaymentDocMeta {
  final String id;
  final DateTime serverCreatedAtUtc;
  final String? invoiceId;
  final bool customerHasNonZeroBalanceOrOpenInvoice;

  const SyncPaymentDocMeta({
    required this.id,
    required this.serverCreatedAtUtc,
    this.invoiceId,
    this.customerHasNonZeroBalanceOrOpenInvoice = false,
  });
}

List<SyncPaymentDocMeta> filterPaymentsForPull({
  required List<SyncPaymentDocMeta> serverPayments,
  required SyncRoleScope scope,
  required DateTime nowUtc,
}) {
  if (scope == SyncRoleScope.owner) {
    return List<SyncPaymentDocMeta>.from(serverPayments);
  }
  // Clamp to last day of month so Feb 29 -> Feb 28 in non-leap years.
  final cutoffYear = nowUtc.year - 2;
  final cutoffMonth = nowUtc.month;
  final cutoffDay = DateTime.utc(cutoffYear, cutoffMonth + 1, 0).day;
  final twoYearsAgo = DateTime.utc(cutoffYear, cutoffMonth, cutoffDay);
  return serverPayments
      .where(
        (p) =>
            !p.serverCreatedAtUtc.isBefore(twoYearsAgo) ||
            p.customerHasNonZeroBalanceOrOpenInvoice,
      )
      .toList();
}

/// Round 3 #12: A quotation converts on the CLIENT at current local catalog prices
/// (never locked quote prices) and is sent as a normal `sync_sale` invoice.
class QuotationConversionLineInput {
  final String productId;
  final int quantityThousandths;
  final int quotedUnitPricePiasters;

  const QuotationConversionLineInput({
    required this.productId,
    required this.quantityThousandths,
    required this.quotedUnitPricePiasters,
  });
}

class QuotationConversionLineResult {
  final String productId;
  final int quantityThousandths;
  final int quotedUnitPricePiasters;
  final int currentLocalUnitPricePiasters;
  final int lineTotalPiasters;

  const QuotationConversionLineResult({
    required this.productId,
    required this.quantityThousandths,
    required this.quotedUnitPricePiasters,
    required this.currentLocalUnitPricePiasters,
    required this.lineTotalPiasters,
  });
}

class QuotationConversionResult {
  final String quotationId;
  final String eventType;
  final bool convertedOnClient;
  final List<QuotationConversionLineResult> lines;
  final int subtotalPiasters;

  const QuotationConversionResult({
    required this.quotationId,
    required this.eventType,
    required this.convertedOnClient,
    required this.lines,
    required this.subtotalPiasters,
  });
}

QuotationConversionResult convertQuotationAtCurrentPrices({
  required String quotationId,
  required List<QuotationConversionLineInput> lines,
  required Map<String, int> currentLocalUnitPricesByProductId,
}) {
  final converted = <QuotationConversionLineResult>[];
  var subtotal = 0;
  for (final line in lines) {
    final currentPrice = currentLocalUnitPricesByProductId[line.productId];
    if (currentPrice == null) {
      throw StateError(
        'No current local catalog price for product ${line.productId}.',
      );
    }
    final lineTotal =
        roundHalfUpThousandths(line.quantityThousandths, currentPrice);
    subtotal += lineTotal;
    converted.add(QuotationConversionLineResult(
      productId: line.productId,
      quantityThousandths: line.quantityThousandths,
      quotedUnitPricePiasters: line.quotedUnitPricePiasters,
      currentLocalUnitPricePiasters: currentPrice,
      lineTotalPiasters: lineTotal,
    ));
  }
  return QuotationConversionResult(
    quotationId: quotationId,
    eventType: 'sync_sale',
    convertedOnClient: true,
    lines: converted,
    subtotalPiasters: subtotal,
  );
}

/// Round 3 #6: Local SQLite key policy — random 256-bit key generated at install,
/// protected by Windows DPAPI (CurrentUser), never in config/code/server/backups.
class LocalDbKeyPolicy {
  static const int keyLengthBytes = 32; // 256-bit
  static const String protection = 'windows_dpapi_current_user';
  /// Round 5 C3: DPAPI blob lives in a protected file outside the encrypted DB.
  static const String blobFileName = 'local_db_key_dpapi_blob';
  static const String storageField =
      'protected_local_app_file:local_db_key_dpapi_blob';
  static const String blobStorageKind =
      'protected_file_outside_encrypted_db_current_user_scope';
  static const bool blobStoredInsideEncryptedDb = false;
  static const bool everStoredInConfigCodeLogsOrBackupManifest = false;
  static const String profileLostBehavior =
      'local_db_unrecoverable_reinstall_sign_in_restore_from_owner_backup_with_recovery_passphrase';
  static const List<String> clockAndSessionFieldsKeptInEncryptedDb = [
    'last_known_utc_at',
    'monotonic_checkpoint_utc_at',
    'is_time_unverified_mode',
    'unverified_app_usage_ms',
    'last_online_verified_at',
    'workstation_code',
    'local_schema_version',
    'last_backup_at',
  ];
}

List<int> generateLocalDbKeyBytes({Random? random}) {
  final rng = random ?? Random.secure();
  return List<int>.generate(LocalDbKeyPolicy.keyLengthBytes, (_) => rng.nextInt(256));
}

class ExpenseSyncRow {
  final String id;
  final bool isConfidentialToOwner;
  final int amountPiasters;

  const ExpenseSyncRow({
    required this.id,
    required this.isConfidentialToOwner,
    required this.amountPiasters,
  });
}

class CashMovementSyncRow {
  final String id;
  final String sourceType;
  final int amountPiasters;

  const CashMovementSyncRow({
    required this.id,
    required this.sourceType,
    required this.amountPiasters,
  });
}

List<ExpenseSyncRow> filterExpensesForRole({
  required List<ExpenseSyncRow> rows,
  required SyncRoleScope scope,
}) {
  if (scope == SyncRoleScope.owner) return rows;
  return rows.where((r) => !r.isConfidentialToOwner).toList();
}

List<CashMovementSyncRow> filterCashMovementsForRole({
  required List<CashMovementSyncRow> rows,
  required SyncRoleScope scope,
}) {
  if (scope == SyncRoleScope.owner) return rows;
  return rows
      .where((r) =>
          r.sourceType != 'owner_withdrawal' &&
          r.sourceType != 'salary_expense' &&
          r.sourceType != 'owner_reimbursement')
      .toList();
}

/// Round 3 #9: Exact Drift table row shape:
/// `local_stock_deltas(tx_uuid, branch_id, product_id, qty_delta, reserved_delta, confirmed)`.
class LocalStockDeltaRow {
  final String txUuid;
  final String branchId;
  final String productId;
  final int qtyDeltaThousandths;
  final int reservedDeltaThousandths;
  bool confirmed;

  LocalStockDeltaRow({
    required this.txUuid,
    required this.branchId,
    required this.productId,
    this.qtyDeltaThousandths = 0,
    this.reservedDeltaThousandths = 0,
    this.confirmed = false,
  });
}

class EffectiveLocalStockFromDeltaRows {
  final int serverQuantityThousandths;
  final int serverReservedQtyThousandths;
  final List<LocalStockDeltaRow> rows;

  const EffectiveLocalStockFromDeltaRows({
    required this.serverQuantityThousandths,
    required this.serverReservedQtyThousandths,
    required this.rows,
  });

  int get effectiveQtyThousandths =>
      serverQuantityThousandths +
      rows
          .where((r) => !r.confirmed)
          .fold<int>(0, (s, r) => s + r.qtyDeltaThousandths);

  int get effectiveReservedQtyThousandths =>
      serverReservedQtyThousandths +
      rows
          .where((r) => !r.confirmed)
          .fold<int>(0, (s, r) => s + r.reservedDeltaThousandths);
}

class LocalStockDelta {
  final String clientTxUuid;
  final int qtyDeltaThousandths;
  final int reservedDeltaThousandths;
  OutboxStatus status;
  final bool goodsPhysicallyMoved;
  int? committedServerSyncSeq;

  LocalStockDelta({
    required this.clientTxUuid,
    this.qtyDeltaThousandths = 0,
    this.reservedDeltaThousandths = 0,
    this.status = OutboxStatus.pending,
    this.goodsPhysicallyMoved = true,
    this.committedServerSyncSeq,
  });

  bool get isCountedInEffectiveStock =>
      status == OutboxStatus.pending ||
      status == OutboxStatus.synced ||
      ((status == OutboxStatus.rejectedReview ||
              status == OutboxStatus.heldDependency ||
              status == OutboxStatus.voidedDependency) &&
          goodsPhysicallyMoved);
}

/// Blocker 7 & Round 3 #5: Pull updates server_quantity without dropping local deltas until
/// incremental pull confirms `pullServerSyncSeq >= committedServerSyncSeq`. Also retains
/// `rejected_review` and `held_dependency` deltas where goods physically moved.
class EffectiveLocalStock {
  int serverQtyThousandths;
  int serverReservedThousandths;
  int lastPullSyncSeq;
  final Map<String, LocalStockDelta> _deltasByTx = {};

  EffectiveLocalStock({
    required this.serverQtyThousandths,
    this.serverReservedThousandths = 0,
    this.lastPullSyncSeq = 0,
  });

  void recordLocalPendingOp({
    required String clientTxUuid,
    int qtyDeltaThousandths = 0,
    int reservedDeltaThousandths = 0,
    bool goodsPhysicallyMoved = true,
  }) {
    _deltasByTx[clientTxUuid] = LocalStockDelta(
      clientTxUuid: clientTxUuid,
      qtyDeltaThousandths: qtyDeltaThousandths,
      reservedDeltaThousandths: reservedDeltaThousandths,
      status: OutboxStatus.pending,
      goodsPhysicallyMoved: goodsPhysicallyMoved,
    );
  }

  /// Marks outbox item synced at [committedServerSyncSeq], WITHOUT dropping its local delta
  /// until a subsequent pull reaches that seq!
  void markPushSucceededAwaitingPull({
    required String clientTxUuid,
    required int committedServerSyncSeq,
  }) {
    final delta = _deltasByTx[clientTxUuid];
    if (delta != null) {
      delta.status = OutboxStatus.synced;
      delta.committedServerSyncSeq = committedServerSyncSeq;
    }
  }

  void markRejectedOrHeld({
    required String clientTxUuid,
    required OutboxStatus status,
    required bool goodsPhysicallyMoved,
  }) {
    if (status != OutboxStatus.rejectedReview &&
        status != OutboxStatus.heldDependency) {
      throw ArgumentError('Expected rejectedReview or heldDependency');
    }
    final existing = _deltasByTx[clientTxUuid];
    if (existing == null) return;
    if (!goodsPhysicallyMoved) {
      _deltasByTx.remove(clientTxUuid);
      return;
    }
    existing.status = status;
  }

  /// Round 3 #12: Owner voids a rejected dependency. Dependent local stock deltas stay
  /// `confirmed = false` when goods physically moved (surfaced for reconciliation) and
  /// are removed when no physical move happened.
  void markVoidedDependency({
    required String clientTxUuid,
    required bool goodsPhysicallyMoved,
  }) {
    final existing = _deltasByTx[clientTxUuid];
    if (existing == null) return;
    if (!goodsPhysicallyMoved) {
      _deltasByTx.remove(clientTxUuid);
      return;
    }
    existing.status = OutboxStatus.voidedDependency;
  }

  /// Unconfirmed physical deltas left behind by Owner-voided dependencies.
  List<String> get voidedReconciliationTxUuids => _deltasByTx.values
      .where((d) => d.status == OutboxStatus.voidedDependency)
      .map((d) => d.clientTxUuid)
      .toList();

  void resolveOwnerReviewDelta(String clientTxUuid) {
    _deltasByTx.remove(clientTxUuid);
  }

  void applyServerPull({
    required int newServerQtyThousandths,
    int newServerReservedThousandths = 0,
    int? pullServerSyncSeq,
    Set<String> committedOrRejectedTxUuids = const {},
  }) {
    serverQtyThousandths = newServerQtyThousandths;
    serverReservedThousandths = newServerReservedThousandths;
    if (pullServerSyncSeq != null) {
      lastPullSyncSeq = pullServerSyncSeq;
      _deltasByTx.removeWhere(
        (_, d) =>
            d.status == OutboxStatus.synced &&
            d.committedServerSyncSeq != null &&
            d.committedServerSyncSeq! <= pullServerSyncSeq,
      );
    }
    for (final tx in committedOrRejectedTxUuids) {
      final d = _deltasByTx[tx];
      if (d == null) continue;
      if (!((d.status == OutboxStatus.rejectedReview ||
              d.status == OutboxStatus.heldDependency) &&
          d.goodsPhysicallyMoved)) {
        _deltasByTx.remove(tx);
      }
    }
  }

  int get effectivePhysicalQtyThousandths =>
      serverQtyThousandths +
      _deltasByTx.values
          .where((d) => d.isCountedInEffectiveStock)
          .fold<int>(0, (s, v) => s + v.qtyDeltaThousandths);

  int get effectiveReservedQtyThousandths =>
      serverReservedThousandths +
      _deltasByTx.values
          .where((d) => d.isCountedInEffectiveStock)
          .fold<int>(0, (s, v) => s + v.reservedDeltaThousandths);

  int get effectiveSellableQtyThousandths =>
      effectivePhysicalQtyThousandths - effectiveReservedQtyThousandths;
}

/// Blocker 8: Complete invoice settings across all paper sizes & toggles.
enum InvoicePaperSize {
  a3,
  a4,
  a5,
  a6,
  b5,
  letter,
  legal,
  custom,
  thermal80,
  thermal58,
}

enum InvoiceOrientation { portrait, landscape }

/// Round 4 #9: `show_discount` defaults on for A3/A4/A5/A6 (and other standard
/// sizes) and off for thermal 58 mm (may be shown on a second line there).
bool defaultShowDiscountForPaperSize(InvoicePaperSize paperSize) =>
    paperSize != InvoicePaperSize.thermal58;

class InvoiceSettingsConfig {
  final String? branchId;
  final InvoicePaperSize paperSize;
  final double? customWidthMm;
  final double? customHeightMm;
  final InvoiceOrientation orientation;
  final double fontSizePt;
  final double marginTopMm;
  final double marginBottomMm;
  final double marginLeftMm;
  final double marginRightMm;
  final String? logoBase64;
  final bool showItemNumbering;
  final bool showCode;
  final bool showColor;
  final bool showSize;
  final bool showItemName;
  final bool showQuantity;
  final bool showUnitPrice;
  final bool showDiscount;
  final bool showLineTotal;
  final bool showWarranty;
  final bool showCustomer;
  final bool showEmployee;
  final bool showDeliveryLine;
  final bool showCommissionLine;
  final bool showPaidRemaining;
  final bool showPreviousBalance;
  final bool showOverdueInstallments;

  InvoiceSettingsConfig({
    this.branchId,
    required this.paperSize,
    this.customWidthMm,
    this.customHeightMm,
    this.orientation = InvoiceOrientation.portrait,
    this.fontSizePt = 10.0,
    this.marginTopMm = 10.0,
    this.marginBottomMm = 10.0,
    this.marginLeftMm = 10.0,
    this.marginRightMm = 10.0,
    this.logoBase64,
    this.showItemNumbering = true,
    this.showCode = true,
    this.showColor = true,
    this.showSize = true,
    this.showItemName = true,
    this.showQuantity = true,
    this.showUnitPrice = true,
    bool? showDiscount,
    bool? showPreviousBalance,
    bool? showOverdueInstallments,
    this.showLineTotal = true,
    this.showWarranty = true,
    this.showCustomer = true,
    this.showEmployee = true,
    this.showDeliveryLine = true,
    this.showCommissionLine = true,
    this.showPaidRemaining = true,
  })  : showDiscount = showDiscount ?? defaultShowDiscountForPaperSize(paperSize),
       showPreviousBalance = showPreviousBalance ?? true,
       showOverdueInstallments = showOverdueInstallments ?? true
  {
    if (paperSize == InvoicePaperSize.custom &&
        (customWidthMm == null ||
            customWidthMm! <= 0 ||
            customHeightMm == null ||
            customHeightMm! <= 0)) {
      throw ArgumentError(
        'Custom paper size requires positive width and height in mm.',
      );
    }
    if (!showItemName ||
        !showQuantity ||
        !showUnitPrice ||
        !showLineTotal ||
        !showPaidRemaining) {
      throw ArgumentError(
        'Required invoice columns and totals (itemName, quantity, unitPrice, lineTotal, paidRemaining) cannot be hidden.',
      );
    }
  }
}

/// Round 3 #8: Enforces PostgreSQL `UNIQUE NULLS NOT DISTINCT (branch_id, paper_size)`.
class InvoiceSettingsRegistry {
  final Map<String, InvoiceSettingsConfig> _byScopeKey = {};

  static String _key(String? branchId, InvoicePaperSize size) =>
      '${branchId ?? '<GLOBAL>'}::${size.name}';

  void insertSetting(InvoiceSettingsConfig config) {
    final k = _key(config.branchId, config.paperSize);
    if (_byScopeKey.containsKey(k)) {
      throw StateError(
        'Duplicate invoice_settings for branchId=${config.branchId} paperSize=${config.paperSize.name}',
      );
    }
    _byScopeKey[k] = config;
  }
}

/// Item 13: Installment schedule supporting either invoice_id OR opening_balance_id (XOR).
class InstallmentScheduleEntry {
  final String id;
  final String? invoiceId;
  final String? openingBalanceId;
  final String branchId;
  final String customerId;
  final int installmentNo;
  final DateTime dueDate;
  final int amountPiasters;
  final bool isOpening;

  InstallmentScheduleEntry({
    required this.id,
    this.invoiceId,
    this.openingBalanceId,
    required this.branchId,
    required this.customerId,
    required this.installmentNo,
    required this.dueDate,
    required this.amountPiasters,
    this.isOpening = false,
  }) {
    final hasInvoice = invoiceId != null;
    final hasOpening = openingBalanceId != null;
    if (hasInvoice == hasOpening) {
      throw ArgumentError(
        'Installment must link to exactly one of invoiceId or openingBalanceId.',
      );
    }
  }
}

/// Item 15: Offline action from deactivated user is accepted & committed, and flagged for review.
class DeactivatedOpOutcome {
  final bool committed;
  final bool requiresOwnerReview;
  final String flagReason;

  const DeactivatedOpOutcome({
    required this.committed,
    required this.requiresOwnerReview,
    required this.flagReason,
  });
}

DeactivatedOpOutcome processDeactivatedUserOfflineAction({
  required bool userIsActiveOnServer,
  required bool alreadyHappenedOffline,
}) {
  if (!alreadyHappenedOffline && !userIsActiveOnServer) {
    throw StateError('Deactivated users cannot initiate new online operations.');
  }
  return DeactivatedOpOutcome(
    committed: true,
    requiresOwnerReview: !userIsActiveOnServer,
    flagReason: userIsActiveOnServer ? '' : 'deactivated_user_offline_action',
  );
}

/// Part 4 Rules 3, 4 & 5: Offline return window uses return creation date;
/// impossible return qty rejected; cross-branch return requires online;
/// product creation/edit requires online Owner.
enum ReturnValidationStatus {
  accepted,
  acceptedFlaggedOver14Days,
  rejectedImpossibleQty,
  rejectedCrossBranchOffline,
}

ReturnValidationStatus evaluateSalesReturnPolicy({
  required DateTime invoiceCreatedAtUtc,
  required DateTime returnMadeAtUtc,
  required int soldQtyThousandths,
  required int alreadyReturnedQtyThousandths,
  required int requestedReturnQtyThousandths,
  required String invoiceBranchId,
  required String returnBranchId,
  required bool isOnline,
}) {
  if (requestedReturnQtyThousandths <= 0 ||
      alreadyReturnedQtyThousandths + requestedReturnQtyThousandths >
          soldQtyThousandths) {
    return ReturnValidationStatus.rejectedImpossibleQty;
  }
  if (invoiceBranchId != returnBranchId && !isOnline) {
    return ReturnValidationStatus.rejectedCrossBranchOffline;
  }
  final invDay = DateTime.utc(
    invoiceCreatedAtUtc.year,
    invoiceCreatedAtUtc.month,
    invoiceCreatedAtUtc.day,
  );
  final retDay = DateTime.utc(
    returnMadeAtUtc.year,
    returnMadeAtUtc.month,
    returnMadeAtUtc.day,
  );
  if (retDay.difference(invDay).inDays > 14) {
    return ReturnValidationStatus.acceptedFlaggedOver14Days;
  }
  return ReturnValidationStatus.accepted;
}

bool canManageProducts({
  required bool isOwner,
  required bool isOnline,
}) =>
    isOwner && isOnline;

/// Round 3 #12: Offline UTC clock rollback protection without blocking initial sales:
/// - Compares strictly in UTC (immune to DST/timezone).
/// - Rollback <= 5 min: normal operation.
/// - Rollback > 5 min offline: keeps selling with warning, timestamps via
///   `max(osUtc, lastKnownUtcAt + elapsedMonotonicSinceCheckpoint)`, flags records
///   `isTimeUnverified = true`, never rewrites printed dates, persists cumulative
///   unverified app usage across restarts, and requires internet once cumulative
///   unverified usage hits 24 hours.
class TimestampedDocResult {
  final String docId;
  final DateTime effectiveCreatedAtUtc;
  final DateTime printedDateUtc;
  final bool isTimeUnverified;
  final String? warningMessage;

  const TimestampedDocResult({
    required this.docId,
    required this.effectiveCreatedAtUtc,
    required this.printedDateUtc,
    required this.isTimeUnverified,
    this.warningMessage,
  });
}

class UtcClockRollbackGuard {
  static const maxBackwardTolerance = Duration(minutes: 5);
  static const maxUnverifiedAppUsage = Duration(hours: 24);

  DateTime lastKnownUtcAt;
  bool isTimeUnverifiedMode;
  int unverifiedAppUsageMs;
  bool internetRequiredToResume = false;
  int _elapsedInCurrentSessionMs = 0;
  final List<TimestampedDocResult> recordedDocs = [];
  final List<String> loggedEvents = [];

  UtcClockRollbackGuard({
    required DateTime initialUtcAt,
    this.isTimeUnverifiedMode = false,
    this.unverifiedAppUsageMs = 0,
  }) : lastKnownUtcAt = initialUtcAt.toUtc();

  bool get canSellOffline => !internetRequiredToResume;

  /// Round 4 #8: Returns protected UTC time `max(osUtc, lastKnownUtcAt + elapsedMonotonicMs)`
  /// so rolling the raw computer OS clock backward never bypasses elapsed checks.
  DateTime protectedNowUtc(DateTime currentOsUtc) {
    final os = currentOsUtc.toUtc();
    final monotonicFloor =
        lastKnownUtcAt.add(Duration(milliseconds: _elapsedInCurrentSessionMs));
    return os.isAfter(monotonicFloor) ? os : monotonicFloor;
  }

  /// Round 4 #8: Evaluates the 72-hour offline login expiry using protected time, NOT raw OS clock.
  bool is72HourOfflineExpired({
    required DateTime lastOnlineVerifiedAtUtc,
    required DateTime currentOsUtc,
  }) {
    final protected = protectedNowUtc(currentOsUtc);
    return protected.difference(lastOnlineVerifiedAtUtc.toUtc()) >
        const Duration(hours: 72);
  }

  /// Advances simulated app monotonic clock while app is running.
  void advanceMonotonicAppTime(Duration elapsed) {
    final ms = elapsed.inMilliseconds;
    if (ms <= 0) return;
    _elapsedInCurrentSessionMs += ms;
    if (isTimeUnverifiedMode) {
      unverifiedAppUsageMs += ms;
      if (unverifiedAppUsageMs >= maxUnverifiedAppUsage.inMilliseconds) {
        internetRequiredToResume = true;
        loggedEvents.add('clock_unverified_24h_cap_reached');
      }
    }
  }

  /// Evaluates current OS UTC clock and returns whether offline sale is allowed, plus
  /// warning state if rolled back > 5 minutes.
  bool evaluateClock(DateTime currentOsUtc) {
    final os = currentOsUtc.toUtc();
    final earliestAllowed = lastKnownUtcAt.subtract(maxBackwardTolerance);
    if (os.isBefore(earliestAllowed)) {
      if (!isTimeUnverifiedMode) {
        isTimeUnverifiedMode = true;
        loggedEvents.add(
          'clock_rollback_warning:last=${lastKnownUtcAt.toIso8601String()}:os=${os.toIso8601String()}',
        );
      }
    } else if (!isTimeUnverifiedMode && os.isAfter(lastKnownUtcAt)) {
      lastKnownUtcAt = os;
      _elapsedInCurrentSessionMs = 0;
    }
    return canSellOffline;
  }

  /// Creates/timestamps an offline sale/document. Throws StateError if 24h cap reached.
  TimestampedDocResult issueOfflineDocument({
    required String docId,
    required DateTime currentOsUtc,
  }) {
    evaluateClock(currentOsUtc);
    if (internetRequiredToResume) {
      throw StateError(
        'Offline selling paused after 24 cumulative hours in time-unverified mode; internet connection required.',
      );
    }
    final os = currentOsUtc.toUtc();
    final monotonicFloor =
        lastKnownUtcAt.add(Duration(milliseconds: _elapsedInCurrentSessionMs));
    final effectiveTs = os.isAfter(monotonicFloor) ? os : monotonicFloor;

    final result = TimestampedDocResult(
      docId: docId,
      effectiveCreatedAtUtc: effectiveTs,
      printedDateUtc: effectiveTs,
      isTimeUnverified: isTimeUnverifiedMode,
      warningMessage: isTimeUnverifiedMode
          ? 'تحذير: وقت الجهاز متأخر — المستند مسجل كوقت غير موثق'
          : null,
    );
    recordedDocs.add(result);
    return result;
  }

  /// Persists state across app restart, folding session monotonic elapsed onto lastKnownUtcAt.
  UtcClockRollbackGuard simulateAppRestart() {
    final checkpointUtc =
        lastKnownUtcAt.add(Duration(milliseconds: _elapsedInCurrentSessionMs));
    final restarted = UtcClockRollbackGuard(
      initialUtcAt: checkpointUtc,
      isTimeUnverifiedMode: isTimeUnverifiedMode,
      unverifiedAppUsageMs: unverifiedAppUsageMs,
    );
    restarted.internetRequiredToResume = internetRequiredToResume;
    restarted.recordedDocs.addAll(recordedDocs);
    restarted.loggedEvents.addAll(loggedEvents);
    return restarted;
  }

  /// Online authoritative reset — resets `lastKnownUtcAt` even if OS clock was wrongly ahead
  /// and then corrected; clears unverified mode and returns unverified doc IDs for Owner report.
  List<TimestampedDocResult> syncOnlineServerTime(DateTime serverNowUtc, {DateTime? rawOsUtc}) {
    final serverUtc = serverNowUtc.toUtc();
    if (rawOsUtc != null) {
      final skew = rawOsUtc.toUtc().difference(serverUtc).abs();
      if (skew > const Duration(minutes: 10)) {
        loggedEvents.add(
          '${SyncConflictTypes.clockSkew}:delta_s=${skew.inSeconds}',
        );
      }
    }
    lastKnownUtcAt = serverUtc;
    _elapsedInCurrentSessionMs = 0;
    isTimeUnverifiedMode = false;
    unverifiedAppUsageMs = 0;
    internetRequiredToResume = false;
    loggedEvents.add('clock_reset_by_server_time:${serverUtc.toIso8601String()}');
    return recordedDocs.where((d) => d.isTimeUnverified).toList();
  }
}
