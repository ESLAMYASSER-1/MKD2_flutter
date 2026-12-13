/// Pure-Dart domain models and rules introduced in the Phase 2 Part 2 & Part 4 reviews.
library;

import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

import 'accounting/accounting_journal_spec.dart';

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

  const CashboxShiftRecord({
    required this.id,
    required this.clientTxUuid,
    required this.branchId,
    required this.openedBy,
    required this.openedAt,
    required this.openingCashPiasters,
    required this.status,
    this.mergedIntoShiftId,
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

  /// Acquires commit lock at transaction finalization so sync_seq strictly matches commit order.
  SyncRowRecord commitWrite(PendingWriteTx tx) {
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
    return record;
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

/// Blocker 6 & Security 17: Role-aware pull filtering (Owner gets everything; Employee gets 2yr sales & no salaries/withdrawals).
class SyncSalesDocMeta {
  final String id;
  final DateTime serverCreatedAtUtc;

  const SyncSalesDocMeta({required this.id, required this.serverCreatedAtUtc});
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
      .where((d) => !d.serverCreatedAtUtc.isBefore(twoYearsAgo))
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

/// Blocker 7: Pull updates server_quantity without overwriting unsynced pending outbox deltas.
class EffectiveLocalStock {
  int serverQtyThousandths;
  int serverReservedThousandths;
  final Map<String, int> pendingQtyDeltasByTx = {};
  final Map<String, int> pendingReservedDeltasByTx = {};

  EffectiveLocalStock({
    required this.serverQtyThousandths,
    this.serverReservedThousandths = 0,
  });

  void recordLocalPendingOp({
    required String clientTxUuid,
    int qtyDeltaThousandths = 0,
    int reservedDeltaThousandths = 0,
  }) {
    if (qtyDeltaThousandths != 0) {
      pendingQtyDeltasByTx[clientTxUuid] = qtyDeltaThousandths;
    }
    if (reservedDeltaThousandths != 0) {
      pendingReservedDeltasByTx[clientTxUuid] = reservedDeltaThousandths;
    }
  }

  void applyServerPull({
    required int newServerQtyThousandths,
    int newServerReservedThousandths = 0,
    Set<String> committedOrRejectedTxUuids = const {},
  }) {
    serverQtyThousandths = newServerQtyThousandths;
    serverReservedThousandths = newServerReservedThousandths;
    for (final tx in committedOrRejectedTxUuids) {
      pendingQtyDeltasByTx.remove(tx);
      pendingReservedDeltasByTx.remove(tx);
    }
  }

  int get effectivePhysicalQtyThousandths =>
      serverQtyThousandths +
      pendingQtyDeltasByTx.values.fold<int>(0, (s, v) => s + v);

  int get effectiveReservedQtyThousandths =>
      serverReservedThousandths +
      pendingReservedDeltasByTx.values.fold<int>(0, (s, v) => s + v);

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

  const InvoiceSettingsConfig({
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
  }) : assert(
          paperSize != InvoicePaperSize.custom ||
              (customWidthMm != null &&
                  customWidthMm > 0 &&
                  customHeightMm != null &&
                  customHeightMm > 0),
          'Custom paper size requires positive width and height in mm.',
        );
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

/// Part 4 Rule 9 & Security 16: UTC-only clock guard with 5-minute backward tolerance,
/// authoritative online reset, ECDSA P-256 asymmetric Owner unlock (no Owner PIN hash on employee PC),
/// and full incident logging.
class AsymmetricClockUnlockAuthority {
  final ECPrivateKey _ownerPrivateKey;
  final ECPublicKey ownerPublicKey;

  AsymmetricClockUnlockAuthority._(this._ownerPrivateKey, this.ownerPublicKey);

  factory AsymmetricClockUnlockAuthority.generate() {
    final domain = ECDomainParameters('secp256r1');
    final rng = FortunaRandom()..seed(KeyParameter(_deterministicSeed()));
    final gen = ECKeyGenerator()
      ..init(ParametersWithRandom(ECKeyGeneratorParameters(domain), rng));
    final pair = gen.generateKeyPair();
    return AsymmetricClockUnlockAuthority._(
      pair.privateKey as ECPrivateKey,
      pair.publicKey as ECPublicKey,
    );
  }

  static Uint8List _deterministicSeed() {
    final r = Random.secure();
    return Uint8List.fromList(List.generate(32, (_) => r.nextInt(256)));
  }

  String signUnlockChallenge(String challenge) {
    final signer = ECDSASigner(SHA256Digest())
      ..init(
        true,
        ParametersWithRandom(
          PrivateKeyParameter<ECPrivateKey>(_ownerPrivateKey),
          FortunaRandom()..seed(KeyParameter(_deterministicSeed())),
        ),
      );
    final sig =
        signer.generateSignature(Uint8List.fromList(utf8.encode(challenge)))
            as ECSignature;
    return '${sig.r.toRadixString(16)}:${sig.s.toRadixString(16)}';
  }

  static bool verifyUnlockSignature({
    required ECPublicKey publicKey,
    required String challenge,
    required String signatureToken,
  }) {
    final parts = signatureToken.split(':');
    if (parts.length != 2) return false;
    final r = BigInt.tryParse(parts[0], radix: 16);
    final s = BigInt.tryParse(parts[1], radix: 16);
    if (r == null || s == null) return false;
    final verifier = ECDSASigner(SHA256Digest())
      ..init(false, PublicKeyParameter<ECPublicKey>(publicKey));
    return verifier.verifySignature(
      Uint8List.fromList(utf8.encode(challenge)),
      ECSignature(r, s),
    );
  }
}

class UtcClockGuard {
  static const maxBackwardTolerance = Duration(minutes: 5);

  final ECPublicKey? ownerPublicKey;
  DateTime lastKnownUtcAt;
  bool sellingBlocked = false;
  String? activeChallenge;
  final List<String> loggedEvents = [];

  UtcClockGuard({
    required DateTime initialUtcAt,
    this.ownerPublicKey,
  }) : lastKnownUtcAt = initialUtcAt.toUtc();

  void syncOnlineServerTime(DateTime serverNowUtc) {
    final serverUtc = serverNowUtc.toUtc();
    lastKnownUtcAt = serverUtc;
    activeChallenge = null;
    if (sellingBlocked) {
      sellingBlocked = false;
      loggedEvents.add('clock_unlocked_by_server_time:${serverUtc.toIso8601String()}');
    }
  }

  bool evaluateLocalClock(DateTime currentLocalUtc) {
    final current = currentLocalUtc.toUtc();
    final earliestAllowed = lastKnownUtcAt.subtract(maxBackwardTolerance);
    if (current.isBefore(earliestAllowed)) {
      sellingBlocked = true;
      activeChallenge ??=
          'CHK-${current.millisecondsSinceEpoch}-${Random.secure().nextInt(999999)}';
      loggedEvents.add(
        'clock_backward_blocked:last=${lastKnownUtcAt.toIso8601String()}:current=${current.toIso8601String()}',
      );
      return false;
    }
    if (current.isAfter(lastKnownUtcAt)) {
      lastKnownUtcAt = current;
    }
    return !sellingBlocked;
  }

  /// Security 16: Employee PC verifies an asymmetric Owner signature using public key only (no Owner PIN hash stored).
  bool unlockWithOwnerSignedToken({
    required String signatureToken,
    required DateTime currentLocalUtc,
  }) {
    final key = ownerPublicKey;
    final challenge = activeChallenge;
    if (key == null || challenge == null) {
      loggedEvents.add('clock_unlock_failed_missing_challenge');
      return false;
    }
    final valid = AsymmetricClockUnlockAuthority.verifyUnlockSignature(
      publicKey: key,
      challenge: challenge,
      signatureToken: signatureToken,
    );
    if (!valid) {
      loggedEvents.add('clock_unlock_failed_invalid_signature');
      return false;
    }
    sellingBlocked = false;
    activeChallenge = null;
    lastKnownUtcAt = currentLocalUtc.toUtc();
    loggedEvents.add('clock_unlocked_by_owner_signature:${lastKnownUtcAt.toIso8601String()}');
    return true;
  }
}
