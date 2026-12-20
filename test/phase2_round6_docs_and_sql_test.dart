import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

void main() {
  const docDir = 'agent files/phase 1 and phase 2';
  final architecture = File('$docDir/phase2_architecture_and_rules.md').readAsStringSync();
  final schemas = File('$docDir/phase2_database_schemas.md').readAsStringSync();
  final accounting = File('$docDir/phase2_accounting_and_permissions.md').readAsStringSync();
  final sync = File('$docDir/phase2_sync_and_acceptance.md').readAsStringSync();
  final migration = File('supabase/migrations/20261220000001_phase2_round4_schema_fixes.sql').readAsStringSync();
  final tail2 = File('round5_tail2.sql').readAsStringSync();
  final round5Rules = File('lib/domain/phase2_round5_rules.dart').readAsStringSync();

  test('D1: no DEFERRABLE CHECK, idempotent ADD CONSTRAINT, standalone DROP POLICY', () {
    expect(migration, isNot(contains('deferrable initially immediate')));
    expect(migration, contains('drop constraint if exists purchases_owner_personal_no_shift_check'));
    expect(migration, contains('drop constraint if exists supplier_payments_owner_personal_no_shift_check'));
    expect(migration, contains('drop constraint if exists owner_reimbursements_cash_requires_shift_check'));
    expect(migration, isNot(contains('alter table public.sales_invoice_adjustments\n  drop policy')));
    expect(tail2, isNot(contains('alter table public.sales_invoice_adjustments\n  drop policy')));
    expect(tail2, contains('drop policy if exists sales_invoice_adjustments_parent_scope on public.sales_invoice_adjustments;'));
  });

  test('D2: drivers is created before sales_invoice_services and quotation_services', () {
    final driversAt = migration.indexOf('create table if not exists public.drivers');
    final servicesAt = migration.indexOf('create table if not exists public.sales_invoice_services');
    final quoteServicesAt = migration.indexOf('create table if not exists public.quotation_services');
    expect(driversAt, greaterThanOrEqualTo(0));
    expect(driversAt, lessThan(servicesAt));
    expect(driversAt, lessThan(quoteServicesAt));
  });

  test('D3: user_has_flag reads each flag; SECURITY DEFINER + fixed search_path + grants', () {
    for (final flag in const [
      'can_purchase', 'can_expense', 'can_cancel_invoice', 'can_inventory_ops',
      'can_override_14d_return', 'can_return_set_part', 'can_transfer_cashbox',
      'can_payout', 'can_mark_transport_done', 'can_sell_above_stock',
    ]) {
      expect(migration, contains("when '$flag' then up.$flag"));
    }
    expect(migration, contains('else false'));
    expect(migration, isNot(contains("coalesce(can_payout,false) = (p = 'can_payout')")));
    expect(migration, contains('security definer'));
    expect(migration, contains("set search_path = ''"));
    expect(migration, contains('grant usage on schema private to authenticated'));
    expect(migration, contains('grant execute on function private.user_has_flag(text) to authenticated'));
    expect(migration, contains('revoke all on function private.user_has_flag(text) from public'));
  });

  test('D4: child policies follow parent invoice scope, never source_branch_id; drivers readable', () {
    expect(migration, contains('create policy drivers_read_auth on public.drivers'));
    expect(migration, contains('sales_invoice_services_read_via_invoice'));
    expect(migration, contains('sales_invoice_adjustments_parent_scope'));
    expect(migration, contains('sales_invoice_line_set_components_parent_scope'));
    expect(migration, isNot(contains('ii.source_branch_id')));
  });

  test('D5: cost moved to owner-only companion table', () {
    final componentsCreate = migration.substring(
      migration.indexOf('create table if not exists public.sales_invoice_line_set_components ('),
      migration.indexOf('-- D5: owner-only cost companion'),
    );
    expect(componentsCreate, isNot(contains('allocated_sale_cost_piasters')));
    expect(migration, contains('create table if not exists public.sales_invoice_line_set_component_costs'));
    expect(migration, contains('sales_invoice_line_set_component_costs_owner_only'));
    expect(schemas, contains('| `sales_invoice_line_set_component_costs` |'));
  });

  test('D6: deposit pending fees stay in 2201; 2204 only for standard sales; A/B/C = 0', () {
    expect(accounting, contains('total cash out `216`'));
    expect(accounting, contains('total cash out `0`'));
    expect(accounting, contains('total cash out `260`'));
    expect(accounting, contains('`2204 = 0`'));
    expect(accounting, contains('no `Dr 2204` on cancellation'));
    expect(accounting, contains('[PROPOSED FOR ACCOUNTANT]'));
    expect(architecture, contains('`2204 = 0`'));
  });

  test('D7: adjustments are memo rows with no journal template', () {
    expect(architecture, contains('Memo records only (D7): these rows carry NO journal lines.'));
    expect(accounting, contains('Memo rows only (D7): `sales_invoice_adjustments` carries NO journal lines.'));
    expect(architecture, isNot(contains('positive goods reprice: `Dr 1201 / Cr 4101`')));
    expect(accounting, isNot(contains('`goods_reprice > 0`: `Dr 1201 / Cr 4101`')));
    expect(round5Rules, isNot(contains('buildInvoiceAdjustmentEntry')));
  });

  test('D8: guarded legacy backfill, constraint triggers, revokes, inline FK, no local table drop', () {
    expect(migration, contains('Unknown driver'));
    expect(migration, contains('information_schema.columns'));
    expect(migration, contains('create constraint trigger trg_payment_allocations_total'));
    expect(migration, contains('create constraint trigger trg_sales_payments_alloc_total'));
    expect(migration, contains('create constraint trigger trg_supplier_payment_allocations_total'));
    expect(migration, contains('create constraint trigger trg_supplier_payments_alloc_total'));
    expect(migration, contains('deferrable initially deferred'));
    expect(migration, contains('revoke insert, update, delete on public.drivers'));
    expect(migration, contains('revoke insert, update, delete on public.sales_invoice_adjustments'));
    expect(migration, contains('revoke insert, update, delete on public.sales_invoice_line_set_components'));
    expect(migration, contains('revoke insert, update, delete on public.sales_invoice_line_set_component_costs'));
    expect(migration, contains('shift_id uuid references public.cashbox_shifts(id)'));
    expect(migration, isNot(contains("conkey = '{5}'")));
    expect(migration, isNot(contains('alter table public.local_security_state')));
    expect(migration, isNot(contains('drop column local_db_key_dpapi_blob')));
  });

  test('D9: acceptance matrix uses consistent EGP/piaster worked numbers', () {
    expect(sync, contains('1,045 EGP (104,500 piasters)'));
    expect(sync, contains('257,144 / 214,285 / 128,571 piasters (sum 600,000)'));
    expect(sync, contains('180,000 / 150,000 / 90,000 piasters (sum 420,000)'));
    expect(sync, contains('A net 1,000 EGP (100,000 piasters)'));
    expect(sync, contains('Return of A refunds 900 EGP'));
    expect(sync, contains('two delivery services at 50 EGP each (5,000 piasters)'));
    expect(architecture, contains('**Confirmed rule (C8):** any employee may mark a delivery row done'));
    expect(architecture, isNot(contains('Proposed rule awaiting client confirmation')));
  });
}
