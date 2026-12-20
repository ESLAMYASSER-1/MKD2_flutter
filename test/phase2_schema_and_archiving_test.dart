import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/domain/accounting/accounting_journal_spec.dart';
import 'package:shop_manager/domain/archiving/archiving_engine.dart';
import 'package:shop_manager/domain/phase2_rules.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('Part 2 #1: stock_movements uniqueness allows same product on multiple lines & blocks retry duplicates', () {
    final db = sqlite3.openInMemory();
    try {
      db.execute('''
        CREATE TABLE stock_movements (
          id TEXT PRIMARY KEY,
          client_tx_uuid TEXT NOT NULL,
          document_line_id TEXT NOT NULL,
          product_id TEXT NOT NULL,
          movement_type TEXT NOT NULL,
          delta_qty INTEGER NOT NULL,
          UNIQUE(client_tx_uuid, document_line_id, product_id, movement_type)
        );
      ''');

      // Same product ('seat-1') sold once standalone (line-1) and once as a separate line (line-2).
      db.execute('''
        INSERT INTO stock_movements VALUES
          ('m1', 'tx-100', 'line-1', 'seat-1', 'sale', -1000),
          ('m2', 'tx-100', 'line-2', 'seat-1', 'sale', -1000),
          ('m3', 'tx-100', 'line-2', 'bowl-1', 'sale', -1000);
      ''');

      // Retry of the exact same transaction with INSERT OR IGNORE must create 0 duplicates.
      db.execute('''
        INSERT OR IGNORE INTO stock_movements VALUES
          ('m1-dup', 'tx-100', 'line-1', 'seat-1', 'sale', -1000),
          ('m2-dup', 'tx-100', 'line-2', 'seat-1', 'sale', -1000);
      ''');

      final count = db.select('SELECT count(*) AS cnt FROM stock_movements').first['cnt'] as int;
      expect(count, 3);
    } finally {
      db.close();
    }
  });

  test('Part 2 #2: Cost & WAC tables are strictly excluded from employee sync scopes', () {
    final empTables = SyncTableCatalog.tablesForScope(SyncRoleScope.employee);
    final purchaserTables = SyncTableCatalog.tablesForScope(SyncRoleScope.purchaserEmployee);
    final ownerTables = SyncTableCatalog.tablesForScope(SyncRoleScope.owner);

    for (final secretTable in const [
      'branch_stock_costs',
      'sales_invoice_item_costs',
      'stock_movement_costs',
      'branch_transfer_item_costs',
      'sales_return_item_costs',
      'inventory_adjustment_item_costs',
      'journal_entries',
      'journal_lines',
    ]) {
      expect(empTables.contains(secretTable), isFalse);
      expect(purchaserTables.contains(secretTable), isFalse);
      expect(ownerTables.contains(secretTable), isTrue);
    }

    expect(empTables.contains('product_costs'), isFalse);
    expect(purchaserTables.contains('product_costs'), isTrue);
    expect(purchaserTables.contains('purchases'), isTrue);
  });

  test('Part 2 #3: Per-line source_branch_id calculates COGS from each line source WAC without altering B1 WAC', () {
    final result = computeMixedBranchInvoiceCogs(
      invoicingBranchId: 'B1',
      lines: const [
        LineFulfillmentInput(
          lineId: 'l1',
          productId: 'p1',
          sourceBranchId: 'B1',
          qtyThousandths: 2000,
          netLineRevenuePiasters: 30000,
        ),
        LineFulfillmentInput(
          lineId: 'l2',
          productId: 'p1',
          sourceBranchId: 'B2',
          qtyThousandths: 3000,
          netLineRevenuePiasters: 50000,
        ),
      ],
      stockStates: const {
        ('B1', 'p1'): BranchInventoryState(quantityThousandths: 10000, wacPiasters: 10000),
        ('B2', 'p1'): BranchInventoryState(quantityThousandths: 6000, wacPiasters: 14000),
      },
    );

    expect(result.lineCogsPiasters['l1'], 20000); // 2 × B1 WAC 10000
    expect(result.lineCogsPiasters['l2'], 42000); // 3 × B2 WAC 14000
    expect(result.totalCogsPiasters, 62000);
    expect(result.updatedBranchStates['B1:p1']!.quantityThousandths, 8000);
    expect(result.updatedBranchStates['B1:p1']!.wacPiasters, 10000);
    expect(result.updatedBranchStates['B2:p1']!.quantityThousandths, 3000);
  });

  test('Part 2 #4: Offline shift collision merges 2nd shift into 1st, loses 0 movements, and alerts Owner', () {
    final coordinator = OfflineShiftCoordinator();

    final r1 = coordinator.syncShiftOpen(CashboxShiftRecord(
      id: 'shift-pc1',
      clientTxUuid: 'tx-s1',
      branchId: 'B1',
      openedBy: 'emp-1',
      openedAt: DateTime.utc(2026, 12, 14, 7, 0),
      openingCashPiasters: 100000,
      status: ShiftStatus.open,
    ));
    expect(r1.wasMerged, isFalse);

    final r2 = coordinator.syncShiftOpen(CashboxShiftRecord(
      id: 'shift-pc2',
      clientTxUuid: 'tx-s2',
      branchId: 'B1',
      openedBy: 'emp-2',
      openedAt: DateTime.utc(2026, 12, 14, 7, 5),
      openingCashPiasters: 100000,
      status: ShiftStatus.open,
    ));
    expect(r2.wasMerged, isTrue);
    expect(r2.canonicalShift.id, 'shift-pc1');
    expect(r2.storedShift.status, ShiftStatus.merged);
    expect(r2.storedShift.mergedIntoShiftId, 'shift-pc1');
    expect(r2.ownerAlertType, 'offline_shift_merged');
    expect(coordinator.ownerAlerts.length, 1);

    // Movements created offline under shift-pc2 re-link cleanly to shift-pc1.
    coordinator.syncMovement(const CashboxMovementRecord(
      id: 'cm-1',
      branchId: 'B1',
      shiftId: 'shift-pc2',
      amountPiasters: 45000,
    ));
    expect(coordinator.movements.single.shiftId, 'shift-pc1');
    expect(coordinator.movements.single.originalLocalShiftId, 'shift-pc2');
    expect(coordinator.movements.single.amountPiasters, 45000);
  });

  test('Part 2 #6 & #7: Partial/full deliveries record history and start per-line warranty on first delivery date', () {
    var lines = {
      'item-1': const InvoiceLineWarrantyState(
        lineId: 'item-1',
        productId: 'p1',
        orderedQtyThousandths: 2000,
        warrantyMonths: 24,
      ),
      'item-2': const InvoiceLineWarrantyState(
        lineId: 'item-2',
        productId: 'p2',
        orderedQtyThousandths: 1000,
        warrantyMonths: 12,
      ),
    };

    // Deposit created earlier -> no warranty dates yet.
    expect(lines['item-1']!.warrantyStartDate, isNull);
    expect(lines['item-2']!.warrantyStartDate, isNull);

    // Partial Delivery 1 on 2026-02-10 for 1 of 2 units of item-1.
    lines = applyDeliveryToInvoiceLines(
      currentLines: lines,
      delivery: DeliveryDocumentRecord(
        id: 'del-1',
        invoiceId: 'inv-1',
        branchId: 'B1',
        employeeId: 'emp-1',
        deliveryDate: DateTime.utc(2026, 2, 10, 14, 30),
        lines: const [
          DeliveryLineInput(invoiceItemId: 'item-1', productId: 'p1', qtyThousandths: 1000),
        ],
      ),
    );
    expect(lines['item-1']!.deliveredQtyThousandths, 1000);
    expect(lines['item-1']!.warrantyStartDate, DateTime.utc(2026, 2, 10));
    expect(lines['item-1']!.warrantyEndDate, DateTime.utc(2028, 2, 10));
    expect(lines['item-2']!.warrantyStartDate, isNull);

    // Delivery 2 on 2026-03-15 for remaining item-1 + item-2.
    lines = applyDeliveryToInvoiceLines(
      currentLines: lines,
      delivery: DeliveryDocumentRecord(
        id: 'del-2',
        invoiceId: 'inv-1',
        branchId: 'B1',
        employeeId: 'emp-2',
        deliveryDate: DateTime.utc(2026, 3, 15, 11, 0),
        lines: const [
          DeliveryLineInput(invoiceItemId: 'item-1', productId: 'p1', qtyThousandths: 1000),
          DeliveryLineInput(invoiceItemId: 'item-2', productId: 'p2', qtyThousandths: 1000),
        ],
      ),
    );
    // item-1 retains its FIRST delivery warranty start date.
    expect(lines['item-1']!.deliveredQtyThousandths, 2000);
    expect(lines['item-1']!.warrantyStartDate, DateTime.utc(2026, 2, 10));
    expect(lines['item-1']!.warrantyEndDate, DateTime.utc(2028, 2, 10));
    // item-2 warranty starts on 2026-03-15.
    expect(lines['item-2']!.warrantyStartDate, DateTime.utc(2026, 3, 15));
    expect(lines['item-2']!.warrantyEndDate, DateTime.utc(2027, 3, 15));
  });

  test('Part 2 #8: Multi-year archiving archives closed chains, blocks open items, syncs deletion markers, prevents re-upload, and preserves balances', () {
    const engine = ArchivingEngine();
    final cutoff = DateTime.utc(2024, 1, 1); // Start of 2026 -> archive < 2024-01-01 (2022 & 2023)
    final asOf = DateTime.utc(2026, 1, 2);

    // Generate 4 years (2022–2025) of chains with closed & open cases.
    final chains = <ArchivableSalesChain>[
      // 2022 closed chain with delivery, payment, and return -> ELIGIBLE
      ArchivableSalesChain(
        invoiceId: 'inv-2022-closed',
        clientTxUuid: 'tx-inv-2022-1',
        invoiceNumber: 'B1-W1-220001',
        branchId: 'B1',
        customerId: 'cust-inactive-0',
        createdAt: DateTime.utc(2022, 5, 10),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: [
          ArchivableSalesLine(
            id: 'l-22-1',
            productId: 'p1',
            warrantyEndDate: DateTime.utc(2024, 5, 10), // expired before 2026-01-02
          ),
        ],
        deliveries: [
          ArchivableDelivery(
            id: 'del-22-1',
            clientTxUuid: 'tx-del-22-1',
            createdAt: DateTime.utc(2022, 5, 10),
          ),
        ],
        payments: [
          ArchivablePayment(
            id: 'pay-22-1',
            clientTxUuid: 'tx-pay-22-1',
            createdAt: DateTime.utc(2022, 5, 10),
          ),
        ],
        returns: [
          ArchivableReturn(
            id: 'ret-22-1',
            clientTxUuid: 'tx-ret-22-1',
            createdAt: DateTime.utc(2022, 5, 12),
          ),
        ],
      ),
      // 2023 closed chain -> ELIGIBLE
      ArchivableSalesChain(
        invoiceId: 'inv-2023-closed',
        clientTxUuid: 'tx-inv-2023-1',
        invoiceNumber: 'B2-W1-230001',
        branchId: 'B2',
        customerId: 'cust-inactive-0',
        createdAt: DateTime.utc(2023, 8, 1),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: [
          ArchivableSalesLine(
            id: 'l-23-1',
            productId: 'p2',
            warrantyEndDate: DateTime.utc(2025, 8, 1),
          ),
        ],
      ),
      // 2022 invoice with ACTIVE 5-year warranty expiring 2027 -> MUST NOT ARCHIVE
      ArchivableSalesChain(
        invoiceId: 'inv-2022-active-warranty',
        clientTxUuid: 'tx-inv-2022-w',
        invoiceNumber: 'B1-W1-220099',
        branchId: 'B1',
        customerId: 'cust-active-w',
        createdAt: DateTime.utc(2022, 6, 1),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: [
          ArchivableSalesLine(
            id: 'l-22-w',
            productId: 'p1',
            warrantyEndDate: DateTime.utc(2027, 6, 1),
          ),
        ],
      ),
      // 2023 invoice with unpaid installment -> MUST NOT ARCHIVE
      ArchivableSalesChain(
        invoiceId: 'inv-2023-open-inst',
        clientTxUuid: 'tx-inv-2023-inst',
        invoiceNumber: 'B1-W1-230088',
        branchId: 'B1',
        customerId: 'cust-debtor',
        createdAt: DateTime.utc(2023, 11, 1),
        remainingDebtPiasters: 50000,
        hasUnpaidInstallments: true,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: const [ArchivableSalesLine(id: 'l-23-inst', productId: 'p1')],
      ),
      // 2023 deposit pending delivery -> MUST NOT ARCHIVE
      ArchivableSalesChain(
        invoiceId: 'inv-2023-deposit',
        clientTxUuid: 'tx-inv-2023-dep',
        invoiceNumber: 'B1-W1-230077',
        branchId: 'B1',
        customerId: 'cust-inactive-0',
        createdAt: DateTime.utc(2023, 12, 1),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: true,
        hasOpenConflict: false,
        lines: const [ArchivableSalesLine(id: 'l-23-dep', productId: 'p1')],
      ),
      // 2024 & 2025 chains -> within last 2 years -> MUST NOT ARCHIVE
      ArchivableSalesChain(
        invoiceId: 'inv-2024',
        clientTxUuid: 'tx-inv-2024-1',
        invoiceNumber: 'B1-W1-240001',
        branchId: 'B1',
        createdAt: DateTime.utc(2024, 3, 1),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: const [ArchivableSalesLine(id: 'l-24', productId: 'p1')],
      ),
      ArchivableSalesChain(
        invoiceId: 'inv-2025',
        clientTxUuid: 'tx-inv-2025-1',
        invoiceNumber: 'B1-W1-250001',
        branchId: 'B1',
        createdAt: DateTime.utc(2025, 7, 1),
        remainingDebtPiasters: 0,
        hasUnpaidInstallments: false,
        isPendingOrPartialDelivery: false,
        hasOpenConflict: false,
        lines: const [ArchivableSalesLine(id: 'l-25', productId: 'p1')],
      ),
    ];

    final snapshot = LedgerBalancesSnapshot(
      stockQuantities: const {'B1:p1': 24000, 'B2:p2': 15000},
      customerBalances: const {
        'cust-inactive-0': 0,
        'cust-debtor': 50000,
        'cust-active-w': 0,
      },
      supplierBalances: const {'supp-old-0': 0, 'supp-open': 120000},
      plumberBalances: const {'plumber-1': 15000},
      cashboxBalances: const {'B1:1101': 850000, 'B2:1101': 420000},
      retainedEarningsPiasters: 1950000,
    );

    final stockMovements = <ArchivableStockMovement>[
      const ArchivableStockMovement(
        id: 'sm-22-1',
        invoiceId: 'inv-2022-closed',
        branchId: 'B1',
        productId: 'p1',
        deltaQtyThousandths: -2000,
      ),
      const ArchivableStockMovement(
        id: 'sm-23-1',
        invoiceId: 'inv-2023-closed',
        branchId: 'B2',
        productId: 'p2',
        deltaQtyThousandths: -3000,
      ),
      const ArchivableStockMovement(
        id: 'sm-24-1',
        invoiceId: 'inv-2024',
        branchId: 'B1',
        productId: 'p1',
        deltaQtyThousandths: -1000,
      ),
    ];

    final journalEntries = <ArchivableJournalEntry>[
      const ArchivableJournalEntry(
        id: 'je-22-1',
        invoiceId: 'inv-2022-closed',
        branchId: 'B1',
        lines: [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B1', debitPiasters: 50000),
          JournalLineSpec(accountCode: AccountCodes.retainedEarnings, branchId: 'B1', creditPiasters: 50000),
        ],
      ),
      const ArchivableJournalEntry(
        id: 'je-23-1',
        invoiceId: 'inv-2023-closed',
        branchId: 'B2',
        lines: [
          JournalLineSpec(accountCode: AccountCodes.cashPhysical, branchId: 'B2', debitPiasters: 30000),
          JournalLineSpec(accountCode: AccountCodes.retainedEarnings, branchId: 'B2', creditPiasters: 30000),
        ],
      ),
    ];

    // Record pre-archive movement sums and ledger sums per branch/account/party.
    final preMovementSumB1 = stockMovements
        .where((m) => m.branchId == 'B1' && m.productId == 'p1')
        .fold<int>(0, (s, m) => s + m.deltaQtyThousandths);
    final preCashB1 = journalEntries
        .expand((j) => j.lines)
        .where((l) => l.branchId == 'B1' && l.accountCode == AccountCodes.cashPhysical)
        .fold<int>(0, (s, l) => s + l.debitPiasters - l.creditPiasters);

    final dataset = ServerArchiveDataset(
      closedFiscalYears: {2022}, // 2023 NOT closed yet!
      syncedWorkstations: {'B1-W1', 'B2-W1'},
      allRegisteredWorkstations: {'B1-W1', 'B2-W1'},
      salesChains: chains,
      stockMovements: stockMovements,
      journalEntries: journalEntries,
      customers: [
        PartyBalanceRecord(
          id: 'cust-inactive-0',
          name: 'عميل قديم صفر',
          balancePiasters: 0,
          lastActivityAt: DateTime.utc(2023, 8, 1),
        ),
        PartyBalanceRecord(
          id: 'cust-debtor',
          name: 'عميل مديون',
          balancePiasters: 50000,
          lastActivityAt: DateTime.utc(2023, 11, 1),
        ),
        PartyBalanceRecord(
          id: 'cust-active-w',
          name: 'عميل ضمان ساري',
          balancePiasters: 0,
          lastActivityAt: DateTime.utc(2022, 6, 1),
        ),
      ],
      suppliers: [
        PartyBalanceRecord(
          id: 'supp-old-0',
          name: 'مورد قديم صفر',
          balancePiasters: 0,
          lastActivityAt: DateTime.utc(2023, 2, 1),
        ),
        PartyBalanceRecord(
          id: 'supp-open',
          name: 'مورد له رصيد',
          balancePiasters: 120000,
          lastActivityAt: DateTime.utc(2023, 3, 1),
        ),
      ],
      balances: snapshot,
    );

    // Must fail if fiscalYear 2023 has not run year-end closing (3301).
    expect(
      () => engine.executeYearlyArchive(
        dataset: dataset,
        archiveLogId: 'arch-2023',
        fiscalYear: 2023,
        cutoffDate: cutoff,
        asOfDate: asOf,
        ownerId: 'owner-1',
        ownerApproved: true,
        location1: 'C:/Backups/archive_2023.enc',
        location2: 'E:/USB/archive_2023.enc',
        executedAt: asOf,
      ),
      throwsStateError,
    );

    // Close 2023, then run archiving.
    dataset.closedFiscalYears.add(2023);
    final result = engine.executeYearlyArchive(
      dataset: dataset,
      archiveLogId: 'arch-2023',
      fiscalYear: 2023,
      cutoffDate: cutoff,
      asOfDate: asOf,
      ownerId: 'owner-1',
      ownerApproved: true,
      location1: 'C:/Backups/archive_2023.enc',
      location2: 'E:/USB/archive_2023.enc',
      executedAt: asOf,
    );

    expect(result.log.verifiedReadable, isTrue);
    expect(result.archivedChains.map((c) => c.invoiceId).toSet(), {
      'inv-2022-closed',
      'inv-2023-closed',
    });
    // Round 3 #11: ONE deletion marker per archived chain root (2 chains), each carrying
    // cascade rules instead of per-row markers (previously 9 rows -> now 2 root markers).
    expect(result.markers.length, 2);
    expect(
      result.markers.map((m) => m.rootRecordId).toSet(),
      {'inv-2022-closed', 'inv-2023-closed'},
    );
    expect(result.markers.every((m) => m.rootTable == 'sales_invoices'), isTrue);
    final marker2022 =
        result.markers.singleWhere((m) => m.rootRecordId == 'inv-2022-closed');
    expect(marker2022.cascadedClientTxUuids, containsAll([
      'tx-inv-2022-1',
      'tx-del-22-1',
      'tx-pay-22-1',
      'tx-ret-22-1',
    ]));
    expect(
      (marker2022.cascadeRules['tables'] as Map)['stock_movements'],
      ['sm-22-1'],
    );
    expect(
      (marker2022.cascadeRules['tables'] as Map)['journal_entries'],
      ['je-22-1'],
    );
    expect(result.log.rowsDeletedCount, 9); // actual deleted rows still counted
    // Cascaded child tx UUIDs are blocked from stale re-upload as well.
    expect(engine.acceptClientUpload(dataset, 'tx-del-22-1'), isFalse);
    // Blocker 1: Carried-forward stock movements & balanced journals preserve SUM(movements) & ledger totals!
    expect(result.carriedForwardMovements.length, 2);
    expect(result.carriedForwardJournals.length, 2);
    for (final cfJe in result.carriedForwardJournals) {
      expect(cfJe.isBalanced, isTrue);
    }
    final postMovementSumB1 = dataset.stockMovements
        .where((m) => m.branchId == 'B1' && m.productId == 'p1')
        .fold<int>(0, (s, m) => s + m.deltaQtyThousandths);
    final postCashB1 = [
      ...dataset.journalEntries.expand((j) => j.lines),
      ...dataset.carriedForwardJournals.expand((j) => j.lines),
    ]
        .where((l) => l.branchId == 'B1' && l.accountCode == AccountCodes.cashPhysical)
        .fold<int>(0, (s, l) => s + l.debitPiasters - l.creditPiasters);
    expect(postMovementSumB1, preMovementSumB1);
    expect(postCashB1, preCashB1);
    expect(dataset.salesChains.map((c) => c.invoiceId).toSet(), {
      'inv-2022-active-warranty',
      'inv-2023-open-inst',
      'inv-2023-deposit',
      'inv-2024',
      'inv-2025',
    });

    // Customers & suppliers are NEVER deleted; only 0-balance inactive ones with no retained chains are hidden.
    expect(dataset.customers.length, 3);
    expect(
      dataset.customers.singleWhere((c) => c.id == 'cust-inactive-0').isArchivedHidden,
      isFalse, // still referenced by retained inv-2023-deposit!
    );
    expect(
      dataset.customers.singleWhere((c) => c.id == 'cust-debtor').isArchivedHidden,
      isFalse,
    );
    expect(
      dataset.suppliers.singleWhere((s) => s.id == 'supp-old-0').isArchivedHidden,
      isTrue,
    );
    expect(
      dataset.suppliers.singleWhere((s) => s.id == 'supp-open').isArchivedHidden,
      isFalse,
    );

    // Pre/post balances must match identically.
    expect(result.balancesAfter.toFlatMap(), equals(result.balancesBefore.toFlatMap()));

    // Client applies deletion markers -> purges local invoices & blocks stale re-upload.
    final clientPc = ClientLocalMirror();
    for (final c in chains) {
      clientPc.localChainsByInvoiceId[c.invoiceId] = c;
    }
    clientPc.pendingOutboxTxById['stale-outbox-1'] = 'tx-inv-2022-1';
    clientPc.applyDeletionMarkers(result.markers);

    expect(clientPc.localChainsByInvoiceId.containsKey('inv-2022-closed'), isFalse);
    expect(clientPc.localChainsByInvoiceId.containsKey('inv-2023-closed'), isFalse);
    expect(clientPc.localChainsByInvoiceId.containsKey('inv-2022-active-warranty'), isTrue);
    expect(clientPc.blockedReuploadOutboxIds, contains('stale-outbox-1'));
    expect(engine.acceptClientUpload(dataset, 'tx-inv-2022-1'), isFalse);
    expect(engine.acceptClientUpload(dataset, 'tx-new-2026'), isTrue);
  });

  test('Part 4 #1: Non-blocking outbox moves rejected op to owner review, holds dependents, pushes independents, and retries transient errors', () {
    final queue = [
      const OutboxEntry(id: 'o1', clientTxUuid: 'tx-inv-bad', eventType: 'sync_sale'),
      const OutboxEntry(
        id: 'o2',
        clientTxUuid: 'tx-ret-dep',
        dependsOnTxUuid: 'tx-inv-bad',
        eventType: 'sync_sales_return',
      ),
      const OutboxEntry(id: 'o3', clientTxUuid: 'tx-inv-good', eventType: 'sync_sale'),
      const OutboxEntry(id: 'o4', clientTxUuid: 'tx-inv-temp', eventType: 'sync_sale'),
    ];

    final report = processOutboxQueue(
      queue: queue,
      pushFn: (entry) {
        if (entry.clientTxUuid == 'tx-inv-bad') {
          return PushAttemptOutcome.permanentRejection;
        }
        if (entry.clientTxUuid == 'tx-inv-temp') {
          return PushAttemptOutcome.transientError;
        }
        return PushAttemptOutcome.committed;
      },
    );

    expect(report.ownerReviewListTxUuids, ['tx-inv-bad']);
    expect(report.syncedCount, 1);
    expect(report.entries[0].status, OutboxStatus.rejectedReview);
    expect(report.entries[1].status, OutboxStatus.heldDependency);
    expect(report.entries[2].status, OutboxStatus.synced);
    expect(report.entries[3].status, OutboxStatus.pending);
    expect(report.entries[3].retryCount, 1);
  });

  test('Blocker 2 & Part 4 #2: Commit-serialized sync_seq prevents T1/T2 interleaving skips, advances on UPDATEs, and detects daily count mismatches', () {
    final store = CommitSerializedSyncStore();
    // T1 starts earlier; T2 starts later but commits first under commit-end advisory lock.
    // Because sync_seq is assigned under the commit lock, T2 gets 101 and T1 gets 102 in exact commit order!
    final c1 = store.commitWrite(const PendingWriteTx(
      txId: 'T2',
      rowId: 'inv-2',
      payload: 'created-by-T2',
      isUpdate: false,
    ));
    final pulledAtT2 = store.pullAfter(100);
    expect(pulledAtT2.map((r) => r.syncSeq).toList(), [101]);

    final c2 = store.commitWrite(const PendingWriteTx(
      txId: 'T1',
      rowId: 'inv-1',
      payload: 'created-by-T1',
      isUpdate: false,
    ));
    expect(c1.syncSeq, 101);
    expect(c2.syncSeq, 102);
    final pulledAtT1 = store.pullAfter(101);
    expect(pulledAtT1.map((r) => r.syncSeq).toList(), [102]);

    // UPDATE on existing row inv-2 advances sync_seq to 103 so incremental pulls pick up updates!
    final updated = store.commitWrite(const PendingWriteTx(
      txId: 'T3',
      rowId: 'inv-2',
      payload: 'warranty-activated',
      isUpdate: true,
    ));
    expect(updated.syncSeq, 103);
    expect(updated.version, 2);
    expect(store.pullAfter(102).single.payload, 'warranty-activated');

    final mismatches = findDailyRecordCountMismatches(
      localCounts: const {'sales_invoices': 120, 'sales_payments': 95},
      serverCounts: const {'sales_invoices': 121, 'sales_payments': 95},
    );
    expect(mismatches, {'sales_invoices': (120, 121)});
  });

  test('Part 4 #3, #4 & #5: 14-day return uses return date, rejects qty > sold, cross-branch return requires online, products owner+online only', () {
    // Made on day 10, synced later -> accepted
    expect(
      evaluateSalesReturnPolicy(
        invoiceCreatedAtUtc: DateTime.utc(2026, 12, 1),
        returnMadeAtUtc: DateTime.utc(2026, 12, 11),
        soldQtyThousandths: 5000,
        alreadyReturnedQtyThousandths: 2000,
        requestedReturnQtyThousandths: 3000,
        invoiceBranchId: 'B1',
        returnBranchId: 'B1',
        isOnline: false,
      ),
      ReturnValidationStatus.accepted,
    );

    // Made on day 16 -> accepted & flagged
    expect(
      evaluateSalesReturnPolicy(
        invoiceCreatedAtUtc: DateTime.utc(2026, 12, 1),
        returnMadeAtUtc: DateTime.utc(2026, 12, 17),
        soldQtyThousandths: 5000,
        alreadyReturnedQtyThousandths: 0,
        requestedReturnQtyThousandths: 1000,
        invoiceBranchId: 'B1',
        returnBranchId: 'B1',
        isOnline: false,
      ),
      ReturnValidationStatus.acceptedFlaggedOver14Days,
    );

    // Impossible qty > sold -> rejected
    expect(
      evaluateSalesReturnPolicy(
        invoiceCreatedAtUtc: DateTime.utc(2026, 12, 1),
        returnMadeAtUtc: DateTime.utc(2026, 12, 5),
        soldQtyThousandths: 5000,
        alreadyReturnedQtyThousandths: 4000,
        requestedReturnQtyThousandths: 2000,
        invoiceBranchId: 'B1',
        returnBranchId: 'B1',
        isOnline: true,
      ),
      ReturnValidationStatus.rejectedImpossibleQty,
    );

    // Cross-branch return offline -> rejected; online -> accepted
    expect(
      evaluateSalesReturnPolicy(
        invoiceCreatedAtUtc: DateTime.utc(2026, 12, 1),
        returnMadeAtUtc: DateTime.utc(2026, 12, 5),
        soldQtyThousandths: 5000,
        alreadyReturnedQtyThousandths: 0,
        requestedReturnQtyThousandths: 1000,
        invoiceBranchId: 'B1',
        returnBranchId: 'B2',
        isOnline: false,
      ),
      ReturnValidationStatus.rejectedCrossBranchOffline,
    );

    expect(canManageProducts(isOwner: true, isOnline: true), isTrue);
    expect(canManageProducts(isOwner: true, isOnline: false), isFalse);
    expect(canManageProducts(isOwner: false, isOnline: true), isFalse);
  });

  test('Part 4 #12: UTC clock rollback warns & sells using monotonic timestamps, survives restarts, caps at 24h cumulative unverified usage, never rewrites printed dates, and resets online', () {
    var guard = UtcClockRollbackGuard(
      initialUtcAt: DateTime.utc(2026, 12, 14, 10, 0),
    );

    // 4-minute backward shift allowed normally (DST/TZ immune in UTC).
    expect(guard.evaluateClock(DateTime.utc(2026, 12, 14, 9, 56)), isTrue);
    expect(guard.isTimeUnverifiedMode, isFalse);

    // Issue verified doc at 10:00.
    final verifiedDoc = guard.issueOfflineDocument(
      docId: 'inv-verified-1',
      currentOsUtc: DateTime.utc(2026, 12, 14, 10, 0),
    );
    expect(verifiedDoc.isTimeUnverified, isFalse);

    // Roll back OS clock 3 hours (07:00 < 10:00 - 5m): keep selling with warning & monotonic timestamp >= 10:00.
    guard.evaluateClock(DateTime.utc(2026, 12, 14, 7, 0));
    guard.advanceMonotonicAppTime(const Duration(minutes: 10));
    final unverifiedDoc = guard.issueOfflineDocument(
      docId: 'inv-unverified-1',
      currentOsUtc: DateTime.utc(2026, 12, 14, 7, 0),
    );
    expect(unverifiedDoc.isTimeUnverified, isTrue);
    expect(unverifiedDoc.effectiveCreatedAtUtc, DateTime.utc(2026, 12, 14, 10, 10));
    expect(unverifiedDoc.printedDateUtc, DateTime.utc(2026, 12, 14, 10, 10));
    expect(unverifiedDoc.warningMessage, isNotNull);

    // App restart preserves unverified mode, monotonic floor, cumulative usage, and original printed date!
    guard = guard.simulateAppRestart();
    guard.advanceMonotonicAppTime(const Duration(hours: 23, minutes: 50));
    expect(guard.canSellOffline, isFalse); // 10m + 23h50m = 24h cap reached -> requires internet!
    expect(unverifiedDoc.printedDateUtc, DateTime.utc(2026, 12, 14, 10, 10)); // Never rewritten!

    // Online sync resets clock cleanly & returns unverified docs for Owner report.
    final flaggedForOwner = guard.syncOnlineServerTime(DateTime.utc(2026, 12, 15, 10, 20));
    expect(guard.canSellOffline, isTrue);
    expect(guard.isTimeUnverifiedMode, isFalse);
    expect(guard.unverifiedAppUsageMs, 0);
    expect(flaggedForOwner.map((d) => d.docId).toList(), ['inv-unverified-1']);
  });
}
