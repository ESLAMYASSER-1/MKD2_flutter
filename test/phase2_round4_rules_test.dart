import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/domain/phase2_round4_rules.dart';
import 'package:shop_manager/domain/phase2_rules.dart';

void main() {
  group('Round 4 #9: invoice discount allocation', () {
    test('worked numbers: A net 1000, B net 500, invoice discount 150 -> A 100, B 50', () {
      final result = allocateInvoiceDiscountAcrossLines(
        invoiceDiscountPiasters: 150,
        lines: const [
          InvoiceDiscountLineNetInput(lineId: 'A', lineNetPiasters: 1000),
          InvoiceDiscountLineNetInput(lineId: 'B', lineNetPiasters: 500),
        ],
      );
      expect(result.length, 2);
      expect(result[0].lineId, 'A');
      expect(result[0].allocatedInvoiceDiscountPiasters, 100);
      expect(result[0].refundableLineNetPiasters, 900);
      expect(result[1].lineId, 'B');
      expect(result[1].allocatedInvoiceDiscountPiasters, 50);
      expect(result[1].refundableLineNetPiasters, 450);
      expect(
        result.map((l) => l.allocatedInvoiceDiscountPiasters).reduce((a, b) => a + b),
        150,
      );
    });

    test('set line with both line and invoice discount: net 8400, invoice discount 420 -> allocated 420, refundable 7980', () {
      final result = allocateInvoiceDiscountAcrossLines(
        invoiceDiscountPiasters: 420,
        lines: const [
          InvoiceDiscountLineNetInput(lineId: 'set-1', lineNetPiasters: 8400),
        ],
      );
      expect(result[0].allocatedInvoiceDiscountPiasters, 420);
      expect(result[0].refundableLineNetPiasters, 7980);
    });

    test('odd-piaster rounding: nets 100/101/102, discount 100 -> 33/33/34 sum 100', () {
      final result = allocateInvoiceDiscountAcrossLines(
        invoiceDiscountPiasters: 100,
        lines: const [
          InvoiceDiscountLineNetInput(lineId: 'a', lineNetPiasters: 100),
          InvoiceDiscountLineNetInput(lineId: 'b', lineNetPiasters: 101),
          InvoiceDiscountLineNetInput(lineId: 'c', lineNetPiasters: 102),
        ],
      );
      expect(result.map((l) => l.allocatedInvoiceDiscountPiasters).toList(),
          [33, 33, 34]);
      expect(result.map((l) => l.allocatedInvoiceDiscountPiasters).reduce((a, b) => a + b), 100);
    });

    test('rejects discount larger than net subtotal', () {
      expect(
        () => allocateInvoiceDiscountAcrossLines(
          invoiceDiscountPiasters: 100,
          lines: const [
            InvoiceDiscountLineNetInput(lineId: 'A', lineNetPiasters: 50),
          ],
        ),
        throwsArgumentError,
      );
    });
  });

  group('Round 4 #9: return refund proration', () {
    test('line refundable 900, sold 2: return 1 -> 450, next 1 -> 450, sum 900', () {
      expect(lineReturnRefundForIncrement(
        refundableLineNetPiasters: 900,
        soldQtyThousandths: 2000,
        alreadyReturnedQtyThousandths: 0,
        returningQtyThousandths: 1000,
      ), 450);
      expect(lineReturnRefundForIncrement(
        refundableLineNetPiasters: 900,
        soldQtyThousandths: 2000,
        alreadyReturnedQtyThousandths: 1000,
        returningQtyThousandths: 1000,
      ), 450);
    });

    test('line refundable 901, sold 2: return 1 -> 450, next 1 -> 451, sum 901', () {
      expect(lineReturnRefundForIncrement(
        refundableLineNetPiasters: 901,
        soldQtyThousandths: 2000,
        alreadyReturnedQtyThousandths: 0,
        returningQtyThousandths: 1000,
      ), 450);
      expect(lineReturnRefundForIncrement(
        refundableLineNetPiasters: 901,
        soldQtyThousandths: 2000,
        alreadyReturnedQtyThousandths: 1000,
        returningQtyThousandths: 1000,
      ), 451);
    });

    test('several partial returns summing exactly to line net', () {
      // refundable 901 over 3 units -> 300 + 300 + 301
      var returned = 0;
      var sum = 0;
      for (var i = 0; i < 3; i++) {
        final inc = lineReturnRefundForIncrement(
          refundableLineNetPiasters: 901,
          soldQtyThousandths: 3000,
          alreadyReturnedQtyThousandths: returned,
          returningQtyThousandths: 1000,
        );
        sum += inc;
        returned += 1000;
        expect(inc, greaterThanOrEqualTo(0));
      }
      expect(sum, 901);
      expect(
        cumulativeLineReturnRefund(901, 3000, 3000),
        901,
      );
    });
  });

  group('Round 4 #4: set disassembly cost allocation', () {
    test('worked example: set cost 4200, component prices 3000/2500/1500 -> costs 1800/1500/900', () {
      final result = allocateSetDisassemblyCosts(
        setTotalCostPiasters: 4200,
        components: const [
          SetDisassemblyComponentInput(productId: 'c1', qtyThousandths: 1000, standaloneUnitPricePiasters: 3000),
          SetDisassemblyComponentInput(productId: 'c2', qtyThousandths: 1000, standaloneUnitPricePiasters: 2500),
          SetDisassemblyComponentInput(productId: 'c3', qtyThousandths: 1000, standaloneUnitPricePiasters: 1500),
        ],
      );
      expect(result.length, 3);
      expect(result.map((a) => a.allocatedCostPiasters).toList(), [1800, 1500, 900]);
      expect(result.map((a) => a.allocatedUnitCostPiasters).toList(), [1800, 1500, 900]);
      expect(
        result.map((a) => a.allocatedCostPiasters).reduce((a, b) => a + b),
        4200,
      );
    });

    test('block rules: missing recipe, blocked set stock, allowed', () {
      expect(evaluateSetDisassembly(setStockQtyThousandths: 5000, hasDefinedRecipe: false),
          SetConversionBlock.missingRecipe);
      expect(evaluateSetDisassembly(setStockQtyThousandths: 0, hasDefinedRecipe: true),
          SetConversionBlock.blockedSetStock);
      expect(evaluateSetDisassembly(setStockQtyThousandths: 5000, hasDefinedRecipe: true),
          SetConversionBlock.allowed);
    });

    test('assembly blocked when a recipe component is short', () {
      final recipe = const [SetAssemblyRecipeLine(productId: 'c1', qtyThousandths: 2000)];
      expect(evaluateSetAssembly(
        availableQtyByProductId: const {},
        recipe: recipe,
      ), SetConversionBlock.blockedComponentShort);
      expect(evaluateSetAssembly(
        availableQtyByProductId: const {'c1': 2000},
        recipe: recipe,
      ), SetConversionBlock.allowed);
    });

    test('POS shortage hint: available 3, requested 5 -> "Available 3, a set can be disassembled"', () {
      expect(
        setDisassemblyShortageHint(availableQtyThousandths: 3000, requestedQtyThousandths: 5000),
        'Available 3, a set can be disassembled',
      );
      expect(
        setDisassemblyShortageHint(availableQtyThousandths: 5000, requestedQtyThousandths: 3000),
        isNull,
      );
    });
  });

  group('Round 4 #3: overdue installments & customer balance display', () {
    test('overdue = due before today (protected clock) and status pending/partial', () {
      final summary = computeOverdueInstallments(
        todayUtc: DateTime.utc(2026, 12, 20),
        entries: [
          OverdueInstallmentInput(id: 'i1', dueDate: DateTime.utc(2026, 12, 19), amountPiasters: 500, paidPiasters: 200, status: 'pending'),
          OverdueInstallmentInput(id: 'i2', dueDate: DateTime.utc(2026, 12, 21), amountPiasters: 700, paidPiasters: 0, status: 'pending'),
          OverdueInstallmentInput(id: 'i3', dueDate: DateTime.utc(2026, 12, 18), amountPiasters: 300, paidPiasters: 300, status: 'paid'),
          OverdueInstallmentInput(id: 'i4', dueDate: DateTime.utc(2026, 12, 10), amountPiasters: 800, paidPiasters: 100, status: 'partial'),
        ],
      );
      expect(summary.count, 2);
      expect(summary.totalOutstandingPiasters, (500 - 200) + (800 - 100));
      expect(summary.oldestDueDate, DateTime.utc(2026, 12, 10));
    });

    test('customer balance display direction label', () {
      final debit = buildInvoiceCustomerBalanceDisplay(
        previousBalancePiasters: 500,
        thisInvoiceRemainingPiasters: -200,
      );
      expect(debit.totalBalancePiasters, 300);
      expect(debit.isCredit, isFalse);
      expect(debit.directionLabel, 'عليه');
      final credit = buildInvoiceCustomerBalanceDisplay(
        previousBalancePiasters: -300,
        thisInvoiceRemainingPiasters: -100,
      );
      expect(credit.totalBalancePiasters, -400);
      expect(credit.isCredit, isTrue);
      expect(credit.directionLabel, 'له');
    });
  });

  group('Invoice settings print toggles (Round 4 #3/#9)', () {
    test('show_discount defaults on for A4 and off for thermal58', () {
      final a4 = InvoiceSettingsConfig(paperSize: InvoicePaperSize.a4);
      expect(a4.showDiscount, isTrue);
      final t58 = InvoiceSettingsConfig(paperSize: InvoicePaperSize.thermal58);
      expect(t58.showDiscount, isFalse);
      final t58Forced = InvoiceSettingsConfig(
        paperSize: InvoicePaperSize.thermal58,
        showDiscount: true,
      );
      expect(t58Forced.showDiscount, isTrue);
    });

    test('show_previous_balance and show_overdue_installments default true', () {
      final cfg = InvoiceSettingsConfig(paperSize: InvoicePaperSize.a4);
      expect(cfg.showPreviousBalance, isTrue);
      expect(cfg.showOverdueInstallments, isTrue);
      final off = InvoiceSettingsConfig(
        paperSize: InvoicePaperSize.a4,
        showPreviousBalance: false,
        showOverdueInstallments: false,
      );
      expect(off.showPreviousBalance, isFalse);
      expect(off.showOverdueInstallments, isFalse);
    });
  });

  group('Round 4 #10: customer payment allocation oldest-first', () {
    final invoiceA = CustomerDebtTarget(
      id: 'inv-A',
      kind: DebtTargetKind.invoice,
      outstandingPiasters: 4000,
      documentDate: DateTime.utc(2026, 1, 3),
      documentNumber: 'B1-W1-000001',
    );
    final invoiceB = CustomerDebtTarget(
      id: 'inv-B',
      kind: DebtTargetKind.invoice,
      outstandingPiasters: 6000,
      documentDate: DateTime.utc(2026, 2, 5),
      documentNumber: 'B1-W1-000002',
    );

    test('worked numbers: 5,000 paid against 10,000 over two invoices -> A 4,000, B 1,000', () {
      final result = allocateCustomerPayment(
        paymentId: 'pay-1',
        paymentPiasters: 5000,
        targets: [invoiceB, invoiceA], // input order must not matter
      );
      expect(result.allocations.length, 2);
      expect(result.allocations[0].targetId, 'inv-A');
      expect(result.allocations[0].amountPiasters, 4000);
      expect(result.allocations[1].targetId, 'inv-B');
      expect(result.allocations[1].amountPiasters, 1000);
      expect(result.creditPiasters, 0);
      expect(result.allocatedPiasters, 5000);

      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-A',
          invoiceTotalAfterAdjustmentsPiasters: 4000,
          allocations: result.allocations,
        ),
        0,
      );
      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-B',
          invoiceTotalAfterAdjustmentsPiasters: 6000,
          allocations: result.allocations,
        ),
        5000,
      );
    });

    test('overpayment: 5,000 paid against 3,000 debt -> 3,000 allocated, 2,000 customer credit له', () {
      final result = allocateCustomerPayment(
        paymentId: 'pay-2',
        paymentPiasters: 5000,
        targets: [
          CustomerDebtTarget(
            id: 'inv-A',
            kind: DebtTargetKind.invoice,
            outstandingPiasters: 3000,
            documentDate: DateTime.utc(2026, 1, 3),
            documentNumber: 'B1-W1-000001',
          ),
        ],
      );
      expect(result.allocatedPiasters, 3000);
      expect(result.allocations.single.targetId, 'inv-A');
      expect(result.creditPiasters, 2000);
    });

    test('reversal removes payment allocations and restores invoice remaining', () {
      final applied = allocateCustomerPayment(
        paymentId: 'pay-1',
        paymentPiasters: 5000,
        targets: [invoiceA, invoiceB],
      );
      final withOther = applyPaymentAllocationsIdempotent(
        paymentId: 'pay-3',
        existing: applied.allocations,
        incoming: [
          const PaymentAllocationRecord(
            paymentId: 'pay-3',
            targetId: 'inv-B',
            kind: DebtTargetKind.invoice,
            invoiceId: 'inv-B',
            amountPiasters: 500,
          ),
        ],
      );
      final afterReversal = reversePaymentAllocations(
        existing: withOther,
        paymentId: 'pay-1',
      );
      expect(afterReversal.length, 1);
      expect(afterReversal.single.paymentId, 'pay-3');
      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-A',
          invoiceTotalAfterAdjustmentsPiasters: 4000,
          allocations: afterReversal,
        ),
        4000,
      );
      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-B',
          invoiceTotalAfterAdjustmentsPiasters: 6000,
          allocations: afterReversal,
        ),
        5500,
      );
    });

    test('installment invoice + opening balance: opening first, then earliest unpaid installment', () {
      final targets = [
        CustomerDebtTarget(
          id: 'inst-A2',
          kind: DebtTargetKind.installment,
          parentInvoiceId: 'inv-A',
          installmentNo: 2,
          dueDate: DateTime.utc(2026, 3, 1),
          documentDate: DateTime.utc(2026, 1, 3),
          documentNumber: 'B1-W1-000010',
          outstandingPiasters: 2500,
        ),
        CustomerDebtTarget(
          id: 'inst-A1',
          kind: DebtTargetKind.installment,
          parentInvoiceId: 'inv-A',
          installmentNo: 1,
          dueDate: DateTime.utc(2026, 2, 1),
          documentDate: DateTime.utc(2026, 1, 3),
          documentNumber: 'B1-W1-000010',
          outstandingPiasters: 1500,
        ),
        CustomerDebtTarget(
          id: 'open-bal-1',
          kind: DebtTargetKind.openingBalance,
          outstandingPiasters: 2000,
          documentDate: DateTime.utc(2025, 12, 1),
          documentNumber: 'OPEN-1',
        ),
      ];
      final result = allocateCustomerPayment(
        paymentId: 'pay-inst',
        paymentPiasters: 4000,
        targets: targets,
      );
      expect(result.allocations.map((a) => a.targetId).toList(),
          ['open-bal-1', 'inst-A1', 'inst-A2']);
      expect(result.allocations.map((a) => a.amountPiasters).toList(),
          [2000, 1500, 500]);
      expect(result.creditPiasters, 0);

      final a1 = deriveInstallmentState(
        amountPiasters: 1500,
        allocatedPiasters: result.allocations[1].amountPiasters,
      );
      expect(a1.paidPiasters, 1500);
      expect(a1.remainingPiasters, 0);
      expect(a1.status, 'paid');

      final a2 = deriveInstallmentState(
        amountPiasters: 2500,
        allocatedPiasters: result.allocations[2].amountPiasters,
      );
      expect(a2.paidPiasters, 500);
      expect(a2.remainingPiasters, 2000);
      expect(a2.status, 'partial');

      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-A',
          invoiceTotalAfterAdjustmentsPiasters: 4000,
          allocations: result.allocations,
        ),
        2000,
      );
    });

    test('employee picks a specific invoice: settled first, then oldest-first', () {
      final result = allocateCustomerPayment(
        paymentId: 'pay-pref',
        paymentPiasters: 7000,
        targets: [invoiceA, invoiceB],
        preferredInvoiceId: 'inv-B',
      );
      expect(result.allocations[0].targetId, 'inv-B');
      expect(result.allocations[0].amountPiasters, 6000);
      expect(result.allocations[1].targetId, 'inv-A');
      expect(result.allocations[1].amountPiasters, 1000);
    });

    test('same customer paying at both branches concurrently (commit-serialized) -> no double allocation', () {
      // Branch 1 payment commits first against A=4,000 / B=6,000.
      final branch1 = allocateCustomerPayment(
        paymentId: 'pay-b1',
        paymentPiasters: 5000,
        targets: [invoiceA, invoiceB],
      );
      // Branch 2 payment evaluates the server-reduced remaining:
      // A remaining 0, B remaining 5,000.
      final branch2 = allocateCustomerPayment(
        paymentId: 'pay-b2',
        paymentPiasters: 5000,
        targets: [
          CustomerDebtTarget(
            id: 'inv-A',
            kind: DebtTargetKind.invoice,
            outstandingPiasters: deriveInvoiceRemainingPiasters(
              invoiceId: 'inv-A',
              invoiceTotalAfterAdjustmentsPiasters: 4000,
              allocations: branch1.allocations,
            ),
            documentDate: DateTime.utc(2026, 1, 3),
            documentNumber: 'B1-W1-000001',
          ),
          CustomerDebtTarget(
            id: 'inv-B',
            kind: DebtTargetKind.invoice,
            outstandingPiasters: deriveInvoiceRemainingPiasters(
              invoiceId: 'inv-B',
              invoiceTotalAfterAdjustmentsPiasters: 6000,
              allocations: branch1.allocations,
            ),
            documentDate: DateTime.utc(2026, 2, 5),
            documentNumber: 'B1-W1-000002',
          ),
        ],
      );
      expect(branch2.allocations.length, 1);
      expect(branch2.allocations.single.targetId, 'inv-B');
      expect(branch2.allocations.single.amountPiasters, 5000);

      final all = [...branch1.allocations, ...branch2.allocations];
      expect(all.fold<int>(0, (s, a) => s + a.amountPiasters), 10000);
      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-A',
          invoiceTotalAfterAdjustmentsPiasters: 4000,
          allocations: all,
        ),
        0,
      );
      expect(
        deriveInvoiceRemainingPiasters(
          invoiceId: 'inv-B',
          invoiceTotalAfterAdjustmentsPiasters: 6000,
          allocations: all,
        ),
        0,
      );
    });

    test('retries: replaying the same payment outbox payload never duplicates allocations', () {
      final first = allocateCustomerPayment(
        paymentId: 'pay-retry',
        paymentPiasters: 5000,
        targets: [invoiceA, invoiceB],
      );
      final once = applyPaymentAllocationsIdempotent(
        paymentId: 'pay-retry',
        existing: const [],
        incoming: first.allocations,
      );
      expect(once.length, 2);
      for (var i = 0; i < 10; i++) {
        final replay = applyPaymentAllocationsIdempotent(
          paymentId: 'pay-retry',
          existing: once,
          incoming: first.allocations,
        );
        expect(replay.length, 2);
        expect(replay.fold<int>(0, (s, a) => s + a.amountPiasters), 5000);
      }
    });

    test('supplier payments use the same oldest-first rule and advances net against later purchases', () {
      final p1 = SupplierPurchaseTarget(
        purchaseId: 'pur-1',
        outstandingPiasters: 4000,
        receivedDate: DateTime.utc(2026, 1, 2),
        purchaseNumber: 'PUR-1',
      );
      final p2 = SupplierPurchaseTarget(
        purchaseId: 'pur-2',
        outstandingPiasters: 6000,
        receivedDate: DateTime.utc(2026, 2, 2),
        purchaseNumber: 'PUR-2',
      );
      final result = allocateSupplierPayment(
        paymentId: 'sp-1',
        paymentPiasters: 7000,
        purchases: [p2, p1],
      );
      expect(result.allocations.map((a) => a.purchaseId).toList(), ['pur-1', 'pur-2']);
      expect(result.allocations.map((a) => a.amountPiasters).toList(), [4000, 3000]);
      expect(result.advancePiasters, 0);

      final advance = allocateSupplierPayment(
        paymentId: 'sp-adv',
        paymentPiasters: 5000,
        purchases: const [],
      );
      expect(advance.allocations, isEmpty);
      expect(advance.advancePiasters, 5000);

      final netted = netSupplierAdvanceAgainstPurchase(
        availableAdvancePiasters: advance.advancePiasters,
        purchaseTotalPiasters: 8000,
      );
      expect(netted.nettedAdvancePiasters, 5000);
      expect(netted.remainingPayablePiasters, 3000);
      expect(netted.leftoverAdvancePiasters, 0);

      final applied = applySupplierPaymentAllocationsIdempotent(
        paymentId: 'sp-1',
        existing: const [],
        incoming: result.allocations,
      );
      final replay = applySupplierPaymentAllocationsIdempotent(
        paymentId: 'sp-1',
        existing: applied,
        incoming: result.allocations,
      );
      expect(replay.length, 2);
      final reversed = reverseSupplierPaymentAllocations(
        existing: applied,
        paymentId: 'sp-1',
      );
      expect(reversed, isEmpty);
    });
  });

  group('Round 4 #11: collection receipt', () {
    test('unique workstation-prefixed receipt number', () {
      expect(
        formatCollectionReceiptNumber(workstationCode: 'B1-W1', sequenceNumber: 1),
        'B1-W1-RCPT-000001',
      );
      expect(
        formatCollectionReceiptNumber(workstationCode: 'B2-W3', sequenceNumber: 123),
        'B2-W3-RCPT-000123',
      );
      expect(
        () => formatCollectionReceiptNumber(workstationCode: '', sequenceNumber: 1),
        throwsArgumentError,
      );
    });

    test('receipt fields: previous 10,000 - paid 5,000 = remaining 5,000; reprint mark only on duplicates', () {
      final receipt = buildCollectionReceipt(
        receiptNumber: 'B1-W1-RCPT-000001',
        dateUtc: DateTime.utc(2026, 12, 20, 13, 30),
        branchName: 'فرع 1',
        employeeName: 'أحمد',
        customerName: 'محمد',
        paymentMethod: 'cash',
        previousBalancePiasters: 10000,
        amountPaidPiasters: 5000,
      );
      expect(receipt.previousBalancePiasters, 10000);
      expect(receipt.amountPaidPiasters, 5000);
      expect(receipt.remainingBalancePiasters, 5000);
      expect(receipt.remainingDirectionLabel, 'عليه');
      expect(receipt.isReprint, isFalse);
      expect(receipt.reprintMark, isEmpty);

      final reprint = buildCollectionReceipt(
        receiptNumber: 'B1-W1-RCPT-000001',
        dateUtc: DateTime.utc(2026, 12, 20, 13, 30),
        branchName: 'فرع 1',
        employeeName: 'أحمد',
        customerName: 'محمد',
        paymentMethod: 'cash',
        previousBalancePiasters: 10000,
        amountPaidPiasters: 5000,
        isReprint: true,
      );
      expect(reprint.isReprint, isTrue);
      expect(reprint.reprintMark, contains('REPRINT'));
      expect(reprint.reprintMark, contains('إعادة طباعة'));
    });

    test('overpaid collection shows credit له on the receipt', () {
      final receipt = buildCollectionReceipt(
        receiptNumber: 'B1-W1-RCPT-000002',
        dateUtc: DateTime.utc(2026, 12, 20),
        branchName: 'B1',
        employeeName: 'Emp',
        customerName: 'Cust',
        paymentMethod: 'instapay',
        previousBalancePiasters: 3000,
        amountPaidPiasters: 5000,
      );
      expect(receipt.remainingBalancePiasters, -2000);
      expect(receipt.remainingDirectionLabel, 'له');
    });

    test('uses same paper-size settings path as invoices: A4, A5, thermal 80, thermal 58', () {
      expect(
        collectionReceiptPaperSizes,
        [InvoicePaperSize.a4, InvoicePaperSize.a5, InvoicePaperSize.thermal80, InvoicePaperSize.thermal58],
      );
      for (final size in collectionReceiptPaperSizes) {
        final cfg = InvoiceSettingsConfig(paperSize: size);
        expect(cfg.showPreviousBalance, isTrue);
      }
    });
  });

  group('Round 4 #12: owner-personal payment source, reimbursements & journals', () {
    test('owner_personal payment leaves shift count/expected cash unchanged; no shift_id required', () {
      final coordinator = OfflineShiftCoordinator();
      coordinator.syncShiftOpen(
        CashboxShiftRecord(
          id: 'shift-1',
          clientTxUuid: 'tx-shift-1',
          branchId: 'B1',
          openedBy: 'owner-1',
          openedAt: DateTime.utc(2026, 12, 20, 9),
          openingCashPiasters: 10000,
          status: ShiftStatus.open,
        ),
      );
      coordinator.syncMovement(
        CashboxMovementRecord(
          id: 'mov-1',
          branchId: 'B1',
          shiftId: 'shift-1',
          amountPiasters: 2000,
        ),
      );

      expect(purchaseRequiresShift(paymentSource: PaymentSource.ownerPersonal, paidPiasters: 5000), isFalse);
      expect(supplierPaymentRequiresShift(paymentSource: PaymentSource.ownerPersonal), isFalse);
      expect(purchaseRequiresShift(paymentSource: PaymentSource.cashbox, paidPiasters: 5000), isTrue);
      expect(purchaseRequiresShift(paymentSource: PaymentSource.cashbox, paidPiasters: 0), isFalse);

      // Owner-personal purchase does not call the shift coordinator at all.
      final unchanged = coordinator.closeShift(shiftId: 'shift-1', countedCashPiasters: 12000);
      expect(unchanged.expectedCashPiasters, 12000);
      expect(unchanged.differencePiasters, 0);
      expect(unchanged.ownerReimbursementTotalPiasters, 0);

      // Shop repays owner from drawer: Dr 3102 / Cr 1101 (separate from 3201).
      final coordinator2 = OfflineShiftCoordinator();
      coordinator2.syncShiftOpen(
        CashboxShiftRecord(
          id: 'shift-2',
          clientTxUuid: 'tx-shift-2',
          branchId: 'B1',
          openedBy: 'owner-1',
          openedAt: DateTime.utc(2026, 12, 20, 9),
          openingCashPiasters: 10000,
          status: ShiftStatus.open,
        ),
      );
      coordinator2.syncMovement(
        CashboxMovementRecord(id: 'mov-2', branchId: 'B1', shiftId: 'shift-2', amountPiasters: 2000),
      );
      coordinator2.recordOwnerReimbursementForBranch(branchId: 'B1', cashAmountPiasters: 3000);
      final afterReimbursement = coordinator2.closeShift(shiftId: 'shift-2', countedCashPiasters: 9000);
      expect(afterReimbursement.ownerReimbursementTotalPiasters, 3000);
      expect(afterReimbursement.ownerCashoutTotalPiasters, 0);
      expect(afterReimbursement.expectedCashPiasters, 9000);
      final employeeView = coordinator2.employeeViewForShift('shift-2');
      expect(employeeView.ownerCashoutTotalPiasters, 3000); // opaque aggregate only
      expect(employeeView.expectedCashPiasters, 9000);
    });

    test('balanced journals: purchase & supplier payment credit 3102; reimbursement debits 3102', () {
      final purchaseEntry = buildOwnerPersonalPurchaseEntry(
        branchId: 'B1',
        supplierId: 'sup-1',
        totalNetPurchasePiasters: 50000,
        paidFromOwnerPiasters: 20000,
      );
      expect(purchaseEntry.isBalanced, isTrue);
      expect(purchaseEntry.lines.length, 3);
      expect(purchaseEntry.lines[0].accountCode, AccountCodes.inventory);
      expect(purchaseEntry.lines[0].debitPiasters, 50000);
      expect(purchaseEntry.lines[1].accountCode, '3102');
      expect(purchaseEntry.lines[1].creditPiasters, 20000);
      expect(purchaseEntry.lines[2].accountCode, AccountCodes.accountsPayable);
      expect(purchaseEntry.lines[2].creditPiasters, 30000);

      final supplierEntry = buildOwnerPersonalSupplierPaymentEntry(
        branchId: 'B1',
        supplierId: 'sup-1',
        amountPiasters: 5000,
      );
      expect(supplierEntry.isBalanced, isTrue);
      expect(supplierEntry.lines[0].accountCode, AccountCodes.accountsPayable);
      expect(supplierEntry.lines[0].debitPiasters, 5000);
      expect(supplierEntry.lines[1].accountCode, '3102');
      expect(supplierEntry.lines[1].creditPiasters, 5000);

      final reimburseCash = buildOwnerReimbursementEntry(
        branchId: 'B1',
        amountPiasters: 3000,
        paymentMethod: 'cash',
      );
      expect(reimburseCash.isBalanced, isTrue);
      expect(reimburseCash.lines[0].accountCode, '3102');
      expect(reimburseCash.lines[0].debitPiasters, 3000);
      expect(reimburseCash.lines[1].accountCode, '1101');
      expect(reimburseCash.lines[1].creditPiasters, 3000);
      expect(reimburseCash.lines.any((l) => l.accountCode == '3201'), isFalse);

      final reimburseElectronic = buildOwnerReimbursementEntry(
        branchId: 'B1',
        amountPiasters: 2000,
        paymentMethod: 'instapay',
      );
      expect(reimburseElectronic.isBalanced, isTrue);
      expect(reimburseElectronic.lines[1].accountCode, '1102');
      expect(resolvePaymentCreditAccount(paymentSource: PaymentSource.ownerPersonal), '3102');
      expect(resolvePaymentCreditAccount(paymentSource: PaymentSource.cashbox, paymentMethod: 'cash'), '1101');
    });

    test('reversal mirrors 3102 lines exactly with balanced journal', () {
      final engine = AccountingJournalEngine();
      final purchaseEntry = buildOwnerPersonalPurchaseEntry(
        branchId: 'B1',
        supplierId: 'sup-1',
        totalNetPurchasePiasters: 50000,
        paidFromOwnerPiasters: 50000,
      );
      final reversal = engine.buildDocumentReversal(
        original: purchaseEntry,
        reversalDescription: 'reverse owner-personal purchase',
      );
      expect(reversal.isBalanced, isTrue);
      expect(reversal.lines[0].accountCode, AccountCodes.inventory);
      expect(reversal.lines[0].creditPiasters, 50000);
      expect(reversal.lines[0].debitPiasters, 0);
      expect(reversal.lines[1].accountCode, '3102');
      expect(reversal.lines[1].debitPiasters, 50000);

      final withdrawalReversal = engine.buildOwnerWithdrawalReversal(
        branchId: 'B1',
        amountPiasters: 1000,
      );
      expect(withdrawalReversal.isBalanced, isTrue);
      expect(withdrawalReversal.lines.any((l) => l.accountCode == '3201'), isTrue);
    });

    test('employee cannot select owner_personal source even with can_purchase = true', () {
      expect(
        canSelectPurchasePaymentSource(
          role: 'employee',
          canPurchase: true,
          source: PaymentSource.ownerPersonal,
        ),
        isFalse,
      );
      expect(
        canSelectPurchasePaymentSource(
          role: 'employee',
          canPurchase: true,
          source: PaymentSource.cashbox,
        ),
        isTrue,
      );
      expect(
        canSelectPurchasePaymentSource(
          role: 'employee',
          canPurchase: false,
          source: PaymentSource.cashbox,
        ),
        isFalse,
      );
      expect(
        canSelectPurchasePaymentSource(
          role: 'owner',
          canPurchase: false,
          source: PaymentSource.ownerPersonal,
        ),
        isTrue,
      );
    });

    test('advance payment before receipt stays supplier balance in our favor and netted on later receipt', () {
      final advance = allocateSupplierPayment(
        paymentId: 'sp-advance',
        paymentPiasters: 5000,
        purchases: const [],
      );
      expect(advance.advancePiasters, 5000);
      final advanceEntry = buildOwnerPersonalSupplierPaymentEntry(
        branchId: 'B1',
        supplierId: 'sup-1',
        amountPiasters: advance.advancePiasters,
      );
      expect(advanceEntry.isBalanced, isTrue);
      expect(advanceEntry.lines[0].accountCode, AccountCodes.accountsPayable);
      expect(advanceEntry.lines[1].accountCode, '3102');

      final netting = netSupplierAdvanceAgainstPurchase(
        availableAdvancePiasters: 5000,
        purchaseTotalPiasters: 8000,
      );
      expect(netting.nettedAdvancePiasters, 5000);
      expect(netting.remainingPayablePiasters, 3000);
      expect(netting.leftoverAdvancePiasters, 0);
    });
  });
}
