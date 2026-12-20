import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';

void main() {
  const engine = AccountingJournalEngine();

  test('1. Cross-branch sale uses exact source WAC for COGS and never alters invoicing WAC', () {
    const sourceB2 = BranchInventoryState(quantityThousandths: 5000, wacPiasters: 14000);
    const invoicingB1 = BranchInventoryState(quantityThousandths: 10000, wacPiasters: 10000);

    final result = engine.buildCrossBranchSale(
      sourceBranchId: 'B2',
      invoicingBranchId: 'B1',
      qtyThousandths: 2000,
      sourceState: sourceB2,
      invoicingState: invoicingB1,
      netGoodsPiasters: 40000,
      paidCashPiasters: 40000,
      paidElectronicPiasters: 0,
      remainingArPiasters: 0,
    );

    expect(result.transferOutEntry.isBalanced, isTrue);
    expect(result.transferInEntry.isBalanced, isTrue);
    expect(result.saleEntry.isBalanced, isTrue);
    expect(result.cogsPiasters, 28000); // 2 × 14000 (B2 WAC)
    expect(result.updatedSourceState.quantityThousandths, 3000);
    expect(result.updatedSourceState.wacPiasters, 14000);
    // Invoicing branch stock and WAC must stay untouched.
    expect(result.updatedInvoicingState.quantityThousandths, 10000);
    expect(result.updatedInvoicingState.wacPiasters, 10000);

    final cogsLine = result.saleEntry.lines.singleWhere(
      (l) => l.accountCode == AccountCodes.cogs,
    );
    expect(cogsLine.debitPiasters, 28000);
  });

  test('2a. Sales return when plumber installed: supports customer deduction or store-absorbed 6105 with mandatory reason', () {
    // Missing reason must throw
    expect(
      () => engine.buildSalesReturn(
        receivingBranchId: 'B1',
        goodsReturnPiasters: 100000,
        originalSaleCostTotalPiasters: 70000,
        didPlumberInstall: true,
        commissionForReturnedGoodsPiasters: 10000,
        plumberCurrentBalancePiasters: 10000,
        plumberId: 'plumber-1',
        keptCommissionBearer: KeptCommissionBearer.customerDeduction,
        isDeliveryPending: false,
        deliveryFeePiasters: 5000,
        invoiceTotalPaidPiasters: 115000,
        invoiceRemainingDebtPiasters: 0,
      ),
      throwsArgumentError,
    );

    // Choice A: Deduct from customer refund
    final deductResult = engine.buildSalesReturn(
      receivingBranchId: 'B1',
      goodsReturnPiasters: 100000,
      originalSaleCostTotalPiasters: 70000,
      didPlumberInstall: true,
      commissionForReturnedGoodsPiasters: 10000,
      plumberCurrentBalancePiasters: 10000,
      plumberId: 'plumber-1',
      keptCommissionBearer: KeptCommissionBearer.customerDeduction,
      keptCommissionReason: 'تم التركيب بالفعل وبموافقة العميل',
      isDeliveryPending: false,
      deliveryFeePiasters: 5000,
      invoiceTotalPaidPiasters: 115000,
      invoiceRemainingDebtPiasters: 0,
    );

    expect(deductResult.entry.isBalanced, isTrue);
    expect(deductResult.commissionKeptPiasters, 10000);
    expect(deductResult.commissionAbsorbedByStorePiasters, 0);
    expect(deductResult.commissionReversedPiasters, 0);
    expect(deductResult.updatedPlumberBalancePiasters, 10000);
    expect(deductResult.cashRefundPiasters, 100000);
    expect(
      deductResult.entry.lines.any((l) => l.accountCode == AccountCodes.plumberPayable),
      isFalse,
    );

    // Choice B: Store bears the commission (Dr 6105) and refunds customer in full
    final storeBearsResult = engine.buildSalesReturn(
      receivingBranchId: 'B1',
      goodsReturnPiasters: 100000,
      originalSaleCostTotalPiasters: 70000,
      didPlumberInstall: true,
      commissionForReturnedGoodsPiasters: 10000,
      plumberCurrentBalancePiasters: 10000,
      plumberId: 'plumber-1',
      keptCommissionBearer: KeptCommissionBearer.storeExpense,
      keptCommissionReason: 'عيب تصنيع بعد التركيب - تحمل المعرض العمولة',
      isDeliveryPending: false,
      deliveryFeePiasters: 5000,
      invoiceTotalPaidPiasters: 115000,
      invoiceRemainingDebtPiasters: 0,
    );

    expect(storeBearsResult.entry.isBalanced, isTrue);
    expect(storeBearsResult.commissionKeptPiasters, 10000);
    expect(storeBearsResult.commissionAbsorbedByStorePiasters, 10000);
    expect(storeBearsResult.updatedPlumberBalancePiasters, 10000);
    expect(storeBearsResult.cashRefundPiasters, 110000);
    expect(
      storeBearsResult.entry.lines
          .singleWhere((l) => l.accountCode == AccountCodes.absorbedPlumberCommission)
          .debitPiasters,
      10000,
    );
  });

  test('2b. Sales return when plumber did NOT install after payout: reverses commission into negative balance & reduces end installments first', () {
    final result = engine.buildSalesReturn(
      receivingBranchId: 'B1',
      goodsReturnPiasters: 100000,
      originalSaleCostTotalPiasters: 70000,
      didPlumberInstall: false,
      commissionForReturnedGoodsPiasters: 10000,
      plumberCurrentBalancePiasters: 0, // already paid out earlier
      plumberId: 'plumber-1',
      isDeliveryPending: false,
      deliveryFeePiasters: 5000,
      invoiceTotalPaidPiasters: 40000,
      invoiceRemainingDebtPiasters: 75000,
      unpaidInstallments: [25000, 25000, 25000],
    );

    expect(result.entry.isBalanced, isTrue);
    expect(result.commissionReversedPiasters, 10000);
    // Negative balance stays on plumber statement to deduct from future commissions.
    expect(result.updatedPlumberBalancePiasters, -10000);
    // Total credit = 100000 + 10000 = 110000 -> wipes 75000 debt from end, refunds 35000 cash.
    expect(result.debtReducedPiasters, 75000);
    expect(result.updatedUnpaidInstallments, [0, 0, 0]);
    expect(result.cashRefundPiasters, 35000);
  });

  test('3. Delivery fee on return: refunded and pending hold (2204) reversed only when delivery is still pending', () {
    final pendingResult = engine.buildSalesReturn(
      receivingBranchId: 'B1',
      goodsReturnPiasters: 50000,
      originalSaleCostTotalPiasters: 35000,
      didPlumberInstall: false,
      commissionForReturnedGoodsPiasters: 0,
      plumberCurrentBalancePiasters: 0,
      isDeliveryPending: true,
      deliveryFeePiasters: 5000,
      invoiceTotalPaidPiasters: 55000,
      invoiceRemainingDebtPiasters: 0,
    );

    expect(pendingResult.entry.isBalanced, isTrue);
    expect(pendingResult.deliveryRefundedPiasters, 5000);
    expect(pendingResult.cashRefundPiasters, 55000);
    expect(
      pendingResult.entry.lines
          .singleWhere((l) => l.accountCode == AccountCodes.deliveryFeesHeld)
          .debitPiasters,
      5000,
    );

    final doneResult = engine.buildSalesReturn(
      receivingBranchId: 'B1',
      goodsReturnPiasters: 50000,
      originalSaleCostTotalPiasters: 35000,
      didPlumberInstall: false,
      commissionForReturnedGoodsPiasters: 0,
      plumberCurrentBalancePiasters: 0,
      isDeliveryPending: false,
      deliveryFeePiasters: 5000,
      invoiceTotalPaidPiasters: 55000,
      invoiceRemainingDebtPiasters: 0,
    );

    expect(doneResult.entry.isBalanced, isTrue);
    expect(doneResult.deliveryRefundedPiasters, 0);
    expect(doneResult.cashRefundPiasters, 50000);
    expect(
      doneResult.entry.lines.any((l) => l.accountCode == AccountCodes.deliveryPayable),
      isFalse,
    );
  });

  test('4. Purchase return recalculates WAC normally and posts zero-qty or negative residual to 5102', () {
    // Normal: 10 units @ WAC 11000 (value 110000), return 5 bought @ 12000 (60000) -> 5 @ 10000
    final normal = engine.buildPurchaseReturn(
      branchId: 'B1',
      branchState: const BranchInventoryState(quantityThousandths: 10000, wacPiasters: 11000),
      returnedQtyThousandths: 5000,
      originalPurchasePricePiasters: 12000,
    );
    expect(normal.entry.isBalanced, isTrue);
    expect(normal.updatedState.quantityThousandths, 5000);
    expect(normal.updatedState.wacPiasters, 10000);
    expect(normal.variance5102SignedPiasters, 0);

    // Zero qty with excess credit: 5 units @ 11000 (55000), return 5 @ 12000 (60000) -> Cr 5102 = 5000
    final zeroQtyExcess = engine.buildPurchaseReturn(
      branchId: 'B1',
      branchState: const BranchInventoryState(quantityThousandths: 5000, wacPiasters: 11000),
      returnedQtyThousandths: 5000,
      originalPurchasePricePiasters: 12000,
    );
    expect(zeroQtyExcess.entry.isBalanced, isTrue);
    expect(zeroQtyExcess.updatedState.quantityThousandths, 0);
    expect(zeroQtyExcess.updatedState.wacPiasters, 0);
    expect(zeroQtyExcess.inventoryCreditedPiasters, 55000);
    expect(zeroQtyExcess.variance5102SignedPiasters, 5000);

    // Zero qty with positive residual value: 5 units @ 11000 (55000), return 5 @ 10000 (50000) -> Dr 5102 = 5000
    final zeroQtyLeftover = engine.buildPurchaseReturn(
      branchId: 'B1',
      branchState: const BranchInventoryState(quantityThousandths: 5000, wacPiasters: 11000),
      returnedQtyThousandths: 5000,
      originalPurchasePricePiasters: 10000,
    );
    expect(zeroQtyLeftover.entry.isBalanced, isTrue);
    expect(zeroQtyLeftover.updatedState.quantityThousandths, 0);
    expect(zeroQtyLeftover.updatedState.wacPiasters, 0);
    expect(zeroQtyLeftover.variance5102SignedPiasters, -5000);

    // Positive qty with negative value: 6 units @ 10000 (60000), return 2 @ 35000 (70000) -> Cr 5102 = 10000
    final negValue = engine.buildPurchaseReturn(
      branchId: 'B1',
      branchState: const BranchInventoryState(quantityThousandths: 6000, wacPiasters: 10000),
      returnedQtyThousandths: 2000,
      originalPurchasePricePiasters: 35000,
    );
    expect(negValue.entry.isBalanced, isTrue);
    expect(negValue.updatedState.quantityThousandths, 4000);
    expect(negValue.updatedState.wacPiasters, 0);
    expect(negValue.inventoryCreditedPiasters, 60000);
    expect(negValue.variance5102SignedPiasters, 10000);
  });

  test('5. Damaged/stocktake (5201/1301), normal transfer (1302), and cashbox 1101<->1102 entries balance', () {
    final damaged = engine.buildInventoryDifferenceEntry(
      branchId: 'B1',
      deltaQtyThousandths: -3000,
      unitCostPiasters: 12000,
      reasonLabel: 'تالف أثناء النقل',
    );
    expect(damaged.isBalanced, isTrue);
    expect(damaged.totalDebit, 36000);

    final overage = engine.buildInventoryDifferenceEntry(
      branchId: 'B1',
      deltaQtyThousandths: 2000,
      unitCostPiasters: 12000,
      reasonLabel: 'زيادة جرد',
    );
    expect(overage.isBalanced, isTrue);
    expect(overage.totalDebit, 24000);

    final dispatch = engine.buildTransferDispatchEntry(
      fromBranchId: 'B1',
      transferCostPiasters: 50000,
    );
    final receive = engine.buildTransferReceiveEntry(
      toBranchId: 'B2',
      transferCostPiasters: 50000,
    );
    expect(dispatch.isBalanced, isTrue);
    expect(receive.isBalanced, isTrue);

    final cashToElec = engine.buildCashboxInternalTransfer(
      branchId: 'B1',
      cashToElectronic: true,
      amountPiasters: 250000,
    );
    final elecToCash = engine.buildCashboxInternalTransfer(
      branchId: 'B1',
      cashToElectronic: false,
      amountPiasters: 100000,
    );
    expect(cashToElec.isBalanced, isTrue);
    expect(elecToCash.isBalanced, isTrue);
  });

  test('6. Year-end closing posts net profit/loss to 3301 Retained Earnings and blocks archiving before close', () {
    final closingProfit = engine.buildYearEndClosingEntry(
      fiscalYear: 2024,
      branchId: 'B1',
      netCreditBalancesByAccount: const {
        AccountCodes.salesRevenue: 500000,
        AccountCodes.salesReturns: -20000,
        AccountCodes.cogs: -300000,
        '6101': -80000,
      },
    );
    expect(closingProfit.isBalanced, isTrue);
    expect(
      closingProfit.lines
          .singleWhere((l) => l.accountCode == AccountCodes.retainedEarnings)
          .creditPiasters,
      100000,
    );

    final closingLoss = engine.buildYearEndClosingEntry(
      fiscalYear: 2025,
      branchId: 'B1',
      netCreditBalancesByAccount: const {
        AccountCodes.salesRevenue: 100000,
        AccountCodes.cogs: -120000,
        '6101': -30000,
      },
    );
    expect(closingLoss.isBalanced, isTrue);
    expect(
      closingLoss.lines
          .singleWhere((l) => l.accountCode == AccountCodes.retainedEarnings)
          .debitPiasters,
      50000,
    );

    expect(
      engine.canArchiveFiscalYear(fiscalYear: 2024, closedFiscalYears: const {2023}),
      isFalse,
    );
    expect(
      engine.canArchiveFiscalYear(fiscalYear: 2024, closedFiscalYears: const {2023, 2024}),
      isTrue,
    );
  });
}
