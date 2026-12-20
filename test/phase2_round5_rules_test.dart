import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/domain/phase2_round5_rules.dart';
import 'package:shop_manager/domain/phase2_rules.dart';

void main() {
  const engine = AccountingJournalEngine();

  group('C1: Examples A/B/C end with 2201 = 0 after cancellation', () {
    test('Example A (refund 216) ends 2201 = 0 and balanced', () {
      final deposit = JournalEntrySpec(
        description: 'deposit A',
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 70000),
          JournalLineSpec(accountCode: AccountCodes.customerDeposits, branchId: 'B1', creditPiasters: 70000),
        ],
      );
      final delivery1 = JournalEntrySpec(
        description: 'delivery 1 A',
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.customerDeposits, branchId: 'B1', debitPiasters: 48400),
          JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 44000),
          JournalLineSpec(accountCode: AccountCodes.plumberPayable, branchId: 'B1', creditPiasters: 4400),
        ],
      );
      final cancel = engine.cancelDepositAfterPartialDelivery(
        branchId: 'B1',
        totalPaidDepositPiasters: 70000,
        deliveredGoodsNetPiasters: 44000,
        totalOrderGoodsNetPiasters: 110000,
        totalOrderPlumberCommissionPiasters: 11000,
        didPlumberInstallDeliveredGoods: true,
        keptCommissionBearer: KeptCommissionBearer.customerDeduction,
        keptCommissionReason: 'السباك ركب البضاعة',
        isDeliveryDone: false,
        deliveryFeePiasters: 5000,
        remainingDepositLiabilityOnBooksPiasters: 21600,
        existingArOnBooksPiasters: 0,
        reservedQtyUndeliveredThousandths: const [6000],
      );
      expect(cancel.cashRefundPiasters, 21600);
      expect(cancel.cancellationEntry!.isBalanced, isTrue);
      final entries = [deposit, delivery1, cancel.cancellationEntry!];
      expect(levelBalance(entries), 0);
      expect(ledgerCreditBalance(entries, AccountCodes.customerDeposits), 0);
    });

    test('Example B (debt 234) ends 2201 = 0 and balanced', () {
      final deposit = JournalEntrySpec(
        description: 'deposit B',
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 30000),
          JournalLineSpec(accountCode: AccountCodes.customerDeposits, branchId: 'B1', creditPiasters: 30000),
        ],
      );
      final delivery1 = JournalEntrySpec(
        description: 'delivery 1 B',
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.customerDeposits, branchId: 'B1', debitPiasters: 30000),
          JournalLineSpec(accountCode: AccountCodes.accountsReceivable, branchId: 'B1', debitPiasters: 23400),
          JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 44000),
          JournalLineSpec(accountCode: AccountCodes.deliveryPayable, branchId: 'B1', creditPiasters: 5000),
          JournalLineSpec(accountCode: AccountCodes.plumberPayable, branchId: 'B1', creditPiasters: 4400),
        ],
      );
      final cancel = engine.cancelDepositAfterPartialDelivery(
        branchId: 'B1',
        totalPaidDepositPiasters: 30000,
        deliveredGoodsNetPiasters: 44000,
        totalOrderGoodsNetPiasters: 110000,
        totalOrderPlumberCommissionPiasters: 11000,
        didPlumberInstallDeliveredGoods: true,
        keptCommissionBearer: KeptCommissionBearer.customerDeduction,
        keptCommissionReason: 'السباك ركب البضاعة',
        isDeliveryDone: true,
        deliveryFeePiasters: 5000,
        remainingDepositLiabilityOnBooksPiasters: 0,
        existingArOnBooksPiasters: 23400,
        reservedQtyUndeliveredThousandths: const [6000],
      );
      expect(cancel.cashRefundPiasters, 0);
      expect(cancel.customerDebtPiasters, 23400);
      expect(cancel.cancellationEntry, isNull);
      final entries = [deposit, delivery1];
      expect(ledgerCreditBalance(entries, AccountCodes.customerDeposits), 0);
      expect(delivery1.isBalanced, isTrue);
    });

    test('Example C (store bears 6105): 2201=216 after delivery, Dr 6105 44 / Cr 2201 44 then Dr 2201 260 / Cr 1101 260 -> 2201=0', () {
      final deposit = JournalEntrySpec(
        description: 'deposit C',
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 70000),
          JournalLineSpec(accountCode: AccountCodes.customerDeposits, branchId: 'B1', creditPiasters: 70000),
        ],
      );
      final delivery1 = JournalEntrySpec(
        description: 'delivery 1 C',
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.customerDeposits, branchId: 'B1', debitPiasters: 48400),
          JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 44000),
          JournalLineSpec(accountCode: AccountCodes.plumberPayable, branchId: 'B1', creditPiasters: 4400),
        ],
      );
      expect(
        ledgerCreditBalance([deposit, delivery1], AccountCodes.customerDeposits),
        21600,
      );
      final cancel = engine.cancelDepositAfterPartialDelivery(
        branchId: 'B1',
        totalPaidDepositPiasters: 70000,
        deliveredGoodsNetPiasters: 44000,
        totalOrderGoodsNetPiasters: 110000,
        totalOrderPlumberCommissionPiasters: 11000,
        didPlumberInstallDeliveredGoods: true,
        keptCommissionBearer: KeptCommissionBearer.storeExpense,
        keptCommissionReason: 'المتجر يتحمل العمولة',
        isDeliveryDone: false,
        deliveryFeePiasters: 5000,
        remainingDepositLiabilityOnBooksPiasters: 21600,
        existingArOnBooksPiasters: 0,
        reservedQtyUndeliveredThousandths: const [6000],
      );
      expect(cancel.cashRefundPiasters, 26000);
      final entry = cancel.cancellationEntry!;
      expect(entry.isBalanced, isTrue);
      expect(
        entry.lines.where((l) => l.accountCode == AccountCodes.absorbedPlumberCommission).single.debitPiasters,
        4400,
      );
      expect(
        entry.lines.where((l) => l.accountCode == AccountCodes.customerDeposits && l.creditPiasters > 0).single.creditPiasters,
        4400,
      );
      expect(
        entry.lines.where((l) => l.accountCode == AccountCodes.customerDeposits && l.debitPiasters > 0).single.debitPiasters,
        26000,
      );
      expect(
        entry.lines.where((l) => l.accountCode == AccountCodes.cashPhysical).single.creditPiasters,
        26000,
      );
      final entries = [deposit, delivery1, entry];
      expect(ledgerCreditBalance(entries, AccountCodes.customerDeposits), 0);
    });
  });

  group('C2/C3/C4: opaque employee projection, DPAPI file, child scope', () {
    test('C2: employee cashbox projection has one combined opaque column; owner_reimbursement movements excluded', () {
      final shift = CashboxShiftRecord(
        id: 's1',
        clientTxUuid: 'tx1',
        branchId: 'B1',
        openedBy: 'owner',
        openedAt: DateTime.utc(2026, 12, 20),
        openingCashPiasters: 100000,
        status: ShiftStatus.open,
        ownerCashoutTotalPiasters: 20000,
        ownerReimbursementTotalPiasters: 5000,
      );
      final projection = projectCashboxShiftForEmployee(
        shift,
        nonConfidentialNetFlowPiasters: 30000,
      );
      expect(projection.ownerCashoutTotalPiasters, 25000);
      expect(projection.expectedCashPiasters, 105000);
      const moves = [
        CashMovementSyncRow(id: 'm1', sourceType: 'sale', amountPiasters: 10000),
        CashMovementSyncRow(id: 'm2', sourceType: 'owner_withdrawal', amountPiasters: 2000),
        CashMovementSyncRow(id: 'm3', sourceType: 'salary_expense', amountPiasters: 3000),
        CashMovementSyncRow(id: 'm4', sourceType: 'owner_reimbursement', amountPiasters: 5000),
      ];
      expect(
        filterCashMovementsForRole(rows: moves, scope: SyncRoleScope.employee).map((m) => m.id).toList(),
        ['m1'],
      );
      expect(filterCashMovementsForRole(rows: moves, scope: SyncRoleScope.owner).length, 4);
    });

    test('C3: deleting the protected key blob file blocks DB open; recovery path uses Owner backup', () {
      expect(LocalDbKeyPolicy.blobStoredInsideEncryptedDb, isFalse);
      expect(LocalDbKeyPolicy.storageField, isNot(contains('local_security_state.')));
      expect(LocalDbKeyPolicy.storageField, contains('local_db_key_dpapi_blob'));
      expect(LocalDbKeyPolicy.clockAndSessionFieldsKeptInEncryptedDb, contains('last_online_verified_at'));
      final deleted = evaluateLocalDbOpen(const LocalDbKeyFileState(
        blobFileExists: false,
        blobDecryptsForCurrentUser: false,
        backupAvailable: true,
        backupPassphraseValid: true,
      ));
      expect(deleted.canOpenEncryptedDatabase, isFalse);
      expect(deleted.outcome, LocalDbOpenOutcome.blockedMissingKeyBlob);
      expect(deleted.mustRestoreFromOwnerBackup, isTrue);
      expect(deleted.recoveryStep, contains('recovery_passphrase'));
      final ok = evaluateLocalDbOpen(const LocalDbKeyFileState(
        blobFileExists: true,
        blobDecryptsForCurrentUser: true,
      ));
      expect(ok.canOpenEncryptedDatabase, isTrue);
    });

    test('C4: all pull-scope child tables audited for parent scope, no cost columns', () {
      expect(round5ChildTablesAuditedForParentScope, containsAll([
        'sales_invoice_items',
        'sales_invoice_services',
        'delivery_items',
        'sales_return_items',
        'payment_allocations',
        'set_conversion_items',
        'quotation_items',
        'quotation_services',
      ]));
      expect(round5ChildTablesWithoutCostColumns, round5ChildTablesAuditedForParentScope);
      expect(
        employeeReadsBothBranchChildRows(employeeBranchId: 'B1', parentBranchId: 'B2'),
        isTrue,
      );
    });
  });

  group('C5: sales_invoice_adjustments and remaining formula', () {
    test('C5/D7: adjustments are memos; Example A revenue 440 and remaining formula', () {
      final adjustment = SalesInvoiceAdjustment(
        id: 'adj1',
        invoiceId: 'invA',
        deliveryId: 'delA1',
        adjustmentType: InvoiceAdjustmentType.goodsReprice,
        amountPiasters: -66000,
        createdAt: DateTime.utc(2026, 12, 20),
      );
      // Example A: order total 1,100 EGP, delivery-time value 440 EGP -> memo -660 EGP.
      final remaining = deriveInvoiceRemainingWithAdjustments(
        orderTotalPiasters: 110000,
        adjustments: [adjustment],
        paymentAllocationsPiasters: 0,
        debtReducedByReturnsPiasters: 0,
      );
      expect(remaining, 44000); // delivered revenue recognized is 440 EGP only
      expect(invoiceAdjustmentTypeDbValue(InvoiceAdjustmentType.goodsReprice), 'goods_reprice');
      // No journal-entry helper exists for adjustments: they are memo rows only.
      expect(adjustment.amountPiasters, -66000);
    });
  });

  group('C6: delivery-lot returns use delivery_items.net_line_total_piasters', () {
    test('4 units at 110 + 6 units at 120, return 5 -> most recent lot first = 600 EGP', () {
      final lots = [
        DeliveryLot(
          deliveryItemId: 'lot-old',
          deliveredAt: DateTime.utc(2026, 11, 1),
          qtyThousandths: 4000,
          netLineTotalPiasters: 44000,
        ),
        DeliveryLot(
          deliveryItemId: 'lot-new',
          deliveredAt: DateTime.utc(2026, 12, 1),
          qtyThousandths: 6000,
          netLineTotalPiasters: 72000,
        ),
      ];
      final first = allocateReturnAcrossDeliveryLots(lots: lots, returnQtyThousandths: 5000);
      expect(first.length, 1);
      expect(first.single.deliveryItemId, 'lot-new');
      expect(first.single.qtyThousandths, 5000);
      expect(first.single.refundPiasters, 60000);
      final rest = allocateReturnAcrossDeliveryLots(lots: lots, returnQtyThousandths: 5000 + 5000);
      final total = rest.fold<int>(0, (sum, a) => sum + a.refundPiasters);
      expect(total, 44000 + 72000);

      // Employee chooses the older lot first (customer says item came from first delivery).
      final chosen = allocateReturnAcrossDeliveryLots(
        lots: lots,
        returnQtyThousandths: 5000,
        selectedDeliveryItemIdOrder: const ['lot-old', 'lot-new'],
      );
      expect(chosen.map((a) => a.deliveryItemId).toList(), ['lot-old', 'lot-new']);
      expect(chosen.map((a) => a.refundPiasters).toList(), [44000, 12000]); // 4/4 of 440 + 1/6 of 720
      expect(chosen.fold<int>(0, (s, a) => s + a.refundPiasters), 56000);
    });
  });

  group('C7/C8: drivers party_type and per-delivery transport completion', () {
    test('C7: drivers directory, employee create, 2203 lines party_type=driver', () {
      const driver = DriverDirectoryRecord(id: 'drv1', name: 'Ali', phone: '010');
      expect(driver.isActive, isTrue);
      expect(roleCanCreateDriver(role: 'employee'), isTrue);
      final payout = buildDriverPayoutEntry(branchId: 'B1', driverId: 'drv1', amountPiasters: 5000);
      expect(payout.isBalanced, isTrue);
      final line = payout.lines.singleWhere((l) => l.accountCode == AccountCodes.deliveryPayable);
      expect(line.partyType, 'driver');
      expect(line.partyId, 'drv1');
    });

    test('C8: two delivery rows one done one pending, derived status pending, then return refunds only pending row', () {
      final rows = [
        const ServiceTransportRow(
          id: 'svc1',
          invoiceId: 'inv1',
          serviceType: 'delivery',
          driverId: 'drv1',
          amountPiasters: 5000,
          transportStatus: ServiceTransportStatus.pending,
        ),
        const ServiceTransportRow(
          id: 'svc2',
          invoiceId: 'inv1',
          serviceType: 'delivery',
          driverId: 'drv2',
          amountPiasters: 7000,
          transportStatus: ServiceTransportStatus.pending,
        ),
      ];
      expect(deriveInvoiceTransportStatus(rows), ServiceTransportStatus.pending);
      // C8 (confirmed): every employee may mark a delivery row done; action is
      // logged in the Owner daily report (audit/event). The flag is not a gate.
      final synced = syncTransportDoneForService(
        rows: rows,
        branchId: 'B1',
        serviceId: 'svc1',
        role: 'employee',
        canMarkTransportDoneFlag: false,
        nowUtc: DateTime.utc(2026, 12, 20),
      );
      expect(synced.entry.isBalanced, isTrue);
      expect(
        synced.entry.lines.singleWhere((l) => l.accountCode == AccountCodes.deliveryFeesHeld).debitPiasters,
        5000,
      );
      final recognized = synced.entry.lines.singleWhere((l) => l.accountCode == AccountCodes.deliveryPayable);
      expect(recognized.creditPiasters, 5000);
      expect(recognized.partyType, 'driver');
      expect(recognized.partyId, 'drv1');
      expect(synced.derivedInvoiceStatus, ServiceTransportStatus.pending);

      final returned = planReturnOfDeliveryServices(rows: synced.updatedRows, branchId: 'B1');
      expect(returned.refundedPendingPiasters, 7000);
      expect(returned.nonRefundedDonePiasters, 5000);
      expect(returned.refundEntry!.isBalanced, isTrue);
      expect(
        returned.refundEntry!.lines.singleWhere((l) => l.accountCode == AccountCodes.deliveryFeesHeld).debitPiasters,
        7000,
      );
      expect(returned.derivedInvoiceStatus, ServiceTransportStatus.pending);

      final second = syncTransportDoneForService(
        rows: synced.updatedRows,
        branchId: 'B1',
        serviceId: 'svc2',
        role: 'owner',
        canMarkTransportDoneFlag: false,
      );
      expect(second.derivedInvoiceStatus, ServiceTransportStatus.done);

      // Round 6 D6: on a deposit invoice the pending fee stayed in 2201, so
      // transport completion debits 2201 (never 2204) and a return refunds 2201.
      final depositSynced = syncTransportDoneForService(
        rows: rows,
        branchId: 'B1',
        serviceId: 'svc1',
        role: 'employee',
        saleType: 'deposit_reservation',
        nowUtc: DateTime.utc(2026, 12, 20),
      );
      expect(
        depositSynced.entry.lines.singleWhere((l) => l.accountCode == AccountCodes.customerDeposits).debitPiasters,
        5000,
      );
      expect(
        depositSynced.entry.lines.any((l) => l.accountCode == AccountCodes.deliveryFeesHeld),
        isFalse,
      );
      final depositReturn = planReturnOfDeliveryServices(
        rows: depositSynced.updatedRows,
        branchId: 'B1',
        saleType: 'deposit_reservation',
      );
      expect(
        depositReturn.refundEntry!.lines.singleWhere((l) => l.accountCode == AccountCodes.customerDeposits).debitPiasters,
        7000,
      );
    });
  });

  group('C9: carried effective discount percent (fixed discount does not disappear)', () {
    test('line 10 x 100 with fixed discount 50 = 5%; repriced to 110 -> net 1,045', () {
      final bps = effectiveDiscountBasisPoints(discountPiasters: 5000, grossPiasters: 100000);
      expect(bps, 500);
      final repriced = applyCarriedEffectiveDiscount(
        orderGrossPiasters: 100000,
        orderFixedDiscountPiasters: 5000,
        repricedGrossPiasters: 110000,
      );
      expect(repriced.effectiveDiscountBasisPoints, 500);
      expect(repriced.repricedDiscountPiasters, 5500);
      expect(repriced.repricedNetPiasters, 104500);
    });
  });

  group('C10: Set sale component snapshot and single-part return', () {
    test('set sold 6,000, cost 4,200; component prices change; return part uses stored share; sum = set net', () {
      final snapshots = snapshotSetComponentSaleAllocations(
        setLineNetPiasters: 600000,
        setLineCostPiasters: 420000,
        components: const [
          SetComponentSaleInput(componentProductId: 'c1', qtyThousandths: 1000, unitSellingPricePiasters: 300000),
          SetComponentSaleInput(componentProductId: 'c2', qtyThousandths: 1000, unitSellingPricePiasters: 250000),
          SetComponentSaleInput(componentProductId: 'c3', qtyThousandths: 1000, unitSellingPricePiasters: 150000),
        ],
      );
      expect(snapshots.map((s) => s.allocatedSharePiasters).toList(), [257144, 214285, 128571]);
      expect(snapshots.fold<int>(0, (s, a) => s + a.allocatedSharePiasters), 600000);
      expect(snapshots.map((s) => s.allocatedSaleCostPiasters).toList(), [180000, 150000, 90000]);
      expect(snapshots.fold<int>(0, (s, a) => s + a.allocatedSaleCostPiasters), 420000);
      final partReturn = refundSetPartFromStoredSnapshot(
        snapshots: snapshots,
        componentProductId: 'c1',
        quantityThousandths: 1000,
      );
      expect(partReturn.refundPiasters, 257144);
      expect(partReturn.restoredCostPiasters, 180000);
    });
  });

  group('C11: set conversion local deltas, reversal blocks and mirror', () {
    const recipe = [
      SetConversionRecipeLine(componentProductId: 'c1', qtyPerSetThousandths: 1000),
      SetConversionRecipeLine(componentProductId: 'c2', qtyPerSetThousandths: 2000),
    ];
    test('sync_set_conversion writes set -n / components +n deltas or reverse', () {
      final disassembly = buildSetConversionLocalStockDeltas(
        direction: 'disassembly',
        setProductId: 'set1',
        setQtyThousandths: 2000,
        recipe: recipe,
      );
      expect(disassembly.map((d) => '${d.productId}:${d.qtyDeltaThousandths}').toList(), [
        'set1:-2000',
        'c1:2000',
        'c2:4000',
      ]);
      final assembly = buildSetConversionLocalStockDeltas(
        direction: 'assembly',
        setProductId: 'set1',
        setQtyThousandths: 1000,
        recipe: recipe,
      );
      expect(assembly.map((d) => '${d.productId}:${d.qtyDeltaThousandths}').toList(), [
        'set1:1000',
        'c1:-1000',
        'c2:-2000',
      ]);
    });

    test('reversal blocks without override and mirror template balances', () {
      expect(
        evaluateSetConversionReversal(
          originalDirection: 'disassembly',
          setQtyThousandths: 2000,
          setStockQtyThousandths: 0,
          recipe: recipe,
          componentAvailableQtyThousandths: const {'c1': 1000, 'c2': 5000},
        ),
        SetConversionReversalBlock.componentStockInsufficient,
      );
      expect(
        evaluateSetConversionReversal(
          originalDirection: 'assembly',
          setQtyThousandths: 2000,
          setStockQtyThousandths: 1000,
          recipe: recipe,
          componentAvailableQtyThousandths: const {'c1': 9000, 'c2': 9000},
        ),
        SetConversionReversalBlock.setStockInsufficient,
      );
      const original = JournalEntrySpec(
        description: 'disassembly',
        lines: [
          JournalLineSpec(accountCode: AccountCodes.inventory, branchId: 'B1', debitPiasters: 180000),
          JournalLineSpec(accountCode: AccountCodes.inventory, branchId: 'B1', creditPiasters: 180000),
        ],
      );
      final mirror = buildSetConversionReversalEntry(originalEntry: original);
      expect(mirror.isBalanced, isTrue);
      expect(mirror.lines.first.debitPiasters, original.lines.first.creditPiasters);
    });
  });

  group('C12/C13: customer_credit, opening direction, employee statement, partial split', () {
    test('C12: customer_credit never exceeds credit, creates no cashbox movement, default/removable', () {
      final applied = applyCustomerCreditToInvoice(
        availableCreditPiasters: 200000,
        invoiceRemainingPiasters: 500000,
        requestedPiasters: 300000,
      );
      expect(applied.appliedPiasters, 200000);
      expect(applied.remainingCustomerCreditPiasters, 0);
      expect(applied.createsCashboxMovement, isFalse);
      expect(paymentMethodCreatesCashboxMovement(paymentMethodCustomerCredit), isFalse);
      expect(
        salePaymentMethodsForCustomer(customerHasCredit: true).first,
        paymentMethodCustomerCredit,
      );
      expect(
        salePaymentMethodsForCustomer(customerHasCredit: true, customerCreditRemovedOnThisInvoice: true),
        isNot(contains(paymentMethodCustomerCredit)),
      );
    });

    test('C12: opening_balances explicit direction (debit/credit); employee statement summary line', () {
      final debit = buildDirectedCustomerOpeningBalance(
        branchId: 'B1',
        direction: 'debit',
        amountPiasters: 150000,
      );
      expect(debit.entry.isBalanced, isTrue);
      expect(
        debit.entry.lines.singleWhere((l) => l.accountCode == AccountCodes.accountsReceivable).debitPiasters,
        150000,
      );
      final credit = buildDirectedCustomerOpeningBalance(
        branchId: 'B1',
        direction: 'credit',
        amountPiasters: 70000,
      );
      expect(credit.entry.isBalanced, isTrue);
      expect(
        credit.entry.lines.singleWhere((l) => l.accountCode == AccountCodes.accountsReceivable).creditPiasters,
        70000,
      );
      final line = buildEmployeeStatementOpeningLine(openingAmountPiasters: 70000, direction: 'credit');
      expect(line.label, 'رصيد افتتاحي');
      expect(line.amountPiasters, 70000);
      expect(isOwnerOnlyOpeningBalancesTable(), isTrue);
    });

    test('C13: invoice 1,000 goods + 200 services, paid 600 -> goods 500, services 100 (display only)', () {
      final split = splitPartialPaymentGoodsServices(
        goodsTotalPiasters: 100000,
        servicesTotalPiasters: 20000,
        paidPiasters: 60000,
      );
      expect(split.goodsPortionPiasters, 50000);
      expect(split.servicesPortionPiasters, 10000);
      expect(split.goodsPortionPiasters + split.servicesPortionPiasters, 60000);
    });
  });

  group('C14/C15/C17: 2204 held fees, allocation limit, owner return & quotation race', () {
    test('C14/D6: pending fee uses 2204 on a standard sale but stays in 2201 on a deposit', () {
      expect(pendingDeliveryFeeUsesSeparateLiability(), isTrue);
      expect(pendingDeliveryFeeUsesSeparateLiability(saleType: 'deposit_reservation'), isFalse);
      expect(deliveryFeesHeldAccountCode, AccountCodes.deliveryFeesHeld);
      final entry = buildHeldDeliveryFeeCancellationEntry(branchId: 'B1', heldFeePiasters: 5000);
      expect(entry.isBalanced, isTrue);
      expect(entry.lines.any((l) => l.accountCode == AccountCodes.deliveryFeesHeld), isTrue);
      expect(entry.lines.any((l) => l.accountCode == AccountCodes.cashPhysical), isTrue);
    });

    test('C15: allocation sum cannot exceed payment amount; private helper schema list', () {
      expect(
        validateAllocationsWithinPayment(
          paymentAmountPiasters: 500000,
          allocationAmountsPiasters: const [400000, 100000],
        ),
        isTrue,
      );
      expect(
        validateAllocationsWithinPayment(
          paymentAmountPiasters: 500000,
          allocationAmountsPiasters: const [400000, 100001],
        ),
        isFalse,
      );
      expect(isPrivateHelperSchemaName('private'), isTrue);
      expect(helperFunctionsRequiredInPrivateSchema, contains('private.user_has_flag(text)'));
      expect(round5TablesWithUpdatedAtTrigger, contains('sales_invoice_services'));
    });

    test('C17: owner_personal purchase return destination chosen by owner; quotation double-conversion first wins', () {
      final toOwner = buildOwnerPersonalPurchaseReturnEntry(branchId: 'B1', returnedCostPiasters: 250000);
      expect(toOwner.isBalanced, isTrue);
      expect(
        toOwner.lines.singleWhere((l) => l.accountCode == AccountCodes.ownerCurrentAccount).debitPiasters,
        250000,
      );
      expect(toOwner.lines.any((l) => l.accountCode == AccountCodes.cashPhysical), isFalse);

      final toSupplier = buildOwnerPersonalPurchaseReturnEntry(
        branchId: 'B1',
        returnedCostPiasters: 250000,
        destination: OwnerPersonalPurchaseReturnDestination.supplierCredit,
      );
      expect(toSupplier.isBalanced, isTrue);
      expect(
        toSupplier.lines.singleWhere((l) => l.accountCode == AccountCodes.accountsPayable).debitPiasters,
        250000,
      );

      final toTill = buildOwnerPersonalPurchaseReturnEntry(
        branchId: 'B1',
        returnedCostPiasters: 250000,
        destination: OwnerPersonalPurchaseReturnDestination.cashToTill,
      );
      expect(toTill.isBalanced, isTrue);
      expect(toTill.lines.singleWhere((l) => l.accountCode == AccountCodes.cashPhysical).debitPiasters, 250000);

      final first = resolveQuotationConversion(
        quotationId: 'q1',
        existingConvertedInvoiceId: null,
        existingStatus: 'open',
        requestingPcId: 'pc1',
        winningPcId: 'pc1',
      );
      expect(first.allowed, isTrue);
      final second = resolveQuotationConversion(
        quotationId: 'q1',
        existingConvertedInvoiceId: first.convertedInvoiceId,
        existingStatus: 'converted',
        requestingPcId: 'pc2',
        winningPcId: 'pc1',
      );
      expect(second.allowed, isFalse);
      expect(second.conflictType, 'quotation_already_converted');
      expect(second.convertedInvoiceId, first.convertedInvoiceId);
      expect(paymentAllocationsOpeningBalanceHasLocalSqliteFk(), isFalse);
      expect(immutableChildTablesCoveredByParentBump, contains('branch_transfer_items'));
    });
  });
}

int levelBalance(List<JournalEntrySpec> entries) =>
    entries.fold<int>(0, (sum, e) => sum + e.totalDebit - e.totalCredit);
