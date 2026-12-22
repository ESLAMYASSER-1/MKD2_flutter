-- Phase 5 stock-document sync test: quotation, inventory adjustment, Set conversion.
-- Requires the full Phase 2 harness + phase5 treasury sync migration.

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

begin;

-- Seed product/set/component rows and exact stock.
insert into public.products (
  id, code, name, selling_price_piasters, contractor_price_piasters
)
values
  ('bbbbbbbb-0000-0000-0000-000000000002', 'SET-1', 'طقم', 20000, 18000),
  ('bbbbbbbb-0000-0000-0000-000000000003', 'CMP-1', 'مكوّن', 8000, 7000)
on conflict (id) do nothing;

insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
values
  ('11111111-1111-1111-1111-111111111111', 'bbbbbbbb-0000-0000-0000-000000000001', 5, 4000),
  ('11111111-1111-1111-1111-111111111111', 'bbbbbbbb-0000-0000-0000-000000000002', 10, 16000),
  ('11111111-1111-1111-1111-111111111111', 'bbbbbbbb-0000-0000-0000-000000000003', 0, 8000)
on conflict (branch_id, product_id) do update
set quantity = excluded.quantity, wac_piasters = excluded.wac_piasters;

-- ===========================================================================
-- 1) Quotation create, retry and cancel
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_quotation(
  p_client_tx_uuid => 'd2d2d2d2-0000-0000-0000-000000000011',
  p_quotation_id => 'd2d2d2d2-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_quote_number => 'QT-SQL-1',
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_employee_id => 'aaaaaaaa-0000-0000-0000-000000000002',
  p_is_contractor_price => false,
  p_discount_piasters => 500,
  p_client_total_piasters => 19000,
  p_validity_days => 14,
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000,"discount_piasters":500}]'::jsonb
);
-- Retry with the same client_tx_uuid.
select public.rpc_sync_quotation(
  p_client_tx_uuid => 'd2d2d2d2-0000-0000-0000-000000000011',
  p_quotation_id => 'd2d2d2d2-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_quote_number => 'QT-SQL-1',
  p_validity_days => 14,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000,"discount_piasters":500}]'::jsonb
);
-- Cancel uses its own client_tx_uuid and only ids.
select public.rpc_sync_quotation(
  p_client_tx_uuid => 'd2d2d2d2-0000-0000-0000-000000000012',
  p_quotation_id => 'd2d2d2d2-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_action => 'cancel'
);
reset role;

select public.test_assert(
  (select count(*) from public.quotations
   where quote_number = 'QT-SQL-1') = 1,
  'quotation retry must not duplicate');
select public.test_assert(
  (select total_piasters = 19000 from public.quotations
   where id = 'd2d2d2d2-0000-0000-0000-000000000001'),
  'quotation total must be subtotal - invoice discount');
select public.test_assert(
  (select line_total_piasters = 19500 from public.quotation_items
   where quotation_id = 'd2d2d2d2-0000-0000-0000-000000000001'),
  'quotation line total must be gross - line discount');
select public.test_assert(
  (select status = 'cancelled' from public.quotations
   where id = 'd2d2d2d2-0000-0000-0000-000000000001'),
  'quotation cancel must set the status');

-- ===========================================================================
-- 2) Inventory adjustment
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_inventory_adjustment(
  p_client_tx_uuid => 'd3d3d3d3-0000-0000-0000-000000000011',
  p_adjustment_id => 'd3d3d3d3-0000-0000-0000-000000000001',
  p_doc_number => 'ADJ-SQL-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","expected_qty":5,"counted_qty":3,"delta_qty":-2,"reason":"تالف"}]'::jsonb
);
do $$
declare v_msg text;
begin
  begin
    perform public.rpc_sync_inventory_adjustment(
      p_client_tx_uuid => 'd3d3d3d3-0000-0000-0000-000000000012',
      p_adjustment_id => 'd3d3d3d3-0000-0000-0000-000000000002',
      p_doc_number => 'ADJ-SQL-2',
      p_branch_id => '11111111-1111-1111-1111-111111111111',
      p_client_created_at => now(),
      p_sync_protocol_version => 1,
      p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","expected_qty":3,"counted_qty":0,"delta_qty":-100,"reason":"خطأ"}]'::jsonb
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%negative%' then
    raise exception 'expected a negative stock rejection, got: %', v_msg;
  end if;
end $$;
reset role;

select public.test_assert(
  (select quantity = 3 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'adjustment must reduce the branch stock');
select public.test_assert(
  (select count(*) from public.stock_movements
   where reference_id = 'd3d3d3d3-0000-0000-0000-000000000001'
     and movement_type = 'adjustment' and delta_qty = -2) = 1,
  'adjustment must write one movement');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'd3d3d3d3-0000-0000-0000-000000000001'
     and l.account_code = '5201' and l.debit_piasters = 8000) = 1
  and (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'd3d3d3d3-0000-0000-0000-000000000001'
     and l.account_code = '1301' and l.credit_piasters = 8000) = 1,
  'shortage must post Dr 5201 / Cr 1301 at WAC');
select public.test_assert(
  (select count(*) from public.inventory_adjustments
   where client_tx_uuid = 'd3d3d3d3-0000-0000-0000-000000000012') = 0,
  'the rejected adjustment must not be stored');

-- ===========================================================================
-- 3) Set disassembly then assembly
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_set_conversion(
  p_client_tx_uuid => 'd4d4d4d4-0000-0000-0000-000000000011',
  p_conversion_id => 'd4d4d4d4-0000-0000-0000-000000000001',
  p_conversion_number => 'SET-SQL-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_direction => 'disassembly',
  p_set_product_id => 'bbbbbbbb-0000-0000-0000-000000000002',
  p_quantity => 1,
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000002","role":"set","quantity":1},{"product_id":"bbbbbbbb-0000-0000-0000-000000000003","role":"component","quantity":2}]'::jsonb
);
select public.rpc_sync_set_conversion(
  p_client_tx_uuid => 'd4d4d4d4-0000-0000-0000-000000000012',
  p_conversion_id => 'd4d4d4d4-0000-0000-0000-000000000002',
  p_conversion_number => 'SET-SQL-2',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_direction => 'assembly',
  p_set_product_id => 'bbbbbbbb-0000-0000-0000-000000000002',
  p_quantity => 1,
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000002","role":"set","quantity":1},{"product_id":"bbbbbbbb-0000-0000-0000-000000000003","role":"component","quantity":2}]'::jsonb
);
do $$
declare v_msg text;
begin
  begin
    perform public.rpc_sync_set_conversion(
      p_client_tx_uuid => 'd4d4d4d4-0000-0000-0000-000000000013',
      p_conversion_id => 'd4d4d4d4-0000-0000-0000-000000000003',
      p_conversion_number => 'SET-SQL-3',
      p_branch_id => '11111111-1111-1111-1111-111111111111',
      p_direction => 'disassembly',
      p_set_product_id => 'bbbbbbbb-0000-0000-0000-000000000002',
      p_quantity => 100,
      p_client_created_at => now(),
      p_sync_protocol_version => 1,
      p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000002","role":"set","quantity":100},{"product_id":"bbbbbbbb-0000-0000-0000-000000000003","role":"component","quantity":200}]'::jsonb
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%negative%' then
    raise exception 'expected a negative stock rejection, got: %', v_msg;
  end if;
end $$;
reset role;

select public.test_assert(
  (select quantity = 10 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000002'),
  'set quantity must be back to 10 after assembly');
select public.test_assert(
  (select quantity = 0 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000003'),
  'component quantity must be back to 0 after assembly');
select public.test_assert(
  (select count(*) from public.set_conversions
   where id in ('d4d4d4d4-0000-0000-0000-000000000001',
                'd4d4d4d4-0000-0000-0000-000000000002')) = 2,
  'both conversions must be stored');
select public.test_assert(
  (select count(*) from public.stock_movements
   where movement_type in ('set_disassembly', 'set_assembly')
     and reference_id in ('d4d4d4d4-0000-0000-0000-000000000001',
                          'd4d4d4d4-0000-0000-0000-000000000002')) = 4,
  'each conversion writes one movement per item');

rollback;

do $$ begin raise notice 'Phase 5 stock document sync tests passed.'; end $$;
