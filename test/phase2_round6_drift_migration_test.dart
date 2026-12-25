import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:sqlite3/sqlite3.dart';

void main() {
  test('Drift v1 -> v4 adds local security state, sync engine and full schema, no DPAPI blob',
      () async {
    final dir = Directory.systemTemp.createTempSync('mkd2_drift_migration_');
    final file = File('${dir.path}/migration.db');

    // Build a minimal v1 database (schema version 1) with one existing row.
    final raw = sqlite3.open(file.path);
    raw.execute('''
      CREATE TABLE local_products (
        id TEXT NOT NULL PRIMARY KEY,
        code TEXT NOT NULL UNIQUE,
        name TEXT NOT NULL,
        category TEXT NOT NULL DEFAULT 'عام',
        selling_price_piasters INTEGER NOT NULL,
        stock_qty_thousandths INTEGER NOT NULL DEFAULT 0
      );
    ''');
    raw.execute('''
      CREATE TABLE local_sales_invoices (
        id TEXT NOT NULL PRIMARY KEY,
        client_tx_uuid TEXT NOT NULL UNIQUE,
        invoice_number TEXT NOT NULL UNIQUE,
        branch_id TEXT NOT NULL,
        total_piasters INTEGER NOT NULL,
        paid_piasters INTEGER NOT NULL,
        sync_status TEXT NOT NULL DEFAULT 'pending',
        client_created_at INTEGER NOT NULL
      );
    ''');
    raw.execute('''
      CREATE TABLE local_sales_invoice_items (
        id TEXT NOT NULL PRIMARY KEY,
        invoice_id TEXT NOT NULL REFERENCES local_sales_invoices (id),
        product_id TEXT NOT NULL,
        qty_thousandths INTEGER NOT NULL,
        unit_price_piasters INTEGER NOT NULL,
        line_total_piasters INTEGER NOT NULL
      );
    ''');
    raw.execute('''
      CREATE TABLE local_stock_movements (
        id TEXT NOT NULL PRIMARY KEY,
        client_tx_uuid TEXT NOT NULL,
        branch_id TEXT NOT NULL,
        product_id TEXT NOT NULL,
        delta_qty_thousandths INTEGER NOT NULL,
        reference_id TEXT NOT NULL,
        created_at INTEGER NOT NULL
      );
    ''');
    raw.execute('''
      CREATE TABLE sync_outbox (
        id TEXT NOT NULL PRIMARY KEY,
        client_tx_uuid TEXT NOT NULL UNIQUE,
        event_type TEXT NOT NULL,
        payload_json TEXT NOT NULL,
        status TEXT NOT NULL DEFAULT 'pending',
        retry_count INTEGER NOT NULL DEFAULT 0,
        last_error TEXT,
        created_at INTEGER NOT NULL
      );
    ''');
    raw.execute(
      "INSERT INTO local_products (id, code, name, selling_price_piasters) "
      "VALUES ('p1', 'C1', 'Product', 1000);",
    );
    raw.execute('PRAGMA user_version = 1;');
    raw.close();

    final db = Phase1Database(NativeDatabase(file));
    addTearDown(() => dir.deleteSync(recursive: true));
    addTearDown(db.close);

    // Opening runs onUpgrade(1 -> 4).
    expect(db.schemaVersion, 5);

    final products = await db.select(db.localProducts).get();
    expect(products.single.name, 'Product');

    final columns =
        db.localSecurityStates.$columns.map((column) => column.name).toList();
    expect(columns, contains('last_known_utc_at'));
    expect(columns, contains('workstation_code'));
    // The DPAPI key blob lives in a protected file outside the encrypted DB.
    expect(
      columns.where(
        (column) => column.contains('dpapi') || column.contains('blob'),
      ),
      isEmpty,
    );

    await db.into(db.localSecurityStates).insert(
          LocalSecurityStatesCompanion.insert(
            lastKnownUtcAt: Value(DateTime.utc(2026, 12, 21)),
            workstationCode: const Value('B1-W1'),
          ),
        );
    final state = await db.select(db.localSecurityStates).getSingle();
    expect(state.lastKnownUtcAt!.toUtc(), DateTime.utc(2026, 12, 21));
    expect(state.workstationCode, 'B1-W1');
    expect(state.isTimeUnverifiedMode, isFalse);

    // v3 foundation tables and outbox columns exist.
    await db.into(db.syncCursors).insert(
          SyncCursorsCompanion.insert(
            tableKey: 'sales_invoices',
            lastSyncSeq: const Value(42),
          ),
        );
    final cursor = await db.select(db.syncCursors).getSingle();
    expect(cursor.lastSyncSeq, 42);

    await db.into(db.localStockDeltas).insert(
          LocalStockDeltasCompanion.insert(
            txUuid: 'tx1',
            branchId: 'B1',
            productId: 'p1',
            qtyDeltaThousandths: const Value(-2),
          ),
        );
    final delta = await db.select(db.localStockDeltas).getSingle();
    expect(delta.qtyDeltaThousandths, -2);
    expect(delta.confirmed, isFalse);

    final outboxColumns =
        db.syncOutbox.$columns.map((column) => column.name).toList();
    expect(outboxColumns, contains('depends_on_tx_uuid'));
    expect(outboxColumns, contains('committed_server_sync_seq'));
    expect(outboxColumns, contains('synced_applied_in_pull'));
    expect(outboxColumns, contains('goods_physically_moved'));

    // v4: full Phase 2 local schema.
    expect(db.allTables.length, greaterThanOrEqualTo(70));
    final productColumns =
        db.localProducts.$columns.map((column) => column.name).toList();
    expect(productColumns, contains('brand'));
    expect(productColumns, contains('is_set'));
    expect(productColumns, contains('contractor_price_piasters'));

    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(id: 'c1', name: const Value('Customer')),
        );
    await db.into(db.localQuotations).insert(
          LocalQuotationsCompanion.insert(id: 'q1'),
        );
    await db.into(db.localSalesInvoiceLineSetComponentCosts).insert(
          LocalSalesInvoiceLineSetComponentCostsCompanion.insert(
            componentId: 'sc1',
            allocatedSaleCostPiasters: const Value(4200),
          ),
        );
    expect((await db.select(db.localCustomers).getSingle()).name, 'Customer');
    expect(
      (await db.select(db.localSalesInvoiceLineSetComponentCosts).getSingle())
          .allocatedSaleCostPiasters,
      4200,
    );
  });
}
