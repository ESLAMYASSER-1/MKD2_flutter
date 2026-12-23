import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/synchronization/foundation_pull_appliers.dart';

void main() {
  late Phase1Database db;

  setUp(() => db = Phase1Database(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('pulling a sale that already exists locally by client tx does not fail',
      () async {
    await db.into(db.localSalesInvoices).insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'LOCAL-1',
            clientTxUuid: 'TX-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            totalPiasters: 10000,
            paidPiasters: 10000,
            clientCreatedAt: DateTime.utc(2026, 12, 22),
          ),
        );

    final applier = foundationPullAppliers(db)['sales_invoices']!;
    await applier({
      'id': 'SERVER-1',
      'client_tx_uuid': 'TX-1',
      'invoice_number': 'INV-1',
      'branch_id': 'B1',
      'total_piasters': 10000,
      'paid_piasters': 10000,
      'client_created_at': '2026-12-22T00:00:00Z',
    });

    final rows = await db.select(db.localSalesInvoices).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, 'LOCAL-1');
    expect(rows.single.syncStatus, 'synced');
  });

  test('only a newer server revision rewrites a local product', () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'LOCAL-P1',
            code: 'P-1',
            name: 'اسم محلي',
            sellingPricePiasters: 1000,
            syncSeq: const Value(10),
          ),
        );
    final applier = foundationPullAppliers(db)['products']!;

    await applier({
      'id': 'SERVER-P1',
      'code': 'P-1',
      'name': 'اسم السيرفر',
      'selling_price_piasters': 1200,
      'sync_seq': 10,
    });
    var row = await db.select(db.localProducts).getSingle();
    expect(row.name, 'اسم محلي', reason: 'same revision must be skipped');

    await applier({
      'id': 'SERVER-P1',
      'code': 'P-1',
      'name': 'اسم السيرفر',
      'selling_price_piasters': 1200,
      'sync_seq': 11,
    });
    row = await db.select(db.localProducts).getSingle();
    expect(row.name, 'اسم السيرفر');
    expect(row.syncSeq, 11);
  });

  test('only a newer server revision rewrites a synced sale', () async {
    await db.into(db.localSalesInvoices).insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'LOCAL-1',
            clientTxUuid: 'TX-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            totalPiasters: 10000,
            paidPiasters: 10000,
            syncStatus: const Value('synced'),
            syncSeq: const Value(5),
            clientCreatedAt: DateTime.utc(2026, 12, 22),
          ),
        );
    final applier = foundationPullAppliers(db)['sales_invoices']!;

    await applier({
      'id': 'SERVER-1',
      'client_tx_uuid': 'TX-1',
      'invoice_number': 'INV-1',
      'branch_id': 'B1',
      'total_piasters': 10000,
      'paid_piasters': 0,
      'sync_seq': 5,
    });
    var row = await db.select(db.localSalesInvoices).getSingle();
    expect(row.paidPiasters, 10000, reason: 'same revision must be skipped');

    await applier({
      'id': 'SERVER-1',
      'client_tx_uuid': 'TX-1',
      'invoice_number': 'INV-1',
      'branch_id': 'B1',
      'total_piasters': 10000,
      'paid_piasters': 0,
      'sync_seq': 6,
    });
    row = await db.select(db.localSalesInvoices).getSingle();
    expect(row.paidPiasters, 0);
    expect(row.syncSeq, 6);
  });

  test('user profiles pull into the mirror without touching the local PIN',
      () async {
    await db.into(db.localUserProfiles).insert(
          LocalUserProfilesCompanion.insert(
            id: 'U1',
            pinHash: const Value('local-pin'),
            syncSeq: const Value(2),
          ),
        );
    final applier = foundationPullAppliers(db)['user_profiles']!;

    await applier({
      'id': 'U1',
      'full_name': 'اسم جديد',
      'role': 'employee',
      'can_expense': true,
      'sync_seq': 3,
    });
    var row = await db.select(db.localUserProfiles).getSingle();
    expect(row.fullName, 'اسم جديد');
    expect(row.canExpense, isTrue);
    expect(row.pinHash, 'local-pin', reason: 'PIN is workstation-local');

    // Same revision: skipped.
    await applier({
      'id': 'U1',
      'full_name': 'اسم قديم',
      'sync_seq': 3,
    });
    row = await db.select(db.localUserProfiles).getSingle();
    expect(row.fullName, 'اسم جديد');
  });

  test('branches and invoice settings pull into the mirrors', () async {
    await foundationPullAppliers(db)['branches']!({
      'id': 'B1',
      'code': 'B-1',
      'name': 'الرئيسي',
      'sync_seq': 1,
    });
    await foundationPullAppliers(db)['invoice_settings']!({
      'id': 'SET-1',
      'branch_id': 'B1',
      'paper_size': 'a5',
      'store_name': 'متجري',
      'sync_seq': 1,
    });

    expect((await db.select(db.localBranches).getSingle()).name, 'الرئيسي');
    final settings = await db.select(db.localInvoiceSettings).getSingle();
    expect(settings.storeName, 'متجري');
    expect(settings.paperSize, 'a5');
  });

  test('pulling a product with an existing local code does not fail',
      () async {
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'LOCAL-P1',
            code: 'P-1',
            name: 'منتج محلي',
            sellingPricePiasters: 1000,
          ),
        );

    final applier = foundationPullAppliers(db)['products']!;
    await applier({
      'id': 'SERVER-P1',
      'code': 'P-1',
      'name': 'منتج السيرفر',
      'selling_price_piasters': 1200,
    });

    final rows = await db.select(db.localProducts).get();
    expect(rows, hasLength(1));
    expect(rows.single.id, 'LOCAL-P1');
    expect(rows.single.name, 'منتج السيرفر');
    expect(rows.single.sellingPricePiasters, 1200);
  });

  test('a pulled invoice keeps its customer, status and lines', () async {
    final appliers = foundationPullAppliers(db);
    await appliers['sales_invoices']!({
      'id': 'INV-S1',
      'client_tx_uuid': 'TX-S1',
      'invoice_number': 'INV-S1',
      'branch_id': 'B1',
      'customer_id': 'C1',
      'employee_id': 'U1',
      'subtotal_piasters': 1000,
      'discount_piasters': 100,
      'total_piasters': 900,
      'paid_piasters': 400,
      'remaining_piasters': 500,
      'sale_type': 'standard',
      'status': 'posted',
      'sync_seq': 7,
      'client_created_at': '2026-12-22T00:00:00Z',
    });

    final invoice = await db.select(db.localSalesInvoices).getSingle();
    expect(invoice.customerId, 'C1');
    expect(invoice.employeeId, 'U1');
    expect(invoice.remainingPiasters, 500);
    expect(invoice.status, 'posted');
    expect(invoice.saleType, 'standard');

    await appliers['sales_invoice_items']!({
      'id': 'ITEM-S1',
      'invoice_id': 'INV-S1',
      'product_id': 'P1',
      'quantity': 2,
      'unit_price_piasters': 500,
      'line_total_piasters': 1000,
      'discount_piasters': 0,
      'cost_piasters_at_sale': 300,
      'delivered_qty': 0,
      'cancelled_qty': 0,
      'returned_qty': 0,
      'warranty_months': 12,
      'sync_seq': 8,
    });

    final item = await db.select(db.localSalesInvoiceItems).getSingle();
    expect(item.qtyThousandths, 2000);
    expect(item.warrantyMonths, 12);
    final cost = await db.select(db.localSalesInvoiceItemCosts).getSingle();
    expect(cost.costPiastersAtSale, 300);
  });

  test('pulled collections and allocations reach the customer history',
      () async {
    final appliers = foundationPullAppliers(db);
    await appliers['sales_payments']!({
      'id': 'PAY-S1',
      'client_tx_uuid': 'TX-PAY-S1',
      'receipt_number': 'RCPT-S1',
      'customer_id': 'C1',
      'branch_id': 'B1',
      'amount_piasters': 500,
      'direction': 'inflow',
      'payment_method': 'cash',
      'status': 'posted',
      'created_at': '2026-12-22T10:00:00Z',
      'sync_seq': 9,
    });
    await appliers['payment_allocations']!({
      'id': 'ALLOC-S1',
      'payment_id': 'PAY-S1',
      'invoice_id': 'INV-S1',
      'amount_piasters': 500,
      'created_at': '2026-12-22T10:00:00Z',
      'sync_seq': 9,
    });

    final payment = await db.select(db.localSalesPayments).getSingle();
    expect(payment.customerId, 'C1');
    expect(payment.amountPiasters, 500);
    final allocation =
        await db.select(db.localPaymentAllocations).getSingle();
    expect(allocation.invoiceId, 'INV-S1');
  });
}
