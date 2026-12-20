import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const docDir = 'agent files/phase 1 and phase 2';
  final architecture = File('$docDir/phase2_architecture_and_rules.md').readAsStringSync();
  final schemas = File('$docDir/phase2_database_schemas.md').readAsStringSync();
  final accounting = File('$docDir/phase2_accounting_and_permissions.md').readAsStringSync();
  final sync = File('$docDir/phase2_sync_and_acceptance.md').readAsStringSync();

  test('All four Phase 2 docs carry the Round-4 client notes header', () {
    for (final doc in [architecture, schemas, accounting, sync]) {
      expect(doc.toLowerCase(), contains('round 4'));
      expect(doc.toLowerCase(), contains('round-4'));
    }
  });

  test('Round 4 #1: price changes, price_history, delivery-time repricing, discount % carry and cancellation examples', () {
    expect(schemas, contains('price_history'));
    expect(schemas, contains("price_type text not null check (price_type in ('selling','contractor'))"));
    expect(schemas, contains("source text not null check (source in ('manual','bulk','pos_button'))"));
    expect(architecture, contains('price_history'));
    expect(architecture, contains('delivery time'));
    expect(architecture, contains('prices subject to change'));
    // Delivery-time snapshots on delivery_items.
    expect(schemas, contains('unit_price_piasters bigint not null'));
    expect(schemas, contains('discount_percent_basis_points int not null default 0'));
    expect(schemas, contains('net_line_total_piasters bigint not null'));
    // Updated examples A/B/C use delivery-time prices (110 EGP/unit) -> refund/debt 216/234/260.
    expect(accounting, contains('Example A — Refund Case'));
    expect(accounting, contains('refund = 700 - 484 = 216'));
    expect(accounting, contains('234` stays Customer Debt'));
    expect(accounting, contains('refund = 700 - (440 + 0 + 0) = 260'));
    expect(accounting, contains('Dr 6105 Absorbed Plumber Commissions: 44'));
  });

  test('Round 4 #2: services table replaces plumber/delivery header fields; totals and shift-close split', () {
    expect(architecture, contains('sales_invoice_services'));
    expect(architecture, contains('commission_percent_basis_points'));
    expect(schemas, contains('| `sales_invoice_services` |'));
    expect(schemas, contains('| `quotation_services` |'));
    expect(schemas, contains('goods_total_piasters'));
    expect(schemas, contains('services_total_piasters'));
    expect(schemas, contains('goods_sales_collected_piasters'));
    expect(schemas, contains('services_collected_piasters'));
    expect(accounting, contains('sales_invoice_services'));
    expect(accounting, contains('2202'));
    expect(accounting, contains('2203'));
    expect(sync, contains('services collected separately from goods sales'));
    expect(sync, contains('sales_invoice_services'));
    expect(sync, contains('quotation_services'));
  });

  test('Round 4 #3: customer balance snapshot and overdue installments with print toggles', () {
    expect(architecture, contains('previous_balance_piasters'));
    expect(architecture, contains('previous_balance_as_of'));
    expect(architecture, contains('show_previous_balance'));
    expect(architecture, contains('show_overdue_installments'));
    expect(schemas, contains('previous_balance_piasters bigint not null default 0'));
    expect(schemas, contains('previous_balance_as_of timestamptz'));
    expect(schemas, contains('show_previous_balance bool not null default true'));
    expect(schemas, contains('show_overdue_installments bool not null default true'));
    expect(sync, contains('oldest due date'));
  });

  test('Round 4 #4: physical sets and conversions replace virtual sets', () {
    expect(architecture, contains('Physical Product Sets & Set Conversions'));
    expect(architecture, contains('4,200'));
    expect(architecture, contains('1,800'));
    expect(architecture, contains('1,500'));
    expect(architecture, contains('900'));
    expect(architecture, contains('Available 3, a set can be disassembled'));
    expect(architecture, contains('owner required'));
    expect(architecture, isNot(contains('V_deliv')));
    expect(schemas, contains('| `set_conversions` |'));
    expect(schemas, contains('| `set_conversion_items` |'));
    expect(schemas, contains('| `set_conversion_item_costs` |'));
    expect(schemas, contains('set_disassembly'));
    expect(schemas, contains('set_assembly'));
    expect(accounting, contains('Physical Set Conversions'));
    expect(accounting, contains('Dr 1301'));
    expect(accounting, contains('5102'));
    expect(sync, contains('sync_set_conversion'));
    expect(sync, contains('set_conversions'));
    // Virtual-set price splitting helper is removed from Dart.
    final spec = File('lib/domain/accounting/accounting_journal_spec.dart').readAsStringSync();
    expect(spec, isNot(contains('allocateSetPriceToComponents')));
    expect(spec, isNot(contains('SetComponentPriceInput')));
    expect(spec, isNot(contains('SetComponentAllocation')));
  });

  test('Round 4 #5: owner price button (owner signed-in PC only, offline this-invoice option)', () {
    expect(architecture, contains('Owner Price Button'));
    expect(architecture, contains('this invoice only'));
    expect(architecture, contains('change catalog price'));
    expect(architecture, contains('open deposits'));
    expect(architecture, contains('price changed to'));
    expect(accounting, contains('pos_button'));
    expect(sync, contains('pos_button'));
    expect(sync, contains('owner-only `price_history`'));
  });

  test('Round 4 #6: company/supplier lists and default_supplier_id', () {
    expect(architecture, contains('default_supplier_id'));
    expect(architecture, contains('brand'));
    expect(schemas, contains('default_supplier_id uuid nullable FK suppliers(id)'));
    expect(schemas, contains('brand text'));
    expect(sync, contains('default_supplier_id'));
    expect(sync, contains('bulk edit'));
  });

  test('Round 4 #7: quotations discount, services, walk-in, contractor price, 14-day validity, conversion', () {
    expect(architecture, contains('Validity defaults to **14 days**'));
    expect(architecture, contains('walk-in **customer name and phone**'));
    expect(architecture, contains('contractor-price option'));
    expect(architecture, contains('copy quote'));
    expect(schemas, contains('validity_days int not null default 14'));
    expect(schemas, contains('walk_in_name text'));
    expect(schemas, contains('walk_in_phone text'));
    expect(schemas, contains('is_contractor_price bool not null default false'));
    expect(sync, contains('sync_quotation'));
    expect(sync, contains('expired quotes still convert'));
  });

  test('Round 4 #8: F4 owner profit panel', () {
    expect(architecture, contains('F4 Profit'));
    expect(architecture, contains('minimum price without loss'));
    expect(architecture, contains('estimated'));
    expect(architecture, contains('cost unknown'));
    expect(architecture, contains('15 seconds'));
    expect(accounting, contains('F4 Profit'));
  });

  test('Round 4 #9: printed discounts & return allocation', () {
    expect(architecture, contains('allocated_invoice_discount_piasters'));
    expect(architecture, contains('total discount'));
    expect(architecture, contains('show_discount'));
    expect(schemas, contains('show_discount bool'));
    expect(schemas, contains('discount_percent_basis_points int not null default 0'));
    expect(schemas, contains('allocated_invoice_discount_piasters bigint not null default 0'));
    expect(schemas, contains('net_unit_refund_piasters bigint >=0'));
    expect(schemas, contains('returned_set_mode'));
    expect(sync, contains('total discount'));
    expect(accounting, contains('allocated_invoice_discount_piasters'));
  });

  test('Round 4 #10: payment allocation oldest-first (customer + supplier), credit له, idempotent/reversible', () {
    for (final doc in [architecture, schemas, accounting, sync]) {
      expect(doc, contains('payment_allocations'));
      expect(doc, contains('supplier_payment_allocations'));
    }
    expect(architecture, contains('opening balances and opening installments count as oldest'));
    expect(architecture, contains('earliest unpaid installment first'));
    expect(architecture, contains('shown **`له`**'));
    expect(architecture, contains('[PROPOSED FOR ACCOUNTANT]'));
    expect(architecture, contains('idempotent'));
    expect(architecture, contains('reversible'));
    expect(accounting, contains('Worked example'));
    expect(accounting, contains('4,000'));
    expect(accounting, contains('6,000'));
    expect(accounting, contains('5,000'));
    expect(accounting, contains('2,000` customer credit'));
    expect(schemas, contains('| `payment_allocations` |'));
    expect(schemas, contains('| `supplier_payment_allocations` |'));
    expect(schemas, contains('opening_balance_id uuid nullable FK opening_balances'));
    expect(sync, contains('oldest-first'));
    expect(sync, contains('deletes its `payment_allocations`'));
    expect(sync, contains('balance in our favor'));
  });

  test('Round 4 #11: collection receipt fields, unique receipt_number, same print path, reprint mark', () {
    for (final doc in [architecture, schemas, accounting, sync]) {
      expect(doc, contains('receipt_number'));
      expect(doc, contains('reprint'));
    }
    expect(architecture, contains('Collection Receipt'));
    expect(architecture, contains('A4, A5, thermal 80 mm and 58 mm'));
    expect(architecture, contains('previous balance'));
    expect(architecture, contains('amount paid'));
    expect(architecture, contains('remaining balance'));
    expect(schemas, contains('`receipt_number text UNIQUE`'));
    expect(accounting, contains('collection receipt'));
    expect(sync, contains('collection receipt'));
  });

  test('Round 4 #12: owner_personal payment source, 3102, reimbursements, no drawer/shift, advance netting', () {
    for (final doc in [architecture, schemas, accounting, sync]) {
      expect(doc, contains('owner_personal'));
      expect(doc, contains('3102'));
      expect(doc, contains('owner_reimbursement'));
    }
    expect(architecture, contains('does not touch the drawer or the shift'));
    expect(architecture, contains('`shift_id` is not required'));
    expect(architecture, contains('expected_cash'));
    expect(architecture, contains('an employee even with `can_purchase = true`'));
    expect(architecture, contains('advance payment before receipt'));
    expect(architecture, contains('balance in our favor'));
    expect(accounting, contains('Owner Current Account'));
    expect(accounting, contains('[PROPOSED FOR ACCOUNTANT]'));
    expect(accounting, contains('Dr 3102'));
    expect(accounting, contains('Credit** `3102`'));
    expect(schemas, contains("check (payment_source in ('cashbox','owner_personal'))"));
    expect(schemas, contains('| `owner_reimbursements` |'));
    expect(schemas, contains('owner_reimbursement_total_piasters'));
    expect(sync, contains('sync_owner_reimbursement'));
    expect(sync, contains('owner-personal'));
    expect(sync, contains('balanced journal'));
  });

  group('Round 4 migration & SQL review test files', () {
    final migration = File(
      'supabase/migrations/20261220000001_phase2_round4_schema_fixes.sql',
    ).readAsStringSync();
    final migrationLower = migration.toLowerCase();
    final sqlTest = File(
      'supabase/tests/phase2_round4_review_test.sql',
    ).readAsStringSync();

    test('migration creates new tables and is idempotent', () {
      for (final table in const [
        'price_history',
        'sales_invoice_services',
        'quotation_services',
        'set_conversions',
        'set_conversion_items',
        'set_conversion_item_costs',
        'payment_allocations',
        'supplier_payment_allocations',
        'owner_reimbursements',
      ]) {
        expect(migrationLower, contains('create table if not exists public.$table'));
        expect(migrationLower, contains('alter table public.$table enable row level security'));
        expect(migrationLower, contains('trg_${table}_sync_seq'));
        expect(sqlTest, contains(table));
      }
      expect(migrationLower, contains('add column if not exists'));
    });

    test('migration drops legacy header fields after backfill and adds Round-4 columns', () {
      expect(migrationLower, contains('insert into public.sales_invoice_services'));
      for (final legacy in const [
        'plumber_id',
        'commission_type',
        'commission_fixed_piasters',
        'commission_percent_basis_points',
        'plumber_commission_piasters',
        'delivery_fee_piasters',
      ]) {
        expect(migrationLower, contains('drop column if exists $legacy'));
      }
      for (final column in const [
        'previous_balance_piasters',
        'previous_balance_as_of',
        'goods_total_piasters',
        'services_total_piasters',
        'allocated_invoice_discount_piasters',
        'net_unit_refund_piasters',
        'component_product_id',
        'allocated_share_piasters',
        'returned_set_mode',
        'goods_sales_collected_piasters',
        'services_collected_piasters',
        'show_previous_balance',
        'show_overdue_installments',
        'default_supplier_id',
        'validity_days',
        'walk_in_name',
        'walk_in_phone',
        'is_contractor_price',
        'discount_percent_basis_points',
        'receipt_number',
        'payment_source',
        'owner_reimbursement_total_piasters',
      ]) {
        expect(migrationLower, contains('add column if not exists $column'));
      }
      for (final movement in const ['set_disassembly', 'set_assembly']) {
        expect(migrationLower, contains(movement));
      }
      expect(migrationLower, contains("revoke insert, update, delete on public.price_history"));
      expect(migrationLower, contains('revoke insert, update, delete on public.payment_allocations'));
      expect(migrationLower, contains('revoke insert, update, delete on public.supplier_payment_allocations'));
      expect(migrationLower, contains('revoke insert, update, delete on public.owner_reimbursements'));
      expect(migrationLower, contains('uq_sales_payments_receipt_number'));
      expect(migrationLower, contains('payment_allocations_one_target_check'));
      expect(migrationLower, contains('unique nulls not distinct'));
    });

    test('migration is marked local-only (not pushed to cloud)', () {
      expect(migrationLower, contains('not pushed to the linked cloud'));
      expect(migrationLower, contains('phase 2 base schema'));
    });

    test('SQL review test covers new tables, RLS, sync_seq triggers, lockdown', () {
      expect(sqlTest, contains("raise notice 'Phase 2 Round 4 schema/RLS/sync_seq checks passed.'"));
      expect(sqlTest, contains('price_history'));
      expect(sqlTest, contains('set_conversion_item_costs'));
      expect(sqlTest, contains('payment_allocations'));
      expect(sqlTest, contains('supplier_payment_allocations'));
      expect(sqlTest, contains('owner_reimbursements'));
      expect(sqlTest, contains('receipt_number'));
      expect(sqlTest, contains('payment_source'));
      expect(sqlTest, contains('relrowsecurity'));
      expect(sqlTest, contains('trg_%s_sync_seq'));
      expect(sqlTest, contains('has_table_privilege'));
    });
  });
}
