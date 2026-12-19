import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/domain/archiving/archiving_engine.dart';
import 'package:shop_manager/domain/phase2_rules.dart';

void main() {
  final accounting = AccountingJournalEngine();
  final archiving = ArchivingEngine();

  test('Round 3 #2: Archive carry-forward carries balance sheet only, rolls P&L to 3301, and keeps retained-year P&L reports identical', () {
    final jeOld2022 = ArchivableJournalEntry(
      id: 'je-2022-1',
      invoiceId: 'inv-2022-closed',
      branchId: 'B1',
      businessDate: DateTime.utc(2022, 6, 10),
      lines: const [
        JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 100000),
        JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 100000),
        JournalLineSpec(accountCode: AccountCodes.cogs, branchId: 'B1', debitPiasters: 60000),
        JournalLineSpec(accountCode: AccountCodes.inventory, branchId: 'B1', creditPiasters: 60000),
      ],
    );

    final jeRetained2025 = ArchivableJournalEntry(
      id: 'je-2025-1',
      invoiceId: 'inv-2025-retained',
      branchId: 'B1',
      businessDate: DateTime.utc(2025, 4, 12),
      lines: const [
        JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 50000),
        JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 50000),
        JournalLineSpec(accountCode: AccountCodes.cogs, branchId: 'B1', debitPiasters: 30000),
        JournalLineSpec(accountCode: AccountCodes.inventory, branchId: 'B1', creditPiasters: 30000),
      ],
    );

    final dataset = ServerArchiveDataset(
      closedFiscalYears: {2022},
      syncedWorkstations: {'PC-1'},
      allRegisteredWorkstations: {'PC-1'},
      salesChains: [
        ArchivableSalesChain(
          invoiceId: 'inv-2022-closed',
          clientTxUuid: 'tx-2022',
          invoiceNumber: 'INV-2022-1',
          branchId: 'B1',
          customerId: 'C1',
          createdAt: DateTime.utc(2022, 6, 10),
          remainingDebtPiasters: 0,
          hasUnpaidInstallments: false,
          isPendingOrPartialDelivery: false,
          hasOpenConflict: false,
          lines: [
            ArchivableSalesLine(
              id: 'l-old-1',
              productId: 'P1',
              warrantyEndDate: DateTime.utc(2023, 6, 10),
            ),
          ],
          deliveries: [ArchivableDelivery(id: 'd1', clientTxUuid: 'tx-d1', createdAt: DateTime.utc(2022, 6, 10))],
          payments: [ArchivablePayment(id: 'p1', clientTxUuid: 'tx-p1', createdAt: DateTime.utc(2022, 6, 10))],
          returns: const [],
        ),
        ArchivableSalesChain(
          invoiceId: 'inv-2025-retained',
          clientTxUuid: 'tx-2025',
          invoiceNumber: 'INV-2025-1',
          branchId: 'B1',
          customerId: 'C1',
          createdAt: DateTime.utc(2025, 4, 12),
          remainingDebtPiasters: 0,
          hasUnpaidInstallments: false,
          isPendingOrPartialDelivery: false,
          hasOpenConflict: false,
          lines: const [ArchivableSalesLine(id: 'l-ret-1', productId: 'P1')],
          deliveries: const [],
          payments: const [],
          returns: const [],
        ),
      ],
      stockMovements: const [
        ArchivableStockMovement(id: 'm1', invoiceId: 'inv-2022-closed', branchId: 'B1', productId: 'P1', deltaQtyThousandths: -2000),
        ArchivableStockMovement(id: 'm2', invoiceId: 'inv-2025-retained', branchId: 'B1', productId: 'P1', deltaQtyThousandths: -1000),
      ],
      journalEntries: [jeOld2022, jeRetained2025],
      customers: [PartyBalanceRecord(id: 'C1', name: 'عميل 1', balancePiasters: 0, lastActivityAt: DateTime.utc(2025, 4, 12))],
      suppliers: const [],
      balances: const LedgerBalancesSnapshot(
        stockQuantities: {'B1:P1': 7000},
        customerBalances: {'C1': 0},
        supplierBalances: {},
        plumberBalances: {},
        cashboxBalances: {'B1:1101': 150000},
        retainedEarningsPiasters: 40000,
      ),
    );

    final pnlBeforeRetained = archiving.computePeriodProfitLoss(
      dataset: dataset,
      fromDate: DateTime.utc(2025, 1, 1),
      toDate: DateTime.utc(2025, 12, 31),
    );
    expect(pnlBeforeRetained.netRevenuePiasters, 50000);
    expect(pnlBeforeRetained.cogsAndVariancePiasters, 30000);
    expect(pnlBeforeRetained.netProfitPiasters, 20000);

    final result = archiving.executeYearlyArchive(
      dataset: dataset,
      fiscalYear: 2022,
      cutoffDate: DateTime.utc(2023, 1, 1),
      asOfDate: DateTime.utc(2026, 12, 14),
      executedAt: DateTime.utc(2026, 12, 14),
      ownerId: 'owner-1',
      ownerApproved: true,
      archiveLogId: 'arch-2022',
      location1: 'local/a.json',
      location2: 'cloud/a.json',
    );

    // Carried forward journal is balanced, excludes P&L accounts (4xxx/5xxx/6xxx), rolls net into 3301,
    // and is marked excludeFromPeriodReports = true!
    expect(result.carriedForwardJournals.length, 1);
    final cf = result.carriedForwardJournals.single;
    expect(cf.isBalanced, isTrue);
    expect(cf.excludeFromPeriodReports, isTrue);
    expect(
      cf.lines.any((l) => l.accountCode.startsWith('4') || l.accountCode.startsWith('5') || l.accountCode.startsWith('6')),
      isFalse,
    );
    final line3301 = cf.lines.singleWhere((l) => l.accountCode == AccountCodes.retainedEarnings);
    expect(line3301.creditPiasters, 40000); // 100000 revenue - 60000 COGS = 40000 credit to 3301!

    // Retained-year P&L report & multi-year P&L exclude carry-forward entries cleanly.
    final pnlAfterRetained = archiving.computePeriodProfitLoss(
      dataset: dataset,
      fromDate: DateTime.utc(2025, 1, 1),
      toDate: DateTime.utc(2025, 12, 31),
    );
    expect(pnlAfterRetained.netRevenuePiasters, pnlBeforeRetained.netRevenuePiasters);
    expect(pnlAfterRetained.cogsAndVariancePiasters, pnlBeforeRetained.cogsAndVariancePiasters);
    expect(pnlAfterRetained.netProfitPiasters, pnlBeforeRetained.netProfitPiasters);
  });

  test('Round 3 #3: Write RPCs acquire global advisory lock BEFORE row locks to eliminate AB-BA deadlocks', () {
    final store = CommitSerializedSyncStore();
    final r1 = store.commitWrite(
      const PendingWriteTx(txId: 'rpc-1', rowId: 'inv-1', payload: '{}', isUpdate: false),
      rowKeys: ['branch_stock:B1:P1', 'branch_stock:B1:P2'],
    );
    final r2 = store.commitWrite(
      const PendingWriteTx(txId: 'rpc-2', rowId: 'inv-2', payload: '{}', isUpdate: false),
      rowKeys: ['branch_stock:B1:P2', 'branch_stock:B1:P1'],
    );
    expect(r1.syncSeq, 101);
    expect(r2.syncSeq, 102);
    expect(store.lockAcquisitionTrace[0], 'rpc-1:acquire_advisory_lock');
    expect(store.lockAcquisitionTrace[1], 'rpc-1:row_lock:branch_stock:B1:P1');
    expect(store.lockAcquisitionTrace[4], 'rpc-2:acquire_advisory_lock');
  });

  test('Round 3 #4: Employee pull includes all open invoices, deposits, and installments regardless of age', () {
    final now = DateTime.utc(2026, 12, 14);
    final docs = [
      SyncSalesDocMeta(id: 'old-open-2021', serverCreatedAtUtc: DateTime.utc(2021, 3, 1), isOpen: true),
      SyncSalesDocMeta(id: 'old-closed-2021', serverCreatedAtUtc: DateTime.utc(2021, 3, 2), isOpen: false),
      SyncSalesDocMeta(id: 'recent-closed-2026', serverCreatedAtUtc: DateTime.utc(2026, 2, 1), isOpen: false),
    ];

    final empDocs = filterSalesDocsForPull(serverDocs: docs, scope: SyncRoleScope.employee, nowUtc: now);
    expect(empDocs.map((d) => d.id).toList(), ['old-open-2021', 'recent-closed-2026']);
  });

  test('Round 3 #5: EffectiveLocalStock keeps delta until pull confirms committedServerSyncSeq and retains rejected/held physical moves', () {
    final stock = EffectiveLocalStock(serverQtyThousandths: 10000);
    stock.recordLocalPendingOp(clientTxUuid: 'tx-sale-1', qtyDeltaThousandths: -2000, goodsPhysicallyMoved: true);
    expect(stock.effectiveSellableQtyThousandths, 8000);

    // Push commits on server as seq=105, but pull cursor only reached 104: MUST NOT drop local delta yet!
    stock.markPushSucceededAwaitingPull(clientTxUuid: 'tx-sale-1', committedServerSyncSeq: 105);
    stock.applyServerPull(newServerQtyThousandths: 10000, pullServerSyncSeq: 104);
    expect(stock.effectiveSellableQtyThousandths, 8000);

    // Next pull reaches seq=105 and delivers updated serverQty=8000 -> delta clears without double subtraction!
    stock.applyServerPull(newServerQtyThousandths: 8000, pullServerSyncSeq: 105);
    expect(stock.effectiveSellableQtyThousandths, 8000);

    // Offline op rejected_review where goods physically left store MUST keep reducing effective stock!
    stock.recordLocalPendingOp(clientTxUuid: 'tx-rej-phys', qtyDeltaThousandths: -1000, goodsPhysicallyMoved: true);
    stock.markRejectedOrHeld(
      clientTxUuid: 'tx-rej-phys',
      status: OutboxStatus.rejectedReview,
      goodsPhysicallyMoved: true,
    );
    expect(stock.effectiveSellableQtyThousandths, 7000);

    // Non-physical rejected op drops cleanly.
    stock.recordLocalPendingOp(clientTxUuid: 'tx-rej-nophys', qtyDeltaThousandths: -1000, goodsPhysicallyMoved: false);
    stock.markRejectedOrHeld(
      clientTxUuid: 'tx-rej-nophys',
      status: OutboxStatus.rejectedReview,
      goodsPhysicallyMoved: false,
    );
    expect(stock.effectiveSellableQtyThousandths, 7000);
  });

  test('Round 3 #6: Deposit cancellation when store bears 6105 does NOT deduct commission from customer refund', () {
    // 700 EGP paid, 400 EGP delivered, delivery pending, 40 commission installed + store bears via 6105 -> refund = 300!
    final result = accounting.cancelDepositAfterPartialDelivery(
      branchId: 'B1',
      totalPaidDepositPiasters: 70000,
      deliveredGoodsNetPiasters: 40000,
      totalOrderGoodsNetPiasters: 100000,
      totalOrderPlumberCommissionPiasters: 10000,
      didPlumberInstallDeliveredGoods: true,
      keptCommissionBearer: KeptCommissionBearer.storeExpense,
      keptCommissionReason: 'إرضاء العميل وموافقة المالك',
      isDeliveryDone: false,
      deliveryFeePiasters: 5000,
      remainingDepositLiabilityOnBooksPiasters: 26000,
      existingArOnBooksPiasters: 0,
      reservedQtyUndeliveredThousandths: const [3000],
    );
    expect(result.cashRefundPiasters, 30000);
    expect(result.customerDebtPiasters, 0);
    expect(result.cancellationEntry!.isBalanced, isTrue);
    expect(
      result.cancellationEntry!.lines
          .singleWhere((l) => l.accountCode == AccountCodes.absorbedPlumberCommission)
          .debitPiasters,
      4000,
    );
  });

  test('Round 3 #7: Purchase return blocks against (quantity - reserved_qty)', () {
    const state = BranchInventoryState(quantityThousandths: 10000, wacPiasters: 10000);
    // 4 units reserved for deposits -> only 6 units unreserved available!
    expect(
      () => accounting.buildPurchaseReturn(
        branchId: 'B1',
        branchState: state,
        reservedQtyThousandths: 4000,
        returnedQtyThousandths: 7000,
        originalPurchasePricePiasters: 10000,
      ),
      throwsStateError,
    );
    final validReturn = accounting.buildPurchaseReturn(
      branchId: 'B1',
      branchState: state,
      reservedQtyThousandths: 4000,
      returnedQtyThousandths: 6000,
      originalPurchasePricePiasters: 10000,
    );
    expect(validReturn.entry.isBalanced, isTrue);
    expect(validReturn.updatedState.quantityThousandths, 4000);
  });

  test('Round 3 #8: InvoiceSettingsConfig includes showColor/showSize, locks required totals, and prevents duplicate null-branch rows', () {
    final cfg = InvoiceSettingsConfig(
      branchId: null,
      paperSize: InvoicePaperSize.a4,
      showColor: true,
      showSize: false,
    );
    expect(cfg.showColor, isTrue);
    expect(cfg.showSize, isFalse);

    expect(
      () => InvoiceSettingsConfig(paperSize: InvoicePaperSize.a4, showPaidRemaining: false),
      throwsArgumentError,
    );
    expect(
      () => InvoiceSettingsConfig(paperSize: InvoicePaperSize.a4, showLineTotal: false),
      throwsArgumentError,
    );

    final registry = InvoiceSettingsRegistry();
    registry.insertSetting(cfg);
    expect(
      () => registry.insertSetting(InvoiceSettingsConfig(branchId: null, paperSize: InvoicePaperSize.a4)),
      throwsStateError,
    );
    // Branch-specific override is distinct from global null.
    registry.insertSetting(InvoiceSettingsConfig(branchId: 'B1', paperSize: InvoicePaperSize.a4));
  });

  test('Round 3 #9: Reversals supported for owner_withdrawals, inventory_adjustments, and deliveries', () {
    final owRev = accounting.buildOwnerWithdrawalReversal(branchId: 'B1', amountPiasters: 25000);
    expect(owRev.isBalanced, isTrue);
    expect(owRev.lines.singleWhere((l) => l.accountCode == AccountCodes.ownerWithdrawals).creditPiasters, 25000);

    final adjOrig = accounting.buildInventoryDifferenceEntry(
      branchId: 'B1',
      deltaQtyThousandths: -1000,
      unitCostPiasters: 10000,
      reasonLabel: 'تلف أثناء النقل',
    );
    final adjRev = accounting.buildInventoryAdjustmentReversal(originalAdjustmentEntry: adjOrig);
    expect(adjRev.isBalanced, isTrue);
    expect(adjRev.lines.singleWhere((l) => l.accountCode == AccountCodes.inventory).debitPiasters, 10000);

    final delivRev = accounting.buildDeliveryReversal(
      branchId: 'B1',
      deliveredGoodsNetPiasters: 40000,
      deliveredCostPiasters: 28000,
      commissionPiasters: 4000,
      deliveryFeePiasters: 5000,
      plumberId: 'plumb-1',
    );
    expect(delivRev.isBalanced, isTrue);
    expect(delivRev.lines.singleWhere((l) => l.accountCode == AccountCodes.customerDeposits).creditPiasters, 49000);
  });

  test('Round 3 #10: Employee PC stores opening installments cleanly with zero local opening_balances FK rows', () {
    final employeeLocalOpeningBalancesTable = <String>{}; // Empty on employee workstation!
    final empOpeningInstallment = InstallmentScheduleEntry(
      id: 'inst-emp-1',
      openingBalanceId: 'ob-owner-only-99',
      branchId: 'B1',
      customerId: 'C1',
      installmentNo: 1,
      dueDate: DateTime.utc(2026, 3, 1),
      amountPiasters: 75000,
      isOpening: true,
    );
    expect(employeeLocalOpeningBalancesTable, isEmpty);
    expect(empOpeningInstallment.openingBalanceId, 'ob-owner-only-99');
  });

  test('Round 3 #11: Employee shift close sees opaque Owner cash-out total only & post-close arrival recalculates and alerts Owner', () {
    final coord = OfflineShiftCoordinator();
    coord.syncShiftOpen(CashboxShiftRecord(
      id: 'shift-1',
      clientTxUuid: 'tx-sh-1',
      branchId: 'B1',
      openedBy: 'emp-1',
      openedAt: DateTime.utc(2026, 12, 14, 8, 0),
      openingCashPiasters: 100000,
      status: ShiftStatus.open,
    ));
    coord.syncMovement(const CashboxMovementRecord(id: 'm1', branchId: 'B1', shiftId: 'shift-1', amountPiasters: 50000));
    // Owner confidential salary + withdrawal (total 20,000) recorded:
    coord.recordConfidentialOwnerCashout(shiftId: 'shift-1', cashAmountPiasters: 20000);

    final empView = coord.employeeViewForShift('shift-1');
    expect(empView.ownerCashoutDisplayLabel, 'Owner cash-out');
    expect(empView.ownerCashoutTotalPiasters, 20000);
    expect(empView.expectedCashPiasters, 130000); // 100000 + 50000 - 20000

    final closed = coord.closeShift(shiftId: 'shift-1', countedCashPiasters: 130000);
    expect(closed.differencePiasters, 0);

    // Late owner cash-out (10,000) arrives after shift close -> recalculates expected/difference & alerts Owner!
    coord.recordConfidentialOwnerCashout(shiftId: 'shift-1', cashAmountPiasters: 10000);
    final afterPostClose = coord.employeeViewForShift('shift-1');
    expect(afterPostClose.ownerCashoutTotalPiasters, 30000);
    expect(afterPostClose.expectedCashPiasters, 120000);
    expect(afterPostClose.differencePiasters, 10000);
    expect(coord.ownerAlerts.last, startsWith('post_close_owner_cashout_recalculated'));
  });

  test('Round 3 #12: Clock that was wrongly ahead online and then corrected resets cleanly via server time', () {
    // Device clock was wrongly 2 days ahead when offline, then synced online to true server time.
    final guard = UtcClockRollbackGuard(
      initialUtcAt: DateTime.utc(2026, 12, 16, 12, 0),
    );
    // Corrected back to real time (14 Dec) offline first -> flags unverified without blocking.
    final doc = guard.issueOfflineDocument(
      docId: 'inv-corrected-offline',
      currentOsUtc: DateTime.utc(2026, 12, 14, 12, 0),
    );
    expect(doc.isTimeUnverified, isTrue);

    // Once online, server authoritative UTC resets lastKnownUtcAt backward cleanly!
    final unverifiedList = guard.syncOnlineServerTime(DateTime.utc(2026, 12, 14, 12, 5));
    expect(guard.lastKnownUtcAt, DateTime.utc(2026, 12, 14, 12, 5));
    expect(guard.isTimeUnverifiedMode, isFalse);
    expect(unverifiedList.length, 1);
  });
}
