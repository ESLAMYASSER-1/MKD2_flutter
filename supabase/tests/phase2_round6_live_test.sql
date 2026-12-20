-- Phase 2 Round 6 live PostgreSQL test (D1-D8 + C2/C4/C5/C7/C10/C12/C15).
-- Requires: local_pg_bootstrap + phase1 + round3 + base_schema_stub + round6 legacy
-- seed + round4 migration. Run with:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/phase2_round6_live_test.sql
--
-- JWT claims are injected through request.jwt.claims exactly like PostgREST, and
-- each scenario runs under `set local role authenticated` so RLS is evaluated.

create or replace function public.test_assert(p_ok boolean, p_msg text)
returns void
language plpgsql
as $$
begin
  if not coalesce(p_ok, false) then
    raise exception 'ASSERT FAILED: %', p_msg;
  end if;
end $$;
grant execute on function public.test_assert(boolean, text) to authenticated, anon;

-- ===========================================================================
-- 1) Legacy backfill results (D2/D8)
-- ===========================================================================
do $$
declare
  v_ali uuid;
  v_unknown uuid;
  v_payout_driver uuid;
begin
  select id into v_ali from public.drivers where name = 'Ali';
  if v_ali is null then raise exception 'D8: legacy driver_name was not seeded'; end if;
  select id into v_unknown from public.drivers where client_tx_uuid = '00000000-0000-0000-0000-000000000001';
  if v_unknown is null then raise exception 'D8: unknown driver row missing'; end if;

  if not exists (
    select 1 from public.sales_invoice_services
    where invoice_id = '33333333-3333-3333-3333-333333333331'
      and service_type = 'delivery' and driver_id = v_ali and amount_piasters = 5000
  ) then raise exception 'D8: legacy delivery fee not backfilled with driver Ali'; end if;

  if not exists (
    select 1 from public.sales_invoice_services
    where invoice_id = '33333333-3333-3333-3333-333333333332'
      and service_type = 'delivery' and driver_id = v_unknown and amount_piasters = 3000
  ) then raise exception 'D8: legacy delivery fee without driver_name not backfilled to unknown driver'; end if;

  if not exists (
    select 1 from public.sales_invoice_services
    where invoice_id = '33333333-3333-3333-3333-333333333331'
      and service_type = 'plumber' and amount_piasters = 2000
  ) then raise exception 'D8: legacy plumber commission not backfilled'; end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name in ('plumber_id','delivery_fee_piasters','driver_name','plumber_commission_piasters')
  ) then raise exception 'D8: legacy header columns were not dropped after backfill'; end if;

  select driver_id into v_payout_driver from public.driver_payouts
  where id = '55555555-5555-5555-5555-555555555551';
  if v_payout_driver is distinct from v_ali then
    raise exception 'D8: driver_payouts.driver_id not backfilled from driver_name';
  end if;
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'driver_payouts' and column_name = 'driver_name'
  ) then raise exception 'D8: driver_payouts.driver_name not dropped'; end if;

  if (select column_default from information_schema.columns
      where table_schema = 'public' and table_name = 'delivery_items'
        and column_name = 'unit_price_piasters') is not null then
    raise exception 'C15: delivery_items.unit_price_piasters still has a default';
  end if;

  raise notice 'Legacy backfill checks passed.';
end $$;

-- ===========================================================================
-- 2) Helper function privileges and SECURITY DEFINER metadata (D3)
-- ===========================================================================
do $$
begin
  if not has_schema_privilege('authenticated', 'private', 'USAGE') then
    raise exception 'D3: authenticated lacks USAGE on private';
  end if;
  if has_schema_privilege('anon', 'private', 'USAGE') then
    raise exception 'D3: anon still has USAGE on private';
  end if;
  if not has_function_privilege('authenticated', 'private.user_has_flag(text)', 'EXECUTE') then
    raise exception 'D3: authenticated lacks EXECUTE on user_has_flag';
  end if;
  if has_function_privilege('anon', 'private.user_has_flag(text)', 'EXECUTE') then
    raise exception 'D3: anon still has EXECUTE on user_has_flag';
  end if;
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private'
      and p.proname in ('current_user_role','current_user_branch','user_has_flag')
      and (not p.prosecdef or p.proconfig is null)
  ) then raise exception 'D3: private helpers are not SECURITY DEFINER with fixed search_path'; end if;
end $$;

-- ===========================================================================
-- 3) Seed data for RLS scenarios
-- ===========================================================================
insert into public.sales_invoice_items (id, invoice_id, product_id, quantity, unit_price_piasters, line_total_piasters, source_branch_id)
values
  ('66666666-6666-6666-6666-666666666661', '33333333-3333-3333-3333-333333333331',
   'bbbbbbbb-0000-0000-0000-000000000001', 2, 5000, 10000,
   '11111111-1111-1111-1111-111111111111'),
  ('66666666-6666-6666-6666-666666666662', '33333333-3333-3333-3333-333333333332',
   'bbbbbbbb-0000-0000-0000-000000000001', 1, 10000, 10000,
   '11111111-1111-1111-1111-111111111111') -- deliberately source B1 while invoice is B2
on conflict (id) do nothing;

insert into public.sales_invoice_services (id, invoice_id, service_type, driver_id, amount_piasters, transport_status)
select '77777777-7777-7777-7777-777777777771', '33333333-3333-3333-3333-333333333331',
       'delivery', id, 5000, 'pending'
from public.drivers where name = 'Ali'
on conflict (id) do nothing;

insert into public.sales_invoice_services (id, invoice_id, service_type, driver_id, amount_piasters, transport_status)
select '77777777-7777-7777-7777-777777777772', '33333333-3333-3333-3333-333333333332',
       'delivery', id, 3000, 'done'
from public.drivers where name = 'Ali'
on conflict (id) do nothing;

insert into public.sales_invoice_adjustments (id, invoice_id, adjustment_type, amount_piasters)
values
  ('88888888-8888-8888-8888-888888888881', '33333333-3333-3333-3333-333333333331', 'goods_reprice', 100),
  ('88888888-8888-8888-8888-888888888882', '33333333-3333-3333-3333-333333333332', 'commission_reprice', -50)
on conflict (id) do nothing;

insert into public.sales_invoice_line_set_components (id, invoice_item_id, component_product_id, quantity, allocated_share_piasters)
values
  ('99999999-9999-9999-9999-999999999991', '66666666-6666-6666-6666-666666666661',
   'bbbbbbbb-0000-0000-0000-000000000001', 1, 6000),
  ('99999999-9999-9999-9999-999999999992', '66666666-6666-6666-6666-666666666662',
   'bbbbbbbb-0000-0000-0000-000000000001', 1, 5000)
on conflict (id) do nothing;

insert into public.sales_invoice_line_set_component_costs (component_id, allocated_sale_cost_piasters)
values
  ('99999999-9999-9999-9999-999999999991', 4200),
  ('99999999-9999-9999-9999-999999999992', 3500)
on conflict (component_id) do nothing;

insert into public.cashbox_shifts (id, branch_id, opened_by, opening_cash_piasters)
values
  ('12121212-1212-1212-1212-121212121211', '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-0000-0000-0000-000000000002', 10000),
  ('12121212-1212-1212-1212-121212121212', '22222222-2222-2222-2222-222222222222',
   'aaaaaaaa-0000-0000-0000-000000000003', 10000)
on conflict (id) do nothing;

insert into public.cashbox_movements (id, branch_id, shift_id, employee_id, direction, amount_piasters, source_type)
values
  ('13131313-1313-1313-1313-131313131311', '11111111-1111-1111-1111-111111111111',
   '12121212-1212-1212-1212-121212121211', 'aaaaaaaa-0000-0000-0000-000000000002',
   'in', 1000, 'sale'),
  ('13131313-1313-1313-1313-131313131312', '11111111-1111-1111-1111-111111111111',
   '12121212-1212-1212-1212-121212121211', 'aaaaaaaa-0000-0000-0000-000000000001',
   'out', 1000, 'owner_reimbursement'),
  ('13131313-1313-1313-1313-131313131313', '22222222-2222-2222-2222-222222222222',
   '12121212-1212-1212-1212-121212121212', 'aaaaaaaa-0000-0000-0000-000000000003',
   'in', 1000, 'sale'),
  ('13131313-1313-1313-1313-131313131314', '22222222-2222-2222-2222-222222222222',
   '12121212-1212-1212-1212-121212121212', 'aaaaaaaa-0000-0000-0000-000000000001',
   'out', 1000, 'owner_reimbursement'),
  ('13131313-1313-1313-1313-131313131315', '11111111-1111-1111-1111-111111111111',
   '12121212-1212-1212-1212-121212121211', 'aaaaaaaa-0000-0000-0000-000000000001',
   'out', 1000, 'owner_withdrawal'),
  ('13131313-1313-1313-1313-131313131316', '11111111-1111-1111-1111-111111111111',
   '12121212-1212-1212-1212-121212121211', 'aaaaaaaa-0000-0000-0000-000000000001',
   'out', 1000, 'salary_expense')
on conflict (id) do nothing;

insert into public.opening_balances (id, client_tx_uuid, entity_type, entity_id, branch_id, direction, amount_piasters)
values ('14141414-1414-1414-1414-141414141411', '14141414-1414-1414-1414-141414141412',
        'customer', 'cccccccc-0000-0000-0000-000000000001',
        '11111111-1111-1111-1111-111111111111', 'debit', 1500)
on conflict (id) do nothing;

insert into public.price_history (id, product_id, price_type, old_price_piasters, new_price_piasters, changed_by, source)
values ('15151515-1515-1515-1515-151515151511', 'bbbbbbbb-0000-0000-0000-000000000001',
        'selling', 9000, 10000, 'aaaaaaaa-0000-0000-0000-000000000001', 'manual')
on conflict (id) do nothing;

insert into public.owner_reimbursements (
  id, client_tx_uuid, reimbursement_number, branch_id, shift_id, owner_id,
  payment_method, amount_piasters, client_created_at
) values (
  '16161616-1616-1616-1616-161616161611', '16161616-1616-1616-1616-161616161612',
  'OR-1', '11111111-1111-1111-1111-111111111111',
  '12121212-1212-1212-1212-121212121211', 'aaaaaaaa-0000-0000-0000-000000000001',
  'cash', 500, now()
) on conflict (id) do nothing;

insert into public.set_conversions (id, client_tx_uuid, conversion_number, branch_id, direction, set_product_id, quantity, shift_id, employee_id, client_created_at)
values ('17171717-1717-1717-1717-171717171711', '17171717-1717-1717-1717-171717171712',
        'SC-1', '11111111-1111-1111-1111-111111111111', 'disassembly',
        'bbbbbbbb-0000-0000-0000-000000000001', 1,
        '12121212-1212-1212-1212-121212121211',
        'aaaaaaaa-0000-0000-0000-000000000002', now())
on conflict (id) do nothing;

insert into public.set_conversion_items (id, conversion_id, product_id, role, quantity)
values ('18181818-1818-1818-1818-181818181811', '17171717-1717-1717-1717-171717171711',
        'bbbbbbbb-0000-0000-0000-000000000001', 'set', 1)
on conflict (id) do nothing;

insert into public.quotations (id, quote_number, branch_id, employee_id)
values ('23232323-2323-2323-2323-232323232311', 'Q-1',
        '11111111-1111-1111-1111-111111111111',
        'aaaaaaaa-0000-0000-0000-000000000002')
on conflict (id) do nothing;

insert into public.quotation_services (id, quotation_id, service_type, plumber_id, amount_piasters)
values ('23232323-2323-2323-2323-232323232312', '23232323-2323-2323-2323-232323232311',
        'plumber', 'eeeeeeee-0000-0000-0000-000000000001', 1000)
on conflict (id) do nothing;

insert into public.set_conversion_item_costs (conversion_item_id, allocated_cost_piasters, wac_after_piasters)
values ('18181818-1818-1818-1818-181818181811', 4200, 4200)
on conflict (conversion_item_id) do nothing;

insert into public.sales_payments (id, branch_id, employee_id, amount_piasters, payment_method)
values ('19191919-1919-1919-1919-191919191911', '11111111-1111-1111-1111-111111111111',
        'aaaaaaaa-0000-0000-0000-000000000002', 100, 'cash')
on conflict (id) do nothing;

insert into public.payment_allocations (id, payment_id, invoice_id, amount_piasters)
values ('19191919-1919-1919-1919-191919191912', '19191919-1919-1919-1919-191919191911',
        '33333333-3333-3333-3333-333333333331', 60)
on conflict (id) do nothing;

insert into public.purchases (id, branch_id, supplier_id, employee_id, payment_method, paid_piasters, total_piasters)
values ('20202020-2020-2020-2020-202020202011', '11111111-1111-1111-1111-111111111111',
        'dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001',
        'cash', 100, 100)
on conflict (id) do nothing;

insert into public.purchases (id, branch_id, supplier_id, employee_id, payment_method, paid_piasters, total_piasters)
values ('20202020-2020-2020-2020-202020202014', '11111111-1111-1111-1111-111111111111',
        'dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001',
        'cash', 100, 100)
on conflict (id) do nothing;

insert into public.supplier_payments (id, branch_id, supplier_id, employee_id, payment_method, amount_piasters)
values ('20202020-2020-2020-2020-202020202012', '11111111-1111-1111-1111-111111111111',
        'dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001',
        'cash', 100)
on conflict (id) do nothing;

insert into public.supplier_payment_allocations (id, payment_id, purchase_id, amount_piasters)
values ('20202020-2020-2020-2020-202020202013', '20202020-2020-2020-2020-202020202012',
        '20202020-2020-2020-2020-202020202011', 60)
on conflict (id) do nothing;

-- ===========================================================================
-- 4) Employee of B1: every RLS policy touched by the round-4/5 delta
-- ===========================================================================
begin;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;

select public.test_assert(
  (select string_agg(flag, ',') from (
     values
       ('can_purchase', private.user_has_flag('can_purchase'), false),
       ('can_expense', private.user_has_flag('can_expense'), true),
       ('can_cancel_invoice', private.user_has_flag('can_cancel_invoice'), false),
       ('can_inventory_ops', private.user_has_flag('can_inventory_ops'), true),
       ('can_override_14d_return', private.user_has_flag('can_override_14d_return'), false),
       ('can_return_set_part', private.user_has_flag('can_return_set_part'), true),
       ('can_transfer_cashbox', private.user_has_flag('can_transfer_cashbox'), false),
       ('can_payout', private.user_has_flag('can_payout'), true),
       ('can_mark_transport_done', private.user_has_flag('can_mark_transport_done'), false),
       ('can_sell_above_stock', private.user_has_flag('can_sell_above_stock'), true)
   ) v(flag, actual, expected)
   where actual is distinct from expected
  ) is null,
  'D3: user_has_flag per-flag mismatch');

select public.test_assert(private.user_has_flag('no_such_flag') = false,
  'D3: unknown flag must be false');

select public.test_assert(
  (select count(*) from public.sales_invoice_services
   where id in ('77777777-7777-7777-7777-777777777771',
                '77777777-7777-7777-7777-777777777772')) = 2,
  'C4: employee B1 must read both B1 and B2 invoice services');
select public.test_assert((select count(*) from public.sales_invoice_adjustments) = 2,
  'C4: employee B1 must read both B1 and B2 invoice adjustments');
select public.test_assert((select count(*) from public.sales_invoice_line_set_components) = 2,
  'C4: employee B1 must read both B1 and B2 Set components');
select public.test_assert((select count(*) from public.sales_invoice_line_set_component_costs) = 0,
  'D5: employee must not read Set component costs');
select public.test_assert((select count(*) from public.drivers) = 2,
  'D4: employee must read the drivers directory');
select public.test_assert((select count(*) from public.cashbox_movements) = 1,
  'C2/D8: employee must see only own-branch non-owner cashbox movements');
select public.test_assert((select count(*) from public.cashbox_movements
                           where source_type = 'owner_reimbursement') = 0,
  'C2: employee must not read owner_reimbursement movements from either branch');
select public.test_assert((select count(*) from public.opening_balances) = 0,
  'C12: employee must not read opening balances');
select public.test_assert((select count(*) from public.price_history) = 0,
  'employee must not read price history');
select public.test_assert((select count(*) from public.owner_reimbursements) = 0,
  'employee must not read owner reimbursements');
select public.test_assert((select count(*) from public.set_conversion_item_costs) = 0,
  'employee must not read set conversion costs');
select public.test_assert((select count(*) from public.payment_allocations) = 1,
  'employee must read payment allocations of visible payments');
select public.test_assert((select count(*) from public.supplier_payment_allocations) = 0,
  'employee without can_purchase must not read supplier allocations');
select public.test_assert((select count(*) from public.quotation_services) = 1,
  'employee must read quotation services');
select public.test_assert((select count(*) from public.set_conversions) = 1,
  'employee must read set conversion headers');
select public.test_assert((select count(*) from public.set_conversion_items) = 1,
  'employee must read set conversion items');

-- Direct writes are RPC-only.
do $$
begin
  begin
    insert into public.drivers (name) values ('direct-write');
    raise exception 'D4: direct drivers INSERT unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.sales_invoice_adjustments (invoice_id, adjustment_type, amount_piasters)
    values ('33333333-3333-3333-3333-333333333331', 'other', 1);
    raise exception 'D8: direct adjustments INSERT unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
  begin
    insert into public.sales_invoice_line_set_components (invoice_item_id, component_product_id, quantity, allocated_share_piasters)
    values ('66666666-6666-6666-6666-666666666661', 'bbbbbbbb-0000-0000-0000-000000000001', 1, 1);
    raise exception 'D8: direct Set components INSERT unexpectedly succeeded';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Writes go through the party RPC.
select public.test_assert(public.rpc_sync_party('driver', 'RPC Driver') is not null,
  'D4: rpc_sync_party must create a driver');
select public.test_assert((select count(*) from public.drivers) = 3,
  'D4: rpc_sync_party driver must be visible');

reset role;
rollback;

-- ===========================================================================
-- 5) Permitted purchaser reads supplier allocations
-- ===========================================================================
begin;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000004","role":"authenticated"}', true);
set local role authenticated;
select public.test_assert((select count(*) from public.supplier_payment_allocations) = 1,
  'purchaser must read supplier payment allocations');
select public.test_assert((select count(*) from public.cashbox_movements) = 1,
  'purchaser B1 sees only B1 non-owner movements');
reset role;
rollback;

-- ===========================================================================
-- 6) Employee of B2
-- ===========================================================================
begin;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000003","role":"authenticated"}', true);
set local role authenticated;
select public.test_assert(
  (select count(*) from public.sales_invoice_services
   where id in ('77777777-7777-7777-7777-777777777771',
                '77777777-7777-7777-7777-777777777772')) = 2,
  'C4: employee B2 must read both branches services');
select public.test_assert((select count(*) from public.cashbox_movements) = 1,
  'employee B2 sees only B2 non-owner movements');
select public.test_assert((select count(*) from public.cashbox_movements
                           where source_type = 'owner_reimbursement') = 0,
  'employee B2 must not read owner_reimbursement movements');
reset role;
rollback;

-- ===========================================================================
-- 7) Owner
-- ===========================================================================
begin;
select set_config('request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;
select public.test_assert((select count(*) from public.cashbox_movements) = 6,
  'owner must read all cashbox movements');
select public.test_assert((select count(*) from public.opening_balances) = 1,
  'owner must read opening balances');
select public.test_assert((select count(*) from public.price_history) = 1,
  'owner must read price history');
select public.test_assert((select count(*) from public.owner_reimbursements) = 1,
  'owner must read owner reimbursements');
select public.test_assert((select count(*) from public.set_conversion_item_costs) = 1,
  'owner must read set conversion costs');
select public.test_assert((select count(*) from public.sales_invoice_line_set_component_costs) = 2,
  'owner must read Set component costs');
select public.test_assert((select count(*) from public.supplier_payment_allocations) = 1,
  'owner must read supplier allocations');
reset role;
rollback;

-- ===========================================================================
-- 8) Anonymous
-- ===========================================================================
begin;
set local role anon;
select public.test_assert((select count(*) from public.drivers) = 0,
  'anon must not read drivers');
select public.test_assert((select count(*) from public.sales_invoice_services) = 0,
  'anon must not read invoice services');
reset role;
rollback;

-- ===========================================================================
-- 9) Deferred allocation-sum constraint triggers (D8)
-- ===========================================================================
do $$
begin
  begin
    insert into public.sales_payments (id, branch_id, employee_id, amount_piasters, payment_method)
    values ('21212121-2121-2121-2121-212121212121', '11111111-1111-1111-1111-111111111111',
            'aaaaaaaa-0000-0000-0000-000000000001', 100, 'cash');
    insert into public.payment_allocations (payment_id, invoice_id, amount_piasters)
    values ('21212121-2121-2121-2121-212121212121', '33333333-3333-3333-3333-333333333331', 60);
    insert into public.payment_allocations (payment_id, invoice_id, amount_piasters)
    values ('21212121-2121-2121-2121-212121212121', '33333333-3333-3333-3333-333333333332', 60);
    set constraints all immediate;
    raise exception 'EXPECTED payment allocation overflow did not fire';
  exception when others then
    if sqlerrm like 'EXPECTED%' then raise; end if;
    if sqlerrm not like '%allocation total exceeds%' then raise; end if;
    raise notice 'Payment allocation overflow correctly deferred until SET CONSTRAINTS: %', sqlerrm;
  end;
end $$;

do $$
begin
  begin
    update public.sales_payments
    set amount_piasters = 50
    where id = '19191919-1919-1919-1919-191919191911';
    set constraints all immediate;
    raise exception 'EXPECTED parent payment reduction did not fire';
  exception when others then
    if sqlerrm like 'EXPECTED%' then raise; end if;
    if sqlerrm not like '%allocation total exceeds%' then raise; end if;
    raise notice 'Parent payment reduction correctly deferred until SET CONSTRAINTS: %', sqlerrm;
  end;
end $$;

do $$
begin
  begin
    insert into public.supplier_payments (id, branch_id, supplier_id, employee_id, payment_method, amount_piasters)
    values ('22222222-3333-4444-5555-666666666661', '11111111-1111-1111-1111-111111111111',
            'dddddddd-0000-0000-0000-000000000001', 'aaaaaaaa-0000-0000-0000-000000000001', 'cash', 100);
    insert into public.supplier_payment_allocations (payment_id, purchase_id, amount_piasters)
    values ('22222222-3333-4444-5555-666666666661', '20202020-2020-2020-2020-202020202011', 60);
    insert into public.supplier_payment_allocations (payment_id, purchase_id, amount_piasters)
    values ('22222222-3333-4444-5555-666666666661', '20202020-2020-2020-2020-202020202014', 60);
    set constraints all immediate;
    raise exception 'EXPECTED supplier allocation overflow did not fire';
  exception when others then
    if sqlerrm like 'EXPECTED%' then raise; end if;
    if sqlerrm not like '%allocation total exceeds%' then raise; end if;
    raise notice 'Supplier allocation overflow correctly deferred until SET CONSTRAINTS: %', sqlerrm;
  end;
end $$;

-- ===========================================================================
-- 10) Exact EGP/piaster rounding vectors used by the docs (D9/C9/C10)
-- ===========================================================================
do $$
declare
  v_set_net bigint := 600000; -- 6,000 EGP in piasters
  v_weights bigint[] := array[300000, 250000, 150000]::bigint[]; -- 3,000/2,500/1,500 EGP
  v_total_weight bigint;
  v_shares bigint[];
  v_costs bigint[];
  v_sum bigint;
  v_largest int;
  i int;
begin
  select sum(w) into v_total_weight from unnest(v_weights) w;

  -- Floor each proportional share, then give the remainder to the largest weight.
  v_shares := array_fill(0::bigint, array[3]);
  for i in 1..3 loop
    v_shares[i] := (v_set_net * v_weights[i]) / v_total_weight;
  end loop;
  select sum(s) into v_sum from unnest(v_shares) s;
  select idx into v_largest from (
    select idx, w, row_number() over (order by w desc, idx) as rn
    from unnest(v_weights) with ordinality as t(w, idx)
  ) ranked where rn = 1;
  v_shares[v_largest] := v_shares[v_largest] + (v_set_net - v_sum);
  if v_shares <> array[257144, 214285, 128571]::bigint[] then
    raise exception 'C10 share split mismatch: %', v_shares;
  end if;

  -- Cost 4,200 EGP split in the same proportions (no remainder here).
  v_costs := array_fill(0::bigint, array[3]);
  for i in 1..3 loop
    v_costs[i] := (420000 * v_weights[i]) / v_total_weight;
  end loop;
  if v_costs <> array[180000, 150000, 90000]::bigint[] then
    raise exception 'C10 cost split mismatch: %', v_costs;
  end if;

  select sum(s) into v_sum from unnest(v_shares) s;
  if v_sum <> v_set_net then
    raise exception 'C10 shares do not sum to the Set line net';
  end if;
end $$;

do $$ begin raise notice 'Phase 2 Round 6 live tests passed.'; end $$;
