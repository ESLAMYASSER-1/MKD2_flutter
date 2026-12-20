import 'dart:io';
import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/domain/archiving/archiving_engine.dart';
import 'package:shop_manager/domain/phase2_rules.dart';

void main() {
  final accounting = AccountingJournalEngine();
  final archiving = ArchivingEngine();

  group('Round 3 #1: own sync_seq on child/join tables reaches second PC', () {
    test('user deactivation, permission flag change, Set component edit, and partial line delivery all pull incrementally', () {
      expect(
        SyncTableCatalog.incrementalChildTablesWithOwnSyncSeq,
        containsAll([
          'user_profiles',
          'branches',
          'expense_categories',
          'product_set_components',
          'sales_invoice_items',
          'delivery_items',
          'sales_return_items',
          'purchase_items',
          'quotation_items',
          'opening_balances',
        ]),
      );

      final server = SyncSeqRegistry(startingSeq: 100);

      // Initial user profile + branch + Set component + invoice line.
      final userV1 = server.upsert(
        tableName: 'user_profiles',
        id: 'emp-1',
        fields: {'is_active': true, 'can_payout': false},
      );
      server.upsert(tableName: 'branches', id: 'B1', fields: {'is_active': true});
      server.upsert(
        tableName: 'product_set_components',
        id: 'set-1:comp-1',
        fields: {'quantity': 1000},
      );
      server.upsert(
        tableName: 'sales_invoices',
        id: 'inv-1',
        fields: {'status': 'pending_delivery'},
      );
      final lineV1 = server.upsert(
        tableName: 'sales_invoice_items',
        id: 'line-1',
        fields: {'delivered_qty': 0, 'cancelled_qty': 0},
      );

      // PC-2 pulls everything initially.
      var epoch = server.currentSeq;
      expect(
        server
            .pull(tableName: 'user_profiles', afterSyncSeq: 0)
            .map((r) => r.id),
        ['emp-1'],
      );
      expect(
        server
            .pull(tableName: 'sales_invoice_items', afterSyncSeq: 0)
            .single
            .syncSeq,
        lineV1.syncSeq,
      );

      // 1) User deactivation.
      final userDeactivated = server.upsert(
        tableName: 'user_profiles',
        id: 'emp-1',
        fields: {'is_active': false},
      );
      expect(userDeactivated.syncSeq, greaterThan(userV1.syncSeq));
      final pulledDeactivated = server.pull(
        tableName: 'user_profiles',
        afterSyncSeq: epoch,
      );
      expect(pulledDeactivated.length, 1);
      expect(pulledDeactivated.single.fields['is_active'], isFalse);
      expect(pulledDeactivated.single.version, 2);
      epoch = server.currentSeq;

      // 2) Permission flag change.
      final userFlag = server.upsert(
        tableName: 'user_profiles',
        id: 'emp-1',
        fields: {'can_payout': true},
      );
      expect(userFlag.syncSeq, greaterThan(epoch - 1));
      final pulledFlag = server.pull(
        tableName: 'user_profiles',
        afterSyncSeq: epoch,
      );
      expect(pulledFlag.single.fields['can_payout'], isTrue);
      expect(pulledFlag.single.fields['is_active'], isFalse);
      epoch = server.currentSeq;

      // 3) Virtual Set component edit.
      final editedSet = server.upsert(
        tableName: 'product_set_components',
        id: 'set-1:comp-1',
        fields: {'quantity': 2500},
      );
      final pulledSet = server.pull(
        tableName: 'product_set_components',
        afterSyncSeq: epoch,
      );
      expect(pulledSet.single.id, 'set-1:comp-1');
      expect(pulledSet.single.syncSeq, editedSet.syncSeq);
      expect(pulledSet.single.fields['quantity'], 2500);
      epoch = server.currentSeq;

      // 4) Partial line delivery (child bumps itself AND parent summary).
      final lineDelivered = server.upsert(
        tableName: 'sales_invoice_items',
        id: 'line-1',
        fields: {
          'delivered_qty': 1000,
          'warranty_start_date': '2026-12-19',
        },
        bumpParent: true,
        parentTable: 'sales_invoices',
        parentId: 'inv-1',
        parentFields: {'status': 'partially_delivered', 'delivered_qty': 1000},
      );
      expect(lineDelivered.version, 2);
      final pulledLine = server.pull(
        tableName: 'sales_invoice_items',
        afterSyncSeq: epoch,
      );
      expect(pulledLine.single.id, 'line-1');
      expect(pulledLine.single.fields['delivered_qty'], 1000);
      final pulledParent = server.pull(
        tableName: 'sales_invoices',
        afterSyncSeq: epoch,
      );
      expect(pulledParent.single.id, 'inv-1');
      expect(pulledParent.single.fields['status'], 'partially_delivered');
      // Stale cursor does not re-pull unchanged rows.
      final staleSeq = lineDelivered.syncSeq - 1;
      expect(
        server
            .pull(tableName: 'sales_invoice_items', afterSyncSeq: staleSeq)
            .any((r) => r.id == 'line-1'),
        isTrue,
      );
      expect(
        server
            .pull(tableName: 'sales_invoice_items', afterSyncSeq: lineDelivered.syncSeq),
        isEmpty,
      );
    });
  });

  group('Round 3 #2: permissions, payouts, and Daily Owner report flags', () {
    test('employees may create customers/plumbers but only owner edits protected fields', () {
      expect(canCreateCustomersOrPlumbers(), isTrue);
      expect(canEditProtectedCustomerFields(isOwner: false), isFalse);
      expect(canEditProtectedCustomerFields(isOwner: true), isTrue);
    });

    test('plumber/driver payouts require owner or explicit can_payout (default off)', () {
      expect(canPayout(isOwner: true, canPayout: false), isTrue);
      expect(canPayout(isOwner: false, canPayout: false), isFalse);
      expect(canPayout(isOwner: false, canPayout: true), isTrue);
    });

    test('daily owner report lists commissions above configurable threshold and all manual price overrides without costs', () {
      final report = buildDailyOwnerReportFlags(
        commissionThresholdPiasters: 50000,
        invoices: [
          const InvoiceOwnerReportInput(
            invoiceId: 'inv-at-threshold',
            employeeId: 'emp-1',
            plumberCommissionPiasters: 50000,
            lines: [
              InvoiceLineOwnerReportInput(
                lineId: 'l1',
                productId: 'P1',
                manualPriceOverride: false,
                unitPricePiasters: 10000,
                quantityThousandths: 1000,
              ),
            ],
          ),
          const InvoiceOwnerReportInput(
            invoiceId: 'inv-above',
            employeeId: 'emp-2',
            plumberCommissionPiasters: 50001,
            lines: [
              InvoiceLineOwnerReportInput(
                lineId: 'l2',
                productId: 'P2',
                manualPriceOverride: true,
                listUnitPricePiasters: 20000,
                unitPricePiasters: 18000,
                quantityThousandths: 2000,
              ),
            ],
          ),
        ],
      );
      expect(report.commissionThresholdPiasters, 50000);
      expect(report.highCommissionInvoiceIds, ['inv-above']);
      expect(report.manualPriceOverrideLines.length, 1);
      final override = report.manualPriceOverrideLines.single;
      expect(override.invoiceId, 'inv-above');
      expect(override.employeeId, 'emp-2');
      expect(override.listUnitPricePiasters, 20000);
      expect(override.overriddenUnitPricePiasters, 18000);
      expect(report.exposesCostOrWac, isFalse);
      expect(
        () => buildDailyOwnerReportFlags(invoices: const [], commissionThresholdPiasters: -1),
        throwsArgumentError,
      );
    });
  });

  group('Round 3 #3: cancelled_qty in reservation invariant & daily audit', () {
    test('reserved_qty = SUM(quantity - delivered_qty - cancelled_qty) over open deposit lines', () {
      final lines = [
        const DepositReservationLine(
          branchId: 'B1',
          productId: 'P1',
          quantityThousandths: 5000,
          deliveredQtyThousandths: 1500,
          cancelledQtyThousandths: 500,
        ),
        const DepositReservationLine(
          branchId: 'B1',
          productId: 'P1',
          quantityThousandths: 3000,
          deliveredQtyThousandths: 0,
          cancelledQtyThousandths: 1000,
        ),
        const DepositReservationLine(
          branchId: 'B1',
          productId: 'P1',
          quantityThousandths: 2000,
          cancelledQtyThousandths: 2000,
          isOpenDepositLine: false,
        ),
      ];
      expect(
        computeDepositReservedQty(lines: lines, branchId: 'B1', productId: 'P1'),
        5000,
      );
      expect(
        isDepositReservationInvariantHeld(
          branchStockReservedQtyThousandths: 5000,
          lines: lines,
          branchId: 'B1',
          productId: 'P1',
        ),
        isTrue,
      );
      expect(
        isDepositReservationInvariantHeld(
          branchStockReservedQtyThousandths: 6000,
          lines: lines,
          branchId: 'B1',
          productId: 'P1',
        ),
        isFalse,
      );

      // Daily record-count check audits the reservation invariant too.
      final mismatches = findDepositReservationAuditMismatches(
        branchStockReservedQty: {('B1', 'P1'): 6000},
        depositLines: lines,
      );
      expect(mismatches['B1:P1'], (6000, 5000));
    });

    test('deposit cancellation writes cancelled_qty and releases reserved quantity', () {
      final initial = {
        'line-1': const InvoiceLineWarrantyState(
          lineId: 'line-1',
          productId: 'P1',
          orderedQtyThousandths: 5000,
          deliveredQtyThousandths: 1500,
          warrantyMonths: 12,
        ),
      };
      final res = cancelUndeliveredDepositLines(
        currentLines: initial,
        cancelledQtyByInvoiceItemId: {'line-1': 3500},
      );
      expect(res.releasedReservedQtyThousandths, 3500);
      final updated = res.updatedLines['line-1']!;
      expect(updated.cancelledQtyThousandths, 3500);
      expect(updated.remainingReservedQtyThousandths, 0);
      expect(
        () => cancelUndeliveredDepositLines(
          currentLines: initial,
          cancelledQtyByInvoiceItemId: {'line-1': 3501},
        ),
        throwsStateError,
      );
      // Delivered + cancelled can never exceed ordered.
      expect(
        () => applyDeliveryToInvoiceLines(
          currentLines: initial,
          delivery: DeliveryDocumentRecord(
            id: 'del-1',
            invoiceId: 'inv-1',
            branchId: 'B1',
            employeeId: 'emp-1',
            deliveryDate: DateTime.utc(2026, 12, 19),
            lines: const [
              DeliveryLineInput(
                invoiceItemId: 'line-1',
                productId: 'P1',
                qtyThousandths: 3500,
              ),
            ],
          ),
        ),
        returnsNormally,
      );
      final cancelled = res.updatedLines;
      expect(
        () => applyDeliveryToInvoiceLines(
          currentLines: cancelled,
          delivery: DeliveryDocumentRecord(
            id: 'del-2',
            invoiceId: 'inv-1',
            branchId: 'B1',
            employeeId: 'emp-1',
            deliveryDate: DateTime.utc(2026, 12, 20),
            lines: const [
              DeliveryLineInput(
                invoiceItemId: 'line-1',
                productId: 'P1',
                qtyThousandths: 1,
              ),
            ],
          ),
        ),
        throwsStateError,
      );
    });
  });

  group('Round 3 #4 & #5: archive FK migration and write lockdown SQL', () {
    test('archive FK migration fixes composite PK mismatch, removes circular reference, and revokes direct writes', () {
      final sql = File(
        'supabase/migrations/20261219000001_phase2_round3_schema_fixes.sql',
      ).readAsStringSync();
      final lower = sql.toLowerCase();

      // fiscal_year_closings composite PK.
      expect(lower, contains('primary key (fiscal_year, branch_id)'));
      // Per-branch archive logging + index.
      expect(lower, contains('idx_archive_logs_fiscal_year_branch'));
      // The only FK direction is fiscal_year_closings.archive_log_id -> archive_logs.
      expect(
        lower,
        contains('archive_log_id uuid references public.archive_logs(id) on delete set null'),
      );
      final archiveLogsBlock = lower.substring(
        lower.indexOf('create table if not exists public.archive_logs'),
        lower.indexOf('create table if not exists public.fiscal_year_closings'),
      );
      expect(archiveLogsBlock, isNot(contains('references public.fiscal_year_closings')));
      // Root markers with cascade rules and uniqueness.
      expect(lower, contains('archive_deletion_markers'));
      expect(lower, contains('cascade_rules jsonb'));
      expect(lower, contains('unique (root_table, root_record_id)'));

      // Round 3 #5: direct writes revoked from anon and authenticated.
      expect(
        lower,
        contains(
          'revoke insert, update, delete on all tables in schema public from anon, authenticated;',
        ),
      );
      expect(
        lower,
        contains(
          'alter default privileges in schema public\n  revoke insert, update, delete on tables from anon, authenticated;',
        ),
      );
      // Live SQL acceptance test exists alongside the migration.
      expect(
        File('supabase/tests/phase2_round3_review_test.sql').existsSync(),
        isTrue,
      );
      expect(
        File('test/phase2_write_lockdown_live_test.dart').existsSync(),
        isTrue,
      );
    });
  });

  group('Round 3 #6: DPAPI-protected local DB key policy', () {
    test('random 256-bit key at install with DPAPI and defined profile-loss behavior', () {
      final keyA = generateLocalDbKeyBytes(random: Random(1));
      final keyB = generateLocalDbKeyBytes(random: Random(2));
      expect(keyA.length, 32);
      expect(256, LocalDbKeyPolicy.keyLengthBytes * 8);
      expect(keyA.every((b) => b >= 0 && b <= 255), isTrue);
      expect(keyA, isNot(equals(keyB)));
      expect(LocalDbKeyPolicy.protection, 'windows_dpapi_current_user');
      expect(LocalDbKeyPolicy.storageField, contains('local_db_key_dpapi_blob'));
      expect(LocalDbKeyPolicy.everStoredInConfigCodeLogsOrBackupManifest, isFalse);
      expect(LocalDbKeyPolicy.profileLostBehavior, contains('unrecoverable'));
      expect(LocalDbKeyPolicy.profileLostBehavior, contains('restore_from_owner_backup'));
    });
  });

  group('Round 3 #7: refund journal follows refund payment method', () {
    SalesReturnResult returnWith(String method) => accounting.buildSalesReturn(
          receivingBranchId: 'B1',
          goodsReturnPiasters: 50000,
          originalSaleCostTotalPiasters: 35000,
          didPlumberInstall: false,
          commissionForReturnedGoodsPiasters: 0,
          plumberCurrentBalancePiasters: 0,
          isDeliveryPending: false,
          deliveryFeePiasters: 0,
          invoiceTotalPaidPiasters: 50000,
          invoiceRemainingDebtPiasters: 0,
          refundPaymentMethod: method,
        );

    test('cash refund credits 1101 and counts in physical drawer', () {
      final result = returnWith('cash');
      expect(result.entry.isBalanced, isTrue);
      expect(result.refundAccountCode, AccountCodes.cashPhysical);
      expect(result.countsInPhysicalCashDrawer, isTrue);
      expect(
        result.entry.lines
            .singleWhere((l) => l.accountCode == AccountCodes.cashPhysical)
            .creditPiasters,
        50000,
      );
      expect(
        result.entry.lines.any((l) => l.accountCode == AccountCodes.cashElectronic),
        isFalse,
      );
    });

    test('electronic refunds credit 1102 and are not counted in drawer', () {
      for (final method in ['instapay', 'bank_transfer', 'mobile_wallet', 'card']) {
        final result = returnWith(method);
        expect(result.entry.isBalanced, isTrue, reason: method);
        expect(result.refundPaymentMethod, method);
        expect(result.refundAccountCode, AccountCodes.cashElectronic);
        expect(result.countsInPhysicalCashDrawer, isFalse);
        expect(
          result.entry.lines
              .singleWhere((l) => l.accountCode == AccountCodes.cashElectronic)
              .creditPiasters,
          50000,
          reason: method,
        );
        expect(
          result.entry.lines.any((l) => l.accountCode == AccountCodes.cashPhysical),
          isFalse,
          reason: method,
        );
      }
      expect(() => returnWith('crypto'), throwsArgumentError);
    });
  });

  group('Round 3 #8: goods_delivery vs transport_status, 2203 rule, warranty start', () {
    const sourceState = BranchInventoryState(quantityThousandths: 10000, wacPiasters: 10000);
    const invoicingState = BranchInventoryState(quantityThousandths: 5000, wacPiasters: 12000);

    CrossBranchSaleResult sale({
      required String transportStatus,
      String saleType = 'standard',
    }) =>
        accounting.buildCrossBranchSale(
          sourceBranchId: 'B2',
          invoicingBranchId: 'B1',
          qtyThousandths: 1000,
          sourceState: sourceState,
          invoicingState: invoicingState,
          netGoodsPiasters: 50000,
          paidCashPiasters: 55000,
          paidElectronicPiasters: 0,
          remainingArPiasters: 0,
          deliveryFeePiasters: 5000,
          plumberCommissionPiasters: 0,
          transportStatus: transportStatus,
          saleType: saleType,
        );

    test('pending transport holds fee in 2204 (not 2201) for both standard and deposit sales', () {
      final standard = sale(transportStatus: 'pending');
      final deposit = sale(transportStatus: 'pending', saleType: 'deposit_reservation');
      for (final r in [standard, deposit]) {
        expect(r.saleEntry.isBalanced, isTrue);
        final hold = r.saleEntry.lines.singleWhere(
          (l) => l.accountCode == AccountCodes.deliveryFeesHeld,
        );
        expect(hold.creditPiasters, 5000);
        expect(
          r.saleEntry.lines.any((l) => l.accountCode == AccountCodes.customerDeposits),
          isFalse,
        );
        expect(
          r.saleEntry.lines.any((l) => l.accountCode == AccountCodes.deliveryPayable),
          isFalse,
        );
      }
    });

    test('done transport recognizes 2203 for both standard and deposit sales', () {
      final standard = sale(transportStatus: 'done');
      final deposit = sale(transportStatus: 'done', saleType: 'deposit_reservation');
      for (final r in [standard, deposit]) {
        expect(
          r.saleEntry.lines
              .singleWhere((l) => l.accountCode == AccountCodes.deliveryPayable)
              .creditPiasters,
          5000,
        );
      }
      final doneEntry = accounting.buildTransportDoneEntry(
        branchId: 'B1',
        deliveryFeePiasters: 5000,
      );
      expect(doneEntry.isBalanced, isTrue);
      expect(
        doneEntry.lines
            .singleWhere((l) => l.accountCode == AccountCodes.deliveryFeesHeld)
            .debitPiasters,
        5000,
      );
      expect(
        doneEntry.lines
            .singleWhere((l) => l.accountCode == AccountCodes.deliveryPayable)
            .creditPiasters,
        5000,
      );
      expect(
        () => accounting.buildTransportDoneEntry(branchId: 'B1', deliveryFeePiasters: 0),
        throwsArgumentError,
      );
      expect(() => sale(transportStatus: 'none'), throwsArgumentError);
    });

    test('immediate standard sale with driver starts warranty on sale date; standalone deposit delivery reversal remains separate', () {
      final base = {
        'line-1': const InvoiceLineWarrantyState(
          lineId: 'line-1',
          productId: 'P1',
          orderedQtyThousandths: 2000,
          warrantyMonths: 12,
        ),
      };
      final withDriver = initializeImmediateSaleWarranty(
        currentLines: base,
        saleDateUtc: DateTime.utc(2026, 3, 15, 18, 30),
        hasDriver: true,
      );
      expect(withDriver['line-1']!.warrantyStartDate, DateTime.utc(2026, 3, 15));
      expect(withDriver['line-1']!.warrantyEndDate, DateTime.utc(2027, 3, 15));

      final withoutDriver = initializeImmediateSaleWarranty(
        currentLines: base,
        saleDateUtc: DateTime.utc(2026, 3, 15),
        hasDriver: false,
      );
      expect(withoutDriver['line-1']!.warrantyStartDate, isNull);

      // Goods delivery of deposit line starts warranty on first delivery date.
      final delivered = applyDeliveryToInvoiceLines(
        currentLines: base,
        delivery: DeliveryDocumentRecord(
          id: 'del-1',
          invoiceId: 'inv-1',
          branchId: 'B1',
          employeeId: 'emp-1',
          deliveryDate: DateTime.utc(2026, 4, 20),
          lines: const [
            DeliveryLineInput(
              invoiceItemId: 'line-1',
              productId: 'P1',
              qtyThousandths: 500,
            ),
          ],
        ),
      );
      expect(delivered['line-1']!.warrantyStartDate, DateTime.utc(2026, 4, 20));
      // Later partial delivery never resets warranty start.
      final deliveredAgain = applyDeliveryToInvoiceLines(
        currentLines: delivered,
        delivery: DeliveryDocumentRecord(
          id: 'del-2',
          invoiceId: 'inv-1',
          branchId: 'B1',
          employeeId: 'emp-1',
          deliveryDate: DateTime.utc(2026, 5, 1),
          lines: const [
            DeliveryLineInput(
              invoiceItemId: 'line-1',
              productId: 'P1',
              qtyThousandths: 500,
            ),
          ],
        ),
      );
      expect(deliveredAgain['line-1']!.warrantyStartDate, DateTime.utc(2026, 4, 20));
      expect(deliveredAgain['line-1']!.deliveredQtyThousandths, 1000);

      // Standalone deposit delivery reversal mirrors amounts; immediate standard auto-delivery blocked.
      final rev = accounting.buildDeliveryReversal(
        branchId: 'B1',
        deliveredGoodsNetPiasters: 40000,
        deliveredCostPiasters: 28000,
        commissionPiasters: 4000,
        deliveryFeePiasters: 5000,
        plumberId: 'plumb-1',
      );
      expect(rev.isBalanced, isTrue);
      expect(
        rev.lines.singleWhere((l) => l.accountCode == AccountCodes.customerDeposits).creditPiasters,
        49000,
      );
      final orig = accounting.buildDepositDeliveryRecognitionEntry(
        branchId: 'B1',
        deliveredGoodsNetPiasters: 40000,
        deliveredCostPiasters: 28000,
        commissionPiasters: 4000,
        deliveryFeePiasters: 5000,
        plumberId: 'plumb-1',
      );
      final revFromEntry = accounting.buildDeliveryReversal(
        saleType: 'deposit_reservation',
        originalDeliveryEntry: orig,
      );
      expect(revFromEntry.isBalanced, isTrue);
      expect(
        () => accounting.buildDeliveryReversal(
          saleType: 'standard',
          originalDeliveryEntry: orig,
        ),
        throwsStateError,
      );
    });
  });

  group('Round 3 #9: local_stock_deltas table shape & Part 2/Part 4 consistency', () {
    test('effective qty/reserved use only unconfirmed local_stock_deltas rows', () {
      final rows = [
        LocalStockDeltaRow(
          txUuid: 'tx-1',
          branchId: 'B1',
          productId: 'P1',
          qtyDeltaThousandths: -2000,
          reservedDeltaThousandths: -1000,
        ),
        LocalStockDeltaRow(
          txUuid: 'tx-2',
          branchId: 'B1',
          productId: 'P1',
          qtyDeltaThousandths: -500,
          reservedDeltaThousandths: 0,
          confirmed: true,
        ),
      ];
      final view = EffectiveLocalStockFromDeltaRows(
        serverQuantityThousandths: 10000,
        serverReservedQtyThousandths: 3000,
        rows: rows,
      );
      expect(view.effectiveQtyThousandths, 8000);
      expect(view.effectiveReservedQtyThousandths, 2000);
      rows[0].confirmed = true;
      final afterConfirm = EffectiveLocalStockFromDeltaRows(
        serverQuantityThousandths: 10000,
        serverReservedQtyThousandths: 3000,
        rows: rows,
      );
      expect(afterConfirm.effectiveQtyThousandths, 10000);
      expect(afterConfirm.effectiveReservedQtyThousandths, 3000);
    });
  });

  group('Round 3 #10: archived-year P&L snapshot vs retained 2022 chain', () {
    test('archived-year report reads carried_forward_snapshot and is unaffected by later live 2022 changes', () {
      final jeClosed2022 = ArchivableJournalEntry(
        id: 'je-closed-2022',
        invoiceId: 'inv-closed-2022',
        branchId: 'B1',
        businessDate: DateTime.utc(2022, 6, 10),
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 100000),
          JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 100000),
          JournalLineSpec(accountCode: AccountCodes.cogs, branchId: 'B1', debitPiasters: 60000),
          JournalLineSpec(accountCode: AccountCodes.inventory, branchId: 'B1', creditPiasters: 60000),
        ],
      );
      final jeRetained2022 = ArchivableJournalEntry(
        id: 'je-open-2022',
        invoiceId: 'inv-open-2022',
        branchId: 'B1',
        businessDate: DateTime.utc(2022, 8, 1),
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
            invoiceId: 'inv-closed-2022',
            clientTxUuid: 'tx-closed-2022',
            invoiceNumber: 'INV-2022-1',
            branchId: 'B1',
            customerId: 'C1',
            createdAt: DateTime.utc(2022, 6, 10),
            remainingDebtPiasters: 0,
            hasUnpaidInstallments: false,
            isPendingOrPartialDelivery: false,
            hasOpenConflict: false,
            lines: const [ArchivableSalesLine(id: 'l-closed-1', productId: 'P1')],
            deliveries: const [],
            payments: const [],
            returns: const [],
          ),
          ArchivableSalesChain(
            invoiceId: 'inv-open-2022',
            clientTxUuid: 'tx-open-2022',
            invoiceNumber: 'INV-2022-2',
            branchId: 'B1',
            customerId: 'C1',
            createdAt: DateTime.utc(2022, 8, 1),
            remainingDebtPiasters: 20000, // open -> retained even though 2022
            hasUnpaidInstallments: false,
            isPendingOrPartialDelivery: false,
            hasOpenConflict: false,
            lines: const [ArchivableSalesLine(id: 'l-open-1', productId: 'P1')],
            deliveries: const [],
            payments: const [],
            returns: const [],
          ),
        ],
        stockMovements: const [
          ArchivableStockMovement(id: 'm-closed', invoiceId: 'inv-closed-2022', branchId: 'B1', productId: 'P1', deltaQtyThousandths: -2000),
          ArchivableStockMovement(id: 'm-open', invoiceId: 'inv-open-2022', branchId: 'B1', productId: 'P1', deltaQtyThousandths: -1000),
        ],
        journalEntries: [jeClosed2022, jeRetained2022],
        customers: [PartyBalanceRecord(id: 'C1', name: 'عميل 1', balancePiasters: 20000, lastActivityAt: DateTime.utc(2022, 8, 1))],
        suppliers: const [],
        balances: const LedgerBalancesSnapshot(
          stockQuantities: {'B1:P1': 7000},
          customerBalances: {'C1': 20000},
          supplierBalances: {},
          plumberBalances: {},
          cashboxBalances: {'B1:1101': 150000},
          retainedEarningsPiasters: 60000,
        ),
      );

      final result = archiving.executeYearlyArchive(
        dataset: dataset,
        fiscalYear: 2022,
        cutoffDate: DateTime.utc(2023, 1, 1),
        asOfDate: DateTime.utc(2026, 12, 19),
        executedAt: DateTime.utc(2026, 12, 19),
        ownerId: 'owner-1',
        ownerApproved: true,
        archiveLogId: 'arch-2022',
        location1: 'local/a.json',
        location2: 'cloud/a.json',
      );
      // Only the closed chain was deleted; the retained open 2022 chain remains live.
      expect(result.archivedChains.map((c) => c.invoiceId), ['inv-closed-2022']);
      expect(dataset.salesChains.map((c) => c.invoiceId), ['inv-open-2022']);
      expect(
        result.log.carriedForwardSnapshot['archived_pnl_by_branch:B1:net_revenue_piasters'],
        150000,
      );
      expect(
        result.log.carriedForwardSnapshot['archived_pnl_by_branch:B1:cogs_and_variance_piasters'],
        90000,
      );
      expect(
        result.log.carriedForwardSnapshot['archived_pnl_by_branch:B1:net_profit_piasters'],
        60000,
      );

      // Archived-year report reads the snapshot (full 2022 = closed + retained).
      final archivedReport = archiving.computeArchivedYearProfitLoss(
        dataset: dataset,
        fiscalYear: 2022,
        branchId: 'B1',
      );
      expect(archivedReport.netRevenuePiasters, 150000);
      expect(archivedReport.cogsAndVariancePiasters, 90000);
      expect(archivedReport.netProfitPiasters, 60000);

      // Later live 2022 changes (e.g., the retained chain changes/extra journal) must not alter
      // the archived-year report because it reads the snapshot.
      dataset.journalEntries.add(ArchivableJournalEntry(
        id: 'je-live-late-2022',
        invoiceId: 'inv-open-2022',
        branchId: 'B1',
        businessDate: DateTime.utc(2022, 12, 30),
        lines: const [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 99900),
          JournalLineSpec(accountCode: AccountCodes.salesRevenue, branchId: 'B1', creditPiasters: 99900),
        ],
      ));
      final archivedAfterLiveChange = archiving.computeArchivedYearProfitLoss(
        dataset: dataset,
        fiscalYear: 2022,
        branchId: 'B1',
      );
      expect(archivedAfterLiveChange.netRevenuePiasters, 150000);
      expect(archivedAfterLiveChange.netProfitPiasters, 60000);
      // Live period report for 2022 now differs (only retained/open + new live journal).
      final live2022 = archiving.computePeriodProfitLoss(
        dataset: dataset,
        fromDate: DateTime.utc(2022, 1, 1),
        toDate: DateTime.utc(2022, 12, 31),
      );
      expect(live2022.netRevenuePiasters, 149900);
    });
  });

  group('Round 3 #11: chain-root deletion markers & cascade purge', () {
    test('one root marker purges whole local chain and blocks cascaded re-upload', () {
      final mirror = ClientLocalMirror();
      mirror.localChainsByInvoiceId['inv-archived'] = ArchivableSalesChain(
        invoiceId: 'inv-archived',
        clientTxUuid: 'tx-root',
        invoiceNumber: 'INV-1',
        branchId: 'B1',
        customerId: 'C1',
        createdAt: DateTime.utc(2022, 6, 10),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: [],
        deliveries: [],
        payments: [],
        returns: [],
      );
      mirror.localChainsByInvoiceId['inv-open'] = ArchivableSalesChain(
        invoiceId: 'inv-open',
        clientTxUuid: 'tx-open',
        invoiceNumber: 'INV-2',
        branchId: 'B1',
        customerId: 'C1',
        createdAt: DateTime.utc(2022, 7, 10),
        remainingDebtPiasters: 100,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: [],
        deliveries: [],
        payments: [],
        returns: [],
      );
      mirror.pendingOutboxTxById['ob-root'] = 'tx-root';
      mirror.pendingOutboxTxById['ob-child'] = 'tx-child-delivery';
      mirror.pendingOutboxTxById['ob-unrelated'] = 'tx-open';

      final marker = ArchiveDeletionMarker(
        archiveLogId: 'arch-2022',
        rootTable: 'sales_invoices',
        rootRecordId: 'inv-archived',
        rootClientTxUuid: 'tx-root',
        cascadeRules: const {
          'tables': {
            'sales_invoices': ['inv-archived'],
            'sales_invoice_items': ['li-1'],
            'deliveries': ['del-1'],
            'stock_movements': ['sm-1'],
            'journal_entries': ['je-1'],
          },
          'client_tx_uuids': ['tx-root', 'tx-child-delivery'],
        },
        deletedAt: DateTime.utc(2026, 12, 19),
      );
      expect(marker.cascadedTables, containsAll(['sales_invoices', 'deliveries', 'journal_entries']));
      expect(marker.cascadedClientTxUuids, ['tx-root', 'tx-child-delivery']);

      mirror.applyDeletionMarkers([marker]);
      expect(mirror.localChainsByInvoiceId.containsKey('inv-archived'), isFalse);
      expect(mirror.localChainsByInvoiceId.containsKey('inv-open'), isTrue);
      expect(mirror.blockedReuploadOutboxIds, {'ob-root', 'ob-child'});
      expect(mirror.pendingOutboxTxById.keys, ['ob-unrelated']);
      expect(mirror.knownArchivedTxUuids, containsAll(['tx-root', 'tx-child-delivery']));
    });
  });

  group('Round 3 #12: small items', () {
    test('payments with no invoice follow 2-year cutoff or customer balance/open invoice pull rule', () {
      const owner = SyncRoleScope.owner;
      const employee = SyncRoleScope.employee;
      final now = DateTime.utc(2026, 12, 14);
      final realPayments = [
        SyncPaymentDocMeta(
          id: 'pay-old-orphan-no-balance',
          serverCreatedAtUtc: DateTime.utc(2021, 1, 1),
          invoiceId: null,
        ),
        SyncPaymentDocMeta(
          id: 'pay-old-orphan-with-balance',
          serverCreatedAtUtc: DateTime.utc(2021, 2, 1),
          invoiceId: null,
          customerHasNonZeroBalanceOrOpenInvoice: true,
        ),
        SyncPaymentDocMeta(
          id: 'pay-recent-orphan',
          serverCreatedAtUtc: DateTime.utc(2026, 5, 1),
          invoiceId: null,
        ),
      ];
      expect(
        filterPaymentsForPull(serverPayments: realPayments, scope: employee, nowUtc: now)
            .map((p) => p.id),
        ['pay-old-orphan-with-balance', 'pay-recent-orphan'],
      );
      expect(
        filterPaymentsForPull(serverPayments: realPayments, scope: owner, nowUtc: now).length,
        3,
      );
    });

    test('Owner voiding rejected dependency voids held dependents transitively and retains physical deltas', () {
      final queue = [
        const OutboxEntry(
          id: 'o1',
          clientTxUuid: 'tx-root',
          eventType: 'sync_sale',
          status: OutboxStatus.rejectedReview,
        ),
        const OutboxEntry(
          id: 'o2',
          clientTxUuid: 'tx-child',
          dependsOnTxUuid: 'tx-root',
          eventType: 'sync_delivery',
          status: OutboxStatus.heldDependency,
        ),
        const OutboxEntry(
          id: 'o3',
          clientTxUuid: 'tx-grand',
          dependsOnTxUuid: 'tx-child',
          eventType: 'sync_sale',
          status: OutboxStatus.heldDependency,
        ),
        const OutboxEntry(
          id: 'o4',
          clientTxUuid: 'tx-independent',
          eventType: 'sync_sale',
          status: OutboxStatus.pending,
        ),
      ];
      final result = voidRejectedDependency(queue: queue, rejectedTxUuid: 'tx-root');
      expect(result.conflictType, SyncConflictTypes.dependencyVoided);
      expect(result.voidedTxUuids.toSet(), {'tx-child', 'tx-grand'});
      expect(result.retainPhysicalStockDeltasForReconciliation, isTrue);
      final byTx = {for (final e in result.entries) e.clientTxUuid: e};
      expect(byTx['tx-child']!.status, OutboxStatus.voidedDependency);
      expect(byTx['tx-grand']!.status, OutboxStatus.voidedDependency);
      expect(byTx['tx-child']!.errorReason, 'dependency_voided');
      expect(byTx['tx-independent']!.status, OutboxStatus.pending);

      // Local physical deltas of voided dependency remain unconfirmed for reconciliation.
      final stock = EffectiveLocalStock(serverQtyThousandths: 10000);
      stock.recordLocalPendingOp(
        clientTxUuid: 'tx-child',
        qtyDeltaThousandths: -1000,
        goodsPhysicallyMoved: true,
      );
      stock.markRejectedOrHeld(
        clientTxUuid: 'tx-child',
        status: OutboxStatus.heldDependency,
        goodsPhysicallyMoved: true,
      );
      stock.markVoidedDependency(clientTxUuid: 'tx-child', goodsPhysicallyMoved: true);
      expect(stock.effectiveSellableQtyThousandths, 9000);
      expect(stock.voidedReconciliationTxUuids, ['tx-child']);

      stock.recordLocalPendingOp(
        clientTxUuid: 'tx-nonphysical',
        qtyDeltaThousandths: 0,
        goodsPhysicallyMoved: false,
      );
      stock.markVoidedDependency(clientTxUuid: 'tx-nonphysical', goodsPhysicallyMoved: false);
      expect(stock.voidedReconciliationTxUuids, ['tx-child']);
    });

    test('Owner cash-out attaches to branch open shift or is blocked with open a shift first', () {
      final coord = OfflineShiftCoordinator();
      expect(
        () => coord.recordOwnerCashoutForBranch(branchId: 'B1', cashAmountPiasters: 10000),
        throwsStateError,
      );
      coord.syncShiftOpen(CashboxShiftRecord(
        id: 'shift-b1',
        clientTxUuid: 'tx-sh-b1',
        branchId: 'B1',
        openedBy: 'emp-1',
        openedAt: DateTime.utc(2026, 12, 19, 8),
        openingCashPiasters: 100000,
        status: ShiftStatus.open,
      ));
      final shiftId = coord.recordOwnerCashoutForBranch(
        branchId: 'B1',
        cashAmountPiasters: 10000,
      );
      expect(shiftId, 'shift-b1');
      expect(coord.shiftsById['shift-b1']!.ownerCashoutTotalPiasters, 10000);
      // No open shift for branch B2 -> blocked.
      expect(
        () => coord.recordOwnerCashoutForBranch(branchId: 'B2', cashAmountPiasters: 5000),
        throwsStateError,
      );
    });

    test('quotation converts on client at current local prices and is sent as normal sync_sale', () {
      final result = convertQuotationAtCurrentPrices(
        quotationId: 'quote-1',
        lines: const [
          QuotationConversionLineInput(
            productId: 'P1',
            quantityThousandths: 2500,
            quotedUnitPricePiasters: 10000,
          ),
        ],
        currentLocalUnitPricesByProductId: const {'P1': 12000},
      );
      expect(result.eventType, 'sync_sale');
      expect(result.convertedOnClient, isTrue);
      final line = result.lines.single;
      expect(line.quotedUnitPricePiasters, 10000);
      expect(line.currentLocalUnitPricePiasters, 12000);
      expect(line.lineTotalPiasters, 30000);
      expect(result.subtotalPiasters, 30000);
      expect(
        () => convertQuotationAtCurrentPrices(
          quotationId: 'quote-1',
          lines: const [
            QuotationConversionLineInput(
              productId: 'missing',
              quantityThousandths: 1000,
              quotedUnitPricePiasters: 10000,
            ),
          ],
          currentLocalUnitPricesByProductId: const {},
        ),
        throwsStateError,
      );
    });

    test('fixed commission stored in integer piasters; percentage in basis points', () {
      expect(
        accounting.computePlumberCommission(
          commissionType: 'fixed',
          netGoodsSubtotalPiasters: 100000,
          fixedPiasters: 7500,
        ),
        7500,
      );
      expect(
        accounting.computePlumberCommission(
          commissionType: 'percent',
          netGoodsSubtotalPiasters: 100000,
          percentBasisPoints: 500,
        ),
        5000,
      );
      expect(
        accounting.computePlumberCommission(
          commissionType: 'percent',
          netGoodsSubtotalPiasters: 10000,
          percentBasisPoints: 333,
        ),
        333,
      );
      expect(
        accounting.computePlumberCommission(
          commissionType: 'none',
          netGoodsSubtotalPiasters: 100000,
          fixedPiasters: 7500,
        ),
        0,
      );
      expect(
        () => accounting.computePlumberCommission(
          commissionType: 'fixed',
          netGoodsSubtotalPiasters: 100000,
          fixedPiasters: -1,
        ),
        throwsArgumentError,
      );
      expect(
        () => accounting.computePlumberCommission(
          commissionType: 'percent',
          netGoodsSubtotalPiasters: 100000,
          percentBasisPoints: 10001,
        ),
        throwsArgumentError,
      );
    });

    test('customer credit balances at opening: negative signed balance posts Cr 1201 / Dr 3101', () {
      final debit = accounting.buildOpeningCustomerBalanceEntry(
        branchId: 'B1',
        signedBalancePiasters: 30000,
      );
      expect(debit.isBalanced, isTrue);
      expect(
        debit.lines
            .singleWhere((l) => l.accountCode == AccountCodes.accountsReceivable)
            .debitPiasters,
        30000,
      );
      expect(
        debit.lines
            .singleWhere((l) => l.accountCode == AccountCodes.openingEquity)
            .creditPiasters,
        30000,
      );
      final credit = accounting.buildOpeningCustomerBalanceEntry(
        branchId: 'B1',
        signedBalancePiasters: -20000,
      );
      expect(credit.isBalanced, isTrue);
      expect(
        credit.lines
            .singleWhere((l) => l.accountCode == AccountCodes.openingEquity)
            .debitPiasters,
        20000,
      );
      expect(
        credit.lines
            .singleWhere((l) => l.accountCode == AccountCodes.accountsReceivable)
            .creditPiasters,
        20000,
      );
      expect(
        () => accounting.buildOpeningCustomerBalanceEntry(
          branchId: 'B1',
          signedBalancePiasters: 0,
        ),
        throwsArgumentError,
      );
    });

    test('design docs contain applied note, single 3.3 section, and credit_limit_exceeded naming', () {
      final architecture = File(
        'agent files/phase 1 and phase 2/phase2_architecture_and_rules.md',
      ).readAsStringSync();
      final accountingDoc = File(
        'agent files/phase 1 and phase 2/phase2_accounting_and_permissions.md',
      ).readAsStringSync();
      final schemas = File(
        'agent files/phase 1 and phase 2/phase2_database_schemas.md',
      ).readAsStringSync();
      final sync = File(
        'agent files/phase 1 and phase 2/phase2_sync_and_acceptance.md',
      ).readAsStringSync();

      expect(
        architecture.toLowerCase(),
        contains('decisions applied, accountant sign-off pending'),
      );
      expect(
        accountingDoc.toLowerCase(),
        contains('decisions applied, accountant sign-off pending'),
      );
      expect(RegExp(r'^### 3\.3 ', multiLine: true).allMatches(architecture).length, 1);
      expect(schemas, contains('credit_limit_exceeded_flagged'));
      expect(schemas, isNot(contains('credit_limit_flagged')));
      expect(sync, contains("refund_payment_method"));
      expect(sync, contains('local_stock_deltas(tx_uuid, branch_id, product_id, qty_delta, reserved_delta, confirmed)'));
      for (final doc in [architecture, schemas, sync]) {
        expect(doc, contains('local_stock_deltas'));
      }
    });
  });
}
