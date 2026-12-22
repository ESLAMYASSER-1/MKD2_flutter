import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/features/treasury/application/treasury_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late TreasuryService service;
  final t0 = DateTime.utc(2026, 12, 21, 9);

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = TreasuryService(db: db, newId: () => 'id-${++counter}');
    await db
        .into(db.localExpenseCategories)
        .insert(
          LocalExpenseCategoriesCompanion.insert(
            id: 'C-RENT',
            name: const Value('إيجار'),
          ),
        );
    await db
        .into(db.localExpenseCategories)
        .insert(
          LocalExpenseCategoriesCompanion.insert(
            id: 'C-SALARY',
            name: const Value('رواتب'),
            isConfidentialToOwner: const Value(true),
          ),
        );
  });

  tearDown(() => db.close());

  Future<LocalCashboxShift> openShift({int opening = 10000}) =>
      service.openShift(
        shiftId: 'S1',
        branchId: 'B1',
        employeeId: 'U1',
        openingCashPiasters: opening,
        openedAt: t0,
      );

  TreasuryExpenseRequest expense({
    int amount = 2000,
    String? categoryId = 'C-RENT',
    String method = 'cash',
    bool canExpense = true,
    bool owner = true,
  }) => TreasuryExpenseRequest(
    expenseId: 'EXP-1',
    branchId: 'B1',
    employeeId: 'U1',
    categoryId: categoryId,
    amountPiasters: amount,
    paymentMethod: method,
    expenseDate: t0,
    isOwnerDevice: owner,
    canExpense: canExpense,
  );

  test('opens one shift per branch and queues sync', () async {
    final shift = await openShift();
    expect(shift.status, 'open');
    expect(shift.openingCashPiasters, 10000);
    expect((await service.activeShift('B1'))!.id, 'S1');

    await expectLater(openShift(), throwsA(isA<ValidationFailure>()));

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_shift_open_close');
  });

  test('close computes expected cash and posts a shortage variance', () async {
    await openShift();
    await service.recordExpense(expense(amount: 2000));
    await service.recordOwnerWithdrawal(
      TreasuryOwnerCashRequest(
        id: 'W1',
        branchId: 'B1',
        ownerId: 'O1',
        amountPiasters: 3000,
        createdAt: t0,
        isOwner: true,
      ),
    );

    final summary = await service.shiftSummary('S1');
    expect(summary.expectedCashPiasters, 5000);
    expect(summary.ownerWithdrawalsCashPiasters, 3000);

    final result = await service.closeShift(
      shiftId: 'S1',
      countedCashPiasters: 4500,
      closedBy: 'U1',
      closedAt: t0,
      isOwnerDevice: true,
    );
    expect(result.differencePiasters, -500);
    expect(result.varianceJournal!.isBalanced, isTrue);
    expect(result.shift.status, 'closed');
    expect(result.shift.countedCashPiasters, 4500);
    expect(result.shift.expectedCashPiasters, 5000);

    final varianceEntry = (await db.select(db.localJournalEntries).get())
        .singleWhere((e) => e.referenceType == 'shift_close');
    final lines = await (db.select(
      db.localJournalLines,
    )..where((l) => l.entryId.equals(varianceEntry.id))).get();
    final variance = lines.where((l) => l.accountCode == '6201').single;
    expect(variance.debitPiasters, 500);
    expect(
      lines.where((l) => l.accountCode == '1101').single.creditPiasters,
      500,
    );

    await expectLater(
      service.closeShift(
        shiftId: 'S1',
        countedCashPiasters: 4500,
        closedBy: 'U1',
        closedAt: t0,
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('close posts an overage the other way', () async {
    await openShift();
    final result = await service.closeShift(
      shiftId: 'S1',
      countedCashPiasters: 10500,
      closedBy: 'U1',
      closedAt: t0,
      isOwnerDevice: true,
    );
    expect(result.differencePiasters, 500);
    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == '1101').single.debitPiasters,
      500,
    );
    expect(
      lines.where((l) => l.accountCode == '6201').single.creditPiasters,
      500,
    );
  });

  test('expense validates permission, category and the open shift', () async {
    await expectLater(
      service.recordExpense(expense()),
      throwsA(isA<ValidationFailure>()),
    );
    await openShift();
    await expectLater(
      service.recordExpense(expense(canExpense: false)),
      throwsA(isA<PermissionFailure>()),
    );
    await expectLater(
      service.recordExpense(expense(categoryId: 'C-SALARY', owner: false)),
      throwsA(isA<PermissionFailure>()),
    );
    await expectLater(
      service.recordExpense(expense(amount: 0)),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.recordExpense(expense(method: 'cheque')),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('cash expense writes the row, movement, journal and outbox', () async {
    await openShift();
    final result = await service.recordExpense(expense());

    expect(result.expense.amountPiasters, 2000);
    expect(result.journal.isBalanced, isTrue);

    final movement = await db.select(db.localCashboxMovements).getSingle();
    expect(movement.direction, 'out');
    expect(movement.amountPiasters, 2000);
    expect(movement.sourceType, 'expense');

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == '6101').single.debitPiasters,
      2000,
    );
    expect(
      lines.where((l) => l.accountCode == '1101').single.creditPiasters,
      2000,
    );

    final outbox = await db.select(db.syncOutbox).get();
    expect(outbox.map((e) => e.eventType), contains('sync_expense'));
  });

  test(
    'a confidential salary expense folds into the owner cash-out total',
    () async {
      await openShift();
      await service.recordExpense(
        expense(categoryId: 'C-SALARY', amount: 4000),
      );
      final shift = await service.activeShift('B1');
      expect(shift!.ownerCashoutTotalPiasters, 4000);
      final summary = await service.shiftSummary('S1');
      expect(summary.expectedCashPiasters, 6000);
      expect(summary.salaryExpensesCashPiasters, 4000);

      final lines = await db.select(db.localJournalLines).get();
      expect(
        lines.where((l) => l.accountCode == '6102').single.debitPiasters,
        4000,
      );
      final movement = await db.select(db.localCashboxMovements).getSingle();
      expect(movement.sourceType, 'salary_expense');
    },
  );

  test(
    'internal transfer moves cash to electronic with a balanced entry',
    () async {
      await openShift();
      final result = await service.recordInternalTransfer(
        TreasuryTransferRequest(
          transferId: 'T1',
          transferNumber: 'TRF-1',
          branchId: 'B1',
          employeeId: 'U1',
          cashToElectronic: true,
          amountPiasters: 4000,
          createdAt: t0,
          canTransferCashbox: true,
          isOwnerDevice: true,
        ),
      );
      expect(result.journal.isBalanced, isTrue);
      expect(result.transfer.direction, 'cash_to_electronic');

      final movements = await db.select(db.localCashboxMovements).get();
      expect(movements, hasLength(2));
      expect(
        movements.where((m) => m.direction == 'out').single.paymentMethod,
        'cash',
      );
      expect(
        movements.where((m) => m.direction == 'in').single.paymentMethod,
        'electronic',
      );
      final lines = await db.select(db.localJournalLines).get();
      expect(
        lines.where((l) => l.accountCode == '1102').single.debitPiasters,
        4000,
      );
      expect(
        lines.where((l) => l.accountCode == '1101').single.creditPiasters,
        4000,
      );

      await expectLater(
        service.recordInternalTransfer(
          TreasuryTransferRequest(
            transferId: 'T2',
            transferNumber: 'TRF-2',
            branchId: 'B1',
            employeeId: 'U1',
            cashToElectronic: false,
            amountPiasters: 1000,
            createdAt: t0,
          ),
        ),
        throwsA(isA<PermissionFailure>()),
      );
    },
  );

  test('owner withdrawal and reimbursement post 3201 and 3102', () async {
    await openShift();
    await expectLater(
      service.recordOwnerWithdrawal(
        TreasuryOwnerCashRequest(
          id: 'W0',
          branchId: 'B1',
          ownerId: 'O1',
          amountPiasters: 1000,
          createdAt: t0,
        ),
      ),
      throwsA(isA<PermissionFailure>()),
    );
    await service.recordOwnerWithdrawal(
      TreasuryOwnerCashRequest(
        id: 'W1',
        branchId: 'B1',
        ownerId: 'O1',
        amountPiasters: 3000,
        createdAt: t0,
        isOwnerDevice: true,
        isOwner: true,
      ),
    );
    await service.recordOwnerReimbursement(
      TreasuryOwnerCashRequest(
        id: 'R1',
        branchId: 'B1',
        ownerId: 'O1',
        amountPiasters: 1000,
        createdAt: t0,
        isOwnerDevice: true,
        isOwner: true,
      ),
    );

    final shift = await service.activeShift('B1');
    expect(shift!.ownerCashoutTotalPiasters, 4000);
    final summary = await service.shiftSummary('S1');
    expect(summary.expectedCashPiasters, 6000);
    expect(summary.ownerReimbursementsCashPiasters, 1000);

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == '3201').single.debitPiasters,
      3000,
    );
    expect(
      lines.where((l) => l.accountCode == '3102').single.debitPiasters,
      1000,
    );
    expect(
      lines
          .where((l) => l.accountCode == '1101')
          .fold<int>(0, (sum, l) => sum + l.creditPiasters),
      4000,
    );
    final outbox = await db.select(db.syncOutbox).get();
    expect(
      outbox.map((e) => e.eventType),
      containsAll(['sync_owner_withdrawal', 'sync_owner_reimbursement']),
    );
  });

  test(
    'an electronic owner withdrawal leaves the cash-out total alone',
    () async {
      await openShift();
      await service.recordOwnerWithdrawal(
        TreasuryOwnerCashRequest(
          id: 'W1',
          branchId: 'B1',
          ownerId: 'O1',
          amountPiasters: 2500,
          paymentMethod: 'instapay',
          createdAt: t0,
          isOwnerDevice: true,
          isOwner: true,
        ),
      );
      final shift = await service.activeShift('B1');
      expect(shift!.ownerCashoutTotalPiasters, 0);
      final lines = await db.select(db.localJournalLines).get();
      expect(
        lines.where((l) => l.accountCode == '1102').single.creditPiasters,
        2500,
      );
    },
  );

  test('payouts reduce party balances and post 2202 / 2203', () async {
    await openShift();
    await db
        .into(db.localPlumbers)
        .insert(
          LocalPlumbersCompanion.insert(
            id: 'PL1',
            name: const Value('سباك'),
            balancePiasters: const Value(8000),
          ),
        );
    await db
        .into(db.localDrivers)
        .insert(
          LocalDriversCompanion.insert(
            id: 'DR1',
            name: const Value('سائق'),
            balancePiasters: const Value(5000),
          ),
        );

    final plumber = await service.recordPayout(
      TreasuryPayoutRequest(
        partyType: 'plumber',
        payoutId: 'P1',
        payoutNumber: 'PYT-1',
        partyId: 'PL1',
        branchId: 'B1',
        employeeId: 'U1',
        amountPiasters: 3000,
        createdAt: t0,
        canPayout: true,
        isOwnerDevice: true,
      ),
    );
    expect(plumber.partyBalanceAfterPiasters, 5000);

    final driver = await service.recordPayout(
      TreasuryPayoutRequest(
        partyType: 'driver',
        payoutId: 'P2',
        payoutNumber: 'PYT-2',
        partyId: 'DR1',
        branchId: 'B1',
        employeeId: 'U1',
        amountPiasters: 2000,
        createdAt: t0,
        canPayout: true,
        isOwnerDevice: true,
      ),
    );
    expect(driver.partyBalanceAfterPiasters, 3000);

    final lines = await db.select(db.localJournalLines).get();
    final plumberLine = lines.where((l) => l.accountCode == '2202').single;
    expect(plumberLine.debitPiasters, 3000);
    expect(plumberLine.partyType, 'plumber');
    expect(plumberLine.partyId, 'PL1');
    final driverLine = lines.where((l) => l.accountCode == '2203').single;
    expect(driverLine.partyType, 'driver');
    expect(driverLine.partyId, 'DR1');

    await expectLater(
      service.recordPayout(
        TreasuryPayoutRequest(
          partyType: 'plumber',
          payoutId: 'P3',
          payoutNumber: 'PYT-3',
          partyId: 'PL1',
          branchId: 'B1',
          employeeId: 'U1',
          amountPiasters: 1000,
          createdAt: t0,
        ),
      ),
      throwsA(isA<PermissionFailure>()),
    );
    await expectLater(
      service.recordPayout(
        TreasuryPayoutRequest(
          partyType: 'plumber',
          payoutId: 'P4',
          payoutNumber: 'PYT-4',
          partyId: 'MISSING',
          branchId: 'B1',
          employeeId: 'U1',
          amountPiasters: 1000,
          createdAt: t0,
          canPayout: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  TreasuryReversalRequest reversal(
    String documentType,
    String documentId, {
    String reversalId = 'REV-1',
    String reason = 'خطأ في التسجيل',
    bool canExpense = true,
    bool canTransferCashbox = true,
    bool canPayout = true,
    bool isOwner = true,
  }) => TreasuryReversalRequest(
    documentType: documentType,
    documentId: documentId,
    reversalId: reversalId,
    branchId: 'B1',
    employeeId: 'U1',
    reason: reason,
    createdAt: t0,
    isOwnerDevice: isOwner,
    canExpense: canExpense,
    canTransferCashbox: canTransferCashbox,
    canPayout: canPayout,
    isOwner: isOwner,
  );

  test('closing all shifts merges the extras into the earliest one',
      () async {
    await openShift();
    // A leftover shift from another PC, bypassing the one-open guard.
    await db.into(db.localCashboxShifts).insert(
          LocalCashboxShiftsCompanion.insert(
            id: 'S2',
            branchId: const Value('B1'),
            openedBy: const Value('U2'),
            openingCashPiasters: const Value(5000),
            openedAt: Value(t0.add(const Duration(hours: 1))),
            ownerCashoutTotalPiasters: const Value(1000),
          ),
        );
    await db.into(db.localCashboxMovements).insert(
          LocalCashboxMovementsCompanion.insert(
            id: 'M2',
            branchId: const Value('B1'),
            shiftId: const Value('S2'),
            direction: const Value('in'),
            amountPiasters: const Value(2000),
            paymentMethod: const Value('cash'),
            sourceType: const Value('sale'),
            createdAt: Value(t0),
          ),
        );

    final result = await service.closeAllShifts(
      branchId: 'B1',
      countedCashPiasters: 16000,
      closedBy: 'U1',
      closedAt: t0,
      isOwnerDevice: true,
    );

    expect(result.mergedShifts, 1);
    expect(result.close.expectedCashPiasters, 16000);
    expect(result.close.differencePiasters, 0);

    final shifts = await db.select(db.localCashboxShifts).get();
    expect(shifts.where((s) => s.status == 'closed'), hasLength(1));
    expect(
      shifts.where((s) => s.status == 'merged').single.mergedIntoShiftId,
      'S1',
    );
    final canonical = shifts.singleWhere((s) => s.id == 'S1');
    expect(canonical.ownerCashoutTotalPiasters, 1000);

    final movements = await db.select(db.localCashboxMovements).get();
    expect(movements.where((m) => m.shiftId == 'S1'), hasLength(2));
    expect(movements.every((m) => m.shiftId == 'S1'), isTrue);
  });

  test('closing all shifts with none open is rejected', () async {
    await expectLater(
      service.closeAllShifts(
        branchId: 'B1',
        countedCashPiasters: 0,
        closedBy: 'U1',
        closedAt: t0,
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('expense reversal restores cash and mirrors the journal', () async {
    await openShift();
    await service.recordExpense(expense());

    final result = await service.reverseDocument(reversal('expense', 'EXP-1'));
    expect(result.cashRestoredPiasters, 2000);

    final summary = await service.shiftSummary('S1');
    expect(summary.expectedCashPiasters, 10000);
    final original = await db.select(db.localExpenses).getSingle();
    expect(original.status, 'reversed');
    expect(original.reversedBy, 'U1');
    expect(original.reversalReason, 'خطأ في التسجيل');

    final movements = await db.select(db.localCashboxMovements).get();
    expect(movements, hasLength(2));
    final mirrored = movements.singleWhere((m) => m.direction == 'in');
    expect(mirrored.sourceType, 'expense_reversal');
    expect(mirrored.amountPiasters, 2000);

    final entry = (await db.select(db.localJournalEntries).get()).singleWhere(
      (e) => e.referenceType == 'expense_reversal',
    );
    final lines = await (db.select(
      db.localJournalLines,
    )..where((l) => l.entryId.equals(entry.id))).get();
    expect(
      lines.where((l) => l.accountCode == '1101').single.debitPiasters,
      2000,
    );
    expect(
      lines.where((l) => l.accountCode == '6101').single.creditPiasters,
      2000,
    );

    final outbox = await db.select(db.syncOutbox).get();
    expect(outbox.map((e) => e.eventType), contains('sync_document_reversal'));

    await expectLater(
      service.reverseDocument(
        reversal('expense', 'EXP-1', reversalId: 'REV-2'),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.reverseDocument(
        reversal('expense', 'EXP-1', reversalId: 'REV-3', reason: ' '),
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('owner withdrawal reversal reduces the opaque cash-out total', () async {
    await openShift();
    await service.recordOwnerWithdrawal(
      TreasuryOwnerCashRequest(
        id: 'W1',
        branchId: 'B1',
        ownerId: 'O1',
        amountPiasters: 3000,
        createdAt: t0,
        isOwnerDevice: true,
        isOwner: true,
      ),
    );
    expect((await service.activeShift('B1'))!.ownerCashoutTotalPiasters, 3000);

    await service.reverseDocument(reversal('owner_withdrawal', 'W1'));

    final shift = await service.activeShift('B1');
    expect(shift!.ownerCashoutTotalPiasters, 0);
    final summary = await service.shiftSummary('S1');
    expect(summary.expectedCashPiasters, 10000);
    expect(summary.ownerWithdrawalsCashPiasters, 0);

    final entry = (await db.select(db.localJournalEntries).get()).singleWhere(
      (e) => e.referenceType == 'owner_withdrawal_reversal',
    );
    final lines = await (db.select(
      db.localJournalLines,
    )..where((l) => l.entryId.equals(entry.id))).get();
    expect(
      lines.where((l) => l.accountCode == '1101').single.debitPiasters,
      3000,
    );
    expect(
      lines.where((l) => l.accountCode == '3201').single.creditPiasters,
      3000,
    );

    await expectLater(
      service.reverseDocument(
        reversal('owner_withdrawal', 'W1', reversalId: 'REV-2', isOwner: false),
      ),
      throwsA(isA<PermissionFailure>()),
    );
  });

  test('payout reversal restores the party balance', () async {
    await openShift();
    await db
        .into(db.localPlumbers)
        .insert(
          LocalPlumbersCompanion.insert(
            id: 'PL1',
            name: const Value('سباك'),
            balancePiasters: const Value(8000),
          ),
        );
    await service.recordPayout(
      TreasuryPayoutRequest(
        partyType: 'plumber',
        payoutId: 'P1',
        payoutNumber: 'PYT-1',
        partyId: 'PL1',
        branchId: 'B1',
        employeeId: 'U1',
        amountPiasters: 3000,
        createdAt: t0,
        canPayout: true,
        isOwnerDevice: true,
      ),
    );
    expect(
      (await db.select(db.localPlumbers).getSingle()).balancePiasters,
      5000,
    );

    final result = await service.reverseDocument(
      reversal('plumber_payout', 'P1'),
    );
    expect(result.cashRestoredPiasters, 3000);
    expect(
      (await db.select(db.localPlumbers).getSingle()).balancePiasters,
      8000,
    );
    final summary = await service.shiftSummary('S1');
    expect(summary.expectedCashPiasters, 10000);
  });

  test('transfer reversal mirrors both legs and nets to zero', () async {
    await openShift();
    await service.recordInternalTransfer(
      TreasuryTransferRequest(
        transferId: 'T1',
        transferNumber: 'TRF-1',
        branchId: 'B1',
        employeeId: 'U1',
        cashToElectronic: true,
        amountPiasters: 4000,
        createdAt: t0,
        canTransferCashbox: true,
        isOwnerDevice: true,
      ),
    );
    await service.reverseDocument(reversal('cashbox_transfer', 'T1'));

    final movements = await db.select(db.localCashboxMovements).get();
    expect(movements, hasLength(4));
    expect(
      movements.where((m) => m.sourceType == 'cashbox_transfer_reversal'),
      hasLength(2),
    );
    final summary = await service.shiftSummary('S1');
    expect(summary.expectedCashPiasters, 10000);

    await expectLater(
      service.reverseDocument(
        reversal('cashbox_transfer', 'T1', reversalId: 'REV-2'),
      ),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('shift summary splits partial sale payment goods vs services', () async {
    await openShift();
    await db
        .into(db.localSalesInvoices)
        .insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV1',
            clientTxUuid: 'ITX1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            totalPiasters: 12000,
            paidPiasters: 6000,
            clientCreatedAt: t0,
          ),
        );
    await db
        .into(db.localSalesInvoiceServices)
        .insert(
          LocalSalesInvoiceServicesCompanion.insert(
            id: 'SRV1',
            invoiceId: 'INV1',
            serviceType: 'plumber',
            amountPiasters: const Value(2000),
          ),
        );
    await db
        .into(db.localCashboxMovements)
        .insert(
          LocalCashboxMovementsCompanion.insert(
            id: 'M1',
            branchId: const Value('B1'),
            shiftId: const Value('S1'),
            direction: const Value('in'),
            amountPiasters: const Value(6000),
            sourceType: const Value('sale'),
            sourceId: const Value('INV1'),
            paymentMethod: const Value('cash'),
            createdAt: Value(t0),
          ),
        );

    final summary = await service.shiftSummary('S1');
    expect(summary.goodsSalesCollectedPiasters, 5000);
    expect(summary.servicesCollectedPiasters, 1000);
  });

  test(
    'employee reads hide owner cash-outs and confidential expenses',
    () async {
      await openShift();
      await service.recordExpense(
        expense(categoryId: 'C-SALARY', amount: 4000),
      );
      await service.recordOwnerWithdrawal(
        TreasuryOwnerCashRequest(
          id: 'W1',
          branchId: 'B1',
          ownerId: 'O1',
          amountPiasters: 3000,
          createdAt: t0,
          isOwner: true,
        ),
      );

      expect(await service.movements(branchId: 'B1'), hasLength(2));
      expect(
        await service.movements(branchId: 'B1', ownerView: false),
        isEmpty,
      );
      expect(await service.expenses('B1'), hasLength(1));
      expect(await service.expenses('B1', ownerView: false), isEmpty);
      expect(await service.ownerWithdrawals('B1'), hasLength(1));
      expect(await service.ownerWithdrawals('B1', ownerView: false), isEmpty);
    },
  );

  test('expense categories hide confidential rows from employees', () async {
    expect(await service.expenseCategories(ownerView: true), hasLength(2));
    final employee = await service.expenseCategories(ownerView: false);
    expect(employee.map((c) => c.id), ['C-RENT']);
  });

  test('expense account mapping follows the category', () {
    expect(expenseAccountForCategory('إيجار'), '6101');
    expect(expenseAccountForCategory('رواتب'), '6102');
    expect(expenseAccountForCategory('كهرباء ومياه'), '6103');
    expect(expenseAccountForCategory('صيانة'), '6104');
    expect(expenseAccountForCategory(null), '6104');
    expect(
      expenseAccountForCategory('متنوعة', confidentialToOwner: true),
      '6102',
    );
  });
}
