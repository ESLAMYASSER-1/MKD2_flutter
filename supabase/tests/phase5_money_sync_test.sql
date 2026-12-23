-- Phase 5 money-document sync test: purchase, customer payment, supplier payment.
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

-- Fixed ids from the legacy seed:
--   Owner      aaaaaaaa-0000-0000-0000-000000000001
--   Employee   aaaaaaaa-0000-0000-0000-000000000002 (no can_purchase)
--   Purchaser  aaaaaaaa-0000-0000-0000-000000000004 (can_purchase)
--   Customer   cccccccc-0000-0000-0000-000000000001
--   Supplier   dddddddd-0000-0000-0000-000000000001
--   Product    bbbbbbbb-0000-0000-0000-000000000001
--   Branch B1  11111111-1111-1111-1111-111111111111

update public.cashbox_shifts set status = 'closed', closed_at = now()
where status = 'open';

insert into public.cashbox_shifts (
  id, client_tx_uuid, branch_id, opened_by, status, opening_cash_piasters, opened_at
) values (
  '99999999-0000-0000-0000-000000000005',
  '99999999-0000-0000-0000-000000000015',
  '11111111-1111-1111-1111-111111111111',
  'aaaaaaaa-0000-0000-0000-000000000002',
  'open', 20000, now()
);

update public.suppliers set balance_piasters = 12000
where id = 'dddddddd-0000-0000-0000-000000000001';
update public.customers set balance_piasters = 5000
where id = 'cccccccc-0000-0000-0000-000000000001';

-- ===========================================================================
-- 1) Purchase receipt
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000004","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_purchase(
  p_client_tx_uuid => 'c1c1c1c1-0000-0000-0000-000000000031',
  p_purchase_id => 'c1c1c1c1-0000-0000-0000-000000000101',
  p_purchase_number => 'PUR-SQL-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
  p_discount_piasters => 1000,
  p_paid_piasters => 3000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_cost_piasters":4000,"net_line_total_piasters":7000}]'::jsonb
);
-- Idempotent retry.
select public.rpc_sync_purchase(
  p_client_tx_uuid => 'c1c1c1c1-0000-0000-0000-000000000031',
  p_purchase_id => 'c1c1c1c1-0000-0000-0000-000000000999',
  p_purchase_number => 'PUR-SQL-1-RETRY',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
  p_discount_piasters => 1000,
  p_paid_piasters => 3000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_cost_piasters":4000,"net_line_total_piasters":7000}]'::jsonb
);
reset role;

select public.test_assert(
  (select total_piasters = 7000 and paid_piasters = 3000
   from public.purchases
   where client_tx_uuid = 'c1c1c1c1-0000-0000-0000-000000000031'),
  'purchase total/paid must be server computed and idempotent');

select public.test_assert(
  (select net_unit_cost_piasters = 3500 and line_total_piasters = 7000
   from public.purchase_items
   where purchase_id = 'c1c1c1c1-0000-0000-0000-000000000101'),
  'purchase line net cost must follow the allocated net total');

select public.test_assert(
  (select count(*) from public.stock_movements
   where reference_id = 'c1c1c1c1-0000-0000-0000-000000000101'
     and movement_type = 'purchase_receipt' and delta_qty = 2) = 1,
  'purchase must write one stock movement');

select public.test_assert(
  (select count(*) from public.cashbox_movements
   where source_id = 'c1c1c1c1-0000-0000-0000-000000000101'
     and direction = 'out' and amount_piasters = 3000) = 1,
  'paid purchase must write the cash out');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'c1c1c1c1-0000-0000-0000-000000000101'
     and ((l.account_code = '1301' and l.debit_piasters = 7000)
       or (l.account_code = '1101' and l.credit_piasters = 3000)
       or (l.account_code = '2101' and l.credit_piasters = 4000))) = 3,
  'purchase journal must be 1301 / 1101 + 2101');

-- ===========================================================================
-- 2) Customer collection
-- ===========================================================================
insert into public.sales_invoices (
  id, client_tx_uuid, invoice_number, branch_id, customer_id, employee_id,
  subtotal_piasters, total_piasters, paid_piasters, remaining_piasters,
  client_created_at
) values (
  'c2c2c2c2-0000-0000-0000-000000000201',
  'c2c2c2c2-0000-0000-0000-000000000211',
  'INV-SQL-1', '11111111-1111-1111-1111-111111111111',
  'cccccccc-0000-0000-0000-000000000001',
  'aaaaaaaa-0000-0000-0000-000000000002',
  5000, 5000, 0, 5000, now()
);

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_payment(
  p_client_tx_uuid => 'c2c2c2c2-0000-0000-0000-000000000041',
  p_payment_id => 'c2c2c2c2-0000-0000-0000-000000000111',
  p_receipt_number => 'RCPT-SQL-1',
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_amount_piasters => 5000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_allocations => '[{"invoice_id":"c2c2c2c2-0000-0000-0000-000000000201","amount_piasters":3000}]'::jsonb
);
reset role;

select public.test_assert(
  (select remaining_piasters = 2000 and paid_piasters = 3000
   from public.sales_invoices
   where id = 'c2c2c2c2-0000-0000-0000-000000000201'),
  'collection allocation must reduce the invoice remaining and raise paid');

select public.test_assert(
  (select count(*) from public.payment_allocations
   where payment_id = 'c2c2c2c2-0000-0000-0000-000000000111'
     and invoice_id = 'c2c2c2c2-0000-0000-0000-000000000201'
     and amount_piasters = 3000) = 1,
  'collection must store its allocation');

select public.test_assert(
  (select balance_piasters = 0 from public.customers
   where id = 'cccccccc-0000-0000-0000-000000000001'),
  'a 5000 collection (3000 allocated + 2000 credit) nets the balance to zero');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'c2c2c2c2-0000-0000-0000-000000000111'
     and ((l.account_code = '1101' and l.debit_piasters = 5000)
       or (l.account_code = '1201' and l.credit_piasters = 5000))) = 2,
  'collection journal must be Dr 1101 / Cr 1201');

-- ===========================================================================
-- 3) Supplier payment
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000004","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_supplier_payment(
  p_client_tx_uuid => 'c3c3c3c3-0000-0000-0000-000000000051',
  p_payment_id => 'c3c3c3c3-0000-0000-0000-000000000121',
  p_payment_number => 'SPAY-SQL-1',
  p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_amount_piasters => 2000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_allocations => '[{"purchase_id":"c1c1c1c1-0000-0000-0000-000000000101","amount_piasters":2000}]'::jsonb
);
reset role;

select public.test_assert(
  (select paid_piasters = 5000 from public.purchases
   where id = 'c1c1c1c1-0000-0000-0000-000000000101'),
  'supplier payment must raise the purchase paid amount');

select public.test_assert(
  (select balance_piasters = 10000 from public.suppliers
   where id = 'dddddddd-0000-0000-0000-000000000001'),
  'supplier payment must reduce the supplier balance');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'c3c3c3c3-0000-0000-0000-000000000121'
     and ((l.account_code = '2101' and l.debit_piasters = 2000)
       or (l.account_code = '1101' and l.credit_piasters = 2000))) = 2,
  'supplier payment journal must be Dr 2101 / Cr 1101');

-- ===========================================================================
-- 4) Permission gates
-- ===========================================================================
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
    perform public.rpc_sync_purchase(
      p_client_tx_uuid => 'c4c4c4c4-0000-0000-0000-000000000031',
      p_purchase_id => 'c4c4c4c4-0000-0000-0000-000000000101',
      p_purchase_number => 'PUR-SQL-DENIED',
      p_branch_id => '11111111-1111-1111-1111-111111111111',
      p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
      p_discount_piasters => 0,
      p_paid_piasters => 0,
      p_payment_method => 'cash',
      p_client_created_at => now(),
      p_sync_protocol_version => 1,
      p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":1,"unit_cost_piasters":100}]'::jsonb
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%can_purchase%' then
    raise exception 'expected can_purchase rejection, got: %', v_msg;
  end if;

  begin
    perform public.rpc_sync_supplier_payment(
      p_client_tx_uuid => 'c4c4c4c4-0000-0000-0000-000000000051',
      p_payment_id => 'c4c4c4c4-0000-0000-0000-000000000121',
      p_payment_number => 'SPAY-SQL-DENIED',
      p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
      p_branch_id => '11111111-1111-1111-1111-111111111111',
      p_amount_piasters => 100,
      p_payment_method => 'cash',
      p_client_created_at => now(),
      p_sync_protocol_version => 1
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%can_purchase%' then
    raise exception 'expected can_purchase rejection for supplier payment, got: %', v_msg;
  end if;
end $$;
reset role;

-- ===========================================================================
-- 5) Branch stock transfer dispatch + receive
-- ===========================================================================
update public.branch_stock set quantity = 10, wac_piasters = 4000
where branch_id = '11111111-1111-1111-1111-111111111111'
  and product_id = 'bbbbbbbb-0000-0000-0000-000000000001';
insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
values ('22222222-2222-2222-2222-222222222222',
        'bbbbbbbb-0000-0000-0000-000000000001', 0, 0)
on conflict (branch_id, product_id) do update set quantity = 0;

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_branch_transfer(
  p_action => 'dispatch',
  p_client_tx_uuid => 'c5c5c5c5-0000-0000-0000-000000000031',
  p_transfer_id => 'c5c5c5c5-0000-0000-0000-000000000101',
  p_sync_protocol_version => 1,
  p_transfer_number => 'BT-SQL-1',
  p_from_branch_id => '11111111-1111-1111-1111-111111111111',
  p_to_branch_id => '22222222-2222-2222-2222-222222222222',
  p_created_by => 'aaaaaaaa-0000-0000-0000-000000000002',
  p_client_created_at => now(),
  p_items => '[{"item_id":"c5c5c5c5-0000-0000-0000-000000000201","product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":4,"unit_cost_piasters":4000}]'::jsonb
);
reset role;

select public.test_assert(
  (select quantity = 6 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'dispatch must remove stock from the source branch');
select public.test_assert(
  (select status = 'in_transit' from public.branch_transfers
   where id = 'c5c5c5c5-0000-0000-0000-000000000101'),
  'dispatch must leave the transfer in transit');
select public.test_assert(
  (select count(*) from public.stock_movements
   where reference_id = 'c5c5c5c5-0000-0000-0000-000000000101'
     and movement_type = 'transfer_out' and delta_qty = -4) = 1,
  'dispatch must write a transfer_out movement');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'c5c5c5c5-0000-0000-0000-000000000101'
     and ((l.account_code = '1302' and l.debit_piasters = 16000)
       or (l.account_code = '1301' and l.credit_piasters = 16000))) = 2,
  'dispatch journal must be Dr 1302 / Cr 1301');

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000003","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_branch_transfer(
  p_action => 'receive',
  p_client_tx_uuid => 'c5c5c5c5-0000-0000-0000-000000000032',
  p_transfer_id => 'c5c5c5c5-0000-0000-0000-000000000101',
  p_sync_protocol_version => 1,
  p_to_branch_id => '22222222-2222-2222-2222-222222222222',
  p_received_by => 'aaaaaaaa-0000-0000-0000-000000000003',
  p_received_at => now()
);
-- Retry must not duplicate.
select public.rpc_sync_branch_transfer(
  p_action => 'receive',
  p_client_tx_uuid => 'c5c5c5c5-0000-0000-0000-000000000033',
  p_transfer_id => 'c5c5c5c5-0000-0000-0000-000000000101',
  p_sync_protocol_version => 1,
  p_to_branch_id => '22222222-2222-2222-2222-222222222222'
);
reset role;

select public.test_assert(
  (select quantity = 4 from public.branch_stock
   where branch_id = '22222222-2222-2222-2222-222222222222'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'receive must add the stock to the destination branch exactly once');
select public.test_assert(
  (select status = 'received' and received_by is not null
   from public.branch_transfers
   where id = 'c5c5c5c5-0000-0000-0000-000000000101'),
  'receive must mark the transfer received');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'c5c5c5c5-0000-0000-0000-000000000101'
     and ((l.account_code = '1301' and l.debit_piasters = 16000)
       or (l.account_code = '1302' and l.credit_piasters = 16000))) = 2,
  'receive journal must be Dr 1301 / Cr 1302');

-- ===========================================================================
-- 6) Purchase return
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000004","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_purchase_return(
  p_client_tx_uuid => 'c6c6c6c6-0000-0000-0000-000000000031',
  p_return_id => 'c6c6c6c6-0000-0000-0000-000000000101',
  p_return_number => 'PRET-SQL-1',
  p_original_purchase_id => 'c1c1c1c1-0000-0000-0000-000000000101',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
  p_shift_id => null,
  p_refund_cash => false,
  p_reason => 'تالف',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => jsonb_build_array(jsonb_build_object(
    'purchase_item_id',
    (select id from public.purchase_items
     where purchase_id = 'c1c1c1c1-0000-0000-0000-000000000101' limit 1),
    'product_id', 'bbbbbbbb-0000-0000-0000-000000000001',
    'quantity', 1,
    'unit_cost_piasters', 3500,
    'line_total_piasters', 3500
  ))
);
reset role;

select public.test_assert(
  (select returned_qty = 1 from public.purchase_items
   where purchase_id = 'c1c1c1c1-0000-0000-0000-000000000101'),
  'purchase return must raise the item returned quantity');
select public.test_assert(
  (select balance_piasters = 6500 from public.suppliers
   where id = 'dddddddd-0000-0000-0000-000000000001'),
  'purchase return must reduce the supplier payable');
select public.test_assert(
  (select count(*) from public.stock_movements
   where reference_id = 'c6c6c6c6-0000-0000-0000-000000000101'
     and movement_type = 'purchase_return' and delta_qty = -1) = 1,
  'purchase return must write a stock movement');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'c6c6c6c6-0000-0000-0000-000000000101'
     and ((l.account_code = '2101' and l.debit_piasters = 3500)
       or (l.account_code = '1301' and l.credit_piasters = 3500))) = 2,
  'purchase return journal must be Dr 2101 / Cr 1301');

-- A cash refund goes into the open shift drawer instead.
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000004","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_purchase_return(
  p_client_tx_uuid => 'c6c6c6c6-0000-0000-0000-000000000032',
  p_return_id => 'c6c6c6c6-0000-0000-0000-000000000102',
  p_return_number => 'PRET-SQL-2',
  p_original_purchase_id => 'c1c1c1c1-0000-0000-0000-000000000101',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_supplier_id => 'dddddddd-0000-0000-0000-000000000001',
  p_shift_id => '99999999-0000-0000-0000-000000000005',
  p_refund_cash => true,
  p_reason => 'خطأ',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => jsonb_build_array(jsonb_build_object(
    'purchase_item_id',
    (select id from public.purchase_items
     where purchase_id = 'c1c1c1c1-0000-0000-0000-000000000101' limit 1),
    'product_id', 'bbbbbbbb-0000-0000-0000-000000000001',
    'quantity', 1,
    'unit_cost_piasters', 3500,
    'line_total_piasters', 3500
  ))
);
reset role;

select public.test_assert(
  (select count(*) from public.cashbox_movements
   where source_id = 'c6c6c6c6-0000-0000-0000-000000000102'
     and direction = 'in' and amount_piasters = 3500) = 1,
  'a cash purchase return must enter the drawer');

rollback;

do $$ begin raise notice 'Phase 5 money sync tests passed.'; end $$;
