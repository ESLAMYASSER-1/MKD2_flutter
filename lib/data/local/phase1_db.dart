import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';

part 'phase1_db.g.dart';
part 'tables/catalog_tables.dart';
part 'tables/sales_tables.dart';
part 'tables/inventory_purchase_tables.dart';
part 'tables/finance_tables.dart';

class LocalProducts extends Table {
  TextColumn get id => text()();
  TextColumn get code => text().unique()();
  TextColumn get name => text()();
  TextColumn get category => text().withDefault(const Constant('عام'))();
  TextColumn get unit => text().withDefault(const Constant('قطعة'))();
  IntColumn get sellingPricePiasters => integer()();
  IntColumn get contractorPricePiasters => integer().withDefault(const Constant(0))();
  BoolColumn get isSet => boolean().withDefault(const Constant(false))();
  TextColumn get brand => text().nullable()();
  TextColumn get manufacturer => text().nullable()();
  TextColumn get description => text().nullable()();
  TextColumn get color => text().nullable()();
  TextColumn get size => text().nullable()();
  TextColumn get model => text().nullable()();
  IntColumn get defaultWarrantyMonths => integer().withDefault(const Constant(0))();
  IntColumn get minStockThousandths => integer().withDefault(const Constant(0))();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();
  IntColumn get stockQtyThousandths => integer().withDefault(const Constant(0))();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesInvoices extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().unique()();
  TextColumn get invoiceNumber => text().unique()();
  TextColumn get branchId => text()();
  TextColumn get customerId => text().nullable()();
  TextColumn get employeeId => text().nullable()();
  TextColumn get saleType => text().withDefault(const Constant('standard'))();
  TextColumn get status => text().withDefault(const Constant('posted'))();
  IntColumn get subtotalPiasters => integer().withDefault(const Constant(0))();
  IntColumn get discountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get taxPiasters => integer().withDefault(const Constant(0))();
  IntColumn get totalPiasters => integer()();
  IntColumn get paidPiasters => integer()();
  IntColumn get remainingPiasters => integer().withDefault(const Constant(0))();
  TextColumn get convertedFromQuotationId => text().nullable()();
  TextColumn get reversalOf => text().nullable()();
  TextColumn get syncStatus => text().withDefault(const Constant('pending'))();
  DateTimeColumn get clientCreatedAt => dateTime()();
  DateTimeColumn get serverCreatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalSalesInvoiceItems extends Table {
  TextColumn get id => text()();
  TextColumn get invoiceId => text().references(LocalSalesInvoices, #id)();
  TextColumn get productId => text()();
  TextColumn get parentSetProductId => text().nullable()();
  TextColumn get sourceBranchId => text().nullable()();
  IntColumn get qtyThousandths => integer()();
  IntColumn get deliveredQtyThousandths => integer().withDefault(const Constant(0))();
  IntColumn get cancelledQtyThousandths => integer().withDefault(const Constant(0))();
  IntColumn get returnedQtyThousandths => integer().withDefault(const Constant(0))();
  IntColumn get unitPricePiasters => integer()();
  IntColumn get discountPiasters => integer().withDefault(const Constant(0))();
  IntColumn get lineTotalPiasters => integer()();
  IntColumn get warrantyMonths => integer().withDefault(const Constant(0))();
  DateTimeColumn get warrantyStartDate => dateTime().nullable()();
  DateTimeColumn get warrantyEndDate => dateTime().nullable()();
  DateTimeColumn get updatedAt => dateTime().nullable()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class LocalStockMovements extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text()();
  TextColumn get documentLineId => text().nullable()();
  TextColumn get branchId => text()();
  TextColumn get productId => text()();
  IntColumn get deltaQtyThousandths => integer()();
  TextColumn get movementType => text().withDefault(const Constant('sale'))();
  TextColumn get referenceType => text().nullable()();
  TextColumn get referenceId => text()();
  TextColumn get createdBy => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();
  IntColumn get syncSeq => integer().withDefault(const Constant(0))();

  @override
  Set<Column> get primaryKey => {id};
}

class SyncOutbox extends Table {
  TextColumn get id => text()();
  TextColumn get clientTxUuid => text().unique()();
  TextColumn get dependsOnTxUuid => text().nullable()();
  TextColumn get eventType => text()();
  TextColumn get payloadJson => text()();
  TextColumn get status => text().withDefault(const Constant('pending'))();
  IntColumn get committedServerSyncSeq => integer().nullable()();
  BoolColumn get syncedAppliedInPull =>
      boolean().withDefault(const Constant(false))();
  BoolColumn get goodsPhysicallyMoved =>
      boolean().withDefault(const Constant(false))();
  IntColumn get retryCount => integer().withDefault(const Constant(0))();
  TextColumn get lastError => text().nullable()();
  DateTimeColumn get createdAt => dateTime()();

  @override
  Set<Column> get primaryKey => {id};
}

/// Local-only clock/session state kept inside the encrypted database.
///
/// Round 6 D8: the DPAPI-protected database key blob is deliberately NOT a
/// column here. It lives in a protected file outside the encrypted database
/// (`LocalDbKeyPolicy.blobFileName`, CurrentUser scope), so deleting that file
/// blocks opening the DB and recovery is reinstall + Owner backup restore.
class LocalSecurityStates extends Table {
  TextColumn get id => text().withDefault(const Constant('singleton'))();
  DateTimeColumn get lastKnownUtcAt => dateTime().nullable()();
  DateTimeColumn get monotonicCheckpointUtcAt => dateTime().nullable()();
  BoolColumn get isTimeUnverifiedMode =>
      boolean().withDefault(const Constant(false))();
  IntColumn get unverifiedAppUsageMs => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastOnlineVerifiedAt => dateTime().nullable()();
  TextColumn get workstationCode => text().nullable()();
  IntColumn get localSchemaVersion => integer().withDefault(const Constant(5))();
  DateTimeColumn get lastBackupAt => dateTime().nullable()();

  @override
  String get tableName => 'local_security_state';

  @override
  Set<Column> get primaryKey => {id};
}

/// One pull cursor per incrementally pulled server table (Part 2 §1.5/§1.8).
class SyncCursors extends Table {
  TextColumn get tableKey => text().named('table_name')();
  IntColumn get lastSyncSeq => integer().withDefault(const Constant(0))();
  DateTimeColumn get lastSyncedAt => dateTime().nullable()();
  DateTimeColumn get lastDailyCountAuditAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {tableKey};
}

/// Maps a server-generated row id to the local (offline-generated) row id.
///
/// The server allocates its own ids for invoices/items/returns pushed from a
/// PC, so pulls must relink to the row that already exists locally instead of
/// inserting a duplicate or losing references held by local documents.
class LocalSyncIdMap extends Table {
  TextColumn get entityType => text()();
  TextColumn get serverId => text()();
  TextColumn get localId => text()();
  DateTimeColumn get updatedAt => dateTime().nullable()();

  @override
  Set<Column> get primaryKey => {entityType, serverId};
}

/// Effective local stock rule (Part 1 §1.1): server quantities are never
/// overwritten blindly; unconfirmed local deltas are added on top.
class LocalStockDeltas extends Table {
  TextColumn get txUuid => text()();
  TextColumn get branchId => text()();
  TextColumn get productId => text()();
  IntColumn get qtyDeltaThousandths =>
      integer().withDefault(const Constant(0))();
  IntColumn get reservedDeltaThousandths =>
      integer().withDefault(const Constant(0))();
  BoolColumn get confirmed => boolean().withDefault(const Constant(false))();

  @override
  Set<Column> get primaryKey => {txUuid, branchId, productId};
}

@DriftDatabase(
  tables: [
    // Foundation / infrastructure.
    LocalProducts,
    LocalSalesInvoices,
    LocalSalesInvoiceItems,
    LocalStockMovements,
    SyncOutbox,
    LocalSecurityStates,
    SyncCursors,
    LocalSyncIdMap,
    LocalStockDeltas,
    // Catalog, parties, branches.
    LocalBranches,
    LocalWorkstationCounters,
    LocalUserProfiles,
    LocalInvoiceSettings,
    LocalCustomers,
    LocalSuppliers,
    LocalPlumbers,
    LocalDrivers,
    LocalProductSetComponents,
    LocalBranchStock,
    LocalBranchStockCosts,
    LocalProductCosts,
    LocalPriceHistory,
    // Sales, quotations, deliveries, returns, payments, Sets.
    LocalQuotations,
    LocalQuotationItems,
    LocalQuotationServices,
    LocalSalesInvoiceServices,
    LocalSalesInvoiceAdjustments,
    LocalSalesInvoiceLineSetComponents,
    LocalSalesInvoiceLineSetComponentCosts,
    LocalSalesInvoiceItemCosts,
    LocalDeliveries,
    LocalDeliveryItems,
    LocalSalesPayments,
    LocalPaymentAllocations,
    LocalInstallmentSchedules,
    LocalSalesReturns,
    LocalSalesReturnItems,
    LocalSalesReturnItemCosts,
    LocalSetConversions,
    LocalSetConversionItems,
    LocalSetConversionItemCosts,
    // Inventory, transfers, purchases, suppliers.
    LocalStockMovementCosts,
    LocalBranchTransfers,
    LocalBranchTransferItems,
    LocalBranchTransferItemCosts,
    LocalInventoryAdjustments,
    LocalInventoryAdjustmentItems,
    LocalInventoryAdjustmentItemCosts,
    LocalPurchases,
    LocalPurchaseItems,
    LocalPurchaseReturns,
    LocalPurchaseReturnItems,
    LocalSupplierPayments,
    LocalSupplierPaymentAllocations,
    // Cashbox, payouts, owner-only accounting and audit.
    LocalCashboxShifts,
    LocalCashboxMovements,
    LocalCashboxTransfers,
    LocalPlumberPayouts,
    LocalDriverPayouts,
    LocalExpenseCategories,
    LocalExpenses,
    LocalOwnerWithdrawals,
    LocalOwnerReimbursements,
    LocalAccounts,
    LocalAccountingPeriods,
    LocalFiscalYearClosings,
    LocalJournalEntries,
    LocalJournalLines,
    LocalOpeningBalances,
    LocalArchiveLogs,
    LocalArchiveDeletionMarkers,
    LocalSyncConflicts,
    LocalAuditLog,
  ],
)
class Phase1Database extends _$Phase1Database {
  Phase1Database(super.e);

  @override
  int get schemaVersion => 5;

  @override
  MigrationStrategy get migration => MigrationStrategy(
        onCreate: (m) => m.createAll(),
        onUpgrade: (m, from, to) async {
          // v2: local_security_state (clock/session only; DPAPI blob stays in a
          // protected file outside the encrypted DB).
          if (from < 2) {
            await m.createTable(localSecurityStates);
          }
          // v3: sync engine foundation (outbox dependency/commit tracking,
          // per-table pull cursors, effective local stock deltas).
          if (from < 3) {
            await m.addColumn(syncOutbox, syncOutbox.dependsOnTxUuid);
            await m.addColumn(syncOutbox, syncOutbox.committedServerSyncSeq);
            await m.addColumn(syncOutbox, syncOutbox.syncedAppliedInPull);
            await m.addColumn(syncOutbox, syncOutbox.goodsPhysicallyMoved);
            await m.createTable(syncCursors);
            await m.createTable(localStockDeltas);
          }
          // v4: full Phase 2 local schema. Existing synced tables gain their
          // Phase 2 columns; every missing table is created (IF NOT EXISTS).
          if (from < 4) {
            await m.addColumn(localProducts, localProducts.contractorPricePiasters);
            await m.addColumn(localProducts, localProducts.unit);
            await m.addColumn(localProducts, localProducts.isSet);
            await m.addColumn(localProducts, localProducts.brand);
            await m.addColumn(localProducts, localProducts.manufacturer);
            await m.addColumn(localProducts, localProducts.description);
            await m.addColumn(localProducts, localProducts.color);
            await m.addColumn(localProducts, localProducts.size);
            await m.addColumn(localProducts, localProducts.model);
            await m.addColumn(localProducts, localProducts.defaultWarrantyMonths);
            await m.addColumn(localProducts, localProducts.minStockThousandths);
            await m.addColumn(localProducts, localProducts.isActive);
            await m.addColumn(localProducts, localProducts.updatedAt);
            await m.addColumn(localProducts, localProducts.syncSeq);

            await m.addColumn(localSalesInvoices, localSalesInvoices.customerId);
            await m.addColumn(localSalesInvoices, localSalesInvoices.employeeId);
            await m.addColumn(localSalesInvoices, localSalesInvoices.saleType);
            await m.addColumn(localSalesInvoices, localSalesInvoices.status);
            await m.addColumn(localSalesInvoices, localSalesInvoices.subtotalPiasters);
            await m.addColumn(localSalesInvoices, localSalesInvoices.discountPiasters);
            await m.addColumn(localSalesInvoices, localSalesInvoices.taxPiasters);
            await m.addColumn(localSalesInvoices, localSalesInvoices.remainingPiasters);
            await m.addColumn(localSalesInvoices, localSalesInvoices.convertedFromQuotationId);
            await m.addColumn(localSalesInvoices, localSalesInvoices.reversalOf);
            await m.addColumn(localSalesInvoices, localSalesInvoices.serverCreatedAt);
            await m.addColumn(localSalesInvoices, localSalesInvoices.syncSeq);

            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.parentSetProductId);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.sourceBranchId);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.deliveredQtyThousandths);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.cancelledQtyThousandths);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.returnedQtyThousandths);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.discountPiasters);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.warrantyMonths);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.warrantyStartDate);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.warrantyEndDate);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.updatedAt);
            await m.addColumn(localSalesInvoiceItems, localSalesInvoiceItems.syncSeq);

            await m.addColumn(localStockMovements, localStockMovements.documentLineId);
            await m.addColumn(localStockMovements, localStockMovements.movementType);
            await m.addColumn(localStockMovements, localStockMovements.referenceType);
            await m.addColumn(localStockMovements, localStockMovements.createdBy);
            await m.addColumn(localStockMovements, localStockMovements.syncSeq);

            await m.createAll();
          }
          // v5: server -> local id map for rows whose server id differs from
          // the offline local id, and sync_seq on journal lines so repeated
          // pulls skip unchanged rows. Guarded because the v4 `createAll()`
          // above already creates missing tables using the current schema.
          if (from < 5) {
            final lineColumns = await m.database
                .customSelect('PRAGMA table_info("local_journal_lines")')
                .get();
            if (!lineColumns.any(
              (column) => column.read<String>('name') == 'sync_seq',
            )) {
              await m.addColumn(localJournalLines, localJournalLines.syncSeq);
            }
            final mapTable = await m.database
                .customSelect(
                  "SELECT name FROM sqlite_master WHERE type = 'table' "
                  "AND name = 'local_sync_id_map'",
                )
                .get();
            if (mapTable.isEmpty) {
              await m.createTable(localSyncIdMap);
            }
          }
        },
      );

  /// Creates an encrypted file-backed Drift database using SQLite3MultipleCiphers.
  factory Phase1Database.encryptedFile(
    File file, {
    required String encryptionKey,
  }) {
    final escapedKey = encryptionKey.replaceAll("'", "''");
    return Phase1Database(
      NativeDatabase(
        file,
        setup: (rawDb) {
          rawDb.execute("PRAGMA key = '$escapedKey';");
          // Verify SQLite3MultipleCiphers / cipher is active.
          final cipherRows = rawDb.select('PRAGMA cipher;');
          if (cipherRows.isEmpty) {
            throw StateError('SQLite encryption cipher is not active.');
          }
          // Touch schema check so wrong key fails immediately upon open.
          rawDb.select('SELECT count(*) FROM sqlite_master;');
        },
      ),
    );
  }

  /// Atomically writes invoice, items, stock movement, and outbox event.
  Future<void> recordOfflineSale({
    required String invoiceId,
    required String clientTxUuid,
    required String invoiceNumber,
    required String branchId,
    required int discountPiasters,
    required int paidPiasters,
    required List<OfflineSaleItemInput> items,
    required DateTime clientCreatedAt,
    required String outboxId,
    required String movementIdPrefix,
  }) async {
    await transaction(() async {
      final subtotal = items.fold<int>(0, (sum, i) => sum + i.lineTotalPiasters);
      final total = (subtotal - discountPiasters).clamp(0, 1 << 62);

      await into(localSalesInvoices).insert(
        LocalSalesInvoicesCompanion.insert(
          id: invoiceId,
          clientTxUuid: clientTxUuid,
          invoiceNumber: invoiceNumber,
          branchId: branchId,
          totalPiasters: total,
          paidPiasters: paidPiasters,
          clientCreatedAt: clientCreatedAt,
        ),
      );

      final rpcItems = <Map<String, dynamic>>[];
      for (var idx = 0; idx < items.length; idx++) {
        final item = items[idx];
        await into(localSalesInvoiceItems).insert(
          LocalSalesInvoiceItemsCompanion.insert(
            id: item.itemId,
            invoiceId: invoiceId,
            productId: item.productId,
            qtyThousandths: item.qtyThousandths,
            unitPricePiasters: item.unitPricePiasters,
            lineTotalPiasters: item.lineTotalPiasters,
          ),
        );

        await into(localStockMovements).insert(
          LocalStockMovementsCompanion.insert(
            id: '$movementIdPrefix-$idx',
            clientTxUuid: clientTxUuid,
            branchId: branchId,
            productId: item.productId,
            deltaQtyThousandths: -item.qtyThousandths,
            referenceId: invoiceId,
            createdAt: clientCreatedAt,
          ),
        );

        await customUpdate(
          'UPDATE local_products SET stock_qty_thousandths = stock_qty_thousandths - ? WHERE id = ?',
          variables: [
            Variable.withInt(item.qtyThousandths),
            Variable.withString(item.productId),
          ],
          updates: {localProducts},
        );

        rpcItems.add({
          'product_id': item.productId,
          'quantity': item.qtyThousandths / 1000.0,
          'unit_price_piasters': item.unitPricePiasters,
        });
      }

      final payload = {
        'p_client_tx_uuid': clientTxUuid,
        'p_invoice_number': invoiceNumber,
        'p_branch_id': branchId,
        'p_discount_piasters': discountPiasters,
        'p_paid_piasters': paidPiasters,
        'p_client_total_piasters': total,
        'p_client_created_at': clientCreatedAt.toUtc().toIso8601String(),
        'p_sync_protocol_version': 1,
        'p_items': rpcItems,
      };

      await into(syncOutbox).insert(
        SyncOutboxCompanion.insert(
          id: outboxId,
          clientTxUuid: clientTxUuid,
          eventType: 'sync_offline_sale',
          payloadJson: jsonEncode(payload),
          createdAt: clientCreatedAt,
        ),
      );
    });
  }

  /// Searches up to 50 products by code or Arabic/English name.
  Future<List<LocalProduct>> searchProducts(String query) {
    final pattern = '%$query%';
    return (select(localProducts)
          ..where((t) => t.code.like(pattern) | t.name.like(pattern))
          ..limit(50))
        .get();
  }
}

class OfflineSaleItemInput {
  final String itemId;
  final String productId;
  final int qtyThousandths;
  final int unitPricePiasters;

  const OfflineSaleItemInput({
    required this.itemId,
    required this.productId,
    required this.qtyThousandths,
    required this.unitPricePiasters,
  });

  int get lineTotalPiasters => ((qtyThousandths * unitPricePiasters) / 1000).round();
}
