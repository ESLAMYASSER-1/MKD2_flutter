-- Phase 5 sales sync test: rpc_sync_sale and rpc_sync_sale_return.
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

update public.cashbox_shifts set status = 'closed', closed_at = now()
where status = 'open';
update public.branch_stock set quantity = 100, wac_piasters = 3000
where branch_id = '11111111-1111-1111-1111-111111111111'
  and product_id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
values ('11111111-1111-1111-1111-111111111111',
        'bbbbbbbb-0000-0000-0000-000000000001', 100, 3000)
on conflict (branch_id, product_id) do update
set quantity = 100, wac_piasters = 3000;
update public.customers set balance_piasters = 0
where id = 'cccccccc-0000-0000-0000-000000000001';

-- ===========================================================================
-- 1) Standard cash sale
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e1e1e1e1-0000-0000-0000-000000000011',
  p_invoice_id => 'e1e1e1e1-0000-0000-0000-000000000101',
  p_invoice_number => 'INV-SYNC-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_discount_piasters => 1000,
  p_paid_piasters => 5000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000}]'::jsonb
);
-- Retry must not duplicate.
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e1e1e1e1-0000-0000-0000-000000000011',
  p_invoice_number => 'INV-SYNC-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_paid_piasters => 5000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000}]'::jsonb
);
reset role;

select public.test_assert(
  (select count(*) from public.sales_invoices
   where invoice_number = 'INV-SYNC-1') = 1,
  'sale retry must not duplicate');
select public.test_assert(
  (select id = 'e1e1e1e1-0000-0000-0000-000000000101'::uuid
   from public.sales_invoices where invoice_number = 'INV-SYNC-1'),
  'the sale keeps the client invoice id for follow-up documents');
select public.test_assert(
  (select total_piasters = 19000 and paid_piasters = 5000
      and remaining_piasters = 14000
   from public.sales_invoices where invoice_number = 'INV-SYNC-1'),
  'sale totals must be server computed');
select public.test_assert(
  (select quantity = 98 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'sale must reduce the branch stock');
select public.test_assert(
  (select balance_piasters = 14000 from public.customers
   where id = 'cccccccc-0000-0000-0000-000000000001'),
  'unpaid sale must grow the customer balance');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   join public.sales_invoices i on i.id = e.reference_id
   where i.invoice_number = 'INV-SYNC-1'
     and ((l.account_code = '1101' and l.debit_piasters = 5000)
       or (l.account_code = '1201' and l.debit_piasters = 14000)
       or (l.account_code = '4101' and l.credit_piasters = 19000)
       or (l.account_code = '5101' and l.debit_piasters = 6000)
       or (l.account_code = '1301' and l.credit_piasters = 6000))) = 5,
  'sale journal must be cash + AR = revenue, and COGS = inventory');

-- ===========================================================================
-- 2) Credit sale consumes the customer credit
-- ===========================================================================
update public.customers set balance_piasters = -2000
where id = 'cccccccc-0000-0000-0000-000000000001';

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e1e1e1e1-0000-0000-0000-000000000012',
  p_invoice_number => 'INV-SYNC-2',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_paid_piasters => 0,
  p_payment_method => 'customer_credit',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":1,"unit_price_piasters":10000}]'::jsonb
);
reset role;

select public.test_assert(
  (select paid_piasters = 2000 and remaining_piasters = 8000
   from public.sales_invoices where invoice_number = 'INV-SYNC-2'),
  'credit sale must apply the existing customer credit');
select public.test_assert(
  (select balance_piasters = 8000 from public.customers
   where id = 'cccccccc-0000-0000-0000-000000000001'),
  'credit sale balance must net the applied credit');

-- ===========================================================================
-- 3) Return of one unit from the first sale
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale_return(
  p_client_tx_uuid => 'e2e2e2e2-0000-0000-0000-000000000021',
  p_return_number => 'RET-SYNC-1',
  p_original_invoice_id => (
    select id from public.sales_invoices where invoice_number = 'INV-SYNC-1'
  ),
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_refund_payment_method => 'cash',
  p_reason => 'اختبار',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => jsonb_build_array(jsonb_build_object(
    'original_item_id', (
      select ii.id from public.sales_invoice_items ii
      join public.sales_invoices i on i.id = ii.invoice_id
      where i.invoice_number = 'INV-SYNC-1' limit 1
    ),
    'product_id', 'bbbbbbbb-0000-0000-0000-000000000001',
    'quantity', 1
  ))
);
reset role;

select public.test_assert(
  (select returned_qty = 1 from public.sales_invoice_items ii
   join public.sales_invoices i on i.id = ii.invoice_id
   where i.invoice_number = 'INV-SYNC-1'),
  'return must raise the item returned quantity');
select public.test_assert(
  (select quantity = 98 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'return must put the goods back in stock');
select public.test_assert(
  (select remaining_piasters = 9000 and paid_piasters = 0
   from public.sales_invoices where invoice_number = 'INV-SYNC-1'),
  'return must reduce remaining and paid');
select public.test_assert(
  (select count(*) from public.sales_returns
   where return_number = 'RET-SYNC-1') = 1,
  'return document must be stored');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_type = 'sale_return'
     and ((l.account_code = '4102' and l.debit_piasters = 10000)
       or (l.account_code = '1101' and l.credit_piasters = 5000)
       or (l.account_code = '1201' and l.credit_piasters = 5000)
       or (l.account_code = '1301' and l.debit_piasters = 3000)
       or (l.account_code = '5101' and l.credit_piasters = 3000))) = 5,
  'return journal must mirror revenue, refund, AR and cost');

-- Over-return is blocked.
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
do $$
declare v_msg text;
begin
  begin
    perform public.rpc_sync_sale_return(
      p_client_tx_uuid => 'e2e2e2e2-0000-0000-0000-000000000022',
      p_return_number => 'RET-SYNC-2',
      p_original_invoice_id => (
        select id from public.sales_invoices where invoice_number = 'INV-SYNC-1'
      ),
      p_branch_id => '11111111-1111-1111-1111-111111111111',
      p_refund_payment_method => 'cash',
      p_client_created_at => now(),
      p_sync_protocol_version => 1,
      p_items => jsonb_build_array(jsonb_build_object(
        'original_item_id', (
          select ii.id from public.sales_invoice_items ii
          join public.sales_invoices i on i.id = ii.invoice_id
          where i.invoice_number = 'INV-SYNC-1' limit 1
        ),
        'product_id', 'bbbbbbbb-0000-0000-0000-000000000001',
        'quantity', 2
      ))
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%exceeds the sold%' then
    raise exception 'expected an over-return rejection, got: %', v_msg;
  end if;
end $$;
reset role;

-- ===========================================================================
-- 4) A completed sale is accepted even when stock goes negative
-- ===========================================================================
update public.branch_stock set quantity = 1
where branch_id = '11111111-1111-1111-1111-111111111111'
  and product_id = 'bbbbbbbb-0000-0000-0000-000000000001';

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e1e1e1e1-0000-0000-0000-000000000013',
  p_invoice_number => 'INV-SYNC-3',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_paid_piasters => 2000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":1000}]'::jsonb
);
reset role;

select public.test_assert(
  (select quantity = -1 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'a completed sale must be accepted even when stock goes negative');
select public.test_assert(
  (select count(*) = 1 from public.sales_invoices
   where invoice_number = 'INV-SYNC-3'),
  'the shortage sale must be stored for Owner review');

-- ===========================================================================
-- 5) A service sale credits the plumber and its reversal takes it back
-- ===========================================================================
insert into public.plumbers (id, name, balance_piasters)
values ('a1a1a1a1-0000-0000-0000-000000000001', 'سباك الخدمة', 0);

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e1e1e1e1-0000-0000-0000-000000000014',
  p_invoice_id => 'e1e1e1e1-0000-0000-0000-000000000104',
  p_invoice_number => 'INV-SYNC-SVC',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_paid_piasters => 12000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_services => '{"plumber_id":"a1a1a1a1-0000-0000-0000-000000000001","plumber_commission_piasters":2000,"delivery_fee_piasters":0,"transport_status":"none"}'::jsonb,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":1,"unit_price_piasters":10000}]'::jsonb
);
select public.rpc_sync_document_reversal(
  p_client_tx_uuid => 'e1e1e1e1-0000-0000-0000-000000000015',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_original_invoice_id => 'e1e1e1e1-0000-0000-0000-000000000104',
  p_reversal_invoice_id => 'e1e1e1e1-0000-0000-0000-000000000105',
  p_reason => 'اختبار',
  p_client_created_at => now()
);
reset role;

select public.test_assert(
  (select balance_piasters = 0 from public.plumbers
   where id = 'a1a1a1a1-0000-0000-0000-000000000001'),
  'a service sale credits the plumber and its reversal takes it back');

rollback;

do $$ begin raise notice 'Phase 5 sales sync tests passed.'; end $$;
