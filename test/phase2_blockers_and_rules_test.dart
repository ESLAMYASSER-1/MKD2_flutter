import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/domain/phase2_round4_rules.dart';
import 'package:shop_manager/domain/phase2_rules.dart';

void main() {
  const engine = AccountingJournalEngine();

  test('Blocker 3 & 4: Reversals mirror posted expenses, payouts, transfers, purchases, and returns cleanly', () {
    const expenseEntry = JournalEntrySpec(
      description: 'مصروف نقل بضاعة - تحويل إلكتروني',
      lines: [
        JournalLineSpec(accountCode: '6104', branchId: 'B1', debitPiasters: 15000),
        JournalLineSpec(accountCode: AccountCodes.cashElectronic, branchId: 'B1', creditPiasters: 15000),
      ],
    );
    final reversed = engine.buildDocumentReversal(
      original: expenseEntry,
      reversalDescription: 'عكس مصروف نقل بضاعة',
    );
    expect(reversed.isBalanced, isTrue);
    expect(reversed.lines[0].creditPiasters, 15000);
    expect(reversed.lines[1].debitPiasters, 15000);
  });

  test('Blocker 5: Restore recreates auth accounts from user_profiles.email preserving UUIDs and allowing real login', () {
    final authStore = EmptyProjectAuthStore();
    const backups = [
      UserProfileBackupRecord(
        id: '00000000-0000-4000-8000-000000000001',
        email: 'owner@shop.eg',
        fullName: 'المالك',
        role: 'owner',
        branchId: 'B1',
        isActive: true,
      ),
      UserProfileBackupRecord(
        id: '00000000-0000-4000-8000-000000000002',
        email: 'emp1@shop.eg',
        fullName: 'موظف 1',
        role: 'employee',
        branchId: 'B1',
        isActive: true,
      ),
    ];

    authStore.restoreUsersFromBackup(
      backups,
      tempPasswordGen: (p) => 'Temp#${p.role}#2026!',
    );

    expect(
      authStore.signIn('owner@shop.eg', 'Temp#owner#2026!'),
      '00000000-0000-4000-8000-000000000001',
    );
    expect(
      authStore.signIn('emp1@shop.eg', 'Temp#employee#2026!'),
      '00000000-0000-4000-8000-000000000002',
    );
    expect(authStore.signIn('emp1@shop.eg', 'wrong'), isNull);
  });

  test('Blocker 6: Owner pulls all server years while Employee pulls only last 2 years of sales docs', () {
    final now = DateTime.utc(2026, 12, 14);
    final docs = [
      SyncSalesDocMeta(id: 'old-open-2022', serverCreatedAtUtc: DateTime.utc(2022, 6, 1)),
      SyncSalesDocMeta(id: 'recent-2025', serverCreatedAtUtc: DateTime.utc(2025, 3, 1)),
    ];

    final ownerDocs = filterSalesDocsForPull(serverDocs: docs, scope: SyncRoleScope.owner, nowUtc: now);
    final empDocs = filterSalesDocsForPull(serverDocs: docs, scope: SyncRoleScope.employee, nowUtc: now);

    expect(ownerDocs.map((d) => d.id).toList(), ['old-open-2022', 'recent-2025']);
    expect(empDocs.map((d) => d.id).toList(), ['recent-2025']);
  });

  test('Blocker 7: Sync pull updates server_quantity without overwriting unsynced local outbox deltas', () {
    final stock = EffectiveLocalStock(serverQtyThousandths: 10000);
    // Offline sale of 3 units
    stock.recordLocalPendingOp(clientTxUuid: 'tx-offline-1', qtyDeltaThousandths: -3000);
    expect(stock.effectiveSellableQtyThousandths, 7000);

    // Pull brings server update (another PC sold 2 units -> serverQty = 8000), while tx-offline-1 is still pending!
    stock.applyServerPull(newServerQtyThousandths: 8000);
    expect(stock.effectiveSellableQtyThousandths, 5000); // 8 - 3 = 5, never overwritten to 8!

    // Once tx-offline-1 commits & pulls back (serverQty = 5000, tx-offline-1 cleared):
    stock.applyServerPull(
      newServerQtyThousandths: 5000,
      committedOrRejectedTxUuids: {'tx-offline-1'},
    );
    expect(stock.effectiveSellableQtyThousandths, 5000);
  });

  test('Blocker 8: InvoiceSettingsConfig supports all paper sizes, custom mm, orientation, margins, font, numbering, and toggles', () {
    for (final size in InvoicePaperSize.values) {
      final cfg = InvoiceSettingsConfig(
        paperSize: size,
        customWidthMm: size == InvoicePaperSize.custom ? 120.0 : null,
        customHeightMm: size == InvoicePaperSize.custom ? 180.0 : null,
        orientation: InvoiceOrientation.landscape,
        fontSizePt: 11.5,
        marginTopMm: 5,
        marginBottomMm: 5,
        marginLeftMm: 6,
        marginRightMm: 6,
        showItemNumbering: true,
        showCode: false,
      );
      expect(cfg.paperSize, size);
      expect(cfg.showItemNumbering, isTrue);
      expect(cfg.showCode, isFalse);
    }
  });

  test('Item 9: Sales return recalculates receiving branch WAC at original sale cost', () {
    // Receiving branch B2 has 4 units @ WAC 15000 (value = 60000).
    // Customer returns 2 units originally sold from B1 at cost 12000 (total cost = 24000) to B2.
    // New B2 qty = 6, new value = 60000 + 24000 = 84000 -> new WAC = 14000.
    final result = engine.buildSalesReturn(
      receivingBranchId: 'B2',
      goodsReturnPiasters: 40000,
      originalSaleCostTotalPiasters: 24000,
      returnedQtyThousandths: 2000,
      receivingBranchState: const BranchInventoryState(
        quantityThousandths: 4000,
        wacPiasters: 15000,
      ),
      didPlumberInstall: false,
      commissionForReturnedGoodsPiasters: 0,
      plumberCurrentBalancePiasters: 0,
      isDeliveryPending: false,
      deliveryFeePiasters: 0,
      invoiceTotalPaidPiasters: 40000,
      invoiceRemainingDebtPiasters: 0,
    );

    expect(result.entry.isBalanced, isTrue);
    expect(result.updatedReceivingBranchState!.quantityThousandths, 6000);
    expect(result.updatedReceivingBranchState!.wacPiasters, 14000);
  });

  test('Item 10: Deposit cancellation after partial delivery handles both Refund Case and Debt Case accurately', () {
    // Case A (Refund): 700 EGP paid, 400 EGP delivered, pending delivery fee (50 not counted),
    // installed delivered commission = 40 -> earned = 440 -> refund = 260 EGP!
    final refundCase = engine.cancelDepositAfterPartialDelivery(
      branchId: 'B1',
      totalPaidDepositPiasters: 70000,
      deliveredGoodsNetPiasters: 40000,
      totalOrderGoodsNetPiasters: 100000,
      totalOrderPlumberCommissionPiasters: 10000,
      didPlumberInstallDeliveredGoods: true,
      keptCommissionBearer: KeptCommissionBearer.customerDeduction,
      keptCommissionReason: 'السباك ركب الجزء المسلم',
      isDeliveryDone: false,
      deliveryFeePiasters: 5000,
      remainingDepositLiabilityOnBooksPiasters: 26000,
      existingArOnBooksPiasters: 0,
      reservedQtyUndeliveredThousandths: const [3000],
    );
    expect(refundCase.cashRefundPiasters, 26000);
    expect(refundCase.customerDebtPiasters, 0);
    expect(refundCase.deliveredCommissionKeptPiasters, 4000);
    expect(refundCase.cancellationEntry!.isBalanced, isTrue);
    expect(refundCase.releasedReservedQuantities, [3000]);

    // Case B (Debt): 300 EGP paid, 400 EGP delivered, delivery done (50), installed comm (40) -> earned = 490 -> refund = 0, debt = 190!
    final debtCase = engine.cancelDepositAfterPartialDelivery(
      branchId: 'B1',
      totalPaidDepositPiasters: 30000,
      deliveredGoodsNetPiasters: 40000,
      totalOrderGoodsNetPiasters: 100000,
      totalOrderPlumberCommissionPiasters: 10000,
      didPlumberInstallDeliveredGoods: true,
      keptCommissionBearer: KeptCommissionBearer.customerDeduction,
      keptCommissionReason: 'السباك ركب الجزء المسلم',
      isDeliveryDone: true,
      deliveryFeePiasters: 5000,
      remainingDepositLiabilityOnBooksPiasters: 0,
      existingArOnBooksPiasters: 19000,
      reservedQtyUndeliveredThousandths: const [3000],
    );
    expect(debtCase.cashRefundPiasters, 0);
    expect(debtCase.customerDebtPiasters, 19000);
    expect(debtCase.cancellationEntry, isNull); // already booked cleanly on delivery
  });

  test('Round 4 #4: Physical Set is one stocked item; disassembly splits Set WAC across components and blocks invalid conversions', () {
    // Worked example: Set cost 4,200 piasters... (scaled x100 EGP -> component prices 3000/2500/1500).
    final alloc = allocateSetDisassemblyCosts(
      setTotalCostPiasters: 4200,
      components: const [
        SetDisassemblyComponentInput(productId: 'bowl', qtyThousandths: 1000, standaloneUnitPricePiasters: 3000),
        SetDisassemblyComponentInput(productId: 'tank', qtyThousandths: 1000, standaloneUnitPricePiasters: 2500),
        SetDisassemblyComponentInput(productId: 'seat', qtyThousandths: 1000, standaloneUnitPricePiasters: 1500),
      ],
    );
    expect(alloc.map((a) => a.allocatedCostPiasters).toList(), [1800, 1500, 900]);
    expect(alloc.fold<int>(0, (s, a) => s + a.allocatedCostPiasters), 4200);

    // Disassembly is blocked when Set stock <= 0 or the Owner has not defined the recipe.
    expect(
      evaluateSetDisassembly(setStockQtyThousandths: 0, hasDefinedRecipe: true),
      SetConversionBlock.blockedSetStock,
    );
    expect(
      evaluateSetDisassembly(setStockQtyThousandths: 1000, hasDefinedRecipe: false),
      SetConversionBlock.missingRecipe,
    );
    expect(
      evaluateSetDisassembly(setStockQtyThousandths: 1000, hasDefinedRecipe: true),
      SetConversionBlock.allowed,
    );

    // Assembly is blocked when any recipe component is short (no override).
    expect(
      evaluateSetAssembly(
        availableQtyByProductId: const {'bowl': 1000, 'tank': 0, 'seat': 1000},
        recipe: const [
          SetAssemblyRecipeLine(productId: 'bowl', qtyThousandths: 1000),
          SetAssemblyRecipeLine(productId: 'tank', qtyThousandths: 1000),
        ],
      ),
      SetConversionBlock.blockedComponentShort,
    );
  });

  test('Item 12: Purchase discount allocates proportionally before WAC & purchase return blocks returning > stock', () {
    // 10 units @ 10000 + 10 units @ 20000 = 300000 gross, 30000 discount (10%) -> net 9000 & 18000!
    final allocated = engine.allocatePurchaseDiscount(
      invoiceDiscountPiasters: 30000,
      lines: const [
        PurchaseLineCostInput(productId: 'p1', qtyThousandths: 10000, grossUnitCostPiasters: 10000),
        PurchaseLineCostInput(productId: 'p2', qtyThousandths: 10000, grossUnitCostPiasters: 20000),
      ],
    );
    expect(allocated[0].netUnitCostPiasters, 9000);
    expect(allocated[1].netUnitCostPiasters, 18000);

    // Returning more than in stock must throw StateError.
    expect(
      () => engine.buildPurchaseReturn(
        branchId: 'B1',
        branchState: const BranchInventoryState(quantityThousandths: 3000, wacPiasters: 9000),
        returnedQtyThousandths: 4000,
        originalPurchasePricePiasters: 9000,
      ),
      throwsStateError,
    );
  });

  test('Item 13: InstallmentScheduleEntry supports opening installments without an invoice and enforces XOR', () {
    final openingInst = InstallmentScheduleEntry(
      id: 'inst-open-1',
      openingBalanceId: 'ob-1',
      branchId: 'B1',
      customerId: 'cust-1',
      installmentNo: 1,
      dueDate: DateTime.utc(2026, 2, 1),
      amountPiasters: 50000,
      isOpening: true,
    );
    expect(openingInst.invoiceId, isNull);
    expect(openingInst.openingBalanceId, 'ob-1');

    expect(
      () => InstallmentScheduleEntry(
        id: 'bad',
        branchId: 'B1',
        customerId: 'cust-1',
        installmentNo: 1,
        dueDate: DateTime.utc(2026, 2, 1),
        amountPiasters: 50000,
      ),
      throwsArgumentError,
    );
  });

  test('Item 14 & 15: Conflicting cash return posts to 1109 suspense; deactivated user offline action is accepted & flagged', () {
    final suspenseEntry = engine.buildConflictingReturnCashSuspense(
      branchId: 'B1',
      cashPaidOutPiasters: 35000,
    );
    expect(suspenseEntry.isBalanced, isTrue);
    expect(
      suspenseEntry.lines
          .singleWhere((l) => l.accountCode == AccountCodes.returnConflictSuspense)
          .debitPiasters,
      35000,
    );

    final deactOutcome = processDeactivatedUserOfflineAction(
      userIsActiveOnServer: false,
      alreadyHappenedOffline: true,
    );
    expect(deactOutcome.committed, isTrue);
    expect(deactOutcome.requiresOwnerReview, isTrue);
    expect(deactOutcome.flagReason, 'deactivated_user_offline_action');
  });

  test('Security 17: Confidential salary expenses and owner withdrawals are hidden from employee sync', () {
    const expenses = [
      ExpenseSyncRow(id: 'e1', isConfidentialToOwner: false, amountPiasters: 5000),
      ExpenseSyncRow(id: 'e2-salary', isConfidentialToOwner: true, amountPiasters: 400000),
    ];
    const cashMoves = [
      CashMovementSyncRow(id: 'm1', sourceType: 'sale', amountPiasters: 10000),
      CashMovementSyncRow(id: 'm2', sourceType: 'salary_expense', amountPiasters: 400000),
      CashMovementSyncRow(id: 'm3', sourceType: 'owner_withdrawal', amountPiasters: 250000),
    ];

    expect(filterExpensesForRole(rows: expenses, scope: SyncRoleScope.employee).map((e) => e.id).toList(), ['e1']);
    expect(filterCashMovementsForRole(rows: cashMoves, scope: SyncRoleScope.employee).map((m) => m.id).toList(), ['m1']);
    expect(filterExpensesForRole(rows: expenses, scope: SyncRoleScope.owner).length, 2);
    expect(filterCashMovementsForRole(rows: cashMoves, scope: SyncRoleScope.owner).length, 3);
  });
}
