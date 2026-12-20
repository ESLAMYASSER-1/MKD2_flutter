import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const docDir = 'agent files/phase 1 and phase 2';
  final architecture = File('$docDir/phase2_architecture_and_rules.md').readAsStringSync();
  final schemas = File('$docDir/phase2_database_schemas.md').readAsStringSync();
  final accounting = File('$docDir/phase2_accounting_and_permissions.md').readAsStringSync();
  final sync = File('$docDir/phase2_sync_and_acceptance.md').readAsStringSync();
  final migration = File('supabase/migrations/20261220000001_phase2_round4_schema_fixes.sql').readAsStringSync();
  final sqlTest = File('supabase/tests/phase2_round4_review_test.sql').readAsStringSync();

  test('All four Phase 2 docs carry the Round 5 C1-C17 header', () {
    for (final doc in [architecture, schemas, accounting, sync]) {
      expect(doc.toLowerCase(), contains('round 5'));
    }
  });

  test('C1: Example C corrected with 6105 before 2201 clearing and 2201 = 0 in A/B/C', () {
    expect(accounting, contains('2201 = 0'));
    expect(accounting, contains('Dr 6105 Absorbed Plumber Commissions: 44'));
    expect(accounting, contains('Dr 2201 Deposits: 260'));
    expect(accounting, contains('cashRefundPiasters = 26000'));
    expect(architecture, contains('2201 = 0'));
    expect(sync, contains('2201 = 0'));
  });

  test('C2: owner_reimbursement excluded from employee cashbox RLS/local sync; opaque owner cash-out', () {
    expect(schemas, contains("source_type IN ('owner_withdrawal','salary_expense','owner_reimbursement')"));
    expect(schemas, contains('owner_cashout_total_piasters'));
    expect(schemas, contains('owner_reimbursement_total_piasters'));
    expect(accounting, contains('owner_reimbursement'));
    expect(accounting, contains('Owner cash-out'));
    expect(sync, contains('owner_reimbursement'));
  });

  test('C3/D8: DPAPI blob removed from Drift local_security_state; stored in protected file outside encrypted DB', () {
    expect(schemas, contains('local_db_key_dpapi_blob'));
    expect(schemas, contains('protected file outside the encrypted database'));
    // Round 6 D8: no SQL statement touches the local Drift table.
    expect(migration, isNot(contains('alter table public.local_security_state')));
    expect(migration, isNot(contains('drop column local_db_key_dpapi_blob')));
    final driftSchema = File('lib/data/local/phase1_db.dart').readAsStringSync();
    expect(driftSchema, contains('class LocalSecurityStates extends Table'));
    expect(driftSchema, contains('lastKnownUtcAt'));
    expect(driftSchema, isNot(contains('local_db_key_dpapi_blob')));
  });

  test('C4: child tables audited for parent scope; employee B1 reads B2 invoice services', () {
    expect(schemas, contains('test employee B1 reads services of B2 invoice'));
    expect(schemas, contains('sales_invoice_adjustments'));
    expect(schemas, contains('sales_invoice_line_set_components'));
  });

  test('C5: sales_invoice_adjustments table', () {
    expect(schemas, contains('| `sales_invoice_adjustments` |'));
    expect(schemas, contains("adjustment_type in ('goods_reprice','commission_reprice','other')"));
    expect(accounting, contains('sales_invoice_adjustments'));
  });

  test('C6: delivery_item_id, most recent lot first, worked lot numbers', () {
    expect(schemas, contains('delivery_item_id uuid nullable FK delivery_items'));
    expect(schemas, contains('most recent delivery lot first'));
    expect(accounting, contains('most recent delivery lot first'));
    expect(accounting, contains('1,800'));
    expect(accounting, contains('1,500'));
    expect(accounting, contains('900'));
    expect(accounting, contains('2,571.44'));
    expect(accounting, contains('1,045'));
    expect(accounting, contains('customer_credit'));
  });

  test('C7: drivers directory, driver_id references', () {
    expect(schemas, contains('| `drivers` |'));
    expect(schemas, contains('driver_id uuid not null FK drivers'));
    expect(schemas, contains('driver_id uuid nullable FK drivers'));
  });

  test('C8: per-row transport_status/transport_done_at, sync_transport_done(service_id)', () {
    expect(schemas, contains("transport_status text not null default 'none'"));
    expect(schemas, contains('transport_done_at timestamptz'));
    expect(accounting, contains('sync_transport_done(service_id)'));
    expect(accounting, contains('any employee, confirmed C8'));
  });

  test('C9: effective discount percent basis points', () {
    expect(schemas, contains('effective_discount_percent_basis_points int not null default 0'));
    expect(schemas, contains('effective_discount_percent_basis_points between 0 and 10000'));
    expect(accounting, contains('1,045'));
  });

  test('C10: sales_invoice_line_set_components snapshot', () {
    expect(schemas, contains('| `sales_invoice_line_set_components` |'));
    expect(schemas, contains('allocated_sale_cost_piasters'));
    expect(accounting, contains('1,800'));
    expect(accounting, contains('1,500'));
    expect(accounting, contains('900'));
    expect(accounting, contains('2,571.44'));
  });

  test('C11: set conversion local deltas, reversal blocks', () {
    expect(accounting, contains('local_stock_deltas'));
    expect(accounting, contains('Reversing a **disassembly** is blocked'));
  });

  test('C12: customer_credit, opening_balances direction', () {
    expect(schemas, contains("direction text not null check (direction in ('debit','credit'))"));
    expect(accounting, contains('customer_credit'));
  });

  test('C14: 2204 Delivery Fees Held replaces pending holds in 2201', () {
    expect(accounting, contains('Delivery Fees Held `[PROPOSED FOR ACCOUNTANT]`'));
    expect(accounting, contains('no `Dr 2204` on cancellation'));
  });

  test('C15: private helper schema, updated_at bump triggers, CHECKs, deferred allocation triggers', () {
    expect(schemas, contains('private.current_user_branch()'));
    expect(migration, contains('create schema if not exists private'));
    expect(migration, contains('create or replace function private.current_user_role()'));
    expect(migration, contains('trg_sales_invoice_services_updated_at'));
    expect(migration, contains('trg_payment_allocations_total'));
    expect(migration, contains('alter table public.delivery_items alter column unit_price_piasters drop default'));
  });

  test('C16: Round-4 B1-B12 acceptance matrix with actual archive output', () {
    expect(sync, contains('1277 x 4096 = 5230592 -> 1277 x 4096 = 5230592 -> 24 x 4096 = 98304'));
  });

  test('C17: quotation_already_converted, immutable child tables', () {
    expect(schemas, contains('quotation_already_converted'));
    expect(sync, contains('immutable line rows inserted atomically'));
  });

  test('Round 5 migration and SQL review test carry the round-5 changes', () {
    expect(migration, contains('create table if not exists public.drivers'));
    expect(migration, contains('create table if not exists public.sales_invoice_adjustments'));
    expect(migration, contains('create table if not exists public.sales_invoice_line_set_components'));
    expect(migration, contains('delivery_item_id'));
    expect(migration, contains('effective_discount_percent_basis_points'));
    expect(migration, contains('trg_drivers_sync_seq'));
    expect(sqlTest, contains('Missing Round-5 tables'));
    expect(sqlTest, contains('Phase 2 Round 5'));
  });
}
