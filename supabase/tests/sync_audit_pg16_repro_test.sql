-- Step 2 PostgreSQL 16 sync audit reproduction tests.
-- Reproduces security leaks, refund bugs, missing triggers, retry failures, and shift merge bugs.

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

-- Setup clean stock + customer
update public.cashbox_shifts set status = 'closed', closed_at = now() where status = 'open';
update public.customers set balance_piasters = 0 where id = 'cccccccc-0000-0000-0000-000000000001';
insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
values ('11111111-1111-1111-1111-111111111111', 'bbbbbbbb-0000-0000-0000-000000000001', 10, 3000)
on conflict (branch_id, product_id) do update
set quantity = 10, reserved_qty = 0, wac_piasters = 3000;

-- S1: Employee role MUST NOT be able to SELECT wac_piasters or cost_piasters_at_sale directly
do $$
declare
  v_can_read_wac boolean;
  v_can_read_cost boolean;
begin
  v_can_read_wac := has_column_privilege('authenticated', 'public.branch_stock', 'wac_piasters', 'SELECT');
  v_can_read_cost := has_column_privilege('authenticated', 'public.sales_invoice_items', 'cost_piasters_at_sale', 'SELECT');
  perform public.test_assert(
    not v_can_read_wac and not v_can_read_cost,
    format('S1 failed: authenticated must NOT have SELECT on cost columns (wac=%s, item_cost=%s)', v_can_read_wac, v_can_read_cost)
  );
end $$;

-- S2: rpc_sync_sale_return on a discounted invoice must pro-rate net refundable amount
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'f1f1f1f1-0000-0000-0000-000000000001',
  p_invoice_id => 'f1f1f1f1-0000-0000-0000-000000000101',
  p_invoice_number => 'INV-DISC-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_discount_piasters => 4000,
  p_paid_piasters => 16000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000}]'::jsonb
);
select public.rpc_sync_sale_return(
  p_client_tx_uuid => 'f1f1f1f1-0000-0000-0000-000000000002',
  p_return_number => 'RET-DISC-1',
  p_original_invoice_id => 'f1f1f1f1-0000-0000-0000-000000000101',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_refund_payment_method => 'cash',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => jsonb_build_array(jsonb_build_object(
    'original_item_id', (select id from public.sales_invoice_items where invoice_id = 'f1f1f1f1-0000-0000-0000-000000000101' limit 1),
    'product_id', 'bbbbbbbb-0000-0000-0000-000000000001',
    'quantity', 2
  ))
);
reset role;

select public.test_assert(
  (select total_return_piasters = 16000 from public.sales_returns where return_number = 'RET-DISC-1'),
  'S2 failed: return of discounted invoice must refund net 16000, not gross 20000'
);

-- S3: rpc_sync_deposit_cancel after partial delivery (delivered 20000, paid 20000) refunds 0, not 20000
insert into public.sales_invoices (
  id, client_tx_uuid, invoice_number, branch_id, customer_id, employee_id,
  sale_type, status, subtotal_piasters, total_piasters, paid_piasters,
  remaining_piasters, client_created_at
) values (
  'f2f2f2f2-0000-0000-0000-000000000101',
  'f2f2f2f2-0000-0000-0000-000000000001',
  'DEP-PARTIAL-1', '11111111-1111-1111-1111-111111111111',
  'cccccccc-0000-0000-0000-000000000001',
  'aaaaaaaa-0000-0000-0000-000000000002',
  'deposit_reservation', 'posted', 50000, 50000, 20000, 30000, now()
);
insert into public.sales_invoice_items (
  id, invoice_id, product_id, quantity, unit_price_piasters, line_total_piasters, cost_piasters_at_sale
) values (
  'f2f2f2f2-0000-0000-0000-000000000201',
  'f2f2f2f2-0000-0000-0000-000000000101',
  'bbbbbbbb-0000-0000-0000-000000000001', 5, 10000, 50000, 3000
);

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
select public.rpc_sync_delivery(
  p_client_tx_uuid => 'f2f2f2f2-0000-0000-0000-000000000002',
  p_delivery_id => 'f2f2f2f2-0000-0000-0000-000000000301',
  p_invoice_id => 'f2f2f2f2-0000-0000-0000-000000000101',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_client_created_at => now(),
  p_items => '[{"invoice_item_id":"f2f2f2f2-0000-0000-0000-000000000201","product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2}]'::jsonb
);
select public.rpc_sync_deposit_cancel(
  p_invoice_id => 'f2f2f2f2-0000-0000-0000-000000000101',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_reason => 'partial cancel',
  p_refund_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"invoice_item_id":"f2f2f2f2-0000-0000-0000-000000000201","quantity":3}]'::jsonb
);
reset role;

select public.test_assert(
  (select coalesce(sum(amount_piasters), 0) = 0
   from public.cashbox_movements
   where source_id = 'f2f2f2f2-0000-0000-0000-000000000101'
     and direction = 'out'),
  'S3 failed: cancelling undelivered items when delivered value (20000) >= paid deposit (20000) must refund 0'
);

-- S4: rpc_sync_party with opening balance retry must be idempotent (Owner creates with opening balance)
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;
do $$
declare v_res jsonb;
begin
  perform public.rpc_sync_party(
    party_type => 'customer',
    id => 'f3f3f3f3-0000-0000-0000-000000000101',
    name => 'New Party',
    opening_balance_piasters => 5000,
    p_client_tx_uuid => 'f3f3f3f3-0000-0000-0000-000000000001'
  );
  v_res := public.rpc_sync_party(
    party_type => 'customer',
    id => 'f3f3f3f3-0000-0000-0000-000000000999',
    name => 'New Party Retry',
    opening_balance_piasters => 5000,
    p_client_tx_uuid => 'f3f3f3f3-0000-0000-0000-000000000001'
  );
  perform public.test_assert(
    v_res->>'status' = 'already_committed',
    format('S4 failed: retry with same p_client_tx_uuid must return already_committed, got %s', v_res)
  );
end $$;
reset role;

-- S5: shift open merge assigns canonical_shift_id and positive sync_seq without doubling float
update public.cashbox_shifts set status = 'closed', closed_at = now() where status = 'open';
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
do $$
declare
  v_r1 jsonb;
  v_r2 jsonb;
begin
  v_r1 := public.rpc_sync_shift_open_close(
    p_client_tx_uuid => 'f4f4f4f4-0000-0000-0000-000000000001',
    p_action => 'open',
    p_shift_id => 'f4f4f4f4-0000-0000-0000-000000000101',
    p_branch_id => '11111111-1111-1111-1111-111111111111',
    p_opening_cash_piasters => 5000,
    p_opened_at => now(),
    p_sync_protocol_version => 1
  );
  v_r2 := public.rpc_sync_shift_open_close(
    p_client_tx_uuid => 'f4f4f4f4-0000-0000-0000-000000000002',
    p_action => 'open',
    p_shift_id => 'f4f4f4f4-0000-0000-0000-000000000102',
    p_branch_id => '11111111-1111-1111-1111-111111111111',
    p_opening_cash_piasters => 3000,
    p_opened_at => now(),
    p_sync_protocol_version => 1
  );
  perform public.test_assert(
    v_r2->>'status' = 'merged'
      and v_r2->>'canonical_shift_id' = v_r1->>'shift_id'
      and coalesce((v_r2->>'sync_seq')::bigint, 0) > coalesce((v_r1->>'sync_seq')::bigint, 0),
    format('S5 failed: second shift must merge into first with higher sync_seq (r1=%s, r2=%s)', v_r1, v_r2)
  );
end $$;
reset role;

-- S6: rpc_sync_document_reversal must return non-null sync_seq > 0
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
do $$
declare v_res jsonb;
begin
  v_res := public.rpc_sync_document_reversal(
    p_client_tx_uuid => 'f5f5f5f5-0000-0000-0000-000000000002',
    p_branch_id => '11111111-1111-1111-1111-111111111111',
    p_sync_protocol_version => 1,
    p_original_invoice_id => 'f1f1f1f1-0000-0000-0000-000000000101',
    p_reversal_invoice_id => 'f5f5f5f5-0000-0000-0000-000000000102',
    p_reason => 'seq check',
    p_client_created_at => now()
  );
  perform public.test_assert(
    coalesce((v_res->>'sync_seq')::bigint, 0) > 0,
    format('S6 failed: reversal RPC must return positive sync_seq, got %s', v_res)
  );
end $$;
reset role;

-- S7: Missing sync_seq triggers/columns on operational and conflict tables
do $$
declare
  v_tbl text;
  v_has_seq boolean;
  v_tables text[] := array[
    'expenses', 'quotations', 'quotation_items',
    'branch_transfers', 'branch_transfer_items',
    'deliveries', 'delivery_items',
    'inventory_adjustments', 'inventory_adjustment_items',
    'set_conversions', 'set_conversion_items',
    'cashbox_transfers', 'plumber_payouts', 'driver_payouts',
    'owner_reimbursements', 'stock_movements', 'sync_conflicts',
    'accounts', 'accounting_periods'
  ];
begin
  foreach v_tbl in array v_tables loop
    select exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = v_tbl and column_name = 'sync_seq'
    ) into v_has_seq;
    perform public.test_assert(
      v_has_seq,
      format('S7 failed: table %s must have sync_seq column for pull cursor sync', v_tbl)
    );
  end loop;
end $$;

-- S8: Deactivated user op, locked period, quotation double-conversion,
--     concurrent sales going negative, reserved_qty lifecycle & daily audit.
update public.user_profiles set is_active = false where id = 'aaaaaaaa-0000-0000-0000-000000000002';
insert into public.accounting_periods (year_month, is_locked)
values ('2025-01', true)
on conflict (year_month) do update set is_locked = true;

insert into public.quotations (
  id, client_tx_uuid, quote_number, branch_id, employee_id, total_piasters, status
) values (
  'f8f8f8f8-0000-0000-0000-000000000001',
  'f8f8f8f8-0000-0000-0000-000000000011',
  'QT-DBL-1', '11111111-1111-1111-1111-111111111111',
  'aaaaaaaa-0000-0000-0000-000000000002',
  10000, 'converted'
);

insert into public.branch_stock (branch_id, product_id, quantity, reserved_qty, wac_piasters)
values ('11111111-1111-1111-1111-111111111111', 'bbbbbbbb-0000-0000-0000-000000000001', 2, 0, 3000)
on conflict (branch_id, product_id) do update set quantity = 2, reserved_qty = 0;

select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
-- Deactivated employee offline sale backdated into locked period, converting already-converted quote, and selling last 2 + 2 = 4 units (negative stock -2)!
select public.rpc_sync_sale(
  p_client_tx_uuid => 'f8f8f8f8-0000-0000-0000-000000000021',
  p_invoice_id => 'f8f8f8f8-0000-0000-0000-000000000121',
  p_invoice_number => 'INV-DEACT-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_paid_piasters => 20000,
  p_payment_method => 'cash',
  p_client_created_at => '2025-01-15T10:00:00Z'::timestamptz,
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000}]'::jsonb,
  p_converted_from_quotation_id => 'f8f8f8f8-0000-0000-0000-000000000001',
  p_is_time_unverified => true
);
select public.rpc_sync_sale(
  p_client_tx_uuid => 'f8f8f8f8-0000-0000-0000-000000000022',
  p_invoice_id => 'f8f8f8f8-0000-0000-0000-000000000122',
  p_invoice_number => 'INV-CONC-2',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_paid_piasters => 20000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":2,"unit_price_piasters":10000}]'::jsonb
);
-- Verify deposit_reservation updates reserved_qty cleanly
select public.rpc_sync_sale(
  p_client_tx_uuid => 'f8f8f8f8-0000-0000-0000-000000000023',
  p_invoice_id => 'f8f8f8f8-0000-0000-0000-000000000123',
  p_invoice_number => 'DEP-RSV-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_sale_type => 'deposit_reservation',
  p_paid_piasters => 5000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":3,"unit_price_piasters":10000}]'::jsonb
);
-- Verify rpc_daily_sync_audit succeeds for authenticated
select public.test_assert(
  (public.rpc_daily_sync_audit()->>'products')::int >= 1,
  'S8 daily audit RPC must return product count'
);
reset role;

select public.test_assert(
  (select quantity = -2 and reserved_qty = 3
   from public.branch_stock
   where branch_id = '11111111-1111-1111-1111-111111111111'
     and product_id = 'bbbbbbbb-0000-0000-0000-000000000001'),
  'S8 concurrent sales + deposit reservation must track quantity=-2 and reserved_qty=3'
);
select public.test_assert(
  (select requires_owner_review and late_period_flagged and is_time_unverified
   from public.sales_invoices where id = 'f8f8f8f8-0000-0000-0000-000000000121'),
  'S8 invoice must store all review/late/clock flags'
);
select public.test_assert(
  (select count(distinct conflict_type) >= 4
   from public.sync_conflicts
   where client_tx_uuid in ('f8f8f8f8-0000-0000-0000-000000000021', 'f8f8f8f8-0000-0000-0000-000000000022')
     and conflict_type in ('deactivated_user_op', 'locked_period_backdated', 'quotation_already_converted', 'stock_shortage')),
  'S8 must create pending sync_conflicts for deactivated user, locked period, quote collision, and stock shortage'
);

-- Owner can resolve conflict via RPC
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}', true);
set local role authenticated;
select public.rpc_resolve_sync_conflict(
  (select id from public.sync_conflicts
   where client_tx_uuid = 'f8f8f8f8-0000-0000-0000-000000000021'
     and conflict_type = 'deactivated_user_op'
   limit 1),
  'resolved',
  'reviewed by owner'
);
reset role;

select public.test_assert(
  (select status = 'resolved' from public.sync_conflicts
   where client_tx_uuid = 'f8f8f8f8-0000-0000-0000-000000000021'
     and conflict_type = 'deactivated_user_op'
   limit 1),
  'S8 owner conflict resolution RPC must mark conflict resolved'
);

-- S9: Credit/partial-paid return reduces debt first (1200 total, 800 paid, 400 remaining -> return 320 -> 80 remaining)
update public.user_profiles set is_active = true where id = 'aaaaaaaa-0000-0000-0000-000000000002';
update public.customers set balance_piasters = 0 where id = 'cccccccc-0000-0000-0000-000000000001';
select set_config('request.jwt.claims', '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}', true);
set local role authenticated;
select public.rpc_sync_sale(
  p_client_tx_uuid => 'f9f9f9f9-0000-0000-0000-000000000001',
  p_invoice_id => 'f9f9f9f9-0000-0000-0000-000000000101',
  p_invoice_number => 'INV-DEBT-FIRST-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_sync_protocol_version => 1,
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_paid_piasters => 80000,
  p_payment_method => 'cash',
  p_client_created_at => now(),
  p_items => '[{"product_id":"bbbbbbbb-0000-0000-0000-000000000001","quantity":15,"unit_price_piasters":8000}]'::jsonb
);
do $$
declare
  v_ret_res jsonb;
  v_bs_seq bigint;
begin
  v_ret_res := public.rpc_sync_sale_return(
    p_client_tx_uuid => 'f9f9f9f9-0000-0000-0000-000000000002',
    p_return_number => 'RET-DEBT-FIRST-1',
    p_original_invoice_id => 'f9f9f9f9-0000-0000-0000-000000000101',
    p_branch_id => '11111111-1111-1111-1111-111111111111',
    p_refund_payment_method => 'cash',
    p_client_created_at => now(),
    p_sync_protocol_version => 1,
    p_items => jsonb_build_array(jsonb_build_object(
      'original_item_id', (select id from public.sales_invoice_items where invoice_id = 'f9f9f9f9-0000-0000-0000-000000000101' limit 1),
      'product_id', 'bbbbbbbb-0000-0000-0000-000000000001',
      'quantity', 4
    ))
  );
  select sync_seq into v_bs_seq
  from public.branch_stock
  where branch_id = '11111111-1111-1111-1111-111111111111'
    and product_id = 'bbbbbbbb-0000-0000-0000-000000000001';
  perform public.test_assert(
    (v_ret_res->>'stock_sync_seq')::bigint = v_bs_seq,
    format('S9 stock_sync_seq (%s) must match branch_stock.sync_seq (%s)', v_ret_res->>'stock_sync_seq', v_bs_seq)
  );
end $$;
reset role;

select public.test_assert(
  (select remaining_piasters = 8000 and paid_piasters = 80000
   from public.sales_invoices where id = 'f9f9f9f9-0000-0000-0000-000000000101'),
  'S9 failed: returning 32000 on 120000 total / 80000 paid / 40000 remaining must leave remaining=8000 and paid=80000'
);
select public.test_assert(
  (select debt_reduced_piasters = 32000 and cash_refund_piasters = 0
   from public.sales_returns where return_number = 'RET-DEBT-FIRST-1'),
  'S9 failed: return document must record debt_reduced=32000, cash_refund=0'
);
select public.test_assert(
  (select balance_piasters = 8000 from public.customers where id = 'cccccccc-0000-0000-0000-000000000001'),
  'S9 failed: customer balance must drop from 40000 to 8000'
);

rollback;
