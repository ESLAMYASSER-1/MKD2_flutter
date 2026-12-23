-- Phase 5 treasury sync RPC test (expenses).
-- Requires the full Phase 2 harness:
--   local_pg_bootstrap + phase1 + round3 + base_schema_stub +
--   round6 legacy seed + round4 migration + phase5 treasury sync migration.
-- Run with:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/phase5_treasury_sync_test.sql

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
--   Owner        aaaaaaaa-0000-0000-0000-000000000001
--   Employee B1  aaaaaaaa-0000-0000-0000-000000000002 (can_expense)
--   Purchaser    aaaaaaaa-0000-0000-0000-000000000004 (no can_expense)
--   Branch B1    11111111-1111-1111-1111-111111111111
--   Branch B2    22222222-2222-2222-2222-222222222222

-- Isolate from leftovers of other SQL test runs (this whole test rolls back).
update public.cashbox_shifts set status = 'closed', closed_at = now()
where status = 'open';

insert into public.expense_categories (id, name, is_confidential_to_owner)
values
  ('eeeeeeee-0000-0000-0000-0000000000e1', 'إيجار', false),
  ('eeeeeeee-0000-0000-0000-0000000000e2', 'مرتبات', true);

insert into public.cashbox_shifts (
  id, client_tx_uuid, branch_id, opened_by, status, opening_cash_piasters, opened_at
) values (
  '99999999-0000-0000-0000-000000000001',
  '99999999-0000-0000-0000-000000000011',
  '11111111-1111-1111-1111-111111111111',
  'aaaaaaaa-0000-0000-0000-000000000002',
  'open', 10000, now()
);

-- ===========================================================================
-- 1) Employee with can_expense posts a cash expense (idempotent)
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;

select public.rpc_sync_expense(
  '44444444-0000-0000-0000-000000000001',
  '44444444-0000-0000-0000-000000000101',
  '11111111-1111-1111-1111-111111111111',
  '99999999-0000-0000-0000-000000000001',
  'eeeeeeee-0000-0000-0000-0000000000e1',
  'aaaaaaaa-0000-0000-0000-000000000002',
  'cash', 2500, 'اختبار', now(), now(), '6101', 1
);

-- Same client_tx_uuid again: must not duplicate anything.
select public.rpc_sync_expense(
  '44444444-0000-0000-0000-000000000001',
  '44444444-0000-0000-0000-000000000999',
  '11111111-1111-1111-1111-111111111111',
  '99999999-0000-0000-0000-000000000001',
  'eeeeeeee-0000-0000-0000-0000000000e1',
  'aaaaaaaa-0000-0000-0000-000000000002',
  'cash', 2500, 'اختبار', now(), now(), '6101', 1
);

reset role;

select public.test_assert(
  (select count(*) from public.expenses
   where client_tx_uuid = '44444444-0000-0000-0000-000000000001') = 1,
  'expense retried by client_tx_uuid must insert once');

select public.test_assert(
  (select count(*) from public.cashbox_movements
   where source_id = '44444444-0000-0000-0000-000000000101'
     and direction = 'out' and payment_method = 'cash'
     and source_type = 'expense' and amount_piasters = 2500) = 1,
  'expense must write one cash movement');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '44444444-0000-0000-0000-000000000101'
     and l.account_code = '6101' and l.debit_piasters = 2500) = 1,
  'expense must debit 6101');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '44444444-0000-0000-0000-000000000101'
     and l.account_code = '1101' and l.credit_piasters = 2500) = 1,
  'cash expense must credit 1101');

-- ===========================================================================
-- 2) Purchaser without can_expense is rejected
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000004","role":"authenticated"}',
  true
);
set local role authenticated;
do $$
declare
  v_msg text;
begin
  begin
    perform public.rpc_sync_expense(
      '44444444-0000-0000-0000-000000000002',
      '44444444-0000-0000-0000-000000000102',
      '11111111-1111-1111-1111-111111111111',
      '99999999-0000-0000-0000-000000000001',
      'eeeeeeee-0000-0000-0000-0000000000e1',
      'aaaaaaaa-0000-0000-0000-000000000004',
      'cash', 100, null, now(), now(), '6101', 1
    );
    v_msg := 'no error';
  exception when others then
    v_msg := sqlerrm;
  end;
  if v_msg not like '%can_expense%' then
    raise exception 'expected can_expense rejection, got: %', v_msg;
  end if;
end $$;
reset role;

select public.test_assert(
  (select count(*) from public.expenses
   where id = '44444444-0000-0000-0000-000000000102') = 0,
  'rejected expense must not be written');

-- ===========================================================================
-- 3) A confidential category is Owner-only
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
do $$
declare
  v_msg text;
begin
  begin
    perform public.rpc_sync_expense(
      '44444444-0000-0000-0000-000000000003',
      '44444444-0000-0000-0000-000000000103',
      '11111111-1111-1111-1111-111111111111',
      '99999999-0000-0000-0000-000000000001',
      'eeeeeeee-0000-0000-0000-0000000000e2',
      'aaaaaaaa-0000-0000-0000-000000000002',
      'cash', 100, null, now(), now(), '6102', 1
    );
    v_msg := 'no error';
  exception when others then
    v_msg := sqlerrm;
  end;
  if v_msg not like '%Confidential%' then
    raise exception 'expected confidential rejection, got: %', v_msg;
  end if;
end $$;
reset role;

-- ===========================================================================
-- 4) Owner salary expense folds into the opaque owner cash-out total
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_expense(
  '44444444-0000-0000-0000-000000000004',
  '44444444-0000-0000-0000-000000000104',
  '11111111-1111-1111-1111-111111111111',
  '99999999-0000-0000-0000-000000000001',
  'eeeeeeee-0000-0000-0000-0000000000e2',
  'aaaaaaaa-0000-0000-0000-000000000001',
  'cash', 3000, null, now(), now(), '6104', 1
);
reset role;

select public.test_assert(
  (select owner_cashout_total_piasters from public.cashbox_shifts
   where id = '99999999-0000-0000-0000-000000000001') = 3000,
  'confidential cash expense must grow the opaque owner cash-out');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '44444444-0000-0000-0000-000000000104'
     and l.account_code = '6102' and l.debit_piasters = 3000) = 1,
  'confidential expense must post to 6102 regardless of the sent code');

-- ===========================================================================
-- 5) Branch mismatch is rejected for an employee
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
do $$
declare
  v_msg text;
begin
  begin
    perform public.rpc_sync_expense(
      '44444444-0000-0000-0000-000000000005',
      '44444444-0000-0000-0000-000000000105',
      '22222222-2222-2222-2222-222222222222',
      '99999999-0000-0000-0000-000000000001',
      'eeeeeeee-0000-0000-0000-0000000000e1',
      'aaaaaaaa-0000-0000-0000-000000000002',
      'cash', 100, null, now(), now(), '6101', 1
    );
    v_msg := 'no error';
  exception when others then
    v_msg := sqlerrm;
  end;
  if v_msg not like '%Branch mismatch%' then
    raise exception 'expected branch mismatch, got: %', v_msg;
  end if;
end $$;
reset role;

-- ===========================================================================
-- 6) anon has no execute grant
-- ===========================================================================
set local role anon;
do $$
declare
  v_msg text;
begin
  begin
    perform public.rpc_sync_expense(
      '44444444-0000-0000-0000-000000000006',
      '44444444-0000-0000-0000-000000000106',
      '11111111-1111-1111-1111-111111111111',
      '99999999-0000-0000-0000-000000000001',
      null, null, 'cash', 100, null, now(), now(), '6101', 1
    );
    v_msg := 'no error';
  exception when others then
    v_msg := sqlerrm;
  end;
  if v_msg not like '%permission denied%' then
    raise exception 'expected anon permission denial, got: %', v_msg;
  end if;
end $$;
reset role;

-- ===========================================================================
-- 7) A second offline shift open is merged into the first
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_shift_open_close(
  p_action => 'open',
  p_client_tx_uuid => '55555555-0000-0000-0000-000000000001',
  p_shift_id => '99999999-0000-0000-0000-000000000002',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_opened_by => 'aaaaaaaa-0000-0000-0000-000000000002',
  p_opening_cash_piasters => 5000,
  p_opened_at => now(),
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select status = 'merged'
      and merged_into_shift_id = '99999999-0000-0000-0000-000000000001'
   from public.cashbox_shifts where id = '99999999-0000-0000-0000-000000000002'),
  'a second offline open must merge into the canonical shift');

-- ===========================================================================
-- 8) Close with a physical cash shortage posts the 6201 variance
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_shift_open_close(
  p_action => 'close',
  p_client_tx_uuid => '55555555-0000-0000-0000-000000000003',
  p_shift_id => '99999999-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_counted_cash_piasters => 4000,
  p_sync_protocol_version => 1
);
-- Idempotent retry.
select public.rpc_sync_shift_open_close(
  p_action => 'close',
  p_client_tx_uuid => '55555555-0000-0000-0000-000000000003',
  p_shift_id => '99999999-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_counted_cash_piasters => 4000,
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select status = 'closed'
      and expected_cash_piasters = 4500
      and counted_cash_piasters = 4000
      and difference_piasters = -500
      and owner_cashout_total_piasters = 3000
   from public.cashbox_shifts where id = '99999999-0000-0000-0000-000000000001'),
  'close must store the recomputed expected/counted/difference');

select public.test_assert(
  (select count(*) from public.journal_entries
   where reference_type = 'shift_close'
     and reference_id = '99999999-0000-0000-0000-000000000001') = 1,
  'the shift variance must post exactly one journal entry');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '99999999-0000-0000-0000-000000000001'
     and l.account_code = '6201' and l.debit_piasters = 500) = 1
  and (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '99999999-0000-0000-0000-000000000001'
     and l.account_code = '1101' and l.credit_piasters = 500) = 1,
  'shortage must debit 6201 and credit 1101');

-- ===========================================================================
-- 9) A balanced shift close (B2) posts no variance
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000003","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_shift_open_close(
  p_action => 'open',
  p_client_tx_uuid => '55555555-0000-0000-0000-000000000004',
  p_shift_id => '99999999-0000-0000-0000-000000000003',
  p_branch_id => '22222222-2222-2222-2222-222222222222',
  p_opening_cash_piasters => 7000,
  p_opened_at => now(),
  p_sync_protocol_version => 1
);
select public.rpc_sync_shift_open_close(
  p_action => 'close',
  p_client_tx_uuid => '55555555-0000-0000-0000-000000000005',
  p_shift_id => '99999999-0000-0000-0000-000000000003',
  p_branch_id => '22222222-2222-2222-2222-222222222222',
  p_counted_cash_piasters => 7000,
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select status = 'closed' and expected_cash_piasters = 7000
      and difference_piasters = 0
   from public.cashbox_shifts where id = '99999999-0000-0000-0000-000000000003'),
  'a balanced close must have a zero difference');

select public.test_assert(
  (select count(*) from public.journal_entries
   where reference_type = 'shift_close'
     and reference_id = '99999999-0000-0000-0000-000000000003') = 0,
  'a zero difference must not post a variance entry');

-- ===========================================================================
-- 10) Cashbox transfer (Owner) and its permission gate
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_shift_open_close(
  p_action => 'open',
  p_client_tx_uuid => '55555555-0000-0000-0000-000000000006',
  p_shift_id => '99999999-0000-0000-0000-000000000004',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_opening_cash_piasters => 10000,
  p_opened_at => now(),
  p_sync_protocol_version => 1
);
select public.rpc_sync_cashbox_transfer(
  p_client_tx_uuid => '66666666-0000-0000-0000-000000000011',
  p_transfer_id => '66666666-0000-0000-0000-000000000001',
  p_transfer_number => 'TRF-TEST-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_shift_id => '99999999-0000-0000-0000-000000000004',
  p_direction => 'cash_to_electronic',
  p_payment_method => 'electronic',
  p_amount_piasters => 4000,
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select count(*) from public.cashbox_movements
   where source_id = '66666666-0000-0000-0000-000000000001') = 2,
  'a transfer must write both cashbox legs');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '66666666-0000-0000-0000-000000000001'
     and l.account_code = '1102' and l.debit_piasters = 4000) = 1
  and (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = '66666666-0000-0000-0000-000000000001'
     and l.account_code = '1101' and l.credit_piasters = 4000) = 1,
  'transfer must debit 1102 and credit 1101');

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
    perform public.rpc_sync_cashbox_transfer(
      p_client_tx_uuid => '66666666-0000-0000-0000-000000000012',
      p_transfer_id => '66666666-0000-0000-0000-000000000002',
      p_transfer_number => 'TRF-TEST-2',
      p_branch_id => '11111111-1111-1111-1111-111111111111',
      p_shift_id => '99999999-0000-0000-0000-000000000004',
      p_direction => 'electronic_to_cash',
      p_payment_method => 'cash',
      p_amount_piasters => 100,
      p_sync_protocol_version => 1
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%can_transfer_cashbox%' then
    raise exception 'expected can_transfer_cashbox rejection, got: %', v_msg;
  end if;
end $$;
reset role;

-- ===========================================================================
-- 11) Owner withdrawal and reimbursement
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_owner_withdrawal(
  p_client_tx_uuid => '77777777-0000-0000-0000-000000000011',
  p_withdrawal_id => '77777777-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_shift_id => '99999999-0000-0000-0000-000000000004',
  p_owner_id => 'aaaaaaaa-0000-0000-0000-000000000001',
  p_amount_piasters => 3000,
  p_payment_method => 'cash',
  p_sync_protocol_version => 1
);
select public.rpc_sync_owner_reimbursement(
  p_client_tx_uuid => '88888888-0000-0000-0000-000000000011',
  p_reimbursement_id => '88888888-0000-0000-0000-000000000001',
  p_reimbursement_number => 'RMB-TEST-1',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_shift_id => '99999999-0000-0000-0000-000000000004',
  p_owner_id => 'aaaaaaaa-0000-0000-0000-000000000001',
  p_amount_piasters => 1000,
  p_payment_method => 'cash',
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select owner_cashout_total_piasters from public.cashbox_shifts
   where id = '99999999-0000-0000-0000-000000000004') = 4000,
  'withdrawal + reimbursement cash must grow the opaque owner total');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_type = 'owner_withdrawal'
     and l.account_code = '3201' and l.debit_piasters = 3000) = 1,
  'withdrawal must debit 3201');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_type = 'owner_reimbursement'
     and l.account_code = '3102' and l.debit_piasters = 1000) = 1,
  'reimbursement must debit 3102');

-- ===========================================================================
-- 12) Payouts to a plumber and a driver
-- ===========================================================================
update public.plumbers set balance_piasters = 8000
where id = 'eeeeeeee-0000-0000-0000-000000000001';
update public.drivers set balance_piasters = 5000 where name = 'Ali';

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_plumber_driver_payout(
  p_client_tx_uuid => 'a1a1a1a1-0000-0000-0000-000000000011',
  p_payout_type => 'plumber',
  p_payout_id => 'a1a1a1a1-0000-0000-0000-000000000001',
  p_payout_number => 'PYT-TEST-1',
  p_party_id => 'eeeeeeee-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_shift_id => '99999999-0000-0000-0000-000000000004',
  p_payment_method => 'cash',
  p_amount_piasters => 3000,
  p_sync_protocol_version => 1
);
select public.rpc_sync_plumber_driver_payout(
  p_client_tx_uuid => 'a2a2a2a2-0000-0000-0000-000000000011',
  p_payout_type => 'driver',
  p_payout_id => 'a2a2a2a2-0000-0000-0000-000000000001',
  p_payout_number => 'PYT-TEST-2',
  p_party_id => (select id from public.drivers where name = 'Ali'),
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_shift_id => '99999999-0000-0000-0000-000000000004',
  p_payment_method => 'cash',
  p_amount_piasters => 2000,
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select balance_piasters from public.plumbers
   where id = 'eeeeeeee-0000-0000-0000-000000000001') = 5000,
  'a plumber payout must reduce the plumber balance');
select public.test_assert(
  (select balance_piasters from public.drivers where name = 'Ali') = 3000,
  'a driver payout must reduce the driver balance');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_type = 'plumber_payout'
     and l.account_code = '2202' and l.debit_piasters = 3000) = 1,
  'plumber payout must debit 2202');
select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_type = 'driver_payout'
     and l.account_code = '2203' and l.debit_piasters = 2000) = 1,
  'driver payout must debit 2203');

-- ===========================================================================
-- 13) Party upsert with an Owner opening balance
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_party(
  party_type => 'customer',
  id => 'cccccccc-0000-0000-0000-0000000000f1',
  name => 'عميل افتتاحي',
  credit_limit_piasters => 5000,
  is_contractor => true,
  opening_balance_piasters => 1500
);
reset role;

select public.test_assert(
  (select balance_piasters = 1500 and credit_limit_piasters = 5000
      and is_contractor
   from public.customers where id = 'cccccccc-0000-0000-0000-0000000000f1'),
  'party opening balance must land on the customer balance');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'cccccccc-0000-0000-0000-0000000000f1'
     and l.account_code = '1201' and l.debit_piasters = 1500) = 1
  and (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'cccccccc-0000-0000-0000-0000000000f1'
     and l.account_code = '3101' and l.credit_piasters = 1500) = 1,
  'customer opening balance must post Dr 1201 / Cr 3101');

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_party(
  party_type => 'customer',
  id => 'cccccccc-0000-0000-0000-0000000000f1',
  name => 'اسم معدل'
);
do $$
declare v_msg text;
begin
  begin
    perform public.rpc_sync_party(
      party_type => 'customer',
      id => 'cccccccc-0000-0000-0000-0000000000f1',
      name => 'اسم معدل',
      credit_limit_piasters => 9999
    );
    v_msg := 'no error';
  exception when others then v_msg := sqlerrm; end;
  if v_msg not like '%Owner-only%' then
    raise exception 'expected protected field rejection, got: %', v_msg;
  end if;
end $$;
reset role;

select public.test_assert(
  (select name from public.customers
   where id = 'cccccccc-0000-0000-0000-0000000000f1') = 'اسم معدل',
  'an employee may edit the customer name');

-- ===========================================================================
-- 14) Owner edits employee permissions
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_user_profile(
  p_client_tx_uuid => 'b1b1b1b1-0000-0000-0000-000000000011',
  p_employee_id => 'aaaaaaaa-0000-0000-0000-000000000004',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_role => 'employee',
  p_is_active => true,
  p_flags => '{"can_expense": true}'::jsonb,
  p_changed_by => 'aaaaaaaa-0000-0000-0000-000000000001',
  p_client_created_at => now(),
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select can_expense from public.user_profiles
   where id = 'aaaaaaaa-0000-0000-0000-000000000004'),
  'Owner permission edit must update the flag');

-- ===========================================================================
-- 15) Invoice settings
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_invoice_settings(
  p_id => 'd1d1d1d1-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_store_name => 'متجري',
  p_header_text => 'رأس الفاتورة',
  p_footer_text => 'تذييل الفاتورة',
  p_paper_size => 'a5',
  p_show_previous_balance => true,
  p_show_overdue_installments => false,
  p_updated_at => now(),
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select store_name = 'متجري' and header_text = 'رأس الفاتورة'
      and paper_size = 'a5' and not show_overdue_installments
   from public.invoice_settings
   where id = 'd1d1d1d1-0000-0000-0000-000000000001'),
  'invoice settings must be upserted with all fields');

-- ===========================================================================
-- 16) Expense category
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_expense_category(
  p_action => 'upsert',
  p_id => 'e1e1e1e1-0000-0000-0000-000000000001',
  p_name => 'صيانة أجهزة',
  p_is_confidential_to_owner => false,
  p_is_active => true,
  p_updated_at => now(),
  p_sync_protocol_version => 1
);
select public.rpc_sync_expense_category(
  p_action => 'toggle',
  p_id => 'e1e1e1e1-0000-0000-0000-000000000001',
  p_name => 'صيانة أجهزة',
  p_is_confidential_to_owner => false,
  p_is_active => false,
  p_updated_at => now(),
  p_sync_protocol_version => 1
);
reset role;

select public.test_assert(
  (select not is_active from public.expense_categories
   where id = 'e1e1e1e1-0000-0000-0000-000000000001'),
  'category toggle must deactivate the row');

-- ===========================================================================
-- 17) Opening balance (cashbox)
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000001","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_opening_balance(
  p_client_tx_uuid => 'f1f1f1f1-0000-0000-0000-000000000011',
  p_opening_balance_id => 'f1f1f1f1-0000-0000-0000-000000000001',
  p_entity_type => 'cashbox',
  p_entity_id => null,
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_direction => 'debit',
  p_amount_piasters => 5000,
  p_effective_date => now(),
  p_created_by => 'aaaaaaaa-0000-0000-0000-000000000001',
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_payment_method => 'cash'
);
reset role;

select public.test_assert(
  (select direction = 'debit' and amount_piasters = 5000
   from public.opening_balances
   where id = 'f1f1f1f1-0000-0000-0000-000000000001'),
  'opening balance row must be stored');

select public.test_assert(
  (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'f1f1f1f1-0000-0000-0000-000000000001'
     and l.account_code = '1101' and l.debit_piasters = 5000) = 1
  and (select count(*) from public.journal_lines l
   join public.journal_entries e on e.id = l.entry_id
   where e.reference_id = 'f1f1f1f1-0000-0000-0000-000000000001'
     and l.account_code = '3101' and l.credit_piasters = 5000) = 1,
  'cashbox opening balance must post Dr 1101 / Cr 3101');

-- ===========================================================================
-- 18) Installment plan
-- ===========================================================================
delete from public.installment_schedules
where invoice_id = '33333333-3333-3333-3333-333333333331';

select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_installments(
  p_client_tx_uuid => 'a3a3a3a3-0000-0000-0000-000000000011',
  p_invoice_id => '33333333-3333-3333-3333-333333333331',
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_employee_id => 'aaaaaaaa-0000-0000-0000-000000000002',
  p_total_piasters => 1000,
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"installment_no":1,"due_date":"2026-01-15","amount_piasters":500},{"installment_no":2,"due_date":"2026-02-15","amount_piasters":500}]'::jsonb
);
-- Retry must not duplicate.
select public.rpc_sync_installments(
  p_client_tx_uuid => 'a3a3a3a3-0000-0000-0000-000000000012',
  p_invoice_id => '33333333-3333-3333-3333-333333333331',
  p_customer_id => 'cccccccc-0000-0000-0000-000000000001',
  p_branch_id => '11111111-1111-1111-1111-111111111111',
  p_employee_id => 'aaaaaaaa-0000-0000-0000-000000000002',
  p_total_piasters => 1000,
  p_client_created_at => now(),
  p_sync_protocol_version => 1,
  p_items => '[{"installment_no":1,"due_date":"2026-01-15","amount_piasters":500},{"installment_no":2,"due_date":"2026-02-15","amount_piasters":500}]'::jsonb
);
reset role;

select public.test_assert(
  (select count(*) from public.installment_schedules
   where invoice_id = '33333333-3333-3333-3333-333333333331') = 2,
  'installment plan must insert once and be idempotent');

-- ===========================================================================
-- Plumbers and drivers are created/edited through rpc_sync_party
-- ===========================================================================
select set_config(
  'request.jwt.claims',
  '{"sub":"aaaaaaaa-0000-0000-0000-000000000002","role":"authenticated"}',
  true
);
set local role authenticated;
select public.rpc_sync_party(
  party_type => 'plumber',
  id => 'f1f1f1f1-0000-0000-0000-000000000001',
  name => 'سباك من التطبيق',
  phone => '01000000001',
  notes => 'ملاحظة'
);
select public.rpc_sync_party(
  party_type => 'driver',
  id => 'f1f1f1f1-0000-0000-0000-000000000002',
  name => 'سائق من التطبيق',
  phone => '01000000002'
);
select public.rpc_sync_party(
  party_type => 'plumber',
  id => 'f1f1f1f1-0000-0000-0000-000000000001',
  name => 'سباك معدل',
  phone => '01000000001'
);
reset role;

select public.test_assert(
  (select name = 'سباك معدل' and phone = '01000000001'
   from public.plumbers where id = 'f1f1f1f1-0000-0000-0000-000000000001'),
  'plumber must be created then edited');
select public.test_assert(
  (select name = 'سائق من التطبيق'
   from public.drivers where id = 'f1f1f1f1-0000-0000-0000-000000000002'),
  'driver must be created');

rollback;

do $$ begin raise notice 'Phase 5 treasury sync tests passed.'; end $$;
