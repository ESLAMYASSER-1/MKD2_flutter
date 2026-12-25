-- Phase 5 final sync test: delivery, deposit cancel, document reversal.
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
insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
values ('11111111-1111-1111-1111-111111111111',
        'bbbbbbbb-0000-0000-0000-000000000001', 100, 3000)
on conflict (branch_id, product_id) do update
set quantity = 100, wac_piasters = 3000;
update public.customers set balance_piasters = 0
where id = 'cccccccc-0000-0000-0000-000000000001';

insert into public.sales_invoices (
  id, client_tx_uuid, invoice_number, branch_id, customer_id, employee_id,
  sale_type, status, subtotal_piasters, total_piasters, paid_piasters,
  remaining_piasters, client_created_at
) values (
  'd5d5d5d5-0000-0000-0000-000000000001',
  'd5d5d5d5-0000-0000-0000-000000000011',
  'DEP-SQL-1', '11111111-1111-1111-1111-111111111111',
  'cccccccc-0000-0000-0000-000000000001',
  'aaaaaaaa-0000-0000-0000-000000000002',
  'deposit_reservation', 'posted', 50000, 50000, 20000, 30000, now()
);
insert into public.sales_invoice_items (
  id, invoice_id, product_id, quantity, unit_price_piasters,
  line_total_piasters, cost_piasters_at_sale
) values (
  'd5d5d5d5-0000-0000-0000-000000000011',
  'd5d5d5d5-0000-0000-0000-000000000001',
  'bbbbbbbb-0000-0000-0000-000000000001', 5, 10000, 50000, 3000
);

-- ===========================================================================
-- 1) Delivery of two units from the reservation
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_delivery(
  p_client_tx_uuid => 'd6d6d6d6-0000-0000-0000-000000000011',
  p_delivery_id => 'd6d6d6d6-0000-0000-0000-000000000001',
  p_invoice_id => 'd5d5d5d5-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_client_created_at => now(),
  p_items => '[{"invoice_item_id":"d5d5d5d5-0000-0000-0000-000000000011","product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2}]'::jsonb
);
-- Retry is idempotent.
select public.rpc_sync_delivery(
  p_client_tx_uuid => 'd6d6d6d6-0000-0000-0000-000000000011',
  p_delivery_id => 'd6d6d6d6-0000-0000-0000-000000000001',
  p_invoice_id => 'd5d5d5d5-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_client_created_at => now(),
  p_items => '[{"invoice_item_id":"d5d5d5d5-0000-0000-0000-000000000011","product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2}]'::jsonb
);
reset role;

select public.test_assert(
  (select delivered_qty = 2 from public.sales_invoice_items
   where id = 'd5d5d5d5-0000-0000-0000-000000000011'),
  'delivery must raise the delivered quantity once');
select public.test_assert(
  (select quantity = 98 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'delivery must remove the goods from stock');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'd6d6d6d6-0000-0000-0000-000000000001'
     and ((l.account_code = '2201' and l.debit_piasters = 20000)
       or (l.account_code = '4101' and l.credit_piasters = 20000)
       or (l.account_code = '5101' and l.debit_piasters = 6000)
       or (l.account_code = '1301' and l.credit_piasters = 6000))) = 4,
  'delivery journal must recognize revenue against deposits and COGS');

-- ===========================================================================
-- 2) Cancelling the rest of the reservation
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_deposit_cancel(
  p_invoice_id => 'd5d5d5d5-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_reason => 'اختبار',
  p_refund_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"invoice_item_id":"d5d5d5d5-0000-0000-0000-000000000011","quantity":3}]'::jsonb
);
reset role;

select public.test_assert(
  (select cancelled_qty = 3 and delivered_qty = 2
   from public.sales_invoice_items
   where id = 'd5d5d5d5-0000-0000-0000-000000000011'),
  'cancel must release the undelivered reservation');
select public.test_assert(
  (select status = 'cancelled' from public.sales_invoices
   where id = 'd5d5d5d5-0000-0000-0000-000000000001'),
  'cancel must mark the reservation cancelled');
select public.test_assert(
  (select coalesce(sum(amount_piasters), 0) = 0
   from public.cashbox_movements
   where source_id = 'd5d5d5d5-0000-0000-0000-000000000001'
     and direction = 'out'),
  'cancel after partial delivery of full paid deposit (20000 delivered = 20000 paid) must refund 0');

-- ===========================================================================
-- 3) Reversing a treasury expense
-- ===========================================================================
insert into public.expense_categories (id, name)
values ('e7e7e7e7-0000-0000-0000-000000000001', 'إيجار')
on conflict (id) do nothing;

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_expense(
  p_client_tx_uuid => 'e7e7e7e7-0000-0000-0000-000000000011',
  p_expense_id => 'e7e7e7e7-0000-0000-0000-000000000101',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_shift_id => private.ensure_open_shift(
    '11111111-1111-1111-1111-111111111111',
    'aaaaaaaa-0000-0000-0000-000000000002', now()),
  p_category_id => 'e7e7e7e7-0000-0000-0000-000000000001',
  p_employee_id => 'aaaaaaaa-0000-0000-0000-000000000002',
  p_payment_method => 'cash',
  p_amount_piasters => 2500,
  p_notes => null,
  p_expense_date => now(),
  p_client_created_at => now(),
  p_expense_account_code => '6101',
  p_sync_protocol_version => 1
);
select public.rpc_sync_document_reversal(
  p_client_tx_uuid => 'e7e7e7e7-0000-0000-0000-000000000012',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_document_type => 'expense',
  p_original_document_id => 'e7e7e7e7-0000-0000-0000-000000000101',
  p_reversal_document_id => 'e7e7e7e7-0000-0000-0000-000000000102',
  p_reason => 'خطأ',
  p_client_created_at => now()
);
reset role;

select public.test_assert(
  (select status = 'reversed' from public.expenses
   where id = 'e7e7e7e7-0000-0000-0000-000000000101'),
  'expense reversal must mark the document reversed');
select public.test_assert(
  (select count(*) from public.cashbox_movements
   where source_id = 'e7e7e7e7-0000-0000-0000-000000000102'
     and direction = 'in' and amount_piasters = 2500
     and source_type = 'expense_reversal') = 1,
  'expense reversal must mirror the cash movement');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'e7e7e7e7-0000-0000-0000-000000000102'
     and ((l.account_code = '1101' and l.debit_piasters = 2500)
       or (l.account_code = '6101' and l.credit_piasters = 2500))) = 2,
  'expense reversal must mirror the journal');

-- ===========================================================================
-- 4) Reversing a sale invoice restores stock and mirrors the journal
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e8e8e8e8-0000-0000-0000-000000000011',
  p_invoice_number => 'INV-REV-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_paid_piasters => 10000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":1,"unit_price_piasters":10000}]'::jsonb
);
select public.rpc_sync_document_reversal(
  p_client_tx_uuid => 'e8e8e8e8-0000-0000-0000-000000000012',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_original_invoice_id => (
    select id from public.sales_invoices where invoice_number = 'INV-REV-1'
  ),
  p_reversal_invoice_id => 'e8e8e8e8-0000-0000-0000-000000000102',
  p_reason => 'اختبار',
  p_client_created_at => now()
);
reset role;

select public.test_assert(
  (select status = 'reversed' from public.sales_invoices
   where invoice_number = 'INV-REV-1'),
  'invoice reversal must mark the invoice reversed');
select public.test_assert(
  (select quantity = 98 from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'invoice reversal must restore the sold stock');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'e8e8e8e8-0000-0000-0000-000000000102'
     and ((l.account_code = '1101' and l.credit_piasters = 10000)
       or (l.account_code = '4101' and l.debit_piasters = 10000)
       or (l.account_code = '5101' and l.credit_piasters = 3000)
       or (l.account_code = '1301' and l.debit_piasters = 3000))) = 4,
  'invoice reversal must mirror the sale journal');

-- ===========================================================================
-- 5) Reversal restores the customer balance of a partially paid sale
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'e9e9e9e9-0000-0000-0000-000000000011',
  p_invoice_number => 'INV-REV-2',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_paid_piasters => 5000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":1,"unit_price_piasters":20000}]'::jsonb
);
select public.rpc_sync_document_reversal(
  p_client_tx_uuid => 'e9e9e9e9-0000-0000-0000-000000000012',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_original_invoice_id => (
    select id from public.sales_invoices where invoice_number = 'INV-REV-2'
  ),
  p_reversal_invoice_id => 'e9e9e9e9-0000-0000-0000-000000000102',
  p_reason => 'اختبار',
  p_client_created_at => now()
);
reset role;

select public.test_assert(
  (select balance_piasters = 0 from public.customers
   where id = 'cccccccc-0000-0000-0000-000000000001'),
  'invoice reversal must clear the balance the sale created');
select public.test_assert(
  (select count(*) from public.cashbox_movements
   where source_type = 'invoice_cancel'
     and direction = 'out'
     and amount_piasters = 5000) = 1,
  'invoice reversal must hand back only the cash received');

rollback;

do $$ begin raise notice 'Phase 5 final sync tests passed.'; end $$;
