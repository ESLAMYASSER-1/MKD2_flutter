/// Pure-Dart double-entry accounting rules & journal templates validated in Phase 2.
library;

class AccountCodes {
  static const cashPhysical = '1101';
  static const cashElectronic = '1102';
  static const returnConflictSuspense = '1109';
  static const accountsReceivable = '1201';
  static const inventory = '1301';
  static const inventoryInTransit = '1302';
  static const accountsPayable = '2101';
  static const customerDeposits = '2201';
  static const plumberPayable = '2202';
  static const deliveryPayable = '2203';
  /// Round 5 C14: pending delivery fees are held separately from customer deposits (2201).
  static const deliveryFeesHeld = '2204';
  static const openingEquity = '3101';
  static const ownerCurrentAccount = '3102';
  static const ownerWithdrawals = '3201';
  static const retainedEarnings = '3301';
  static const salesRevenue = '4101';
  static const salesReturns = '4102';
  static const cogs = '5101';
  static const inventoryCostVariance = '5102';
  static const inventoryShrinkageDiff = '5201';
  static const absorbedPlumberCommission = '6105';
  static const shiftOverShort = '6201';

  // Operating expense accounts (Phase 2 §2.7): configured categories map to
  // 6101-6109. The treasury screen stores no account per category, so the
  // mapping is derived from the category name with 6104 as the safe default.
  static const operatingExpenseRent = '6101';
  static const operatingExpenseSalaries = '6102';
  static const operatingExpenseUtilities = '6103';
  static const operatingExpenseOther = '6104';
}

/// Maps an expense category name to its 61xx expense account.
///
/// Confidential payroll categories always post to 6102; otherwise the known
/// Arabic/English keywords pick rent / utilities, and everything else falls to
/// 6104 (transport, maintenance & other).
String expenseAccountForCategory(
  String? categoryName, {
  bool confidentialToOwner = false,
}) {
  if (confidentialToOwner) return AccountCodes.operatingExpenseSalaries;
  final name = (categoryName ?? '').toLowerCase();
  bool has(List<String> words) => words.any(name.contains);
  if (has(['إيجار', 'ايجار', 'rent'])) return AccountCodes.operatingExpenseRent;
  if (has(['مرتب', 'رواتب', 'راتب', 'salary', 'salaries', 'أجر', 'اجر'])) {
    return AccountCodes.operatingExpenseSalaries;
  }
  if (has(['كهرب', 'مياه', 'مرافق', 'utility', 'electric', 'water'])) {
    return AccountCodes.operatingExpenseUtilities;
  }
  return AccountCodes.operatingExpenseOther;
}

enum KeptCommissionBearer { customerDeduction, storeExpense }

class BranchInventoryState {
  final int quantityThousandths;
  final int wacPiasters;

  const BranchInventoryState({
    required this.quantityThousandths,
    required this.wacPiasters,
  });

  int get totalValuePiasters => roundHalfUpThousandths(quantityThousandths, wacPiasters);
}

int roundHalfUpThousandths(int qtyThousandths, int unitPiasters) {
  final product = qtyThousandths * unitPiasters;
  if (product >= 0) {
    return (product + 500) ~/ 1000;
  }
  return -((-product + 500) ~/ 1000);
}

class JournalLineSpec {
  final String accountCode;
  final String branchId;
  final int debitPiasters;
  final int creditPiasters;
  final String? partyId;
  /// Round 5 C7: sub-ledger party type (e.g. `driver` for 2203, `plumber` for 2202).
  final String? partyType;

  const JournalLineSpec({
    required this.accountCode,
    required this.branchId,
    this.debitPiasters = 0,
    this.creditPiasters = 0,
    this.partyId,
    this.partyType,
  }) : assert(
          (debitPiasters > 0 && creditPiasters == 0) ||
              (creditPiasters > 0 && debitPiasters == 0),
          'Each journal line must be strictly debit or strictly credit.',
        );
}

class JournalEntrySpec {
  final String description;
  final List<JournalLineSpec> lines;
  final bool excludeFromPeriodReports;

  const JournalEntrySpec({
    required this.description,
    required this.lines,
    this.excludeFromPeriodReports = false,
  });

  int get totalDebit => lines.fold(0, (sum, l) => sum + l.debitPiasters);
  int get totalCredit => lines.fold(0, (sum, l) => sum + l.creditPiasters);
  bool get isBalanced => lines.isNotEmpty && totalDebit > 0 && totalDebit == totalCredit;
}

class CrossBranchSaleResult {
  final JournalEntrySpec transferOutEntry;
  final JournalEntrySpec transferInEntry;
  final JournalEntrySpec saleEntry;
  final BranchInventoryState updatedSourceState;
  final BranchInventoryState updatedInvoicingState;
  final int cogsPiasters;

  const CrossBranchSaleResult({
    required this.transferOutEntry,
    required this.transferInEntry,
    required this.saleEntry,
    required this.updatedSourceState,
    required this.updatedInvoicingState,
    required this.cogsPiasters,
  });
}

class SalesReturnResult {
  final JournalEntrySpec entry;
  final int customerReturnCreditPiasters;
  final int debtReducedPiasters;
  final int cashRefundPiasters;
  final int commissionKeptPiasters;
  final int commissionAbsorbedByStorePiasters;
  final int commissionReversedPiasters;
  final int deliveryRefundedPiasters;
  final int updatedPlumberBalancePiasters;
  final List<int> updatedUnpaidInstallments;
  final BranchInventoryState? updatedReceivingBranchState;
  final String refundPaymentMethod;
  final String refundAccountCode;

  const SalesReturnResult({
    required this.entry,
    required this.customerReturnCreditPiasters,
    required this.debtReducedPiasters,
    required this.cashRefundPiasters,
    required this.commissionKeptPiasters,
    required this.commissionAbsorbedByStorePiasters,
    required this.commissionReversedPiasters,
    required this.deliveryRefundedPiasters,
    required this.updatedPlumberBalancePiasters,
    required this.updatedUnpaidInstallments,
    this.updatedReceivingBranchState,
    this.refundPaymentMethod = 'cash',
    this.refundAccountCode = AccountCodes.cashPhysical,
  });

  /// Round 3 #7: Only physical cash refunds (`1101`) are counted in the physical drawer.
  bool get countsInPhysicalCashDrawer => refundAccountCode == AccountCodes.cashPhysical;
}

class PurchaseReturnResult {
  final JournalEntrySpec entry;
  final BranchInventoryState updatedState;
  final int inventoryCreditedPiasters;
  final int variance5102SignedPiasters;

  const PurchaseReturnResult({
    required this.entry,
    required this.updatedState,
    required this.inventoryCreditedPiasters,
    required this.variance5102SignedPiasters,
  });
}

class AccountingJournalEngine {
  const AccountingJournalEngine();

  /// Rule 1: Cross-branch sale uses exact source WAC for COGS; invoicing branch WAC & qty stay unchanged.
  CrossBranchSaleResult buildCrossBranchSale({
    required String sourceBranchId,
    required String invoicingBranchId,
    required int qtyThousandths,
    required BranchInventoryState sourceState,
    required BranchInventoryState invoicingState,
    required int netGoodsPiasters,
    required int paidCashPiasters,
    required int paidElectronicPiasters,
    required int remainingArPiasters,
    int deliveryFeePiasters = 0,
    int plumberCommissionPiasters = 0,
    String? plumberId,
    String? driverId,
    String transportStatus = 'done',
    String saleType = 'standard',
  }) {
    if (transportStatus != 'none' &&
        transportStatus != 'pending' &&
        transportStatus != 'done') {
      throw ArgumentError('Invalid transportStatus "$transportStatus".');
    }
    if (saleType != 'standard' && saleType != 'deposit_reservation') {
      throw ArgumentError('Invalid saleType "$saleType".');
    }
    if (deliveryFeePiasters > 0 && transportStatus == 'none') {
      throw ArgumentError(
        'A delivery fee requires transportStatus pending or done (not none).',
      );
    }
    final cogs = roundHalfUpThousandths(qtyThousandths, sourceState.wacPiasters);

    final transferOut = JournalEntrySpec(
      description: 'تحويل داخلي تلقائي للمبيعات من فرع $sourceBranchId',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.inventoryInTransit,
          branchId: sourceBranchId,
          debitPiasters: cogs,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: sourceBranchId,
          creditPiasters: cogs,
        ),
      ],
    );

    final transferIn = JournalEntrySpec(
      description: 'استلام تحويل داخلي للمبيعات بفرع $invoicingBranchId',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: invoicingBranchId,
          debitPiasters: cogs,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventoryInTransit,
          branchId: invoicingBranchId,
          creditPiasters: cogs,
        ),
      ],
    );

    final saleLines = <JournalLineSpec>[];
    if (paidCashPiasters > 0) {
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.cashPhysical,
        branchId: invoicingBranchId,
        debitPiasters: paidCashPiasters,
      ));
    }
    if (paidElectronicPiasters > 0) {
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.cashElectronic,
        branchId: invoicingBranchId,
        debitPiasters: paidElectronicPiasters,
      ));
    }
    if (remainingArPiasters > 0) {
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.accountsReceivable,
        branchId: invoicingBranchId,
        debitPiasters: remainingArPiasters,
      ));
    }
    if (netGoodsPiasters > 0) {
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.salesRevenue,
        branchId: invoicingBranchId,
        creditPiasters: netGoodsPiasters,
      ));
    }
    if (deliveryFeePiasters > 0) {
      // Round 3 #8 + Round 5 C14: 2203 is recognized ONLY when transport is done;
      // while pending the fee is held in 2204 (same rule for standard and deposit sales).
      saleLines.add(JournalLineSpec(
        accountCode: transportStatus == 'done'
            ? AccountCodes.deliveryPayable
            : AccountCodes.deliveryFeesHeld,
        branchId: invoicingBranchId,
        creditPiasters: deliveryFeePiasters,
        partyId: driverId,
        partyType: 'driver',
      ));
    }
    if (plumberCommissionPiasters > 0) {
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.plumberPayable,
        branchId: invoicingBranchId,
        creditPiasters: plumberCommissionPiasters,
        partyId: plumberId,
      ));
    }
    if (cogs > 0) {
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.cogs,
        branchId: invoicingBranchId,
        debitPiasters: cogs,
      ));
      saleLines.add(JournalLineSpec(
        accountCode: AccountCodes.inventory,
        branchId: invoicingBranchId,
        creditPiasters: cogs,
      ));
    }

    return CrossBranchSaleResult(
      transferOutEntry: transferOut,
      transferInEntry: transferIn,
      saleEntry: JournalEntrySpec(
        description: 'فاتورة مبيعات من مخزون فرع آخر',
        lines: saleLines,
      ),
      updatedSourceState: BranchInventoryState(
        quantityThousandths: sourceState.quantityThousandths - qtyThousandths,
        wacPiasters: sourceState.wacPiasters,
      ),
      // Invoicing branch stock & WAC remain untouched.
      updatedInvoicingState: invoicingState,
      cogsPiasters: cogs,
    );
  }

  /// Rule 1: standard same-branch sale journal (goods revenue, plumber payable,
  /// per-row delivery fee, COGS).
  ///
  /// Pending delivery fee goes to `2204` for an immediate standard sale; a
  /// deposit delivery uses [buildDepositDeliveryRecognitionEntry] instead.
  JournalEntrySpec buildStandardSale({
    required String branchId,
    required int goodsNetPiasters,
    required int paidCashPiasters,
    required int paidElectronicPiasters,
    required int remainingArPiasters,
    required int cogsPiasters,
    int deliveryFeePiasters = 0,
    String transportStatus = 'done',
    String? driverId,
    int plumberCommissionPiasters = 0,
    String? plumberId,
  }) {
    if (goodsNetPiasters < 0 ||
        paidCashPiasters < 0 ||
        paidElectronicPiasters < 0 ||
        remainingArPiasters < 0 ||
        cogsPiasters < 0 ||
        deliveryFeePiasters < 0 ||
        plumberCommissionPiasters < 0) {
      throw ArgumentError('Sale journal amounts cannot be negative.');
    }
    if (transportStatus != 'none' &&
        transportStatus != 'pending' &&
        transportStatus != 'done') {
      throw ArgumentError('Invalid transportStatus "$transportStatus".');
    }
    if (deliveryFeePiasters > 0 && transportStatus == 'none') {
      throw ArgumentError(
        'A delivery fee requires transportStatus pending or done (not none).',
      );
    }

    final lines = <JournalLineSpec>[
      if (paidCashPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.cashPhysical,
          branchId: branchId,
          debitPiasters: paidCashPiasters,
        ),
      if (paidElectronicPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.cashElectronic,
          branchId: branchId,
          debitPiasters: paidElectronicPiasters,
        ),
      if (remainingArPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.accountsReceivable,
          branchId: branchId,
          debitPiasters: remainingArPiasters,
        ),
      if (goodsNetPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.salesRevenue,
          branchId: branchId,
          creditPiasters: goodsNetPiasters,
        ),
      if (plumberCommissionPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.plumberPayable,
          branchId: branchId,
          creditPiasters: plumberCommissionPiasters,
          partyId: plumberId,
        ),
      if (deliveryFeePiasters > 0)
        JournalLineSpec(
          accountCode: transportStatus == 'done'
              ? AccountCodes.deliveryPayable
              : AccountCodes.deliveryFeesHeld,
          branchId: branchId,
          creditPiasters: deliveryFeePiasters,
          partyId: driverId,
          partyType: 'driver',
        ),
      if (cogsPiasters > 0) ...[
        JournalLineSpec(
          accountCode: AccountCodes.cogs,
          branchId: branchId,
          debitPiasters: cogsPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: branchId,
          creditPiasters: cogsPiasters,
        ),
      ],
    ];
    final entry = JournalEntrySpec(description: 'فاتورة مبيعات', lines: lines);
    if (!entry.isBalanced) {
      throw StateError('Standard sale journal is not balanced.');
    }
    return entry;
  }

  /// Rules 2, 3, 9 & Part 4 #10: Plumber installed/not-installed commission (customer deduction
  /// vs store-absorbed 6105 with mandatory reason), pending/done delivery fee, and receiving branch WAC recalc.
  SalesReturnResult buildSalesReturn({
    required String receivingBranchId,
    required int goodsReturnPiasters,
    required int originalSaleCostTotalPiasters,
    int returnedQtyThousandths = 0,
    BranchInventoryState? receivingBranchState,
    required bool didPlumberInstall,
    required int commissionForReturnedGoodsPiasters,
    required int plumberCurrentBalancePiasters,
    String? plumberId,
    KeptCommissionBearer keptCommissionBearer =
        KeptCommissionBearer.customerDeduction,
    String? keptCommissionReason,
    required bool isDeliveryPending,
    required int deliveryFeePiasters,
    required int invoiceTotalPaidPiasters,
    required int invoiceRemainingDebtPiasters,
    List<int> unpaidInstallments = const [],
    String refundPaymentMethod = 'cash',
    bool isDepositSale = false,
  }) {
    final normalizedRefundMethod =
        refundPaymentMethod.trim().isEmpty ? 'cash' : refundPaymentMethod.trim();
    if (normalizedRefundMethod != 'cash' &&
        normalizedRefundMethod != 'bank_transfer' &&
        normalizedRefundMethod != 'instapay' &&
        normalizedRefundMethod != 'mobile_wallet' &&
        normalizedRefundMethod != 'card') {
      throw ArgumentError(
        'Unsupported refund payment method "$refundPaymentMethod".',
      );
    }
    final refundAccountCode = normalizedRefundMethod == 'cash'
        ? AccountCodes.cashPhysical
        : AccountCodes.cashElectronic;
    if (didPlumberInstall &&
        commissionForReturnedGoodsPiasters > 0 &&
        (keptCommissionReason == null || keptCommissionReason.trim().isEmpty)) {
      throw ArgumentError(
        'A reason is required when the plumber keeps the commission on a return.',
      );
    }

    final commissionKept = didPlumberInstall ? commissionForReturnedGoodsPiasters : 0;
    final commissionAbsorbedByStore = (didPlumberInstall &&
            keptCommissionBearer == KeptCommissionBearer.storeExpense)
        ? commissionForReturnedGoodsPiasters
        : 0;
    final commissionReversed = didPlumberInstall ? 0 : commissionForReturnedGoodsPiasters;
    final deliveryRefunded = isDeliveryPending ? deliveryFeePiasters : 0;

    final customerReturnCredit = goodsReturnPiasters +
        commissionReversed +
        commissionAbsorbedByStore +
        deliveryRefunded;

    // Reduce unpaid debt first; for installments, reduce from end of schedule first.
    final updatedInstallments = List<int>.from(unpaidInstallments);
    var creditLeft = customerReturnCredit;
    var debtReduced = 0;

    if (updatedInstallments.isNotEmpty) {
      for (var i = updatedInstallments.length - 1; i >= 0 && creditLeft > 0; i--) {
        final due = updatedInstallments[i];
        final cut = creditLeft < due ? creditLeft : due;
        updatedInstallments[i] = due - cut;
        debtReduced += cut;
        creditLeft -= cut;
      }
    } else if (invoiceRemainingDebtPiasters > 0) {
      debtReduced = creditLeft < invoiceRemainingDebtPiasters
          ? creditLeft
          : invoiceRemainingDebtPiasters;
      creditLeft -= debtReduced;
    }

    final cashRefund =
        creditLeft < invoiceTotalPaidPiasters ? creditLeft : invoiceTotalPaidPiasters;

    final lines = <JournalLineSpec>[];
    if (goodsReturnPiasters > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.salesReturns,
        branchId: receivingBranchId,
        debitPiasters: goodsReturnPiasters,
      ));
    }
    if (commissionAbsorbedByStore > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.absorbedPlumberCommission,
        branchId: receivingBranchId,
        debitPiasters: commissionAbsorbedByStore,
      ));
    }
    if (commissionReversed > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.plumberPayable,
        branchId: receivingBranchId,
        debitPiasters: commissionReversed,
        partyId: plumberId,
      ));
    }
    if (deliveryRefunded > 0) {
      // Round 6 D6: a pending fee on a standard sale sits in 2204; on a deposit
      // invoice it was never booked to 2204 and is refunded from 2201.
      lines.add(JournalLineSpec(
        accountCode: isDepositSale
            ? AccountCodes.customerDeposits
            : AccountCodes.deliveryFeesHeld,
        branchId: receivingBranchId,
        debitPiasters: deliveryRefunded,
      ));
    }
    if (debtReduced > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.accountsReceivable,
        branchId: receivingBranchId,
        creditPiasters: debtReduced,
      ));
    }
    if (cashRefund > 0) {
      lines.add(JournalLineSpec(
        accountCode: refundAccountCode,
        branchId: receivingBranchId,
        creditPiasters: cashRefund,
      ));
    }
    if (originalSaleCostTotalPiasters > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.inventory,
        branchId: receivingBranchId,
        debitPiasters: originalSaleCostTotalPiasters,
      ));
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.cogs,
        branchId: receivingBranchId,
        creditPiasters: originalSaleCostTotalPiasters,
      ));
    }

    BranchInventoryState? nextReceivingState;
    if (receivingBranchState != null && returnedQtyThousandths > 0) {
      final newQty = receivingBranchState.quantityThousandths + returnedQtyThousandths;
      if (receivingBranchState.quantityThousandths >= 0) {
        final newValue =
            receivingBranchState.totalValuePiasters + originalSaleCostTotalPiasters;
        final newWac =
            newQty > 0 ? ((newValue * 1000) + (newQty ~/ 2)) ~/ newQty : 0;
        nextReceivingState = BranchInventoryState(
          quantityThousandths: newQty,
          wacPiasters: newWac,
        );
      } else {
        final unitCost = ((originalSaleCostTotalPiasters * 1000) +
                (returnedQtyThousandths ~/ 2)) ~/
            returnedQtyThousandths;
        nextReceivingState = BranchInventoryState(
          quantityThousandths: newQty,
          wacPiasters: newQty > 0 ? unitCost : receivingBranchState.wacPiasters,
        );
      }
    }

    return SalesReturnResult(
      entry: JournalEntrySpec(description: 'مرتجع مبيعات', lines: lines),
      customerReturnCreditPiasters: customerReturnCredit,
      debtReducedPiasters: debtReduced,
      cashRefundPiasters: cashRefund,
      commissionKeptPiasters: commissionKept,
      commissionAbsorbedByStorePiasters: commissionAbsorbedByStore,
      commissionReversedPiasters: commissionReversed,
      deliveryRefundedPiasters: deliveryRefunded,
      updatedPlumberBalancePiasters:
          plumberCurrentBalancePiasters - commissionReversed,
      updatedUnpaidInstallments: updatedInstallments,
      updatedReceivingBranchState: nextReceivingState,
      refundPaymentMethod: normalizedRefundMethod,
      refundAccountCode: refundAccountCode,
    );
  }

  /// Rule 4, Item 12 & Round 3 #7: Purchase return blocks returning > (quantity - reserved_qty),
  /// credits inventory at net original purchase cost & recalculates WAC; zero-quantity residual
  /// or negative inventory value posts to 5102.
  PurchaseReturnResult buildPurchaseReturn({
    required String branchId,
    required BranchInventoryState branchState,
    required int returnedQtyThousandths,
    required int originalPurchasePricePiasters,
    int reservedQtyThousandths = 0,
    bool reduceAccountsPayable = true,
  }) {
    final unreservedStockThousandths =
        branchState.quantityThousandths - reservedQtyThousandths;
    if (returnedQtyThousandths > unreservedStockThousandths) {
      throw StateError(
        'Cannot return more quantity ($returnedQtyThousandths) than unreserved available stock ($unreservedStockThousandths = ${branchState.quantityThousandths} - $reservedQtyThousandths reserved).',
      );
    }
    final returnTotal =
        roundHalfUpThousandths(returnedQtyThousandths, originalPurchasePricePiasters);
    final oldValue = branchState.totalValuePiasters;
    final remQty = branchState.quantityThousandths - returnedQtyThousandths;
    final rawRemValue = oldValue - returnTotal;

    final bool needs5102 = (remQty <= 0 && rawRemValue != 0) || rawRemValue < 0;
    final int invCredited;
    final int newWac;
    final int varianceSigned; // + means Credit 5102; - means Debit 5102

    if (needs5102) {
      invCredited = oldValue;
      newWac = 0;
      varianceSigned = returnTotal - oldValue;
    } else {
      invCredited = returnTotal;
      newWac = remQty > 0 ? ((rawRemValue * 1000) + (remQty ~/ 2)) ~/ remQty : 0;
      varianceSigned = 0;
    }

    final lines = <JournalLineSpec>[
      JournalLineSpec(
        accountCode: reduceAccountsPayable
            ? AccountCodes.accountsPayable
            : AccountCodes.cashPhysical,
        branchId: branchId,
        debitPiasters: returnTotal,
      ),
    ];

    if (invCredited > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.inventory,
        branchId: branchId,
        creditPiasters: invCredited,
      ));
    } else if (invCredited < 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.inventory,
        branchId: branchId,
        debitPiasters: -invCredited,
      ));
    }

    if (varianceSigned > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.inventoryCostVariance,
        branchId: branchId,
        creditPiasters: varianceSigned,
      ));
    } else if (varianceSigned < 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.inventoryCostVariance,
        branchId: branchId,
        debitPiasters: -varianceSigned,
      ));
    }

    return PurchaseReturnResult(
      entry: JournalEntrySpec(description: 'مرتجع مشتريات', lines: lines),
      updatedState: BranchInventoryState(
        quantityThousandths: remQty,
        wacPiasters: newWac,
      ),
      inventoryCreditedPiasters: invCredited,
      variance5102SignedPiasters: varianceSigned,
    );
  }

  /// Rule 5a: Damaged, lost, broken in transport, or stocktake difference (5201 / 1301).
  JournalEntrySpec buildInventoryDifferenceEntry({
    required String branchId,
    required int deltaQtyThousandths,
    required int unitCostPiasters,
    required String reasonLabel,
  }) {
    final amount = roundHalfUpThousandths(deltaQtyThousandths.abs(), unitCostPiasters);
    if (deltaQtyThousandths < 0) {
      return JournalEntrySpec(
        description: reasonLabel,
        lines: [
          JournalLineSpec(
            accountCode: AccountCodes.inventoryShrinkageDiff,
            branchId: branchId,
            debitPiasters: amount,
          ),
          JournalLineSpec(
            accountCode: AccountCodes.inventory,
            branchId: branchId,
            creditPiasters: amount,
          ),
        ],
      );
    }
    return JournalEntrySpec(
      description: reasonLabel,
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: branchId,
          debitPiasters: amount,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventoryShrinkageDiff,
          branchId: branchId,
          creditPiasters: amount,
        ),
      ],
    );
  }

  /// Rule 5b: Normal inter-branch transfer via 1302 (dispatch & receipt).
  JournalEntrySpec buildTransferDispatchEntry({
    required String fromBranchId,
    required int transferCostPiasters,
  }) {
    return JournalEntrySpec(
      description: 'صرف تحويل مخزون بين الفروع',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.inventoryInTransit,
          branchId: fromBranchId,
          debitPiasters: transferCostPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: fromBranchId,
          creditPiasters: transferCostPiasters,
        ),
      ],
    );
  }

  JournalEntrySpec buildTransferReceiveEntry({
    required String toBranchId,
    required int transferCostPiasters,
  }) {
    return JournalEntrySpec(
      description: 'استلام تحويل مخزون بين الفروع',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: toBranchId,
          debitPiasters: transferCostPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventoryInTransit,
          branchId: toBranchId,
          creditPiasters: transferCostPiasters,
        ),
      ],
    );
  }

  /// Rule 5c: Money movement between 1101 (physical cash) and 1102 (electronic).
  JournalEntrySpec buildCashboxInternalTransfer({
    required String branchId,
    required bool cashToElectronic,
    required int amountPiasters,
  }) {
    return JournalEntrySpec(
      description: cashToElectronic
          ? 'تحويل من الخزينة النقدية إلى الحساب الإلكتروني'
          : 'تحويل من الحساب الإلكتروني إلى الخزينة النقدية',
      lines: [
        JournalLineSpec(
          accountCode: cashToElectronic
              ? AccountCodes.cashElectronic
              : AccountCodes.cashPhysical,
          branchId: branchId,
          debitPiasters: amountPiasters,
        ),
        JournalLineSpec(
          accountCode: cashToElectronic
              ? AccountCodes.cashPhysical
              : AccountCodes.cashElectronic,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Rule 6: Year-end closing entry into 3301 Retained Earnings (mandatory before archiving).
  /// [netCreditBalancesByAccount] maps P&L account codes -> (credits - debits) for the year.
  JournalEntrySpec buildYearEndClosingEntry({
    required int fiscalYear,
    required String branchId,
    required Map<String, int> netCreditBalancesByAccount,
  }) {
    final lines = <JournalLineSpec>[];
    var netProfit = 0;

    for (final entry in netCreditBalancesByAccount.entries) {
      final bal = entry.value;
      if (bal == 0) continue;
      netProfit += bal;
      if (bal > 0) {
        // Account has net credit balance (e.g., 4101 Revenue) -> Debit to close.
        lines.add(JournalLineSpec(
          accountCode: entry.key,
          branchId: branchId,
          debitPiasters: bal,
        ));
      } else {
        // Account has net debit balance (e.g., 4102, 5101, 6101) -> Credit to close.
        lines.add(JournalLineSpec(
          accountCode: entry.key,
          branchId: branchId,
          creditPiasters: -bal,
        ));
      }
    }

    if (netProfit > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.retainedEarnings,
        branchId: branchId,
        creditPiasters: netProfit,
      ));
    } else if (netProfit < 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.retainedEarnings,
        branchId: branchId,
        debitPiasters: -netProfit,
      ));
    }

    return JournalEntrySpec(
      description: 'قيد إقفال السنة المالية $fiscalYear في الأرباح المحتجزة - فرع $branchId',
      lines: lines,
      excludeFromPeriodReports: true,
    );
  }

  /// Archiving guard: a fiscal year cannot be archived until its annual closing entry is posted
  /// for every active branch (one closing entry per branch per year).
  bool canArchiveFiscalYear({
    required int fiscalYear,
    required Set<int> closedFiscalYears,
  }) {
    return closedFiscalYears.contains(fiscalYear);
  }

  bool canArchiveFiscalYearPerBranch({
    required int fiscalYear,
    required Set<String> activeBranchIds,
    required Set<(int fiscalYear, String branchId)> closedBranchYears,
  }) {
    if (activeBranchIds.isEmpty) return false;
    return activeBranchIds.every(
      (b) => closedBranchYears.contains((fiscalYear, b)),
    );
  }

  /// Blocker 4: Reversal mirror counter-entry for any posted document.
  JournalEntrySpec buildDocumentReversal({
    required JournalEntrySpec original,
    required String reversalDescription,
  }) {
    final reversedLines = original.lines
        .map((l) => JournalLineSpec(
              accountCode: l.accountCode,
              branchId: l.branchId,
              debitPiasters: l.creditPiasters,
              creditPiasters: l.debitPiasters,
              partyId: l.partyId,
              partyType: l.partyType,
            ))
        .toList();
    return JournalEntrySpec(
      description: reversalDescription,
      lines: reversedLines,
    );
  }

  /// Round 3 #9: Explicit reversal template for owner_withdrawals (`Dr 1101/1102 / Cr 3201`).
  JournalEntrySpec buildOwnerWithdrawalReversal({
    required String branchId,
    required int amountPiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
  }) {
    return JournalEntrySpec(
      description: 'عكس مسحوبات مالك',
      lines: [
        JournalLineSpec(
          accountCode: cashAccountCode,
          branchId: branchId,
          debitPiasters: amountPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.ownerWithdrawals,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Round 3 #9: Explicit reversal template for inventory_adjustments (`5201 <-> 1301`).
  JournalEntrySpec buildInventoryAdjustmentReversal({
    required JournalEntrySpec originalAdjustmentEntry,
  }) {
    return buildDocumentReversal(
      original: originalAdjustmentEntry,
      reversalDescription: 'عكس تسوية/توالف مخزون',
    );
  }

  /// Marks one delivery service row transport-done and recognizes its fee.
  /// Round 6 D6:
  /// - immediate standard sale: `Dr 2204 Delivery Fees Held / Cr 2203` (the fee
  ///   was held in 2204 at sale posting while the row was pending);
  /// - deposit/reservation invoice: `Dr 2201 Customer Deposits / Cr 2203` (the
  ///   fee was never booked to 2204; it stayed in 2201 until the row was done).
  JournalEntrySpec buildTransportDoneEntry({
    required String branchId,
    required int deliveryFeePiasters,
    String? serviceId,
    String? driverId,
    String saleType = 'standard',
  }) {
    if (deliveryFeePiasters <= 0) {
      throw ArgumentError('Transport completion requires a positive delivery fee.');
    }
    if (saleType != 'standard' && saleType != 'deposit_reservation') {
      throw ArgumentError('Invalid saleType "$saleType".');
    }
    return JournalEntrySpec(
      description: serviceId == null
          ? 'اعتماد أجرة النقل بعد إتمام التوصيل'
          : 'اعتماد أجرة النقل للخدمة $serviceId بعد إتمام التوصيل',
      lines: [
        JournalLineSpec(
          accountCode: saleType == 'deposit_reservation'
              ? AccountCodes.customerDeposits
              : AccountCodes.deliveryFeesHeld,
          branchId: branchId,
          debitPiasters: deliveryFeePiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.deliveryPayable,
          branchId: branchId,
          creditPiasters: deliveryFeePiasters,
          partyId: driverId,
          partyType: 'driver',
        ),
      ],
    );
  }

  /// Standalone deposit (goods) delivery recognition entry, mirrored on delivery reversal.
  /// Round 6 D6: a pending delivery row's fee is NOT booked to 2204 on a deposit
  /// invoice; it stays in 2201 until `sync_transport_done(service_id)` posts
  /// `Dr 2201 / Cr 2203`. A done row is recognized in 2203 inside this entry.
  JournalEntrySpec buildDepositDeliveryRecognitionEntry({
    required String branchId,
    required int deliveredGoodsNetPiasters,
    required int deliveredCostPiasters,
    required int commissionPiasters,
    required int deliveryFeePiasters,
    String? plumberId,
    String? driverId,
    bool isDeliveryPending = false,
    int? depositAppliedPiasters,
    int accountsReceivablePiasters = 0,
    String? customerId,
  }) {
    final recognizedDeliveryFee = isDeliveryPending ? 0 : deliveryFeePiasters;
    final customerDepositCredit = deliveredGoodsNetPiasters +
        commissionPiasters +
        recognizedDeliveryFee;
    final appliedDeposit = depositAppliedPiasters == null
        ? customerDepositCredit
        : depositAppliedPiasters < 0
            ? 0
            : (depositAppliedPiasters > customerDepositCredit
                ? customerDepositCredit
                : depositAppliedPiasters);
    final ar = accountsReceivablePiasters > 0
        ? accountsReceivablePiasters
        : (customerDepositCredit - appliedDeposit > 0
            ? customerDepositCredit - appliedDeposit
            : 0);
    final lines = <JournalLineSpec>[
      if (appliedDeposit > 0)
        JournalLineSpec(
          accountCode: AccountCodes.customerDeposits,
          branchId: branchId,
          debitPiasters: appliedDeposit,
        ),
      if (ar > 0)
        JournalLineSpec(
          accountCode: AccountCodes.accountsReceivable,
          branchId: branchId,
          debitPiasters: ar,
          partyId: customerId,
          partyType: customerId == null ? null : 'customer',
        ),
      if (deliveredGoodsNetPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.salesRevenue,
          branchId: branchId,
          creditPiasters: deliveredGoodsNetPiasters,
        ),
      if (commissionPiasters > 0)
        JournalLineSpec(
          accountCode: AccountCodes.plumberPayable,
          branchId: branchId,
          creditPiasters: commissionPiasters,
          partyId: plumberId,
        ),
      if (recognizedDeliveryFee > 0)
        JournalLineSpec(
          accountCode: AccountCodes.deliveryPayable,
          branchId: branchId,
          creditPiasters: recognizedDeliveryFee,
          partyId: driverId,
          partyType: 'driver',
        ),
      if (deliveredCostPiasters > 0) ...<JournalLineSpec>[
        JournalLineSpec(
          accountCode: AccountCodes.cogs,
          branchId: branchId,
          debitPiasters: deliveredCostPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.inventory,
          branchId: branchId,
          creditPiasters: deliveredCostPiasters,
        ),
      ],
    ];
    return JournalEntrySpec(
      description: 'تسليم بضاعة عربون',
      lines: lines,
    );
  }

  /// Round 3 #9 & Round 4 #4: Explicit reversal template for standalone deposit deliveries.
  /// Blocks reversing automatic deliveries of immediate `standard` sales (reverse invoice instead),
  /// and posts the exact mirror (`debit <-> credit`) of the original delivery entry.
  /// Supports either an already-built [originalDeliveryEntry] + [saleType], or amount inputs
  /// (builds the original deposit delivery recognition entry then mirrors it).
  JournalEntrySpec buildDeliveryReversal({
    String? saleType,
    JournalEntrySpec? originalDeliveryEntry,
    String? branchId,
    int deliveredGoodsNetPiasters = 0,
    int deliveredCostPiasters = 0,
    int commissionPiasters = 0,
    int deliveryFeePiasters = 0,
    String? plumberId,
  }) {
    if (saleType != null && saleType != 'deposit_reservation') {
      throw StateError(
        'Cannot reverse the automatic delivery of an immediate $saleType sale; reverse the sales_invoice instead.',
      );
    }
    final JournalEntrySpec original;
    if (originalDeliveryEntry != null) {
      original = originalDeliveryEntry;
    } else {
      if (branchId == null) {
        throw ArgumentError(
          'buildDeliveryReversal requires originalDeliveryEntry or branchId.',
        );
      }
      original = buildDepositDeliveryRecognitionEntry(
        branchId: branchId,
        deliveredGoodsNetPiasters: deliveredGoodsNetPiasters,
        deliveredCostPiasters: deliveredCostPiasters,
        commissionPiasters: commissionPiasters,
        deliveryFeePiasters: deliveryFeePiasters,
        plumberId: plumberId,
      );
    }
    return buildDocumentReversal(
      original: original,
      reversalDescription: 'عكس مستند تسليم عربون وإعادة الكمية للحجز',
    );
  }

  /// Round 3 #12: Opening customer balance entry; a negative signed balance means the
  /// store owes the customer (credit balance -> Cr 1201 / Dr 3101).
  JournalEntrySpec buildOpeningCustomerBalanceEntry({
    required String branchId,
    required int signedBalancePiasters,
  }) {
    if (signedBalancePiasters == 0) {
      throw ArgumentError('Opening customer balance must be non-zero.');
    }
    if (signedBalancePiasters > 0) {
      return JournalEntrySpec(
        description: 'رصيد افتتاحي مدين على عميل',
        lines: [
          JournalLineSpec(
            accountCode: AccountCodes.accountsReceivable,
            branchId: branchId,
            debitPiasters: signedBalancePiasters,
          ),
          JournalLineSpec(
            accountCode: AccountCodes.openingEquity,
            branchId: branchId,
            creditPiasters: signedBalancePiasters,
          ),
        ],
      );
    }
    final creditBalance = -signedBalancePiasters;
    return JournalEntrySpec(
      description: 'رصيد افتتاحي دائن لعميل',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.openingEquity,
          branchId: branchId,
          debitPiasters: creditBalance,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.accountsReceivable,
          branchId: branchId,
          creditPiasters: creditBalance,
        ),
      ],
    );
  }

  /// Round 3 #12: Plumber commission stored as integer piasters (fixed) or basis points
  /// (percentage of net goods subtotal, rounded half-up to piasters).
  int computePlumberCommission({
    required String commissionType,
    required int netGoodsSubtotalPiasters,
    int fixedPiasters = 0,
    int percentBasisPoints = 0,
  }) {
    switch (commissionType) {
      case 'none':
        return 0;
      case 'fixed':
        if (fixedPiasters < 0) {
          throw ArgumentError('Fixed commission cannot be negative.');
        }
        return fixedPiasters;
      case 'percent':
        if (percentBasisPoints < 0 || percentBasisPoints > 10000) {
          throw ArgumentError('Commission basis points must be between 0 and 10000.');
        }
        return ((netGoodsSubtotalPiasters * percentBasisPoints) + 5000) ~/ 10000;
      default:
        throw ArgumentError('Invalid commission type "$commissionType".');
    }
  }

  /// Item 14: Conflicting offline return where cash already physically left the drawer.
  JournalEntrySpec buildConflictingReturnCashSuspense({
    required String branchId,
    required int cashPaidOutPiasters,
  }) {
    return JournalEntrySpec(
      description: 'معلق نقدية مرتجع متعارض لحين مراجعة المالك',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.returnConflictSuspense,
          branchId: branchId,
          debitPiasters: cashPaidOutPiasters,
        ),
        JournalLineSpec(
          accountCode: AccountCodes.cashPhysical,
          branchId: branchId,
          creditPiasters: cashPaidOutPiasters,
        ),
      ],
    );
  }

  /// Item 10: Deposit partial delivery recognition & cancellation (Refund vs Debt cases).
  DepositCancelAfterPartialDeliveryResult cancelDepositAfterPartialDelivery({
    required String branchId,
    required int totalPaidDepositPiasters,
    required int deliveredGoodsNetPiasters,
    required int totalOrderGoodsNetPiasters,
    required int totalOrderPlumberCommissionPiasters,
    required bool didPlumberInstallDeliveredGoods,
    KeptCommissionBearer keptCommissionBearer =
        KeptCommissionBearer.customerDeduction,
    String? keptCommissionReason,
    required bool isDeliveryDone,
    required int deliveryFeePiasters,
    required int remainingDepositLiabilityOnBooksPiasters,
    required int existingArOnBooksPiasters,
    required List<int> reservedQtyUndeliveredThousandths,
    String refundPaymentMethod = 'cash',
  }) {
    final refundAccountCode = refundPaymentMethod == 'cash'
        ? AccountCodes.cashPhysical
        : AccountCodes.cashElectronic;
    if (didPlumberInstallDeliveredGoods &&
        totalOrderPlumberCommissionPiasters > 0 &&
        (keptCommissionReason == null || keptCommissionReason.trim().isEmpty)) {
      throw ArgumentError(
        'Reason is required when plumber keeps delivered commission on cancellation.',
      );
    }

    final proportionalDeliveredComm = totalOrderGoodsNetPiasters == 0
        ? 0
        : ((totalOrderPlumberCommissionPiasters * deliveredGoodsNetPiasters) +
                (totalOrderGoodsNetPiasters ~/ 2)) ~/
            totalOrderGoodsNetPiasters;

    final int keptComm;
    final int reversedComm;
    final int storeAbsorbedComm;
    if (didPlumberInstallDeliveredGoods) {
      keptComm = proportionalDeliveredComm;
      reversedComm = 0;
      storeAbsorbedComm = keptCommissionBearer == KeptCommissionBearer.storeExpense
          ? proportionalDeliveredComm
          : 0;
    } else {
      keptComm = 0;
      reversedComm = proportionalDeliveredComm;
      storeAbsorbedComm = 0;
    }

    final countedDeliveryFee = isDeliveryDone ? deliveryFeePiasters : 0;
    final customerChargeableComm =
        didPlumberInstallDeliveredGoods &&
                keptCommissionBearer == KeptCommissionBearer.customerDeduction
            ? proportionalDeliveredComm
            : 0;
    final earnedTotal =
        deliveredGoodsNetPiasters + countedDeliveryFee + customerChargeableComm;

    final netDiff = totalPaidDepositPiasters - earnedTotal;
    final cashRefund = netDiff >= 0 ? netDiff : 0;
    final remainingCustomerDebt = netDiff < 0 ? -netDiff : 0;

    final lines = <JournalLineSpec>[];
    // Round 5 C1: when the store bears the kept commission (`6105`), post first
    // Dr 6105 / Cr 2201 for the absorbed commission, then clear the remaining
    // customer deposit (including that absorbed amount) with Dr 2201 / Cr cash
    // (or AR). This keeps the entry balanced and ends 2201 = 0 (Example C:
    // Dr 6105: 44 / Cr 2201: 44, then Dr 2201: 260 / Cr 1101: 260).
    if (storeAbsorbedComm > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.absorbedPlumberCommission,
        branchId: branchId,
        debitPiasters: storeAbsorbedComm,
      ));
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.customerDeposits,
        branchId: branchId,
        creditPiasters: storeAbsorbedComm,
      ));
    }
    final depositDebit = remainingDepositLiabilityOnBooksPiasters +
        storeAbsorbedComm;
    if (depositDebit > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.customerDeposits,
        branchId: branchId,
        debitPiasters: depositDebit,
      ));
    }
    if (reversedComm > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.plumberPayable,
        branchId: branchId,
        debitPiasters: reversedComm,
      ));
    }

    // Balance against AR adjustment and/or cash refund.
    final arDelta = remainingCustomerDebt - existingArOnBooksPiasters;
    if (arDelta > 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.accountsReceivable,
        branchId: branchId,
        debitPiasters: arDelta,
      ));
    } else if (arDelta < 0) {
      lines.add(JournalLineSpec(
        accountCode: AccountCodes.accountsReceivable,
        branchId: branchId,
        creditPiasters: -arDelta,
      ));
    }
    if (cashRefund > 0) {
      lines.add(JournalLineSpec(
        accountCode: refundAccountCode,
        branchId: branchId,
        creditPiasters: cashRefund,
      ));
    }

    return DepositCancelAfterPartialDeliveryResult(
      cancellationEntry: lines.isEmpty
          ? null
          : JournalEntrySpec(
              description: 'إلغاء حجز عربون بعد تسليم جزئي',
              lines: lines,
            ),
      cashRefundPiasters: cashRefund,
      customerDebtPiasters: remainingCustomerDebt,
      deliveredCommissionKeptPiasters: keptComm,
      deliveredCommissionReversedPiasters: reversedComm,
      releasedReservedQuantities: reservedQtyUndeliveredThousandths,
    );
  }

  /// Item 12: Allocates purchase invoice discount proportionally across lines before WAC/returns.
  List<PurchaseDiscountAllocatedLine> allocatePurchaseDiscount({
    required int invoiceDiscountPiasters,
    required List<PurchaseLineCostInput> lines,
  }) {
    final grossTotals = lines
        .map((l) => roundHalfUpThousandths(l.qtyThousandths, l.grossUnitCostPiasters))
        .toList();
    final grossSum = grossTotals.fold<int>(0, (s, v) => s + v);
    if (grossSum <= 0 || invoiceDiscountPiasters < 0 || invoiceDiscountPiasters > grossSum) {
      throw ArgumentError('Invalid purchase gross sum or invoice discount.');
    }

    final discounts = <int>[];
    var allocated = 0;
    var largestIdx = 0;
    for (var i = 0; i < lines.length; i++) {
      if (grossTotals[i] > grossTotals[largestIdx]) {
        largestIdx = i;
      }
      final d = (invoiceDiscountPiasters * grossTotals[i]) ~/ grossSum;
      discounts.add(d);
      allocated += d;
    }
    discounts[largestIdx] += invoiceDiscountPiasters - allocated;

    return [
      for (var i = 0; i < lines.length; i++)
        PurchaseDiscountAllocatedLine(
          productId: lines[i].productId,
          netLineTotalPiasters: grossTotals[i] - discounts[i],
          netUnitCostPiasters:
              (((grossTotals[i] - discounts[i]) * 1000) + (lines[i].qtyThousandths ~/ 2)) ~/
                  lines[i].qtyThousandths,
        ),
    ];
  }

  // ---------------------------------------------------------------------------
  // Treasury documents (§2.7): expenses, owner cash-outs, payouts, variances.
  // ---------------------------------------------------------------------------

  static void _requirePositiveAmount(int amount, String label) {
    if (amount <= 0) {
      throw ArgumentError('$label requires a positive amount.');
    }
  }

  /// Operating expense: `Dr 61xx / Cr 1101 or 1102`.
  JournalEntrySpec buildExpenseEntry({
    required String branchId,
    required String expenseAccountCode,
    required int amountPiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
    String? categoryId,
  }) {
    _requirePositiveAmount(amountPiasters, 'Expense');
    if (!expenseAccountCode.startsWith('61') &&
        expenseAccountCode != AccountCodes.shiftOverShort) {
      throw ArgumentError('Expense must post to a 61xx account.');
    }
    return JournalEntrySpec(
      description: 'مصروف تشغيلي',
      lines: [
        JournalLineSpec(
          accountCode: expenseAccountCode,
          branchId: branchId,
          debitPiasters: amountPiasters,
        ),
        JournalLineSpec(
          accountCode: cashAccountCode,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Owner drawing: `Dr 3201 / Cr 1101 or 1102` (never an operating expense).
  JournalEntrySpec buildOwnerWithdrawalEntry({
    required String branchId,
    required int amountPiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
    String? ownerId,
  }) {
    _requirePositiveAmount(amountPiasters, 'Owner withdrawal');
    return JournalEntrySpec(
      description: 'مسحوبات مالك',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.ownerWithdrawals,
          branchId: branchId,
          debitPiasters: amountPiasters,
        ),
        JournalLineSpec(
          accountCode: cashAccountCode,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Shop repays the owner from the drawer:
  /// `Dr 3102 / Cr 1101 or 1102` (separate from 3201).
  JournalEntrySpec buildOwnerReimbursementEntry({
    required String branchId,
    required int amountPiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
    String? ownerId,
  }) {
    _requirePositiveAmount(amountPiasters, 'Owner reimbursement');
    return JournalEntrySpec(
      description: 'رد مبالغ للمالك من الخزينة',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.ownerCurrentAccount,
          branchId: branchId,
          debitPiasters: amountPiasters,
        ),
        JournalLineSpec(
          accountCode: cashAccountCode,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Plumber commission payout: `Dr 2202 / Cr 1101 or 1102`.
  JournalEntrySpec buildPlumberPayoutEntry({
    required String branchId,
    required String plumberId,
    required int amountPiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
  }) {
    _requirePositiveAmount(amountPiasters, 'Plumber payout');
    return JournalEntrySpec(
      description: 'صرف مستحقات سباك',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.plumberPayable,
          branchId: branchId,
          debitPiasters: amountPiasters,
          partyType: 'plumber',
          partyId: plumberId,
        ),
        JournalLineSpec(
          accountCode: cashAccountCode,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Driver delivery-fee payout: `Dr 2203 / Cr 1101 or 1102`.
  JournalEntrySpec buildDriverPayoutEntry({
    required String branchId,
    required String driverId,
    required int amountPiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
  }) {
    _requirePositiveAmount(amountPiasters, 'Driver payout');
    return JournalEntrySpec(
      description: 'صرف أجرة نقل لسائق',
      lines: [
        JournalLineSpec(
          accountCode: AccountCodes.deliveryPayable,
          branchId: branchId,
          debitPiasters: amountPiasters,
          partyType: 'driver',
          partyId: driverId,
        ),
        JournalLineSpec(
          accountCode: cashAccountCode,
          branchId: branchId,
          creditPiasters: amountPiasters,
        ),
      ],
    );
  }

  /// Shift close physical cash variance (`counted - expected`).
  ///
  /// Shortage (`difference < 0`): `Dr 6201 / Cr 1101`.
  /// Overage (`difference > 0`): `Dr 1101 / Cr 6201`.
  JournalEntrySpec buildShiftVarianceEntry({
    required String branchId,
    required int differencePiasters,
    String cashAccountCode = AccountCodes.cashPhysical,
  }) {
    if (differencePiasters == 0) {
      throw ArgumentError('Shift variance requires a non-zero difference.');
    }
    final amount = differencePiasters.abs();
    final shortage = differencePiasters < 0;
    return JournalEntrySpec(
      description: shortage
          ? 'عجز جرد الصندوق عند إغلاق الوردية'
          : 'زيادة جرد الصندوق عند إغلاق الوردية',
      lines: [
        if (shortage) ...[
          JournalLineSpec(
            accountCode: AccountCodes.shiftOverShort,
            branchId: branchId,
            debitPiasters: amount,
          ),
          JournalLineSpec(
            accountCode: cashAccountCode,
            branchId: branchId,
            creditPiasters: amount,
          ),
        ] else ...[
          JournalLineSpec(
            accountCode: cashAccountCode,
            branchId: branchId,
            debitPiasters: amount,
          ),
          JournalLineSpec(
            accountCode: AccountCodes.shiftOverShort,
            branchId: branchId,
            creditPiasters: amount,
          ),
        ],
      ],
    );
  }
}

class DepositCancelAfterPartialDeliveryResult {
  final JournalEntrySpec? cancellationEntry;
  final int cashRefundPiasters;
  final int customerDebtPiasters;
  final int deliveredCommissionKeptPiasters;
  final int deliveredCommissionReversedPiasters;
  final List<int> releasedReservedQuantities;

  const DepositCancelAfterPartialDeliveryResult({
    required this.cancellationEntry,
    required this.cashRefundPiasters,
    required this.customerDebtPiasters,
    required this.deliveredCommissionKeptPiasters,
    required this.deliveredCommissionReversedPiasters,
    required this.releasedReservedQuantities,
  });
}

class PurchaseLineCostInput {
  final String productId;
  final int qtyThousandths;
  final int grossUnitCostPiasters;

  const PurchaseLineCostInput({
    required this.productId,
    required this.qtyThousandths,
    required this.grossUnitCostPiasters,
  });
}

class PurchaseDiscountAllocatedLine {
  final String productId;
  final int netLineTotalPiasters;
  final int netUnitCostPiasters;

  const PurchaseDiscountAllocatedLine({
    required this.productId,
    required this.netLineTotalPiasters,
    required this.netUnitCostPiasters,
  });
}
