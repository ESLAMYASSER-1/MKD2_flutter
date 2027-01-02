import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

/// Supported cashbox payment methods (no cheques, per the client rules).
const Set<String> treasuryPaymentMethods = {
  'cash',
  'bank_transfer',
  'instapay',
  'mobile_wallet',
  'card',
};

/// Source types excluded from the non-confidential cash flow; their cash
/// amounts are folded into the opaque `owner_cashout_total_piasters`.
const Set<String> _ownerCashoutSources = {
  'owner_withdrawal',
  'salary_expense',
  'owner_reimbursement',
};

/// Reversal counterparts of the owner-only sources. They keep the same
/// confidentiality treatment and reduce the owner buckets back to zero.
const Set<String> _ownerCashoutReversalSources = {
  'owner_withdrawal_reversal',
  'salary_expense_reversal',
  'owner_reimbursement_reversal',
};

bool _isOwnerCashoutSource(String? sourceType) =>
    _ownerCashoutSources.contains(sourceType) ||
    _ownerCashoutReversalSources.contains(sourceType);

class TreasuryShiftSummary {
  final LocalCashboxShift shift;
  final int cashInPiasters;
  final int cashOutNonOwnerPiasters;
  final int ownerWithdrawalsCashPiasters;
  final int ownerReimbursementsCashPiasters;
  final int salaryExpensesCashPiasters;
  final int expectedCashPiasters;
  final int goodsSalesCollectedPiasters;
  final int servicesCollectedPiasters;
  final Map<String, int> electronicNetByMethod;
  final int movementCount;

  const TreasuryShiftSummary({
    required this.shift,
    required this.cashInPiasters,
    required this.cashOutNonOwnerPiasters,
    required this.ownerWithdrawalsCashPiasters,
    required this.ownerReimbursementsCashPiasters,
    required this.salaryExpensesCashPiasters,
    required this.expectedCashPiasters,
    required this.goodsSalesCollectedPiasters,
    required this.servicesCollectedPiasters,
    required this.electronicNetByMethod,
    required this.movementCount,
  });

  bool get isOpen => shift.status == 'open';

  /// The single opaque line employees are allowed to see.
  int get opaqueOwnerCashoutPiasters => shift.ownerCashoutTotalPiasters;

  int? get countedCashPiasters => shift.countedCashPiasters;
  int? get differencePiasters => shift.differencePiasters;
}

class TreasuryShiftCloseResult {
  final LocalCashboxShift shift;
  final int expectedCashPiasters;
  final int countedCashPiasters;
  final int differencePiasters;
  final JournalEntrySpec? varianceJournal;

  const TreasuryShiftCloseResult({
    required this.shift,
    required this.expectedCashPiasters,
    required this.countedCashPiasters,
    required this.differencePiasters,
    this.varianceJournal,
  });
}

class TreasuryCloseAllResult {
  final TreasuryShiftCloseResult close;
  final int mergedShifts;

  const TreasuryCloseAllResult({
    required this.close,
    required this.mergedShifts,
  });
}

class TreasuryExpenseRequest {
  final String expenseId;
  final String? clientTxUuid;
  final String branchId;
  final String employeeId;
  final String? categoryId;
  final int amountPiasters;
  final String paymentMethod;
  final String notes;
  final DateTime expenseDate;
  final String? shiftId;
  final bool isOwnerDevice;
  final bool canExpense;

  /// Optional override; when null the category name picks the 61xx account.
  final String? accountCode;

  const TreasuryExpenseRequest({
    required this.expenseId,
    required this.branchId,
    required this.employeeId,
    required this.amountPiasters,
    required this.expenseDate,
    this.clientTxUuid,
    this.categoryId,
    this.paymentMethod = 'cash',
    this.notes = '',
    this.shiftId,
    this.isOwnerDevice = false,
    this.canExpense = false,
    this.accountCode,
  });
}

class TreasuryExpenseResult {
  final LocalExpense expense;
  final JournalEntrySpec journal;
  final String shiftId;

  const TreasuryExpenseResult({
    required this.expense,
    required this.journal,
    required this.shiftId,
  });
}

class TreasuryTransferRequest {
  final String transferId;
  final String? clientTxUuid;
  final String transferNumber;
  final String branchId;
  final String employeeId;
  final String? shiftId;
  final bool cashToElectronic;
  final int amountPiasters;
  final String notes;
  final DateTime createdAt;
  final bool isOwnerDevice;
  final bool canTransferCashbox;

  const TreasuryTransferRequest({
    required this.transferId,
    required this.transferNumber,
    required this.branchId,
    required this.employeeId,
    required this.cashToElectronic,
    required this.amountPiasters,
    required this.createdAt,
    this.clientTxUuid,
    this.shiftId,
    this.notes = '',
    this.isOwnerDevice = false,
    this.canTransferCashbox = false,
  });
}

class TreasuryTransferResult {
  final LocalCashboxTransfer transfer;
  final JournalEntrySpec journal;
  final String shiftId;

  const TreasuryTransferResult({
    required this.transfer,
    required this.journal,
    required this.shiftId,
  });
}

/// Owner cash-out document (withdrawal or reimbursement).
class TreasuryOwnerCashRequest {
  final String id;
  final String? clientTxUuid;
  final String documentNumber;
  final String branchId;
  final String ownerId;
  final String? shiftId;
  final int amountPiasters;
  final String paymentMethod;
  final String notes;
  final DateTime createdAt;
  final bool isOwnerDevice;

  /// Owner-only documents (RLS equivalent on the local side).
  final bool isOwner;

  const TreasuryOwnerCashRequest({
    required this.id,
    required this.branchId,
    required this.ownerId,
    required this.amountPiasters,
    required this.createdAt,
    this.clientTxUuid,
    this.documentNumber = '',
    this.shiftId,
    this.paymentMethod = 'cash',
    this.notes = '',
    this.isOwnerDevice = false,
    this.isOwner = false,
  });
}

class TreasuryOwnerCashResult {
  final JournalEntrySpec journal;
  final String shiftId;
  final String documentId;

  const TreasuryOwnerCashResult({
    required this.journal,
    required this.shiftId,
    required this.documentId,
  });
}

class TreasuryPayoutRequest {
  /// `plumber` or `driver`.
  final String partyType;
  final String payoutId;
  final String? clientTxUuid;
  final String payoutNumber;
  final String partyId;
  final String branchId;
  final String employeeId;
  final String? shiftId;
  final String? invoiceId;
  final int amountPiasters;
  final String paymentMethod;
  final String notes;
  final DateTime createdAt;
  final bool isOwnerDevice;
  final bool canPayout;

  const TreasuryPayoutRequest({
    required this.partyType,
    required this.payoutId,
    required this.payoutNumber,
    required this.partyId,
    required this.branchId,
    required this.employeeId,
    required this.amountPiasters,
    required this.createdAt,
    this.clientTxUuid,
    this.shiftId,
    this.invoiceId,
    this.paymentMethod = 'cash',
    this.notes = '',
    this.isOwnerDevice = false,
    this.canPayout = false,
  });
}

class TreasuryPayoutResult {
  final JournalEntrySpec journal;
  final String shiftId;
  final String payoutId;
  final int partyBalanceAfterPiasters;

  const TreasuryPayoutResult({
    required this.journal,
    required this.shiftId,
    required this.payoutId,
    required this.partyBalanceAfterPiasters,
  });
}

/// Reversal of a posted treasury document.
class TreasuryReversalRequest {
  /// `expense`, `cashbox_transfer`, `plumber_payout`, `driver_payout`,
  /// `owner_withdrawal` or `owner_reimbursement`.
  final String documentType;
  final String documentId;

  /// Id reserved for the server-side counter-document.
  final String reversalId;
  final String? clientTxUuid;
  final String branchId;
  final String employeeId;
  final String reason;
  final DateTime createdAt;
  final bool isOwnerDevice;
  final bool canExpense;
  final bool canTransferCashbox;
  final bool canPayout;
  final bool isOwner;

  const TreasuryReversalRequest({
    required this.documentType,
    required this.documentId,
    required this.reversalId,
    required this.branchId,
    required this.employeeId,
    required this.reason,
    required this.createdAt,
    this.clientTxUuid,
    this.isOwnerDevice = false,
    this.canExpense = false,
    this.canTransferCashbox = false,
    this.canPayout = false,
    this.isOwner = false,
  });
}

class TreasuryReversalResult {
  final String documentType;
  final String originalId;
  final JournalEntrySpec? journal;

  /// Net cash returned to (positive) or taken from the drawer by the reversal.
  final int cashRestoredPiasters;
  final String shiftId;

  const TreasuryReversalResult({
    required this.documentType,
    required this.originalId,
    required this.journal,
    required this.cashRestoredPiasters,
    required this.shiftId,
  });
}

/// Cashbox session, expenses, transfers, owner cash-outs and party payouts.
///
/// Every document is written atomically with its cashbox movement, the Owner
/// journal mirror (Owner device only) and a `sync_*` outbox event. Physical
/// cash is the only amount counted at shift close (`1101`).
class TreasuryService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  TreasuryService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  // ---------------------------------------------------------------------------
  // Shifts
  // ---------------------------------------------------------------------------

  Future<LocalCashboxShift?> activeShift(String branchId) async {
    final rows =
        await (db.select(db.localCashboxShifts)
              ..where(
                (t) => t.branchId.equals(branchId) & t.status.equals('open'),
              )
              ..orderBy([(t) => OrderingTerm.asc(t.openedAt)])
              ..limit(1))
            .get();
    return rows.isEmpty ? null : rows.single;
  }

  Future<List<LocalCashboxShift>> shifts(String branchId, {int limit = 10}) {
    return (db.select(db.localCashboxShifts)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.openedAt)])
          ..limit(limit))
        .get();
  }

  Future<LocalCashboxShift> openShift({
    required String shiftId,
    required String branchId,
    required String employeeId,
    required int openingCashPiasters,
    required DateTime openedAt,
    String? clientTxUuid,
  }) async {
    if (openingCashPiasters < 0) {
      throw const ValidationFailure('النقد الافتتاحي لا يمكن أن يكون سالباً.');
    }
    final tx = clientTxUuid ?? newId();
    await db.transaction(() async {
      final open =
          await (db.select(db.localCashboxShifts)..where(
                (t) => t.branchId.equals(branchId) & t.status.equals('open'),
              ))
              .get();
      if (open.isNotEmpty) {
        throw const ValidationFailure(
          'توجد وردية مفتوحة بالفعل لهذا الفرع. أغلقها قبل فتح وردية جديدة.',
        );
      }
      await db
          .into(db.localCashboxShifts)
          .insert(
            LocalCashboxShiftsCompanion.insert(
              id: shiftId,
              clientTxUuid: Value(tx),
              branchId: Value(branchId),
              openedBy: Value(employeeId),
              openingCashPiasters: Value(openingCashPiasters),
              openedAt: Value(openedAt.toUtc()),
            ),
          );
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_shift_open_close',
        createdAt: openedAt,
        payload: {
          'p_action': 'open',
          'p_client_tx_uuid': tx,
          'p_shift_id': shiftId,
          'p_branch_id': branchId,
          'p_opened_by': employeeId,
          'p_opening_cash_piasters': openingCashPiasters,
          'p_opened_at': openedAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });
    return (db.select(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(shiftId))).getSingle();
  }

  Future<TreasuryShiftSummary> shiftSummary(String shiftId) async {
    final shift = await (db.select(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(shiftId))).getSingle();
    final movements = await (db.select(
      db.localCashboxMovements,
    )..where((t) => t.shiftId.equals(shiftId))).get();

    var cashIn = 0;
    var cashOutNonOwner = 0;
    var ownerWithdrawals = 0;
    var ownerReimbursements = 0;
    var salaryExpenses = 0;
    final electronic = <String, int>{};

    for (final m in movements) {
      final isCash = (m.paymentMethod ?? 'cash') == 'cash';
      final source = m.sourceType;
      // Owner buckets are net: a normal cash-out is positive, its reversal
      // (cash back in) subtracts it again.
      final ownerSigned = m.direction == 'out'
          ? m.amountPiasters
          : -m.amountPiasters;
      if (!isCash) {
        // Owner-only rows are never itemized into the shared electronic
        // totals (confidentiality); they are summarized as owner cash-out.
        if (_isOwnerCashoutSource(source)) continue;
        final key = m.paymentMethod ?? 'other';
        final signed = m.direction == 'in'
            ? m.amountPiasters
            : -m.amountPiasters;
        electronic[key] = (electronic[key] ?? 0) + signed;
        continue;
      }
      if (source == 'owner_withdrawal' ||
          source == 'owner_withdrawal_reversal') {
        ownerWithdrawals += ownerSigned;
      } else if (source == 'owner_reimbursement' ||
          source == 'owner_reimbursement_reversal') {
        ownerReimbursements += ownerSigned;
      } else if (source == 'salary_expense' ||
          source == 'salary_expense_reversal') {
        salaryExpenses += ownerSigned;
      } else if (m.direction == 'in') {
        cashIn += m.amountPiasters;
      } else {
        cashOutNonOwner += m.amountPiasters;
      }
    }

    final expected =
        shift.openingCashPiasters +
        cashIn -
        cashOutNonOwner -
        shift.ownerCashoutTotalPiasters;
    final (goods, services) = await _collectedSplit(shiftId);

    return TreasuryShiftSummary(
      shift: shift,
      cashInPiasters: cashIn,
      cashOutNonOwnerPiasters: cashOutNonOwner,
      ownerWithdrawalsCashPiasters: ownerWithdrawals,
      ownerReimbursementsCashPiasters: ownerReimbursements,
      salaryExpensesCashPiasters: salaryExpenses,
      expectedCashPiasters: expected,
      goodsSalesCollectedPiasters: goods,
      servicesCollectedPiasters: services,
      electronicNetByMethod: electronic,
      movementCount: movements.length,
    );
  }

  Future<TreasuryShiftCloseResult> closeShift({
    required String shiftId,
    required int countedCashPiasters,
    required String closedBy,
    required DateTime closedAt,
    bool isOwnerDevice = false,
    bool unsyncedPcsAcknowledged = false,
  }) async {
    if (countedCashPiasters < 0) {
      throw const ValidationFailure('النقد المجرود لا يمكن أن يكون سالباً.');
    }
    final shift = await (db.select(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(shiftId))).getSingleOrNull();
    if (shift == null) {
      throw const ValidationFailure('الوردية غير موجودة.');
    }
    if (shift.status != 'open') {
      throw const ValidationFailure('الوردية مغلقة بالفعل.');
    }
    final summary = await shiftSummary(shiftId);
    final expected = summary.expectedCashPiasters;
    final difference = countedCashPiasters - expected;
    final varianceJournal = difference == 0
        ? null
        : journalEngine.buildShiftVarianceEntry(
            branchId: shift.branchId ?? '',
            differencePiasters: difference,
          );
    final tx = newId();

    await db.transaction(() async {
      await (db.update(
        db.localCashboxShifts,
      )..where((t) => t.id.equals(shiftId))).write(
        LocalCashboxShiftsCompanion(
          status: const Value('closed'),
          closedBy: Value(closedBy),
          closedAt: Value(closedAt.toUtc()),
          expectedCashPiasters: Value(expected),
          countedCashPiasters: Value(countedCashPiasters),
          differencePiasters: Value(difference),
          electronicTotalsJson: Value(
            jsonEncode(summary.electronicNetByMethod),
          ),
          unsyncedPcsAcknowledged: Value(unsyncedPcsAcknowledged),
          goodsSalesCollectedPiasters: Value(
            summary.goodsSalesCollectedPiasters,
          ),
          servicesCollectedPiasters: Value(summary.servicesCollectedPiasters),
        ),
      );
      if (isOwnerDevice && varianceJournal != null) {
        await _postJournal(
          branchId: shift.branchId ?? '',
          referenceType: 'shift_close',
          referenceId: shiftId,
          journal: varianceJournal,
          employeeId: closedBy,
          at: closedAt,
        );
      }
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_shift_open_close',
        createdAt: closedAt,
        payload: {
          'p_action': 'close',
          'p_client_tx_uuid': tx,
          'p_shift_id': shiftId,
          'p_branch_id': shift.branchId,
          'p_counted_cash_piasters': countedCashPiasters,
          'p_expected_cash_piasters': expected,
          'p_difference_piasters': difference,
          'p_owner_cashout_total_piasters': shift.ownerCashoutTotalPiasters,
          'p_electronic_totals': summary.electronicNetByMethod,
          'p_goods_sales_collected_piasters':
              summary.goodsSalesCollectedPiasters,
          'p_services_collected_piasters': summary.servicesCollectedPiasters,
          'p_unsynced_pcs_acknowledged': unsyncedPcsAcknowledged,
          'p_closed_by': closedBy,
          'p_closed_at': closedAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    final closed = await (db.select(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(shiftId))).getSingle();
    return TreasuryShiftCloseResult(
      shift: closed,
      expectedCashPiasters: expected,
      countedCashPiasters: countedCashPiasters,
      differencePiasters: difference,
      varianceJournal: varianceJournal,
    );
  }

  /// Closes every open shift of the branch as one drawer: extra shifts are
  /// merged into the earliest one (opening cash becomes an inflow, movements
  /// are re-linked, owner cash-outs are folded), then it is closed with the
  /// counted cash.
  Future<TreasuryCloseAllResult> closeAllShifts({
    required String branchId,
    required int countedCashPiasters,
    required String closedBy,
    required DateTime closedAt,
    bool isOwnerDevice = false,
    bool unsyncedPcsAcknowledged = false,
  }) async {
    if (countedCashPiasters < 0) {
      throw const ValidationFailure('النقد المجرود لا يمكن أن يكون سالباً.');
    }
    late TreasuryShiftCloseResult close;
    var mergedShifts = 0;

    await db.transaction(() async {
      final open = await (db.select(db.localCashboxShifts)
            ..where((t) => t.branchId.equals(branchId) & t.status.equals('open'))
            ..orderBy([(t) => OrderingTerm.asc(t.openedAt)]))
          .get();
      if (open.isEmpty) {
        throw const ValidationFailure('لا توجد ورديات مفتوحة لهذا الفرع.');
      }
      final canonical = open.first;
      mergedShifts = open.length - 1;
      var ownerCashout = canonical.ownerCashoutTotalPiasters;
      for (final shift in open.skip(1)) {
        ownerCashout += shift.ownerCashoutTotalPiasters;
        if (shift.openingCashPiasters > 0) {
          await _cashMovement(
            clientTxUuid: newId(),
            branchId: branchId,
            shiftId: canonical.id,
            employeeId: shift.openedBy ?? closedBy,
            paymentMethod: 'cash',
            direction: 'in',
            amountPiasters: shift.openingCashPiasters,
            sourceType: 'shift_merge',
            sourceId: shift.id,
            createdAt: closedAt,
          );
        }
        await (db.update(db.localCashboxMovements)
              ..where((t) => t.shiftId.equals(shift.id)))
            .write(
          LocalCashboxMovementsCompanion(
            shiftId: Value(canonical.id),
            originalLocalShiftId: Value(shift.id),
          ),
        );
        await (db.update(db.localCashboxShifts)
              ..where((t) => t.id.equals(shift.id)))
            .write(
          LocalCashboxShiftsCompanion(
            status: const Value('merged'),
            mergedIntoShiftId: Value(canonical.id),
          ),
        );
      }
      await (db.update(db.localCashboxShifts)
            ..where((t) => t.id.equals(canonical.id)))
          .write(
        LocalCashboxShiftsCompanion(
          ownerCashoutTotalPiasters: Value(ownerCashout),
        ),
      );
      close = await closeShift(
        shiftId: canonical.id,
        countedCashPiasters: countedCashPiasters,
        closedBy: closedBy,
        closedAt: closedAt,
        isOwnerDevice: isOwnerDevice,
        unsyncedPcsAcknowledged: unsyncedPcsAcknowledged,
      );
    });

    return TreasuryCloseAllResult(
      close: close,
      mergedShifts: mergedShifts,
    );
  }

  // ---------------------------------------------------------------------------
  // Statement
  // ---------------------------------------------------------------------------

  Future<List<LocalCashboxMovement>> movements({
    required String branchId,
    String? shiftId,
    int limit = 200,
    bool ownerView = true,
  }) async {
    final select = db.select(db.localCashboxMovements)
      ..where((t) => t.branchId.equals(branchId))
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);
    if (shiftId != null) select.where((t) => t.shiftId.equals(shiftId));
    final rows = await select.get();
    if (ownerView) return rows;
    // Defense in depth on a shared PC: never render owner cash-outs to an
    // employee, even if the local mirror still has the rows.
    return rows.where((m) => !_isOwnerCashoutSource(m.sourceType)).toList();
  }

  // ---------------------------------------------------------------------------
  // Expenses
  // ---------------------------------------------------------------------------

  Future<List<LocalExpenseCategory>> expenseCategories({
    bool ownerView = true,
  }) {
    final select = db.select(db.localExpenseCategories)
      ..where((t) => t.isActive.equals(true))
      ..orderBy([(t) => OrderingTerm.asc(t.name)]);
    if (!ownerView) {
      select.where((t) => t.isConfidentialToOwner.equals(false));
    }
    return select.get();
  }

  Future<List<LocalExpense>> expenses(
    String branchId, {
    int limit = 100,
    bool ownerView = true,
  }) async {
    final rows =
        await (db.select(db.localExpenses)
              ..where((t) => t.branchId.equals(branchId))
              ..orderBy([(t) => OrderingTerm.desc(t.expenseDate)])
              ..limit(limit))
            .get();
    if (ownerView) return rows;
    final confidential = {
      for (final category in await db.select(db.localExpenseCategories).get())
        if (category.isConfidentialToOwner) category.id,
    };
    return rows.where((e) => !confidential.contains(e.categoryId)).toList();
  }

  Future<TreasuryExpenseResult> recordExpense(
    TreasuryExpenseRequest request,
  ) async {
    _validateAmount(request.amountPiasters);
    _validatePaymentMethod(request.paymentMethod);
    if (!request.canExpense) {
      throw const PermissionFailure('لا تملك صلاحية تسجيل المصروفات.');
    }
    LocalExpenseCategory? category;
    if (request.categoryId != null) {
      category = await (db.select(
        db.localExpenseCategories,
      )..where((t) => t.id.equals(request.categoryId!))).getSingleOrNull();
      if (category == null) {
        throw const ValidationFailure('فئة المصروف غير موجودة.');
      }
      if (category.isConfidentialToOwner && !request.isOwnerDevice) {
        throw const PermissionFailure('هذه الفئة خاصة بالمالك.');
      }
    }

    final shift = await _requireShift(request.branchId, request.shiftId);
    final cashAccount = _cashAccountFor(request.paymentMethod);
    final accountCode =
        request.accountCode ??
        expenseAccountForCategory(
          category?.name,
          confidentialToOwner: category?.isConfidentialToOwner ?? false,
        );
    final journal = journalEngine.buildExpenseEntry(
      branchId: request.branchId,
      expenseAccountCode: accountCode,
      amountPiasters: request.amountPiasters,
      cashAccountCode: cashAccount,
      categoryId: request.categoryId,
    );
    final tx = request.clientTxUuid ?? newId();
    final sourceType = (category?.isConfidentialToOwner ?? false)
        ? 'salary_expense'
        : 'expense';

    await db.transaction(() async {
      await db
          .into(db.localExpenses)
          .insert(
            LocalExpensesCompanion.insert(
              id: request.expenseId,
              clientTxUuid: Value(tx),
              branchId: Value(request.branchId),
              shiftId: Value(shift.id),
              categoryId: Value(request.categoryId),
              employeeId: Value(request.employeeId),
              paymentMethod: Value(request.paymentMethod),
              amountPiasters: Value(request.amountPiasters),
              notes: Value(request.notes.isEmpty ? null : request.notes),
              expenseDate: Value(_dateOnly(request.expenseDate)),
            ),
          );
      await _cashMovement(
        clientTxUuid: tx,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        paymentMethod: request.paymentMethod,
        direction: 'out',
        amountPiasters: request.amountPiasters,
        sourceType: sourceType,
        sourceId: request.expenseId,
        createdAt: request.expenseDate,
      );
      if (request.paymentMethod == 'cash' && sourceType == 'salary_expense') {
        await _addOwnerCashout(shift.id, request.amountPiasters);
      }
      if (request.isOwnerDevice) {
        await _postJournal(
          branchId: request.branchId,
          referenceType: 'expense',
          referenceId: request.expenseId,
          journal: journal,
          employeeId: request.employeeId,
          at: request.expenseDate,
        );
      }
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_expense',
        createdAt: request.expenseDate,
        payload: {
          'p_client_tx_uuid': tx,
          'p_expense_id': request.expenseId,
          'p_branch_id': request.branchId,
          'p_shift_id': shift.id,
          'p_category_id': request.categoryId,
          'p_employee_id': request.employeeId,
          'p_payment_method': request.paymentMethod,
          'p_amount_piasters': request.amountPiasters,
          'p_expense_account_code': accountCode,
          'p_notes': request.notes.isEmpty ? null : request.notes,
          'p_expense_date': _dateOnly(request.expenseDate).toIso8601String(),
          'p_client_created_at': request.expenseDate.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    final expense = await (db.select(
      db.localExpenses,
    )..where((t) => t.id.equals(request.expenseId))).getSingle();
    return TreasuryExpenseResult(
      expense: expense,
      journal: journal,
      shiftId: shift.id,
    );
  }

  // ---------------------------------------------------------------------------
  // Cashbox transfers (1101 <-> 1102)
  // ---------------------------------------------------------------------------

  Future<List<LocalCashboxTransfer>> transfers(
    String branchId, {
    int limit = 100,
  }) {
    return (db.select(db.localCashboxTransfers)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<TreasuryTransferResult> recordInternalTransfer(
    TreasuryTransferRequest request,
  ) async {
    _validateAmount(request.amountPiasters);
    if (!request.canTransferCashbox) {
      throw const PermissionFailure('لا تملك صلاحية تحويل الخزينة.');
    }
    if (request.transferNumber.trim().isEmpty) {
      throw const ValidationFailure('رقم التحويل مطلوب.');
    }
    final shift = await _requireShift(request.branchId, request.shiftId);
    final journal = journalEngine.buildCashboxInternalTransfer(
      branchId: request.branchId,
      cashToElectronic: request.cashToElectronic,
      amountPiasters: request.amountPiasters,
    );
    final tx = request.clientTxUuid ?? newId();
    final direction = request.cashToElectronic
        ? 'cash_to_electronic'
        : 'electronic_to_cash';

    await db.transaction(() async {
      await db
          .into(db.localCashboxTransfers)
          .insert(
            LocalCashboxTransfersCompanion.insert(
              id: request.transferId,
              clientTxUuid: Value(tx),
              transferNumber: Value(request.transferNumber),
              branchId: Value(request.branchId),
              shiftId: Value(shift.id),
              direction: direction,
              paymentMethod: Value(
                request.cashToElectronic ? 'electronic' : 'cash',
              ),
              amountPiasters: Value(request.amountPiasters),
              notes: Value(request.notes.isEmpty ? null : request.notes),
              createdBy: Value(request.employeeId),
              createdAt: Value(request.createdAt.toUtc()),
            ),
          );
      await _cashMovement(
        clientTxUuid: tx,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        paymentMethod: request.cashToElectronic ? 'cash' : 'electronic',
        direction: 'out',
        amountPiasters: request.amountPiasters,
        sourceType: 'cashbox_transfer',
        sourceId: request.transferId,
        createdAt: request.createdAt,
      );
      await _cashMovement(
        clientTxUuid: tx,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        paymentMethod: request.cashToElectronic ? 'electronic' : 'cash',
        direction: 'in',
        amountPiasters: request.amountPiasters,
        sourceType: 'cashbox_transfer',
        sourceId: request.transferId,
        createdAt: request.createdAt,
      );
      if (request.isOwnerDevice) {
        await _postJournal(
          branchId: request.branchId,
          referenceType: 'cashbox_transfer',
          referenceId: request.transferId,
          journal: journal,
          employeeId: request.employeeId,
          at: request.createdAt,
        );
      }
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_cashbox_transfer',
        createdAt: request.createdAt,
        payload: {
          'p_client_tx_uuid': tx,
          'p_transfer_id': request.transferId,
          'p_transfer_number': request.transferNumber,
          'p_branch_id': request.branchId,
          'p_shift_id': shift.id,
          'p_direction': direction,
          'p_payment_method': request.cashToElectronic ? 'electronic' : 'cash',
          'p_amount_piasters': request.amountPiasters,
          'p_notes': request.notes.isEmpty ? null : request.notes,
          'p_created_by': request.employeeId,
          'p_client_created_at': request.createdAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    final transfer = await (db.select(
      db.localCashboxTransfers,
    )..where((t) => t.id.equals(request.transferId))).getSingle();
    return TreasuryTransferResult(
      transfer: transfer,
      journal: journal,
      shiftId: shift.id,
    );
  }

  // ---------------------------------------------------------------------------
  // Owner withdrawals & reimbursements
  // ---------------------------------------------------------------------------

  Future<List<LocalOwnerWithdrawal>> ownerWithdrawals(
    String branchId, {
    int limit = 100,
    bool ownerView = true,
  }) {
    if (!ownerView) return Future.value(const []);
    return (db.select(db.localOwnerWithdrawals)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<List<LocalOwnerReimbursement>> ownerReimbursements(
    String branchId, {
    int limit = 100,
    bool ownerView = true,
  }) {
    if (!ownerView) return Future.value(const []);
    return (db.select(db.localOwnerReimbursements)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
          ..limit(limit))
        .get();
  }

  Future<TreasuryOwnerCashResult> recordOwnerWithdrawal(
    TreasuryOwnerCashRequest request,
  ) async {
    _validateOwnerCash(request);
    _validateAmount(request.amountPiasters);
    _validatePaymentMethod(request.paymentMethod);
    final shift = await _requireShift(request.branchId, request.shiftId);
    final journal = journalEngine.buildOwnerWithdrawalEntry(
      branchId: request.branchId,
      amountPiasters: request.amountPiasters,
      cashAccountCode: _cashAccountFor(request.paymentMethod),
      ownerId: request.ownerId,
    );
    final tx = request.clientTxUuid ?? newId();

    await db.transaction(() async {
      await db
          .into(db.localOwnerWithdrawals)
          .insert(
            LocalOwnerWithdrawalsCompanion.insert(
              id: request.id,
              clientTxUuid: Value(tx),
              branchId: Value(request.branchId),
              shiftId: Value(shift.id),
              ownerId: Value(request.ownerId),
              amountPiasters: Value(request.amountPiasters),
              paymentMethod: Value(request.paymentMethod),
              notes: Value(request.notes.isEmpty ? null : request.notes),
              createdAt: Value(request.createdAt.toUtc()),
            ),
          );
      await _cashMovement(
        clientTxUuid: tx,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.ownerId,
        paymentMethod: request.paymentMethod,
        direction: 'out',
        amountPiasters: request.amountPiasters,
        sourceType: 'owner_withdrawal',
        sourceId: request.id,
        createdAt: request.createdAt,
      );
      if (request.paymentMethod == 'cash') {
        await _addOwnerCashout(shift.id, request.amountPiasters);
      }
      if (request.isOwnerDevice) {
        await _postJournal(
          branchId: request.branchId,
          referenceType: 'owner_withdrawal',
          referenceId: request.id,
          journal: journal,
          employeeId: request.ownerId,
          at: request.createdAt,
        );
      }
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_owner_withdrawal',
        createdAt: request.createdAt,
        payload: {
          'p_client_tx_uuid': tx,
          'p_withdrawal_id': request.id,
          'p_branch_id': request.branchId,
          'p_shift_id': shift.id,
          'p_owner_id': request.ownerId,
          'p_amount_piasters': request.amountPiasters,
          'p_payment_method': request.paymentMethod,
          'p_notes': request.notes.isEmpty ? null : request.notes,
          'p_client_created_at': request.createdAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    return TreasuryOwnerCashResult(
      journal: journal,
      shiftId: shift.id,
      documentId: request.id,
    );
  }

  Future<TreasuryOwnerCashResult> recordOwnerReimbursement(
    TreasuryOwnerCashRequest request,
  ) async {
    _validateOwnerCash(request);
    _validateAmount(request.amountPiasters);
    _validatePaymentMethod(request.paymentMethod);
    final shift = await _requireShift(request.branchId, request.shiftId);
    final journal = journalEngine.buildOwnerReimbursementEntry(
      branchId: request.branchId,
      amountPiasters: request.amountPiasters,
      cashAccountCode: _cashAccountFor(request.paymentMethod),
      ownerId: request.ownerId,
    );
    final tx = request.clientTxUuid ?? newId();

    await db.transaction(() async {
      await db
          .into(db.localOwnerReimbursements)
          .insert(
            LocalOwnerReimbursementsCompanion.insert(
              id: request.id,
              clientTxUuid: Value(tx),
              reimbursementNumber: Value(
                request.documentNumber.isEmpty ? null : request.documentNumber,
              ),
              branchId: Value(request.branchId),
              shiftId: Value(shift.id),
              ownerId: Value(request.ownerId),
              paymentMethod: Value(request.paymentMethod),
              amountPiasters: Value(request.amountPiasters),
              notes: Value(request.notes.isEmpty ? null : request.notes),
              clientCreatedAt: Value(request.createdAt.toUtc()),
            ),
          );
      await _cashMovement(
        clientTxUuid: tx,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.ownerId,
        paymentMethod: request.paymentMethod,
        direction: 'out',
        amountPiasters: request.amountPiasters,
        sourceType: 'owner_reimbursement',
        sourceId: request.id,
        createdAt: request.createdAt,
      );
      if (request.paymentMethod == 'cash') {
        await _addOwnerCashout(shift.id, request.amountPiasters);
      }
      if (request.isOwnerDevice) {
        await _postJournal(
          branchId: request.branchId,
          referenceType: 'owner_reimbursement',
          referenceId: request.id,
          journal: journal,
          employeeId: request.ownerId,
          at: request.createdAt,
        );
      }
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_owner_reimbursement',
        createdAt: request.createdAt,
        payload: {
          'p_client_tx_uuid': tx,
          'p_reimbursement_id': request.id,
          'p_reimbursement_number': request.documentNumber.isEmpty
              ? null
              : request.documentNumber,
          'p_branch_id': request.branchId,
          'p_shift_id': shift.id,
          'p_owner_id': request.ownerId,
          'p_amount_piasters': request.amountPiasters,
          'p_payment_method': request.paymentMethod,
          'p_notes': request.notes.isEmpty ? null : request.notes,
          'p_client_created_at': request.createdAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    return TreasuryOwnerCashResult(
      journal: journal,
      shiftId: shift.id,
      documentId: request.id,
    );
  }

  // ---------------------------------------------------------------------------
  // Plumber / driver payouts
  // ---------------------------------------------------------------------------

  Future<List<LocalPlumber>> plumbers() => (db.select(
    db.localPlumbers,
  )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();

  Future<List<LocalDriver>> drivers() => (db.select(
    db.localDrivers,
  )..orderBy([(t) => OrderingTerm.asc(t.name)])).get();

  Future<List<LocalPlumberPayout>> plumberPayouts(
    String branchId, {
    int limit = 100,
  }) {
    return (db.select(db.localPlumberPayouts)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<List<LocalDriverPayout>> driverPayouts(
    String branchId, {
    int limit = 100,
  }) {
    return (db.select(db.localDriverPayouts)
          ..where((t) => t.branchId.equals(branchId))
          ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
          ..limit(limit))
        .get();
  }

  Future<TreasuryPayoutResult> recordPayout(
    TreasuryPayoutRequest request,
  ) async {
    _validateAmount(request.amountPiasters);
    _validatePaymentMethod(request.paymentMethod);
    if (!request.canPayout) {
      throw const PermissionFailure('لا تملك صلاحية صرف المستحقات.');
    }
    if (request.payoutNumber.trim().isEmpty) {
      throw const ValidationFailure('رقم أمر الصرف مطلوب.');
    }
    if (request.partyType != 'plumber' && request.partyType != 'driver') {
      throw const ValidationFailure('نوع المستحق غير معروف.');
    }
    final shift = await _requireShift(request.branchId, request.shiftId);

    late final JournalEntrySpec journal;
    var balanceAfter = 0;
    if (request.partyType == 'plumber') {
      final plumber = await (db.select(
        db.localPlumbers,
      )..where((t) => t.id.equals(request.partyId))).getSingleOrNull();
      if (plumber == null) {
        throw const ValidationFailure('السباك غير موجود.');
      }
      balanceAfter = plumber.balancePiasters - request.amountPiasters;
      journal = journalEngine.buildPlumberPayoutEntry(
        branchId: request.branchId,
        plumberId: request.partyId,
        amountPiasters: request.amountPiasters,
        cashAccountCode: _cashAccountFor(request.paymentMethod),
      );
    } else {
      final driver = await (db.select(
        db.localDrivers,
      )..where((t) => t.id.equals(request.partyId))).getSingleOrNull();
      if (driver == null) {
        throw const ValidationFailure('السائق غير موجود.');
      }
      balanceAfter = driver.balancePiasters - request.amountPiasters;
      journal = journalEngine.buildDriverPayoutEntry(
        branchId: request.branchId,
        driverId: request.partyId,
        amountPiasters: request.amountPiasters,
        cashAccountCode: _cashAccountFor(request.paymentMethod),
      );
    }

    final tx = request.clientTxUuid ?? newId();
    await db.transaction(() async {
      if (request.partyType == 'plumber') {
        await db
            .into(db.localPlumberPayouts)
            .insert(
              LocalPlumberPayoutsCompanion.insert(
                id: request.payoutId,
                clientTxUuid: Value(tx),
                payoutNumber: Value(request.payoutNumber),
                plumberId: Value(request.partyId),
                branchId: Value(request.branchId),
                shiftId: Value(shift.id),
                employeeId: Value(request.employeeId),
                paymentMethod: Value(request.paymentMethod),
                amountPiasters: Value(request.amountPiasters),
                notes: Value(request.notes.isEmpty ? null : request.notes),
                createdAt: Value(request.createdAt.toUtc()),
              ),
            );
        await db.customUpdate(
          'update local_plumbers set balance_piasters = balance_piasters - ? where id = ?',
          variables: [
            Variable.withInt(request.amountPiasters),
            Variable.withString(request.partyId),
          ],
          updates: {db.localPlumbers},
        );
      } else {
        await db
            .into(db.localDriverPayouts)
            .insert(
              LocalDriverPayoutsCompanion.insert(
                id: request.payoutId,
                clientTxUuid: Value(tx),
                payoutNumber: Value(request.payoutNumber),
                driverId: Value(request.partyId),
                branchId: Value(request.branchId),
                shiftId: Value(shift.id),
                employeeId: Value(request.employeeId),
                invoiceId: Value(request.invoiceId),
                paymentMethod: Value(request.paymentMethod),
                amountPiasters: Value(request.amountPiasters),
                notes: Value(request.notes.isEmpty ? null : request.notes),
                createdAt: Value(request.createdAt.toUtc()),
              ),
            );
        await db.customUpdate(
          'update local_drivers set balance_piasters = balance_piasters - ? where id = ?',
          variables: [
            Variable.withInt(request.amountPiasters),
            Variable.withString(request.partyId),
          ],
          updates: {db.localDrivers},
        );
      }
      await _cashMovement(
        clientTxUuid: tx,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        paymentMethod: request.paymentMethod,
        direction: 'out',
        amountPiasters: request.amountPiasters,
        sourceType: request.partyType == 'plumber'
            ? 'plumber_payout'
            : 'driver_payout',
        sourceId: request.payoutId,
        createdAt: request.createdAt,
      );
      if (request.isOwnerDevice) {
        await _postJournal(
          branchId: request.branchId,
          referenceType: '${request.partyType}_payout',
          referenceId: request.payoutId,
          journal: journal,
          employeeId: request.employeeId,
          at: request.createdAt,
        );
      }
      await _queue(
        clientTxUuid: tx,
        eventType: 'sync_plumber_driver_payout',
        createdAt: request.createdAt,
        payload: {
          'p_client_tx_uuid': tx,
          'p_payout_type': request.partyType,
          'p_payout_id': request.payoutId,
          'p_payout_number': request.payoutNumber,
          'p_party_id': request.partyId,
          'p_branch_id': request.branchId,
          'p_shift_id': shift.id,
          'p_invoice_id': request.invoiceId,
          'p_employee_id': request.employeeId,
          'p_payment_method': request.paymentMethod,
          'p_amount_piasters': request.amountPiasters,
          'p_notes': request.notes.isEmpty ? null : request.notes,
          'p_client_created_at': request.createdAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    return TreasuryPayoutResult(
      journal: journal,
      shiftId: shift.id,
      payoutId: request.payoutId,
      partyBalanceAfterPiasters: balanceAfter,
    );
  }

  // ---------------------------------------------------------------------------
  // Reversals
  // ---------------------------------------------------------------------------

  /// Reverses a posted treasury document: the original is marked `reversed`,
  /// its cashbox movements are mirrored, party/owner balances are restored,
  /// the Owner journal is mirrored and one `sync_document_reversal` event is
  /// queued for the server counter-document.
  Future<TreasuryReversalResult> reverseDocument(
    TreasuryReversalRequest request,
  ) async {
    if (request.reason.trim().isEmpty) {
      throw const ValidationFailure('سبب العكس مطلوب.');
    }
    final shift = await _requireShift(request.branchId, null);
    final tx = request.clientTxUuid ?? newId();
    return switch (request.documentType) {
      'expense' => _reverseExpense(request, shift, tx),
      'cashbox_transfer' => _reverseTransfer(request, shift, tx),
      'plumber_payout' || 'driver_payout' => _reversePayout(request, shift, tx),
      'owner_withdrawal' ||
      'owner_reimbursement' => _reverseOwnerCash(request, shift, tx),
      _ => throw const ValidationFailure('نوع المستند غير مدعوم للعكس.'),
    };
  }

  Future<TreasuryReversalResult> _reverseExpense(
    TreasuryReversalRequest request,
    LocalCashboxShift shift,
    String tx,
  ) async {
    final original = await (db.select(
      db.localExpenses,
    )..where((t) => t.id.equals(request.documentId))).getSingleOrNull();
    if (original == null) {
      throw const ValidationFailure('المصروف غير موجود.');
    }
    if (original.status != 'posted' || original.reversedBy != null) {
      throw const ValidationFailure('المستند معكوس بالفعل.');
    }
    if (!request.canExpense && !request.isOwner) {
      throw const PermissionFailure('لا تملك صلاحية عكس المصروفات.');
    }
    LocalExpenseCategory? category;
    if (original.categoryId != null) {
      category = await (db.select(
        db.localExpenseCategories,
      )..where((t) => t.id.equals(original.categoryId!))).getSingleOrNull();
    }
    final isConfidential = category?.isConfidentialToOwner ?? false;
    if (isConfidential && !request.isOwner) {
      throw const PermissionFailure('هذه الفئة خاصة بالمالك.');
    }
    final sourceType = isConfidential ? 'salary_expense' : 'expense';
    final originalJournal =
        await _storedJournal('expense', original.id) ??
        journalEngine.buildExpenseEntry(
          branchId: original.branchId ?? request.branchId,
          expenseAccountCode: expenseAccountForCategory(
            category?.name,
            confidentialToOwner: isConfidential,
          ),
          amountPiasters: original.amountPiasters,
          cashAccountCode: _cashAccountFor(original.paymentMethod),
        );
    final mirror = journalEngine.buildDocumentReversal(
      original: originalJournal,
      reversalDescription: 'عكس مصروف',
    );
    var restored = 0;
    await db.transaction(() async {
      await (db.update(
        db.localExpenses,
      )..where((t) => t.id.equals(original.id))).write(
        LocalExpensesCompanion(
          status: const Value('reversed'),
          reversedBy: Value(request.employeeId),
          reversedAt: Value(request.createdAt.toUtc()),
          reversalReason: Value(request.reason.trim()),
        ),
      );
      restored = await _mirrorCashMovements(
        originalSourceType: sourceType,
        originalId: original.id,
        reversalId: request.reversalId,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        clientTxUuid: tx,
        createdAt: request.createdAt,
      );
      if (isConfidential && original.paymentMethod == 'cash') {
        await _addOwnerCashout(shift.id, -original.amountPiasters);
      }
      await _finishReversal(
        request: request,
        tx: tx,
        originalJournal: mirror,
        referenceType: 'expense_reversal',
      );
    });
    return TreasuryReversalResult(
      documentType: request.documentType,
      originalId: original.id,
      journal: mirror,
      cashRestoredPiasters: restored,
      shiftId: shift.id,
    );
  }

  Future<TreasuryReversalResult> _reverseTransfer(
    TreasuryReversalRequest request,
    LocalCashboxShift shift,
    String tx,
  ) async {
    final original = await (db.select(
      db.localCashboxTransfers,
    )..where((t) => t.id.equals(request.documentId))).getSingleOrNull();
    if (original == null) {
      throw const ValidationFailure('التحويل غير موجود.');
    }
    if (original.status != 'posted' || original.reversedBy != null) {
      throw const ValidationFailure('المستند معكوس بالفعل.');
    }
    if (!request.canTransferCashbox && !request.isOwner) {
      throw const PermissionFailure('لا تملك صلاحية عكس التحويلات.');
    }
    final originalJournal =
        await _storedJournal('cashbox_transfer', original.id) ??
        journalEngine.buildCashboxInternalTransfer(
          branchId: original.branchId ?? request.branchId,
          cashToElectronic: original.direction == 'cash_to_electronic',
          amountPiasters: original.amountPiasters,
        );
    final mirror = journalEngine.buildDocumentReversal(
      original: originalJournal,
      reversalDescription: 'عكس تحويل خزينة',
    );
    var restored = 0;
    await db.transaction(() async {
      await (db.update(
        db.localCashboxTransfers,
      )..where((t) => t.id.equals(original.id))).write(
        LocalCashboxTransfersCompanion(
          status: const Value('reversed'),
          reversedBy: Value(request.employeeId),
          reversedAt: Value(request.createdAt.toUtc()),
          reversalReason: Value(request.reason.trim()),
        ),
      );
      restored = await _mirrorCashMovements(
        originalSourceType: 'cashbox_transfer',
        originalId: original.id,
        reversalId: request.reversalId,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        clientTxUuid: tx,
        createdAt: request.createdAt,
      );
      await _finishReversal(
        request: request,
        tx: tx,
        originalJournal: mirror,
        referenceType: 'cashbox_transfer_reversal',
      );
    });
    return TreasuryReversalResult(
      documentType: request.documentType,
      originalId: original.id,
      journal: mirror,
      cashRestoredPiasters: restored,
      shiftId: shift.id,
    );
  }

  Future<TreasuryReversalResult> _reversePayout(
    TreasuryReversalRequest request,
    LocalCashboxShift shift,
    String tx,
  ) async {
    if (!request.canPayout && !request.isOwner) {
      throw const PermissionFailure('لا تملك صلاحية عكس أوامر الصرف.');
    }
    final isPlumber = request.documentType == 'plumber_payout';
    final sourceType = isPlumber ? 'plumber_payout' : 'driver_payout';
    String? partyId;
    int amount = 0;
    JournalEntrySpec originalJournal;
    if (isPlumber) {
      final original = await (db.select(
        db.localPlumberPayouts,
      )..where((t) => t.id.equals(request.documentId))).getSingleOrNull();
      if (original == null) {
        throw const ValidationFailure('أمر الصرف غير موجود.');
      }
      if (original.status != 'posted' || original.reversedBy != null) {
        throw const ValidationFailure('المستند معكوس بالفعل.');
      }
      partyId = original.plumberId;
      amount = original.amountPiasters;
      originalJournal =
          await _storedJournal(sourceType, original.id) ??
          journalEngine.buildPlumberPayoutEntry(
            branchId: original.branchId ?? request.branchId,
            plumberId: original.plumberId ?? '',
            amountPiasters: original.amountPiasters,
            cashAccountCode: _cashAccountFor(original.paymentMethod ?? 'cash'),
          );
    } else {
      final original = await (db.select(
        db.localDriverPayouts,
      )..where((t) => t.id.equals(request.documentId))).getSingleOrNull();
      if (original == null) {
        throw const ValidationFailure('أمر الصرف غير موجود.');
      }
      if (original.status != 'posted' || original.reversedBy != null) {
        throw const ValidationFailure('المستند معكوس بالفعل.');
      }
      partyId = original.driverId;
      amount = original.amountPiasters;
      originalJournal =
          await _storedJournal(sourceType, original.id) ??
          journalEngine.buildDriverPayoutEntry(
            branchId: original.branchId ?? request.branchId,
            driverId: original.driverId ?? '',
            amountPiasters: original.amountPiasters,
            cashAccountCode: _cashAccountFor(original.paymentMethod ?? 'cash'),
          );
    }
    final mirror = journalEngine.buildDocumentReversal(
      original: originalJournal,
      reversalDescription: isPlumber
          ? 'عكس صرف مستحقات سباك'
          : 'عكس صرف أجرة سائق',
    );
    var restored = 0;
    await db.transaction(() async {
      if (isPlumber) {
        await (db.update(
          db.localPlumberPayouts,
        )..where((t) => t.id.equals(request.documentId))).write(
          LocalPlumberPayoutsCompanion(
            status: const Value('reversed'),
            reversedBy: Value(request.employeeId),
            reversedAt: Value(request.createdAt.toUtc()),
            reversalReason: Value(request.reason.trim()),
          ),
        );
      } else {
        await (db.update(
          db.localDriverPayouts,
        )..where((t) => t.id.equals(request.documentId))).write(
          LocalDriverPayoutsCompanion(
            status: const Value('reversed'),
            reversedBy: Value(request.employeeId),
            reversedAt: Value(request.createdAt.toUtc()),
            reversalReason: Value(request.reason.trim()),
          ),
        );
      }
      restored = await _mirrorCashMovements(
        originalSourceType: sourceType,
        originalId: request.documentId,
        reversalId: request.reversalId,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        clientTxUuid: tx,
        createdAt: request.createdAt,
      );
      if (partyId != null && partyId.isNotEmpty) {
        if (isPlumber) {
          await db.customUpdate(
            'update local_plumbers set balance_piasters = balance_piasters + ? where id = ?',
            variables: [
              Variable.withInt(amount),
              Variable.withString(partyId),
            ],
            updates: {db.localPlumbers},
          );
        } else {
          await db.customUpdate(
            'update local_drivers set balance_piasters = balance_piasters + ? where id = ?',
            variables: [
              Variable.withInt(amount),
              Variable.withString(partyId),
            ],
            updates: {db.localDrivers},
          );
        }
      }
      await _finishReversal(
        request: request,
        tx: tx,
        originalJournal: mirror,
        referenceType: '${sourceType}_reversal',
      );
    });
    return TreasuryReversalResult(
      documentType: request.documentType,
      originalId: request.documentId,
      journal: mirror,
      cashRestoredPiasters: restored,
      shiftId: shift.id,
    );
  }

  Future<TreasuryReversalResult> _reverseOwnerCash(
    TreasuryReversalRequest request,
    LocalCashboxShift shift,
    String tx,
  ) async {
    if (!request.isOwner) {
      throw const PermissionFailure('عكس مسحوبات المالك خاص بالمالك.');
    }
    final isWithdrawal = request.documentType == 'owner_withdrawal';
    final sourceType = isWithdrawal
        ? 'owner_withdrawal'
        : 'owner_reimbursement';
    String paymentMethod = 'cash';
    int amount = 0;
    JournalEntrySpec originalJournal;
    if (isWithdrawal) {
      final original = await (db.select(
        db.localOwnerWithdrawals,
      )..where((t) => t.id.equals(request.documentId))).getSingleOrNull();
      if (original == null) {
        throw const ValidationFailure('المستند غير موجود.');
      }
      if (original.status != 'posted' || original.reversedBy != null) {
        throw const ValidationFailure('المستند معكوس بالفعل.');
      }
      paymentMethod = original.paymentMethod ?? 'cash';
      amount = original.amountPiasters;
      originalJournal =
          await _storedJournal(sourceType, original.id) ??
          journalEngine.buildOwnerWithdrawalEntry(
            branchId: original.branchId ?? request.branchId,
            amountPiasters: original.amountPiasters,
            cashAccountCode: _cashAccountFor(paymentMethod),
          );
    } else {
      final original = await (db.select(
        db.localOwnerReimbursements,
      )..where((t) => t.id.equals(request.documentId))).getSingleOrNull();
      if (original == null) {
        throw const ValidationFailure('المستند غير موجود.');
      }
      if (original.status != 'posted' || original.reversedBy != null) {
        throw const ValidationFailure('المستند معكوس بالفعل.');
      }
      paymentMethod = original.paymentMethod ?? 'cash';
      amount = original.amountPiasters;
      originalJournal =
          await _storedJournal(sourceType, original.id) ??
          journalEngine.buildOwnerReimbursementEntry(
            branchId: original.branchId ?? request.branchId,
            amountPiasters: original.amountPiasters,
            cashAccountCode: _cashAccountFor(paymentMethod),
          );
    }
    final mirror = journalEngine.buildDocumentReversal(
      original: originalJournal,
      reversalDescription: isWithdrawal
          ? 'عكس مسحوبات مالك'
          : 'عكس رد مبلغ للمالك',
    );
    var restored = 0;
    await db.transaction(() async {
      if (isWithdrawal) {
        await (db.update(
          db.localOwnerWithdrawals,
        )..where((t) => t.id.equals(request.documentId))).write(
          LocalOwnerWithdrawalsCompanion(
            status: const Value('reversed'),
            reversedBy: Value(request.employeeId),
            reversedAt: Value(request.createdAt.toUtc()),
            reversalReason: Value(request.reason.trim()),
          ),
        );
      } else {
        await (db.update(
          db.localOwnerReimbursements,
        )..where((t) => t.id.equals(request.documentId))).write(
          LocalOwnerReimbursementsCompanion(
            status: const Value('reversed'),
            reversedBy: Value(request.employeeId),
            reversedAt: Value(request.createdAt.toUtc()),
            reversalReason: Value(request.reason.trim()),
          ),
        );
      }
      restored = await _mirrorCashMovements(
        originalSourceType: sourceType,
        originalId: request.documentId,
        reversalId: request.reversalId,
        branchId: request.branchId,
        shiftId: shift.id,
        employeeId: request.employeeId,
        clientTxUuid: tx,
        createdAt: request.createdAt,
      );
      if (paymentMethod == 'cash') {
        await _addOwnerCashout(shift.id, -amount);
      }
      await _finishReversal(
        request: request,
        tx: tx,
        originalJournal: mirror,
        referenceType: '${sourceType}_reversal',
      );
    });
    return TreasuryReversalResult(
      documentType: request.documentType,
      originalId: request.documentId,
      journal: mirror,
      cashRestoredPiasters: restored,
      shiftId: shift.id,
    );
  }

  /// Writes the mirror journal (Owner device) and the reversal outbox event.
  Future<void> _finishReversal({
    required TreasuryReversalRequest request,
    required String tx,
    required JournalEntrySpec originalJournal,
    required String referenceType,
  }) async {
    if (request.isOwnerDevice) {
      await _postJournal(
        branchId: request.branchId,
        referenceType: referenceType,
        referenceId: request.documentId,
        journal: originalJournal,
        employeeId: request.employeeId,
        at: request.createdAt,
      );
    }
    await _queue(
      clientTxUuid: tx,
      eventType: 'sync_document_reversal',
      createdAt: request.createdAt,
      payload: {
        'p_client_tx_uuid': tx,
        'p_document_type': request.documentType,
        'p_original_document_id': request.documentId,
        'p_reversal_document_id': request.reversalId,
        'p_branch_id': request.branchId,
        'p_reason': request.reason.trim(),
        'p_client_created_at': request.createdAt.toUtc().toIso8601String(),
        'p_sync_protocol_version': 1,
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Internals
  // ---------------------------------------------------------------------------

  Future<LocalCashboxShift> _requireShift(
    String branchId,
    String? shiftId,
  ) async {
    final select = db.select(db.localCashboxShifts)
      ..where((t) => t.status.equals('open'));
    if (shiftId != null) {
      select.where((t) => t.id.equals(shiftId));
    } else {
      select.where((t) => t.branchId.equals(branchId));
    }
    select
      ..orderBy([(t) => OrderingTerm.asc(t.openedAt)])
      ..limit(1);
    final shift = await select.getSingleOrNull();
    if (shift == null) {
      throw const ValidationFailure(
        'افتح وردية الخزينة أولاً (الخزينة ← الوردية).',
      );
    }
    return shift;
  }

  Future<(int, int)> _collectedSplit(String shiftId) async {
    var goods = 0;
    var services = 0;
    final saleMovements =
        await (db.select(db.localCashboxMovements)..where(
              (t) =>
                  t.shiftId.equals(shiftId) &
                  t.direction.equals('in') &
                  t.sourceType.equals('sale'),
            ))
            .get();
    for (final movement in saleMovements) {
      final invoiceId = movement.sourceId;
      if (invoiceId == null) {
        goods += movement.amountPiasters;
        continue;
      }
      final invoice = await (db.select(
        db.localSalesInvoices,
      )..where((t) => t.id.equals(invoiceId))).getSingleOrNull();
      if (invoice == null || invoice.totalPiasters <= 0) {
        goods += movement.amountPiasters;
        continue;
      }
      final serviceRows = await (db.select(
        db.localSalesInvoiceServices,
      )..where((t) => t.invoiceId.equals(invoiceId))).get();
      final servicesTotal = serviceRows.fold<int>(
        0,
        (sum, r) => sum + r.amountPiasters,
      );
      if (servicesTotal <= 0) {
        goods += movement.amountPiasters;
        continue;
      }
      // C13: remainder piaster(s) go to goods.
      final servicePortion =
          (movement.amountPiasters * servicesTotal) ~/ invoice.totalPiasters;
      services += servicePortion;
      goods += movement.amountPiasters - servicePortion;
    }
    return (goods, services);
  }

  /// Adds (or, with a negative delta on reversal, subtracts) cash owner
  /// cash-outs from the shift's opaque total, never going below zero.
  Future<void> _addOwnerCashout(String shiftId, int deltaPiasters) async {
    final shift = await (db.select(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(shiftId))).getSingle();
    final next = shift.ownerCashoutTotalPiasters + deltaPiasters;
    await (db.update(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(shiftId))).write(
      LocalCashboxShiftsCompanion(
        ownerCashoutTotalPiasters: Value(next < 0 ? 0 : next),
      ),
    );
  }

  Future<void> _cashMovement({
    required String clientTxUuid,
    required String branchId,
    required String shiftId,
    required String employeeId,
    required String paymentMethod,
    required String direction,
    required int amountPiasters,
    required String sourceType,
    required String sourceId,
    required DateTime createdAt,
  }) {
    return db
        .into(db.localCashboxMovements)
        .insert(
          LocalCashboxMovementsCompanion.insert(
            id: newId(),
            clientTxUuid: Value(clientTxUuid),
            branchId: Value(branchId),
            shiftId: Value(shiftId),
            employeeId: Value(employeeId),
            paymentMethod: Value(paymentMethod),
            direction: Value(direction),
            amountPiasters: Value(amountPiasters),
            sourceType: Value(sourceType),
            sourceId: Value(sourceId),
            createdAt: Value(createdAt.toUtc()),
          ),
        );
  }

  Future<void> _postJournal({
    required String branchId,
    required String referenceType,
    required String referenceId,
    required JournalEntrySpec journal,
    required String employeeId,
    required DateTime at,
  }) async {
    final entryId = newId();
    await db
        .into(db.localJournalEntries)
        .insert(
          LocalJournalEntriesCompanion.insert(
            id: entryId,
            branchId: Value(branchId),
            referenceType: Value(referenceType),
            referenceId: Value(referenceId),
            description: Value(journal.description),
            createdBy: Value(employeeId),
            createdAt: Value(at.toUtc()),
          ),
        );
    for (final line in journal.lines) {
      await db
          .into(db.localJournalLines)
          .insert(
            LocalJournalLinesCompanion.insert(
              id: newId(),
              entryId: entryId,
              accountCode: line.accountCode,
              debitPiasters: Value(line.debitPiasters),
              creditPiasters: Value(line.creditPiasters),
              partyType: Value(line.partyType),
              partyId: Value(line.partyId),
            ),
          );
    }
  }

  /// Reads the original Owner journal entry for a document when it exists on
  /// this device. Employee devices have no journal rows and rebuild the entry
  /// from the document instead.
  Future<JournalEntrySpec?> _storedJournal(
    String referenceType,
    String referenceId,
  ) async {
    final entries =
        await (db.select(db.localJournalEntries)
              ..where(
                (t) =>
                    t.referenceId.equals(referenceId) &
                    t.referenceType.equals(referenceType),
              )
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
            .get();
    if (entries.isEmpty) return null;
    final entry = entries.first;
    final lines = await (db.select(
      db.localJournalLines,
    )..where((t) => t.entryId.equals(entry.id))).get();
    if (lines.isEmpty) return null;
    return JournalEntrySpec(
      description: entry.description ?? 'مستند خزينة',
      lines: [
        for (final line in lines)
          JournalLineSpec(
            accountCode: line.accountCode,
            branchId: entry.branchId ?? '',
            debitPiasters: line.debitPiasters,
            creditPiasters: line.creditPiasters,
            partyId: line.partyId,
            partyType: line.partyType,
          ),
      ],
    );
  }

  /// Writes the opposite cashbox movements for a reversed document.
  ///
  /// Returns the net cash restored to the drawer (positive) so callers can
  /// report it. A transfer mirrors both legs and nets to zero.
  Future<int> _mirrorCashMovements({
    required String originalSourceType,
    required String originalId,
    required String reversalId,
    required String branchId,
    required String shiftId,
    required String employeeId,
    required String clientTxUuid,
    required DateTime createdAt,
  }) async {
    final originals =
        await (db.select(db.localCashboxMovements)..where(
              (t) =>
                  t.sourceId.equals(originalId) &
                  t.sourceType.equals(originalSourceType),
            ))
            .get();
    if (originals.isEmpty) {
      throw const ValidationFailure('لا توجد حركة خزينة أصلية لعكسها.');
    }
    var restored = 0;
    for (final movement in originals) {
      restored += movement.direction == 'in'
          ? -movement.amountPiasters
          : movement.amountPiasters;
      await db
          .into(db.localCashboxMovements)
          .insert(
            LocalCashboxMovementsCompanion.insert(
              id: newId(),
              clientTxUuid: Value(clientTxUuid),
              branchId: Value(branchId),
              shiftId: Value(shiftId),
              employeeId: Value(employeeId),
              paymentMethod: Value(movement.paymentMethod),
              direction: Value(movement.direction == 'in' ? 'out' : 'in'),
              amountPiasters: Value(movement.amountPiasters),
              sourceType: Value('${movement.sourceType}_reversal'),
              sourceId: Value(reversalId),
              createdAt: Value(createdAt.toUtc()),
            ),
          );
    }
    return restored;
  }

  Future<void> _queue({
    required String clientTxUuid,
    required String eventType,
    required Map<String, dynamic> payload,
    required DateTime createdAt,
    bool goodsPhysicallyMoved = false,
  }) {
    return db
        .into(db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: newId(),
            clientTxUuid: clientTxUuid,
            eventType: eventType,
            payloadJson: jsonEncode(payload),
            goodsPhysicallyMoved: Value(goodsPhysicallyMoved),
            createdAt: createdAt.toUtc(),
          ),
        );
  }

  static void _validateOwnerCash(TreasuryOwnerCashRequest request) {
    if (!request.isOwner) {
      throw const PermissionFailure('مسحوبات المالك وردودها خاصة بالمالك.');
    }
  }

  static String _cashAccountFor(String paymentMethod) => paymentMethod == 'cash'
      ? AccountCodes.cashPhysical
      : AccountCodes.cashElectronic;

  static void _validateAmount(int amountPiasters) {
    if (amountPiasters <= 0) {
      throw const ValidationFailure('المبلغ يجب أن يكون أكبر من صفر.');
    }
  }

  static void _validatePaymentMethod(String paymentMethod) {
    if (!treasuryPaymentMethods.contains(paymentMethod)) {
      throw const ValidationFailure('طريقة الدفع غير مدعومة.');
    }
  }

  static DateTime _dateOnly(DateTime value) =>
      DateTime(value.year, value.month, value.day);
}
