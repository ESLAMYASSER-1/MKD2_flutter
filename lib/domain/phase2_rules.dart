/// Pure-Dart domain models and rules introduced in the Phase 2 design reviews.
library;

import 'accounting/accounting_journal_spec.dart';

/// Round 4 #6: Standard conflict types on `sync_conflicts` including rejected operations & clock skew.
class SyncConflictTypes {
  static const stockShortage = 'stock_shortage';
  static const creditLimit = 'credit_limit';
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
  };

  static const purchaserOnlyTables = <String>{
    'product_costs',
    'purchases',
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'supplier_payments',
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
    this.countedCashPiasters,
    this.expectedCashPiasters,
    this.differencePiasters,
  });

  CashboxShiftRecord copyWith({
    ShiftStatus? status,
    String? mergedIntoShiftId,
    int? ownerCashoutTotalPiasters,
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

    // Second offline shift merges into the first open shift; zero movements are lost.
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
      final newExpected =
          shift.openingCashPiasters + nonConfFlow - updatedCashout;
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

  CashboxShiftRecord closeShift({
    required String shiftId,
    required int countedCashPiasters,
  }) {
    final shift = shiftsById[shiftId]!;
    final nonConfFlow = _nonConfidentialFlow(shiftId);
    final expected =
        shift.openingCashPiasters + nonConfFlow - shift.ownerCashoutTotalPiasters;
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
    final expected =
        shift.openingCashPiasters + nonConfFlow - shift.ownerCashoutTotalPiasters;
    return EmployeeShiftSummary(
      shiftId: shift.id,
      openingCashPiasters: shift.openingCashPiasters,
      nonConfidentialNetFlowPiasters: nonConfFlow,
      ownerCashoutTotalPiasters: shift.ownerCashoutTotalPiasters,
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
  final int warrantyMonths;
  final DateTime? warrantyStartDate;
  final DateTime? warrantyEndDate;

  const InvoiceLineWarrantyState({
    required this.lineId,
    required this.productId,
    required this.orderedQtyThousandths,
    this.deliveredQtyThousandths = 0,
    required this.warrantyMonths,
    this.warrantyStartDate,
    this.warrantyEndDate,
  });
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
    if (newDelivered > existing.orderedQtyThousandths) {
      throw StateError('Delivered quantity exceeds ordered quantity for ${existing.lineId}');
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
      warrantyMonths: existing.warrantyMonths,
      warrantyStartDate: start,
      warrantyEndDate: end,
    );
  }
  return next;
}

/// Part 4 Rule 1: Non-blocking outbox queue (quarantines rejected ops, holds dependents, keeps pushing independents).
enum OutboxStatus { pending, synced, rejectedReview, heldDependency }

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

  const SyncSalesDocMeta({
    required this.id,
    required this.serverCreatedAtUtc,
    this.status = 'posted',
    this.remainingPiasters = 0,
    this.hasUnpaidInstallments = false,
  });

  bool get isRequiredOpenPullDoc =>
      remainingPiasters > 0 ||
      status == 'pending_delivery' ||
      status == 'partially_delivered' ||
      hasUnpaidInstallments;
}

List<SyncSalesDocMeta> filterSalesDocsForPull({
  required List<SyncSalesDocMeta> serverDocs,
  required SyncRoleScope scope,
  required DateTime nowUtc,
}) {
  if (scope == SyncRoleScope.owner) {
    return List<SyncSalesDocMeta>.from(serverDocs); // Owner holds everything on server.
  }
  final twoYearsAgo = DateTime.utc(nowUtc.year - 2, nowUtc.month, nowUtc.day);
  return serverDocs
      .where(
        (d) =>
            !d.serverCreatedAtUtc.isBefore(twoYearsAgo) ||
            d.isRequiredOpenPullDoc,
      )
      .toList();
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
          r.sourceType != 'salary_expense')
      .toList();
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
              status == OutboxStatus.heldDependency) &&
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
    this.showDiscount = true,
    this.showLineTotal = true,
    this.showWarranty = true,
    this.showCustomer = true,
    this.showEmployee = true,
    this.showDeliveryLine = true,
    this.showCommissionLine = true,
    this.showPaidRemaining = true,
  }) {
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
