-- Phase 5: treasury sync RPCs (local-first outbox -> server).
--
-- First batch: operating expenses. An expense is idempotent by client_tx_uuid,
-- requires Owner or can_expense, respects confidential categories, attaches to
-- the branch's open shift, writes its cashbox movement and the 61xx journal,
-- and folds confidential cash into the opaque owner cash-out total.

create or replace function public.rpc_sync_expense(
  p_client_tx_uuid uuid,
  p_expense_id uuid,
  p_branch_id uuid,
  p_shift_id uuid,
  p_category_id uuid,
  p_employee_id uuid,
  p_payment_method text,
  p_amount_piasters bigint,
  p_notes text,
  p_expense_date timestamptz,
  p_client_created_at timestamptz,
  p_expense_account_code text,
  p_sync_protocol_version int
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.expenses%rowtype;
  v_category public.expense_categories%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_confidential boolean := false;
  v_cash_account text;
  v_expense_account text;
  v_source text;
  v_seq bigint;
  v_entry_id uuid;
begin
  if v_uid is null then
    raise exception 'Unauthorized';
  end if;

  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then
    raise exception 'User profile missing';
  end if;

  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  -- Idempotency: never duplicate an already-committed expense.
  select * into v_existing from public.expenses
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object(
      'status', 'already_committed',
      'expense_id', v_existing.id,
      'sync_seq', v_existing.sync_seq
    );
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_expense') then
      raise exception 'Permission denied: can_expense';
    end if;
  end if;

  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Expense amount must be positive';
  end if;
  if p_payment_method is null
     or p_payment_method not in ('cash', 'bank_transfer', 'instapay', 'mobile_wallet', 'card') then
    raise exception 'Invalid payment method';
  end if;

  if p_category_id is not null then
    select * into v_category from public.expense_categories
    where id = p_category_id;
    if not found then
      raise exception 'Expense category not found';
    end if;
    v_confidential := coalesce(v_category.is_confidential_to_owner, false);
    if v_confidential and v_profile.role <> 'owner' then
      raise exception 'Confidential category is Owner-only';
    end if;
  end if;

  -- Resolve the shift, following an offline merge to its canonical shift.
  select * into v_shift from public.cashbox_shifts
  where id = p_shift_id
  for update;
  if not found then
    raise exception 'Cashbox shift not found';
  end if;
  if v_shift.status = 'merged' and v_shift.merged_into_shift_id is not null then
    select * into v_shift from public.cashbox_shifts
    where id = v_shift.merged_into_shift_id
    for update;
  end if;
  if v_shift.branch_id is distinct from p_branch_id then
    raise exception 'Shift does not belong to the branch';
  end if;
  if v_shift.status <> 'open' then
    raise exception 'Cashbox shift is not open';
  end if;

  v_cash_account := case when p_payment_method = 'cash' then '1101' else '1102' end;
  v_expense_account := nullif(btrim(coalesce(p_expense_account_code, '')), '');
  if v_expense_account is null
     or v_expense_account not in ('6101','6102','6103','6104','6105','6106','6107','6108','6109') then
    v_expense_account := '6104';
  end if;
  if v_confidential then
    v_expense_account := '6102';
  end if;
  v_source := case when v_confidential then 'salary_expense' else 'expense' end;
  v_seq := nextval('public.sync_seq');

  insert into public.expenses (
    id, client_tx_uuid, branch_id, shift_id, category_id, employee_id,
    payment_method, amount_piasters, status, notes, expense_date, sync_seq
  ) values (
    p_expense_id, p_client_tx_uuid, p_branch_id, v_shift.id, p_category_id, v_uid,
    p_payment_method, p_amount_piasters, 'posted', p_notes,
    coalesce(p_expense_date, p_client_created_at, now())::date, v_seq
  );

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
    direction, amount_piasters, source_type, source_id, created_at
  ) values (
    p_client_tx_uuid, p_branch_id, v_shift.id, v_uid, p_payment_method,
    'out', p_amount_piasters, v_source, p_expense_id,
    coalesce(p_client_created_at, now())
  );

  if v_confidential and p_payment_method = 'cash' then
    update public.cashbox_shifts
    set owner_cashout_total_piasters =
      owner_cashout_total_piasters + p_amount_piasters
    where id = v_shift.id;
  end if;

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values (
    'expense', p_expense_id, p_branch_id, 'مصروف تشغيلي', v_uid
  ) returning id into v_entry_id;

  insert into public.journal_lines (
    entry_id, account_code, debit_piasters, credit_piasters
  ) values
    (v_entry_id, v_expense_account, p_amount_piasters, 0),
    (v_entry_id, v_cash_account, 0, p_amount_piasters);

  return jsonb_build_object(
    'status', 'committed',
    'expense_id', p_expense_id,
    'shift_id', v_shift.id,
    'sync_seq', v_seq
  );
end $$;

revoke all on function public.rpc_sync_expense(
  uuid, uuid, uuid, uuid, uuid, uuid, text, bigint, text, timestamptz,
  timestamptz, text, int
) from public, anon;
grant execute on function public.rpc_sync_expense(
  uuid, uuid, uuid, uuid, uuid, uuid, text, bigint, text, timestamptz,
  timestamptz, text, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Shift open / close: one open shift per branch, offline merges, physical cash
-- count variance (6201) and the opaque owner cash-out total.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_shift_open_close(
  p_action text,
  p_client_tx_uuid uuid,
  p_shift_id uuid,
  p_branch_id uuid,
  p_sync_protocol_version int default 1,
  p_opened_by uuid default null,
  p_opening_cash_piasters bigint default 0,
  p_opened_at timestamptz default null,
  p_counted_cash_piasters bigint default null,
  p_expected_cash_piasters bigint default null,
  p_difference_piasters bigint default null,
  p_owner_cashout_total_piasters bigint default null,
  p_electronic_totals jsonb default null,
  p_goods_sales_collected_piasters bigint default 0,
  p_services_collected_piasters bigint default 0,
  p_unsynced_pcs_acknowledged boolean default false,
  p_closed_by uuid default null,
  p_closed_at timestamptz default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.cashbox_shifts%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_open public.cashbox_shifts%rowtype;
  v_seq bigint;
  v_expected bigint;
  v_difference bigint;
  v_net bigint;
  v_goods bigint := 0;
  v_services bigint := 0;
  v_electronic jsonb := '{}'::jsonb;
  v_entry_id uuid;
begin
  if v_uid is null then
    raise exception 'Unauthorized';
  end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then
    raise exception 'User profile missing';
  end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if p_action not in ('open', 'close') then
    raise exception 'Invalid shift action';
  end if;
  if v_profile.role <> 'owner' and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;

  select * into v_existing from public.cashbox_shifts
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object(
      'status', 'already_committed',
      'shift_id', v_existing.id,
      'canonical_shift_id', coalesce(v_existing.merged_into_shift_id, v_existing.id),
      'sync_seq', v_existing.sync_seq
    );
  end if;

  if p_action = 'open' then
    if coalesce(p_opening_cash_piasters, 0) < 0 then
      raise exception 'Opening cash cannot be negative';
    end if;

    select * into v_open from public.cashbox_shifts
    where branch_id = p_branch_id and status = 'open'
    order by opened_at
    limit 1
    for update;

    if found then
      -- A second offline PC opened a shift: keep the first, merge this one.
      v_seq := nextval('public.sync_seq');
      insert into public.cashbox_shifts (
        id, client_tx_uuid, branch_id, opened_by, status,
        merged_into_shift_id, opening_cash_piasters, opened_at, sync_seq
      ) values (
        p_shift_id, p_client_tx_uuid, p_branch_id, v_uid, 'merged',
        v_open.id, 0, coalesce(p_opened_at, now()), v_seq
      );
      return jsonb_build_object(
        'status', 'merged',
        'shift_id', p_shift_id,
        'canonical_shift_id', v_open.id,
        'sync_seq', v_seq
      );
    end if;

    v_seq := nextval('public.sync_seq');
    insert into public.cashbox_shifts (
      id, client_tx_uuid, branch_id, opened_by, status,
      opening_cash_piasters, opened_at, sync_seq
    ) values (
      p_shift_id, p_client_tx_uuid, p_branch_id, v_uid, 'open',
      coalesce(p_opening_cash_piasters, 0), coalesce(p_opened_at, now()), v_seq
    );
    return jsonb_build_object(
      'status', 'committed',
      'shift_id', p_shift_id,
      'canonical_shift_id', p_shift_id,
      'sync_seq', v_seq
    );
  end if;

  -- Close: follow an offline merge to the canonical shift.
  select * into v_shift from public.cashbox_shifts
  where id = p_shift_id
  for update;
  if not found then
    raise exception 'Cashbox shift not found';
  end if;
  if v_shift.status = 'merged' and v_shift.merged_into_shift_id is not null then
    select * into v_shift from public.cashbox_shifts
    where id = v_shift.merged_into_shift_id
    for update;
  end if;
  if v_shift.branch_id is distinct from p_branch_id then
    raise exception 'Shift does not belong to the branch';
  end if;
  if v_shift.status = 'closed' then
    return jsonb_build_object(
      'status', 'already_committed',
      'shift_id', v_shift.id,
      'expected_cash_piasters', v_shift.expected_cash_piasters,
      'difference_piasters', v_shift.difference_piasters,
      'sync_seq', v_shift.sync_seq
    );
  end if;
  if p_counted_cash_piasters is null or p_counted_cash_piasters < 0 then
    raise exception 'Counted cash is required';
  end if;

  select
    coalesce(sum(case when m.direction = 'in' and coalesce(m.payment_method, 'cash') = 'cash'
        then m.amount_piasters else 0 end), 0)
    - coalesce(sum(case when m.direction = 'out' and coalesce(m.payment_method, 'cash') = 'cash'
        and coalesce(m.source_type, '') not in ('owner_withdrawal', 'salary_expense', 'owner_reimbursement')
        then m.amount_piasters else 0 end), 0)
  into v_net
  from public.cashbox_movements m
  where m.shift_id = v_shift.id;

  v_expected := v_shift.opening_cash_piasters + v_net
    - v_shift.owner_cashout_total_piasters;
  v_difference := p_counted_cash_piasters - v_expected;

  select coalesce(jsonb_object_agg(s.method, s.net), '{}'::jsonb)
  into v_electronic
  from (
    select coalesce(m.payment_method, 'other') as method,
           sum(case when m.direction = 'in' then m.amount_piasters
                    else -m.amount_piasters end) as net
    from public.cashbox_movements m
    where m.shift_id = v_shift.id
      and coalesce(m.payment_method, 'cash') <> 'cash'
      and coalesce(m.source_type, '') not in
          ('owner_withdrawal', 'salary_expense', 'owner_reimbursement')
    group by 1
  ) s;

  -- Goods vs services split of collected sale payments (C13: remainder to goods).
  select
    coalesce(sum(m.amount_piasters
      - case when i.total_piasters > 0 and sv.services_total > 0
            then (m.amount_piasters * sv.services_total) / i.total_piasters
            else 0 end), 0),
    coalesce(sum(case when i.total_piasters > 0 and sv.services_total > 0
            then (m.amount_piasters * sv.services_total) / i.total_piasters
            else 0 end), 0)
  into v_goods, v_services
  from public.cashbox_movements m
  join public.sales_invoices i on i.id = m.source_id
  left join lateral (
    select coalesce(sum(s.amount_piasters), 0) as services_total
    from public.sales_invoice_services s where s.invoice_id = i.id
  ) sv on true
  where m.shift_id = v_shift.id
    and m.direction = 'in' and m.source_type = 'sale';

  v_goods := v_goods + coalesce((
    select sum(m.amount_piasters) from public.cashbox_movements m
    where m.shift_id = v_shift.id and m.direction = 'in' and m.source_type = 'sale'
      and (m.source_id is null or not exists (
        select 1 from public.sales_invoices i where i.id = m.source_id))
  ), 0);

  v_seq := nextval('public.sync_seq');
  update public.cashbox_shifts
  set status = 'closed',
      closed_by = v_uid,
      closed_at = coalesce(p_closed_at, now()),
      expected_cash_piasters = v_expected,
      counted_cash_piasters = p_counted_cash_piasters,
      difference_piasters = v_difference,
      electronic_totals_json = v_electronic,
      unsynced_pcs_acknowledged = coalesce(p_unsynced_pcs_acknowledged, false),
      goods_sales_collected_piasters = v_goods,
      services_collected_piasters = v_services,
      sync_seq = v_seq
  where id = v_shift.id;

  if v_difference <> 0 then
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values (
      'shift_close', v_shift.id, v_shift.branch_id,
      case when v_difference < 0
        then 'عجز جرد الصندوق عند إغلاق الوردية'
        else 'زيادة جرد الصندوق عند إغلاق الوردية' end,
      v_uid
    ) returning id into v_entry_id;

    if v_difference < 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '6201', -v_difference, 0),
             (v_entry_id, '1101', 0, -v_difference);
    else
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '1101', v_difference, 0),
             (v_entry_id, '6201', 0, v_difference);
    end if;
  end if;

  return jsonb_build_object(
    'status', 'committed',
    'shift_id', v_shift.id,
    'expected_cash_piasters', v_expected,
    'difference_piasters', v_difference,
    'sync_seq', v_seq
  );
end $$;

revoke all on function public.rpc_sync_shift_open_close(
  text, uuid, uuid, uuid, int, uuid, bigint, timestamptz, bigint, bigint,
  bigint, bigint, jsonb, bigint, bigint, boolean, uuid, timestamptz
) from public, anon;
grant execute on function public.rpc_sync_shift_open_close(
  text, uuid, uuid, uuid, int, uuid, bigint, timestamptz, bigint, bigint,
  bigint, bigint, jsonb, bigint, bigint, boolean, uuid, timestamptz
) to authenticated;

-- ---------------------------------------------------------------------------
-- Cashbox transfer 1101 <-> 1102.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_cashbox_transfer(
  p_client_tx_uuid uuid,
  p_transfer_id uuid,
  p_transfer_number text,
  p_branch_id uuid,
  p_shift_id uuid,
  p_direction text,
  p_payment_method text,
  p_amount_piasters bigint,
  p_notes text default null,
  p_created_by uuid default null,
  p_client_created_at timestamptz default null,
  p_sync_protocol_version int default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.cashbox_transfers%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_seq bigint;
  v_entry_id uuid;
  v_source_account text;
  v_target_account text;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.cashbox_transfers
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'transfer_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_transfer_cashbox') then
      raise exception 'Permission denied: can_transfer_cashbox';
    end if;
  end if;

  if p_direction not in ('cash_to_electronic', 'electronic_to_cash') then
    raise exception 'Invalid transfer direction';
  end if;
  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Transfer amount must be positive';
  end if;

  select * into v_shift from public.cashbox_shifts where id = p_shift_id for update;
  if not found then raise exception 'Cashbox shift not found'; end if;
  if v_shift.status = 'merged' and v_shift.merged_into_shift_id is not null then
    select * into v_shift from public.cashbox_shifts
    where id = v_shift.merged_into_shift_id for update;
  end if;
  if v_shift.branch_id is distinct from p_branch_id then
    raise exception 'Shift does not belong to the branch';
  end if;
  if v_shift.status <> 'open' then raise exception 'Cashbox shift is not open'; end if;

  v_source_account := case when p_direction = 'cash_to_electronic' then '1101' else '1102' end;
  v_target_account := case when p_direction = 'cash_to_electronic' then '1102' else '1101' end;
  v_seq := nextval('public.sync_seq');

  insert into public.cashbox_transfers (
    id, client_tx_uuid, transfer_number, branch_id, shift_id, direction,
    payment_method, amount_piasters, status, created_by, created_at, sync_seq
  ) values (
    p_transfer_id, p_client_tx_uuid, p_transfer_number, p_branch_id, v_shift.id,
    p_direction, p_payment_method, p_amount_piasters, 'posted', v_uid,
    coalesce(p_client_created_at, now()), v_seq
  );

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method, direction,
    amount_piasters, source_type, source_id, created_at
  ) values
    (p_client_tx_uuid, p_branch_id, v_shift.id, v_uid,
     case when p_direction = 'cash_to_electronic' then 'cash' else 'electronic' end,
     'out', p_amount_piasters, 'cashbox_transfer', p_transfer_id,
     coalesce(p_client_created_at, now())),
    (p_client_tx_uuid, p_branch_id, v_shift.id, v_uid,
     case when p_direction = 'cash_to_electronic' then 'electronic' else 'cash' end,
     'in', p_amount_piasters, 'cashbox_transfer', p_transfer_id,
     coalesce(p_client_created_at, now()));

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values (
    'cashbox_transfer', p_transfer_id, p_branch_id,
    case when p_direction = 'cash_to_electronic'
      then 'تحويل من الخزينة النقدية إلى الحساب الإلكتروني'
      else 'تحويل من الحساب الإلكتروني إلى الخزينة النقدية' end,
    v_uid
  ) returning id into v_entry_id;

  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id, v_target_account, p_amount_piasters, 0),
         (v_entry_id, v_source_account, 0, p_amount_piasters);

  return jsonb_build_object('status', 'committed',
    'transfer_id', p_transfer_id, 'shift_id', v_shift.id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_cashbox_transfer(
  uuid, uuid, text, uuid, uuid, text, text, bigint, text, uuid, timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_cashbox_transfer(
  uuid, uuid, text, uuid, uuid, text, text, bigint, text, uuid, timestamptz, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Owner withdrawal (Dr 3201) and reimbursement (Dr 3102).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_owner_withdrawal(
  p_client_tx_uuid uuid,
  p_withdrawal_id uuid,
  p_branch_id uuid,
  p_shift_id uuid,
  p_owner_id uuid,
  p_amount_piasters bigint,
  p_payment_method text default 'cash',
  p_notes text default null,
  p_client_created_at timestamptz default null,
  p_sync_protocol_version int default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.owner_withdrawals%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_seq bigint;
  v_entry_id uuid;
  v_cash_account text;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.owner_withdrawals
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'withdrawal_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Amount must be positive';
  end if;
  v_cash_account := case when coalesce(p_payment_method, 'cash') = 'cash'
    then '1101' else '1102' end;

  select * into v_shift from public.cashbox_shifts where id = p_shift_id for update;
  if not found then raise exception 'Cashbox shift not found'; end if;
  if v_shift.status = 'merged' and v_shift.merged_into_shift_id is not null then
    select * into v_shift from public.cashbox_shifts
    where id = v_shift.merged_into_shift_id for update;
  end if;
  if v_shift.branch_id is distinct from p_branch_id then
    raise exception 'Shift does not belong to the branch';
  end if;
  if v_shift.status <> 'open' then raise exception 'Cashbox shift is not open'; end if;

  v_seq := nextval('public.sync_seq');
  insert into public.owner_withdrawals (
    id, client_tx_uuid, branch_id, shift_id, owner_id, amount_piasters,
    payment_method, status, notes, created_at, sync_seq
  ) values (
    p_withdrawal_id, p_client_tx_uuid, p_branch_id, v_shift.id, v_uid,
    p_amount_piasters, coalesce(p_payment_method, 'cash'), 'posted', p_notes,
    coalesce(p_client_created_at, now()), v_seq
  );

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
    direction, amount_piasters, source_type, source_id, created_at
  ) values (
    p_client_tx_uuid, p_branch_id, v_shift.id, v_uid,
    coalesce(p_payment_method, 'cash'), 'out', p_amount_piasters,
    'owner_withdrawal', p_withdrawal_id, coalesce(p_client_created_at, now())
  );

  if coalesce(p_payment_method, 'cash') = 'cash' then
    update public.cashbox_shifts
    set owner_cashout_total_piasters =
      owner_cashout_total_piasters + p_amount_piasters
    where id = v_shift.id;
  end if;

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('owner_withdrawal', p_withdrawal_id, p_branch_id, 'مسحوبات مالك', v_uid)
  returning id into v_entry_id;
  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id, '3201', p_amount_piasters, 0),
         (v_entry_id, v_cash_account, 0, p_amount_piasters);

  return jsonb_build_object('status', 'committed',
    'withdrawal_id', p_withdrawal_id, 'shift_id', v_shift.id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_owner_withdrawal(
  uuid, uuid, uuid, uuid, uuid, bigint, text, text, timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_owner_withdrawal(
  uuid, uuid, uuid, uuid, uuid, bigint, text, text, timestamptz, int
) to authenticated;

create or replace function public.rpc_sync_owner_reimbursement(
  p_client_tx_uuid uuid,
  p_reimbursement_id uuid,
  p_reimbursement_number text,
  p_branch_id uuid,
  p_shift_id uuid,
  p_owner_id uuid,
  p_amount_piasters bigint,
  p_payment_method text default 'cash',
  p_notes text default null,
  p_client_created_at timestamptz default null,
  p_sync_protocol_version int default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.owner_reimbursements%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_seq bigint;
  v_entry_id uuid;
  v_cash_account text;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.owner_reimbursements
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'reimbursement_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Amount must be positive';
  end if;
  v_cash_account := case when coalesce(p_payment_method, 'cash') = 'cash'
    then '1101' else '1102' end;

  select * into v_shift from public.cashbox_shifts where id = p_shift_id for update;
  if not found then raise exception 'Cashbox shift not found'; end if;
  if v_shift.status = 'merged' and v_shift.merged_into_shift_id is not null then
    select * into v_shift from public.cashbox_shifts
    where id = v_shift.merged_into_shift_id for update;
  end if;
  if v_shift.branch_id is distinct from p_branch_id then
    raise exception 'Shift does not belong to the branch';
  end if;
  if v_shift.status <> 'open' then raise exception 'Cashbox shift is not open'; end if;

  v_seq := nextval('public.sync_seq');
  insert into public.owner_reimbursements (
    id, client_tx_uuid, reimbursement_number, branch_id, shift_id, owner_id,
    payment_method, amount_piasters, status, notes, client_created_at, sync_seq
  ) values (
    p_reimbursement_id, p_client_tx_uuid, p_reimbursement_number, p_branch_id,
    v_shift.id, v_uid, coalesce(p_payment_method, 'cash'), p_amount_piasters,
    'posted', p_notes, coalesce(p_client_created_at, now()), v_seq
  );

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
    direction, amount_piasters, source_type, source_id, created_at
  ) values (
    p_client_tx_uuid, p_branch_id, v_shift.id, v_uid,
    coalesce(p_payment_method, 'cash'), 'out', p_amount_piasters,
    'owner_reimbursement', p_reimbursement_id,
    coalesce(p_client_created_at, now())
  );

  if coalesce(p_payment_method, 'cash') = 'cash' then
    update public.cashbox_shifts
    set owner_cashout_total_piasters =
      owner_cashout_total_piasters + p_amount_piasters
    where id = v_shift.id;
  end if;

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('owner_reimbursement', p_reimbursement_id, p_branch_id,
    'رد مبالغ للمالك من الخزينة', v_uid)
  returning id into v_entry_id;
  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id, '3102', p_amount_piasters, 0),
         (v_entry_id, v_cash_account, 0, p_amount_piasters);

  return jsonb_build_object('status', 'committed',
    'reimbursement_id', p_reimbursement_id, 'shift_id', v_shift.id,
    'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_owner_reimbursement(
  uuid, uuid, text, uuid, uuid, uuid, bigint, text, text, timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_owner_reimbursement(
  uuid, uuid, text, uuid, uuid, uuid, bigint, text, text, timestamptz, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Plumber / driver payouts.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_plumber_driver_payout(
  p_client_tx_uuid uuid,
  p_payout_type text,
  p_payout_id uuid,
  p_payout_number text,
  p_party_id uuid,
  p_branch_id uuid,
  p_shift_id uuid,
  p_employee_id uuid default null,
  p_invoice_id uuid default null,
  p_payment_method text default 'cash',
  p_amount_piasters bigint default null,
  p_notes text default null,
  p_client_created_at timestamptz default null,
  p_sync_protocol_version int default 1
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing_tx uuid;
  v_shift public.cashbox_shifts%rowtype;
  v_seq bigint;
  v_entry_id uuid;
  v_cash_account text;
  v_balance bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  if p_payout_type = 'plumber' then
    select client_tx_uuid into v_existing_tx from public.plumber_payouts
    where client_tx_uuid = p_client_tx_uuid;
  elsif p_payout_type = 'driver' then
    select client_tx_uuid into v_existing_tx from public.driver_payouts
    where client_tx_uuid = p_client_tx_uuid;
  else
    raise exception 'Invalid payout type';
  end if;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'payout_id', p_payout_id);
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_payout') then
      raise exception 'Permission denied: can_payout';
    end if;
  end if;
  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Amount must be positive';
  end if;
  v_cash_account := case when coalesce(p_payment_method, 'cash') = 'cash'
    then '1101' else '1102' end;

  select * into v_shift from public.cashbox_shifts where id = p_shift_id for update;
  if not found then raise exception 'Cashbox shift not found'; end if;
  if v_shift.status = 'merged' and v_shift.merged_into_shift_id is not null then
    select * into v_shift from public.cashbox_shifts
    where id = v_shift.merged_into_shift_id for update;
  end if;
  if v_shift.branch_id is distinct from p_branch_id then
    raise exception 'Shift does not belong to the branch';
  end if;
  if v_shift.status <> 'open' then raise exception 'Cashbox shift is not open'; end if;

  v_seq := nextval('public.sync_seq');
  if p_payout_type = 'plumber' then
    if not exists (select 1 from public.plumbers where id = p_party_id) then
      raise exception 'Plumber not found';
    end if;
    insert into public.plumber_payouts (
      id, client_tx_uuid, payout_number, plumber_id, branch_id, shift_id,
      employee_id, payment_method, amount_piasters, status, created_at, sync_seq
    ) values (
      p_payout_id, p_client_tx_uuid, p_payout_number, p_party_id, p_branch_id,
      v_shift.id, v_uid, coalesce(p_payment_method, 'cash'), p_amount_piasters,
      'posted', coalesce(p_client_created_at, now()), v_seq
    );
    update public.plumbers
    set balance_piasters = coalesce(balance_piasters, 0) - p_amount_piasters
    where id = p_party_id;

    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('plumber_payout', p_payout_id, p_branch_id,
      'صرف مستحقات سباك', v_uid)
    returning id into v_entry_id;
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2202', p_amount_piasters, 0),
           (v_entry_id, v_cash_account, 0, p_amount_piasters);
  else
    if not exists (select 1 from public.drivers where id = p_party_id) then
      raise exception 'Driver not found';
    end if;
    insert into public.driver_payouts (
      id, client_tx_uuid, payout_number, driver_id, branch_id, shift_id,
      employee_id, invoice_id, payment_method, amount_piasters, status,
      created_at, sync_seq
    ) values (
      p_payout_id, p_client_tx_uuid, p_payout_number, p_party_id, p_branch_id,
      v_shift.id, v_uid, p_invoice_id, coalesce(p_payment_method, 'cash'),
      p_amount_piasters, 'posted', coalesce(p_client_created_at, now()), v_seq
    );
    update public.drivers
    set balance_piasters = coalesce(balance_piasters, 0) - p_amount_piasters
    where id = p_party_id;

    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('driver_payout', p_payout_id, p_branch_id,
      'صرف أجرة نقل لسائق', v_uid)
    returning id into v_entry_id;
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2203', p_amount_piasters, 0),
           (v_entry_id, v_cash_account, 0, p_amount_piasters);
  end if;

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
    direction, amount_piasters, source_type, source_id, created_at
  ) values (
    p_client_tx_uuid, p_branch_id, v_shift.id, v_uid,
    coalesce(p_payment_method, 'cash'), 'out', p_amount_piasters,
    case when p_payout_type = 'plumber' then 'plumber_payout' else 'driver_payout' end,
    p_payout_id, coalesce(p_client_created_at, now())
  );

  return jsonb_build_object('status', 'committed', 'payout_id', p_payout_id,
    'shift_id', v_shift.id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_plumber_driver_payout(
  uuid, text, uuid, text, uuid, uuid, uuid, uuid, uuid, text, bigint, text,
  timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_plumber_driver_payout(
  uuid, text, uuid, text, uuid, uuid, uuid, uuid, uuid, text, bigint, text,
  timestamptz, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Master data: parties, employees, invoice settings, expense categories,
-- opening balances and installment plans.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_party(
  party_type text,
  id uuid,
  name text,
  phone text default null,
  address text default null,
  notes text default null,
  credit_limit_piasters bigint default null,
  is_contractor boolean default null,
  opening_balance_piasters bigint default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_party_id uuid := id;
  v_name text := name;
  v_phone text := phone;
  v_address text := address;
  v_notes text := notes;
  v_credit_limit bigint := credit_limit_piasters;
  v_is_contractor boolean := is_contractor;
  v_opening bigint := opening_balance_piasters;
  v_seq bigint;
  v_branch_id uuid;
  v_entry_id uuid;
  v_is_new boolean := false;
  v_current public.customers%rowtype;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles up where up.id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if party_type not in ('customer', 'supplier') then
    raise exception 'Invalid party type';
  end if;
  if v_opening is not null and v_opening <> 0 and v_profile.role <> 'owner' then
    raise exception 'Opening balances are Owner-only';
  end if;

  if party_type = 'customer' then
    select * into v_current from public.customers c where c.id = v_party_id;
    if found then
      if v_profile.role <> 'owner' and (
        (v_credit_limit is not null and v_credit_limit <> v_current.credit_limit_piasters)
        or (v_is_contractor is not null and v_is_contractor <> v_current.is_contractor)
      ) then
        raise exception 'Protected customer fields are Owner-only';
      end if;
      v_seq := nextval('public.sync_seq');
      update public.customers set
        name = coalesce(v_name, public.customers.name),
        phone = v_phone,
        address = v_address,
        notes = v_notes,
        credit_limit_piasters = case when v_profile.role = 'owner'
          then coalesce(v_credit_limit, public.customers.credit_limit_piasters)
          else public.customers.credit_limit_piasters end,
        is_contractor = case when v_profile.role = 'owner'
          then coalesce(v_is_contractor, public.customers.is_contractor)
          else public.customers.is_contractor end,
        last_activity_at = now(),
        sync_seq = v_seq
      where customers.id = v_party_id;
    else
      if v_profile.role <> 'owner' and (
        coalesce(v_credit_limit, 0) <> 0 or coalesce(v_is_contractor, false)
      ) then
        raise exception 'Protected customer fields are Owner-only';
      end if;
      v_is_new := true;
      v_seq := nextval('public.sync_seq');
      insert into public.customers (
        id, name, phone, address, notes, credit_limit_piasters,
        is_contractor, balance_piasters, last_activity_at, sync_seq
      ) values (
        v_party_id, v_name, v_phone, v_address, v_notes,
        coalesce(v_credit_limit, 0), coalesce(v_is_contractor, false), 0,
        now(), v_seq
      );
    end if;
  else
    select * into v_current from public.customers c where false;
    v_seq := nextval('public.sync_seq');
    insert into public.suppliers (
      id, name, phone, address, notes, balance_piasters, last_activity_at, sync_seq
    ) values (
      v_party_id, v_name, v_phone, v_address, v_notes, 0, now(), v_seq
    )
    on conflict (id) do update set
      name = coalesce(excluded.name, public.suppliers.name),
      phone = excluded.phone,
      address = excluded.address,
      notes = excluded.notes,
      last_activity_at = now(),
      sync_seq = excluded.sync_seq;
  end if;

  if v_opening is not null and v_opening <> 0 then
    if not v_is_new then
      raise exception 'Opening balance can only be set when the party is created';
    end if;
    v_branch_id := v_profile.branch_id;
    if v_branch_id is null then
      select b.id into v_branch_id from public.branches b order by b.code limit 1;
    end if;
    if v_branch_id is null then
      raise exception 'A branch is required for the opening balance';
    end if;
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('opening_balance', v_party_id, v_branch_id, 'رصيد افتتاحي', v_uid)
    returning journal_entries.id into v_entry_id;

    if party_type = 'customer' then
      update public.customers
      set balance_piasters = balance_piasters + v_opening
      where customers.id = v_party_id;
      if v_opening > 0 then
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '1201', v_opening, 0),
               (v_entry_id, '3101', 0, v_opening);
      else
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '3101', -v_opening, 0),
               (v_entry_id, '1201', 0, -v_opening);
      end if;
    else
      update public.suppliers
      set balance_piasters = balance_piasters + v_opening
      where suppliers.id = v_party_id;
      if v_opening > 0 then
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '3101', v_opening, 0),
               (v_entry_id, '2101', 0, v_opening);
      else
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '2101', -v_opening, 0),
               (v_entry_id, '3101', 0, -v_opening);
      end if;
    end if;
  end if;

  return jsonb_build_object('status', 'committed', 'party_type', party_type,
    'id', v_party_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_party(
  text, uuid, text, text, text, text, bigint, boolean, bigint
) from public, anon;
grant execute on function public.rpc_sync_party(
  text, uuid, text, text, text, text, bigint, boolean, bigint
) to authenticated;

-- ---------------------------------------------------------------------------
-- Employee profile administration (Owner only; auth accounts stay in Supabase).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_user_profile(
  p_client_tx_uuid uuid,
  p_employee_id uuid,
  p_branch_id uuid,
  p_role text,
  p_is_active boolean,
  p_flags jsonb,
  p_changed_by uuid,
  p_client_created_at timestamptz,
  p_sync_protocol_version int
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_target public.user_profiles%rowtype;
  v_seq bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  select * into v_target from public.user_profiles where id = p_employee_id;
  if not found then raise exception 'Employee not found'; end if;
  if p_employee_id = v_uid and p_is_active = false then
    raise exception 'You cannot deactivate yourself';
  end if;

  v_seq := nextval('public.sync_seq');
  update public.user_profiles set
    branch_id = coalesce(p_branch_id, branch_id),
    is_active = coalesce(p_is_active, is_active),
    can_purchase = coalesce((p_flags->>'can_purchase')::boolean, can_purchase),
    can_expense = coalesce((p_flags->>'can_expense')::boolean, can_expense),
    can_cancel_invoice = coalesce((p_flags->>'can_cancel_invoice')::boolean, can_cancel_invoice),
    can_inventory_ops = coalesce((p_flags->>'can_inventory_ops')::boolean, can_inventory_ops),
    can_override_14d_return = coalesce((p_flags->>'can_override_14d_return')::boolean, can_override_14d_return),
    can_return_set_part = coalesce((p_flags->>'can_return_set_part')::boolean, can_return_set_part),
    can_transfer_cashbox = coalesce((p_flags->>'can_transfer_cashbox')::boolean, can_transfer_cashbox),
    can_payout = coalesce((p_flags->>'can_payout')::boolean, can_payout),
    can_mark_transport_done = coalesce((p_flags->>'can_mark_transport_done')::boolean, can_mark_transport_done),
    can_sell_above_stock = coalesce((p_flags->>'can_sell_above_stock')::boolean, can_sell_above_stock),
    updated_at = now(),
    sync_seq = v_seq
  where id = p_employee_id;

  return jsonb_build_object('status', 'committed', 'employee_id', p_employee_id,
    'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_user_profile(
  uuid, uuid, uuid, text, boolean, jsonb, uuid, timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_user_profile(
  uuid, uuid, uuid, text, boolean, jsonb, uuid, timestamptz, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Invoice settings (Owner only).
-- ---------------------------------------------------------------------------
alter table public.invoice_settings add column if not exists header_text text;
alter table public.invoice_settings add column if not exists footer_text text;

create or replace function public.rpc_sync_invoice_settings(
  p_id uuid,
  p_branch_id uuid,
  p_store_name text,
  p_header_text text,
  p_footer_text text,
  p_paper_size text,
  p_show_previous_balance boolean,
  p_show_overdue_installments boolean,
  p_updated_at timestamptz,
  p_sync_protocol_version int
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_seq bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  if p_paper_size not in ('a4', 'a5', 'thermal80', 'thermal58') then
    raise exception 'Unsupported paper size';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.invoice_settings (
    id, branch_id, paper_size, store_name, header_text, footer_text,
    show_previous_balance, show_overdue_installments, updated_at, sync_seq
  ) values (
    p_id, p_branch_id, p_paper_size, p_store_name, p_header_text, p_footer_text,
    coalesce(p_show_previous_balance, true),
    coalesce(p_show_overdue_installments, true),
    coalesce(p_updated_at, now()), v_seq
  )
  on conflict (id) do update set
    branch_id = excluded.branch_id,
    paper_size = excluded.paper_size,
    store_name = excluded.store_name,
    header_text = excluded.header_text,
    footer_text = excluded.footer_text,
    show_previous_balance = excluded.show_previous_balance,
    show_overdue_installments = excluded.show_overdue_installments,
    updated_at = excluded.updated_at,
    sync_seq = excluded.sync_seq;

  return jsonb_build_object('status', 'committed', 'id', p_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_invoice_settings(
  uuid, uuid, text, text, text, text, boolean, boolean, timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_invoice_settings(
  uuid, uuid, text, text, text, text, boolean, boolean, timestamptz, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Expense categories (Owner only).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_expense_category(
  p_action text,
  p_id uuid,
  p_name text,
  p_is_confidential_to_owner boolean,
  p_is_active boolean,
  p_updated_at timestamptz,
  p_sync_protocol_version int
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_seq bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;

  v_seq := nextval('public.sync_seq');
  if p_action = 'toggle' then
    update public.expense_categories set
      is_active = coalesce(p_is_active, is_active),
      updated_at = coalesce(p_updated_at, now()),
      sync_seq = v_seq
    where id = p_id;
    if not found then raise exception 'Expense category not found'; end if;
  else
    insert into public.expense_categories (
      id, name, is_confidential_to_owner, is_active, updated_at, sync_seq
    ) values (
      p_id, p_name, coalesce(p_is_confidential_to_owner, false),
      coalesce(p_is_active, true), coalesce(p_updated_at, now()), v_seq
    )
    on conflict (id) do update set
      name = excluded.name,
      is_confidential_to_owner = excluded.is_confidential_to_owner,
      is_active = excluded.is_active,
      updated_at = excluded.updated_at,
      sync_seq = excluded.sync_seq;
  end if;

  return jsonb_build_object('status', 'committed', 'id', p_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_expense_category(
  text, uuid, text, boolean, boolean, timestamptz, int
) from public, anon;
grant execute on function public.rpc_sync_expense_category(
  text, uuid, text, boolean, boolean, timestamptz, int
) to authenticated;

-- ---------------------------------------------------------------------------
-- Opening balances (Owner only).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_opening_balance(
  p_client_tx_uuid uuid,
  p_opening_balance_id uuid,
  p_entity_type text,
  p_entity_id uuid,
  p_branch_id uuid,
  p_direction text,
  p_amount_piasters bigint,
  p_effective_date timestamptz,
  p_created_by uuid,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_quantity numeric default null,
  p_quantity_thousandths bigint default null,
  p_unit_cost_piasters bigint default null,
  p_payment_method text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.opening_balances%rowtype;
  v_seq bigint;
  v_entry_id uuid;
  v_branch_id uuid;
  v_amount bigint := p_amount_piasters;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;

  select * into v_existing from public.opening_balances
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'opening_balance_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if p_direction not in ('debit', 'credit') then
    raise exception 'Invalid direction';
  end if;
  if v_amount is null or v_amount <= 0 then
    raise exception 'Opening amount must be positive';
  end if;
  if p_entity_type not in
     ('inventory', 'cashbox', 'customer', 'supplier', 'plumber') then
    raise exception 'Invalid opening balance entity type';
  end if;

  v_branch_id := p_branch_id;
  if v_branch_id is null then
    v_branch_id := v_profile.branch_id;
  end if;
  if v_branch_id is null then
    select b.id into v_branch_id from public.branches b order by b.code limit 1;
  end if;
  if v_branch_id is null then
    raise exception 'A branch is required';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.opening_balances (
    id, client_tx_uuid, entity_type, entity_id, branch_id, direction,
    amount_piasters, quantity, unit_cost_piasters, effective_date, status,
    created_by, created_at, sync_seq
  ) values (
    p_opening_balance_id, p_client_tx_uuid, p_entity_type, p_entity_id,
    v_branch_id, p_direction, v_amount,
    coalesce(p_quantity, p_quantity_thousandths / 1000.0),
    p_unit_cost_piasters, p_effective_date::date, 'posted', v_uid,
    coalesce(p_client_created_at, now()), v_seq
  );

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('opening_balance', p_opening_balance_id, v_branch_id,
    'رصيد افتتاحي', v_uid)
  returning id into v_entry_id;

  if p_entity_type = 'inventory' then
    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (v_branch_id, p_entity_id,
      coalesce(p_quantity, p_quantity_thousandths / 1000.0),
      coalesce(p_unit_cost_piasters, 0))
    on conflict (branch_id, product_id) do update set
      quantity = public.branch_stock.quantity + excluded.quantity,
      wac_piasters = case when public.branch_stock.quantity + excluded.quantity > 0
        then ((public.branch_stock.quantity * public.branch_stock.wac_piasters)
              + (excluded.quantity * excluded.wac_piasters))
             / (public.branch_stock.quantity + excluded.quantity)
        else excluded.wac_piasters end,
      updated_at = now();

    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (
      p_client_tx_uuid, v_branch_id, p_entity_id,
      coalesce(p_quantity, p_quantity_thousandths / 1000.0),
      'opening', p_opening_balance_id
    );
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1301', v_amount, 0),
           (v_entry_id, '3101', 0, v_amount);
  elsif p_entity_type = 'cashbox' then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id,
      case when coalesce(p_payment_method, 'cash') = 'cash' then '1101' else '1102' end,
      v_amount, 0),
      (v_entry_id, '3101', 0, v_amount);
  elsif p_entity_type = 'customer' then
    update public.customers
    set balance_piasters = balance_piasters
      + case when p_direction = 'debit' then v_amount else -v_amount end
    where id = p_entity_id;
    if p_direction = 'debit' then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '1201', v_amount, 0),
             (v_entry_id, '3101', 0, v_amount);
    else
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '3101', v_amount, 0),
             (v_entry_id, '1201', 0, v_amount);
    end if;
  elsif p_entity_type = 'supplier' then
    update public.suppliers
    set balance_piasters = balance_piasters
      + case when p_direction = 'credit' then v_amount else -v_amount end
    where id = p_entity_id;
    if p_direction = 'credit' then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '3101', v_amount, 0),
             (v_entry_id, '2101', 0, v_amount);
    else
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '2101', v_amount, 0),
             (v_entry_id, '3101', 0, v_amount);
    end if;
  else
    update public.plumbers set balance_piasters = coalesce(balance_piasters, 0) + v_amount
    where id = p_entity_id;
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '3101', v_amount, 0),
           (v_entry_id, '2202', 0, v_amount);
  end if;

  return jsonb_build_object('status', 'committed',
    'opening_balance_id', p_opening_balance_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_opening_balance(
  uuid, uuid, text, uuid, uuid, text, bigint, timestamptz, uuid, timestamptz, int,
  numeric, bigint, bigint, text
) from public, anon;
grant execute on function public.rpc_sync_opening_balance(
  uuid, uuid, text, uuid, uuid, text, bigint, timestamptz, uuid, timestamptz, int,
  numeric, bigint, bigint, text
) to authenticated;

-- ---------------------------------------------------------------------------
-- Installment plans.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_installments(
  p_client_tx_uuid uuid,
  p_invoice_id uuid,
  p_customer_id uuid,
  p_branch_id uuid,
  p_employee_id uuid,
  p_total_piasters bigint,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_item jsonb;
  v_sum bigint := 0;
  v_amount bigint;
  v_seq bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner' and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;

  if not exists (select 1 from public.sales_invoices i where i.id = p_invoice_id) then
    raise exception 'Invoice not found';
  end if;
  if exists (select 1 from public.installment_schedules s where s.invoice_id = p_invoice_id) then
    return jsonb_build_object('status', 'already_committed', 'invoice_id', p_invoice_id);
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Installment items are required';
  end if;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_amount := (v_item->>'amount_piasters')::bigint;
    if v_amount <= 0 then raise exception 'Installment amount must be positive'; end if;
    v_sum := v_sum + v_amount;
  end loop;
  if v_sum <> p_total_piasters then
    raise exception 'Installment amounts (%) do not match the total (%)', v_sum, p_total_piasters;
  end if;

  v_seq := nextval('public.sync_seq');
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    insert into public.installment_schedules (
      invoice_id, branch_id, customer_id, installment_no, due_date,
      amount_piasters, paid_piasters, status, sync_seq
    ) values (
      p_invoice_id, p_branch_id, p_customer_id,
      (v_item->>'installment_no')::int,
      (v_item->>'due_date')::timestamptz::date,
      (v_item->>'amount_piasters')::bigint, 0, 'pending', v_seq
    );
  end loop;

  return jsonb_build_object('status', 'committed', 'invoice_id', p_invoice_id,
    'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_installments(
  uuid, uuid, uuid, uuid, uuid, bigint, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_installments(
  uuid, uuid, uuid, uuid, uuid, bigint, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Purchase receipt: stock in + WAC, supplier payable, cash out, journal.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_purchase(
  p_client_tx_uuid uuid,
  p_purchase_id uuid,
  p_purchase_number text,
  p_branch_id uuid,
  p_supplier_id uuid,
  p_discount_piasters bigint,
  p_paid_piasters bigint,
  p_payment_method text,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.purchases%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_item jsonb;
  v_product_id uuid;
  v_qty numeric(14,3);
  v_cost bigint;
  v_net_line bigint;
  v_net_unit bigint;
  v_subtotal bigint := 0;
  v_discount bigint;
  v_total bigint;
  v_paid bigint;
  v_seq bigint;
  v_entry_id uuid;
  v_old_qty numeric(14,3);
  v_old_wac bigint;
  v_new_qty numeric(14,3);
  v_new_wac bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.purchases where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'purchase_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_purchase') then
      raise exception 'Permission denied: can_purchase';
    end if;
  end if;

  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Purchase needs at least one item';
  end if;
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::numeric(14,3);
    v_cost := (v_item->>'unit_cost_piasters')::bigint;
    if v_qty <= 0 or v_cost < 0 then
      raise exception 'Invalid purchase item';
    end if;
    v_subtotal := v_subtotal + round(v_qty * v_cost)::bigint;
  end loop;
  v_discount := least(greatest(coalesce(p_discount_piasters, 0), 0), v_subtotal);
  v_total := v_subtotal - v_discount;
  if v_total <= 0 then raise exception 'Purchase total must be positive'; end if;
  v_paid := least(greatest(coalesce(p_paid_piasters, 0), 0), v_total);
  if v_paid > 0 and p_payment_method is null then
    raise exception 'Payment method is required for a paid purchase';
  end if;
  if v_total - v_paid > 0 and p_supplier_id is null then
    raise exception 'Supplier is required for an unpaid balance';
  end if;

  if v_paid > 0 then
    select * into v_shift from public.cashbox_shifts
    where branch_id = p_branch_id and status = 'open'
    order by opened_at limit 1 for update;
    if not found then raise exception 'Open a shift first'; end if;
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.purchases (
    id, client_tx_uuid, purchase_number, branch_id, supplier_id, shift_id,
    employee_id, status, payment_method, subtotal_piasters, discount_piasters,
    total_piasters, paid_piasters, received_at, client_created_at, sync_seq
  ) values (
    p_purchase_id, p_client_tx_uuid, p_purchase_number, p_branch_id,
    p_supplier_id, case when v_paid > 0 then v_shift.id else null end,
    v_uid, 'received', p_payment_method, v_subtotal, v_discount, v_total,
    v_paid, coalesce(p_client_created_at, now()),
    coalesce(p_client_created_at, now()), v_seq
  );

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    v_cost := (v_item->>'unit_cost_piasters')::bigint;
    v_net_line := coalesce(
      nullif((v_item->>'net_line_total_piasters')::bigint, 0),
      round(v_qty * v_cost)::bigint
    );
    v_net_unit := round(v_net_line / v_qty)::bigint;

    insert into public.purchase_items (
      id, purchase_id, product_id, quantity, unit_cost_piasters,
      net_unit_cost_piasters, line_total_piasters, sync_seq
    ) values (
      coalesce((v_item->>'id')::uuid, gen_random_uuid()),
      p_purchase_id, v_product_id, v_qty, v_cost, v_net_unit, v_net_line, v_seq
    );

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;

    select quantity, wac_piasters into v_old_qty, v_old_wac
    from public.branch_stock
    where branch_id = p_branch_id and product_id = v_product_id
    for update;

    v_new_qty := v_old_qty + v_qty;
    v_new_wac := case when v_new_qty > 0
      then round((v_old_qty * v_old_wac + v_net_line) / v_new_qty)::bigint
      else 0 end;

    update public.branch_stock
    set quantity = v_new_qty, wac_piasters = v_new_wac, updated_at = now()
    where branch_id = p_branch_id and product_id = v_product_id;

    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_product_id, v_qty,
      'purchase_receipt', p_purchase_id);
  end loop;

  if v_paid > 0 then
    insert into public.cashbox_movements (
      client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
      direction, amount_piasters, source_type, source_id, created_at
    ) values (
      p_client_tx_uuid, p_branch_id, v_shift.id, v_uid, p_payment_method,
      'out', v_paid, 'purchase', p_purchase_id,
      coalesce(p_client_created_at, now())
    );
  end if;

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('purchase', p_purchase_id, p_branch_id, 'فاتورة مشتريات', v_uid)
  returning id into v_entry_id;

  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id, '1301', v_total, 0);
  if v_paid > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id,
      case when p_payment_method = 'cash' then '1101' else '1102' end,
      0, v_paid);
  end if;
  if v_total - v_paid > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2101', 0, v_total - v_paid);
  end if;

  return jsonb_build_object('status', 'committed', 'purchase_id', p_purchase_id,
    'total_piasters', v_total, 'paid_piasters', v_paid, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_purchase(
  uuid, uuid, text, uuid, uuid, bigint, bigint, text, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_purchase(
  uuid, uuid, text, uuid, uuid, bigint, bigint, text, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Customer collection: payment, allocations, cashbox, AR journal.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_payment(
  p_client_tx_uuid uuid,
  p_payment_id uuid,
  p_receipt_number text,
  p_customer_id uuid,
  p_branch_id uuid,
  p_amount_piasters bigint,
  p_payment_method text,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_allocations jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.sales_payments%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_customer public.customers%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_alloc jsonb;
  v_invoice_id uuid;
  v_amount bigint;
  v_allocated bigint := 0;
  v_excess bigint;
  v_applied bigint;
  v_balance bigint;
  v_seq bigint;
  v_entry_id uuid;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.sales_payments
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'payment_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;
  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Payment amount must be positive';
  end if;

  select * into v_customer from public.customers where id = p_customer_id;
  if not found then raise exception 'Customer not found'; end if;

  select * into v_shift from public.cashbox_shifts
  where branch_id = p_branch_id and status = 'open'
  order by opened_at limit 1 for update;
  if not found then raise exception 'Open a shift first'; end if;

  if jsonb_typeof(p_allocations) = 'array' then
    for v_alloc in select * from jsonb_array_elements(p_allocations)
    loop
      v_invoice_id := (v_alloc->>'invoice_id')::uuid;
      v_amount := (v_alloc->>'amount_piasters')::bigint;
      if v_amount <= 0 then raise exception 'Invalid allocation amount'; end if;
      select * into v_invoice from public.sales_invoices
      where id = v_invoice_id for update;
      if not found then raise exception 'Invoice not found'; end if;
      if v_invoice.customer_id is distinct from p_customer_id then
        raise exception 'Invoice belongs to another customer';
      end if;
      if v_amount > v_invoice.remaining_piasters then
        raise exception 'Allocation exceeds the invoice remaining';
      end if;
      v_allocated := v_allocated + v_amount;
    end loop;
  end if;
  if v_allocated > p_amount_piasters then
    raise exception 'Allocations exceed the payment amount';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.sales_payments (
    id, client_tx_uuid, receipt_number, customer_id, branch_id, shift_id,
    employee_id, payment_method, amount_piasters, direction, status,
    created_at, sync_seq
  ) values (
    p_payment_id, p_client_tx_uuid, p_receipt_number, p_customer_id, p_branch_id,
    v_shift.id, v_uid, p_payment_method, p_amount_piasters, 'inflow', 'posted',
    coalesce(p_client_created_at, now()), v_seq
  );

  if jsonb_typeof(p_allocations) = 'array' then
    for v_alloc in select * from jsonb_array_elements(p_allocations)
    loop
      v_invoice_id := (v_alloc->>'invoice_id')::uuid;
      v_amount := (v_alloc->>'amount_piasters')::bigint;
      insert into public.payment_allocations (
        payment_id, invoice_id, amount_piasters, sync_seq
      ) values (p_payment_id, v_invoice_id, v_amount, v_seq);
      update public.sales_invoices
      set remaining_piasters = remaining_piasters - v_amount,
          paid_piasters = paid_piasters + v_amount
      where id = v_invoice_id;
    end loop;
  end if;

  v_excess := p_amount_piasters - v_allocated;
  v_applied := greatest(0, least(v_customer.balance_piasters, p_amount_piasters));
  v_balance := v_customer.balance_piasters - v_applied - v_excess;
  update public.customers
  set balance_piasters = v_balance, last_activity_at = now(), sync_seq = v_seq
  where id = p_customer_id;

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
    direction, amount_piasters, source_type, source_id, created_at
  ) values (
    p_client_tx_uuid, p_branch_id, v_shift.id, v_uid, p_payment_method,
    'in', p_amount_piasters, 'customer_payment', p_payment_id,
    coalesce(p_client_created_at, now())
  );

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('customer_payment', p_payment_id, p_branch_id, 'تحصيل من عميل', v_uid)
  returning id into v_entry_id;
  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id,
    case when p_payment_method = 'cash' then '1101' else '1102' end,
    p_amount_piasters, 0),
    (v_entry_id, '1201', 0, p_amount_piasters);

  return jsonb_build_object('status', 'committed', 'payment_id', p_payment_id,
    'allocated_piasters', v_allocated, 'customer_balance', v_balance,
    'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_payment(
  uuid, uuid, text, uuid, uuid, bigint, text, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_payment(
  uuid, uuid, text, uuid, uuid, bigint, text, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Supplier payment: allocations oldest-first style, AP journal, cash out.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_supplier_payment(
  p_client_tx_uuid uuid,
  p_payment_id uuid,
  p_payment_number text,
  p_supplier_id uuid,
  p_branch_id uuid,
  p_amount_piasters bigint,
  p_payment_method text,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_allocations jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.supplier_payments%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_supplier public.suppliers%rowtype;
  v_purchase public.purchases%rowtype;
  v_alloc jsonb;
  v_purchase_id uuid;
  v_amount bigint;
  v_allocated bigint := 0;
  v_seq bigint;
  v_entry_id uuid;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.supplier_payments
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'payment_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_purchase') then
      raise exception 'Permission denied: can_purchase';
    end if;
  end if;
  if p_amount_piasters is null or p_amount_piasters <= 0 then
    raise exception 'Payment amount must be positive';
  end if;

  select * into v_supplier from public.suppliers where id = p_supplier_id;
  if not found then raise exception 'Supplier not found'; end if;

  select * into v_shift from public.cashbox_shifts
  where branch_id = p_branch_id and status = 'open'
  order by opened_at limit 1 for update;
  if not found then raise exception 'Open a shift first'; end if;

  if jsonb_typeof(p_allocations) = 'array' then
    for v_alloc in select * from jsonb_array_elements(p_allocations)
    loop
      v_purchase_id := (v_alloc->>'purchase_id')::uuid;
      v_amount := (v_alloc->>'amount_piasters')::bigint;
      if v_amount <= 0 then raise exception 'Invalid allocation amount'; end if;
      select * into v_purchase from public.purchases
      where id = v_purchase_id for update;
      if not found then raise exception 'Purchase not found'; end if;
      if v_purchase.supplier_id is distinct from p_supplier_id then
        raise exception 'Purchase belongs to another supplier';
      end if;
      if v_amount > v_purchase.total_piasters - v_purchase.paid_piasters then
        raise exception 'Allocation exceeds the purchase open amount';
      end if;
      v_allocated := v_allocated + v_amount;
    end loop;
  end if;
  if v_allocated > p_amount_piasters then
    raise exception 'Allocations exceed the payment amount';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.supplier_payments (
    id, client_tx_uuid, payment_number, supplier_id, branch_id, shift_id,
    employee_id, payment_method, amount_piasters, status, client_created_at,
    sync_seq
  ) values (
    p_payment_id, p_client_tx_uuid, p_payment_number, p_supplier_id, p_branch_id,
    v_shift.id, v_uid, p_payment_method, p_amount_piasters, 'posted',
    coalesce(p_client_created_at, now()), v_seq
  );

  if jsonb_typeof(p_allocations) = 'array' then
    for v_alloc in select * from jsonb_array_elements(p_allocations)
    loop
      v_purchase_id := (v_alloc->>'purchase_id')::uuid;
      v_amount := (v_alloc->>'amount_piasters')::bigint;
      insert into public.supplier_payment_allocations (
        payment_id, purchase_id, amount_piasters, sync_seq
      ) values (p_payment_id, v_purchase_id, v_amount, v_seq);
      update public.purchases
      set paid_piasters = paid_piasters + v_amount
      where id = v_purchase_id;
    end loop;
  end if;

  update public.suppliers
  set balance_piasters = balance_piasters - p_amount_piasters,
      last_activity_at = now(),
      sync_seq = v_seq
  where id = p_supplier_id;

  insert into public.cashbox_movements (
    client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
    direction, amount_piasters, source_type, source_id, created_at
  ) values (
    p_client_tx_uuid, p_branch_id, v_shift.id, v_uid, p_payment_method,
    'out', p_amount_piasters, 'supplier_payment', p_payment_id,
    coalesce(p_client_created_at, now())
  );

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('supplier_payment', p_payment_id, p_branch_id, 'دفعة لمورد', v_uid)
  returning id into v_entry_id;
  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id, '2101', p_amount_piasters, 0),
         (v_entry_id,
          case when p_payment_method = 'cash' then '1101' else '1102' end,
          0, p_amount_piasters);

  return jsonb_build_object('status', 'committed', 'payment_id', p_payment_id,
    'allocated_piasters', v_allocated, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_supplier_payment(
  uuid, uuid, text, uuid, uuid, bigint, text, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_supplier_payment(
  uuid, uuid, text, uuid, uuid, bigint, text, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Quotations (create / cancel).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_quotation(
  p_client_tx_uuid uuid,
  p_quotation_id uuid,
  p_branch_id uuid,
  p_sync_protocol_version int,
  p_quote_number text default null,
  p_customer_id uuid default null,
  p_walk_in_name text default null,
  p_walk_in_phone text default null,
  p_employee_id uuid default null,
  p_is_contractor_price boolean default null,
  p_discount_piasters bigint default 0,
  p_client_total_piasters bigint default null,
  p_validity_days int default 14,
  p_valid_until timestamptz default null,
  p_client_created_at timestamptz default null,
  p_items jsonb default null,
  p_action text default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.quotations%rowtype;
  v_item jsonb;
  v_subtotal bigint := 0;
  v_total bigint;
  v_discount bigint;
  v_seq bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;

  if p_action = 'cancel' then
    select * into v_existing from public.quotations where id = p_quotation_id;
    if not found then raise exception 'Quotation not found'; end if;
    if v_existing.status = 'cancelled' then
      return jsonb_build_object('status', 'already_committed',
        'quotation_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
    end if;
    v_seq := nextval('public.sync_seq');
    update public.quotations
    set status = 'cancelled', sync_seq = v_seq
    where id = p_quotation_id;
    return jsonb_build_object('status', 'committed', 'action', 'cancel',
      'quotation_id', p_quotation_id, 'sync_seq', v_seq);
  end if;

  select * into v_existing from public.quotations
  where client_tx_uuid = p_client_tx_uuid or id = p_quotation_id;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'quotation_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Quotation needs at least one item';
  end if;
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_subtotal := v_subtotal + greatest(0,
      round((v_item->>'quantity')::numeric * (v_item->>'unit_price_piasters')::bigint)::bigint
      - (v_item->>'discount_piasters')::bigint);
  end loop;
  v_discount := least(greatest(coalesce(p_discount_piasters, 0), 0), v_subtotal);
  v_total := v_subtotal - v_discount;
  if coalesce(p_validity_days, 0) < 1 then
    raise exception 'Validity must be at least one day';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.quotations (
    id, client_tx_uuid, quote_number, branch_id, customer_id, employee_id,
    status, total_piasters, created_at, validity_days, walk_in_name,
    walk_in_phone, is_contractor_price, discount_piasters, sync_seq
  ) values (
    p_quotation_id, p_client_tx_uuid, p_quote_number, p_branch_id, p_customer_id,
    v_uid, 'open', v_total, coalesce(p_client_created_at, now()),
    p_validity_days, p_walk_in_name, p_walk_in_phone,
    coalesce(p_is_contractor_price, false), v_discount, v_seq
  );

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    insert into public.quotation_items (
      quotation_id, product_id, quantity, unit_price_piasters,
      discount_piasters, line_total_piasters, sync_seq
    ) values (
      p_quotation_id, (v_item->>'product_id')::uuid,
      (v_item->>'quantity')::numeric,
      (v_item->>'unit_price_piasters')::bigint,
      (v_item->>'discount_piasters')::bigint,
      greatest(0,
        round((v_item->>'quantity')::numeric * (v_item->>'unit_price_piasters')::bigint)::bigint
        - (v_item->>'discount_piasters')::bigint),
      v_seq
    );
  end loop;

  return jsonb_build_object('status', 'committed', 'quotation_id', p_quotation_id,
    'total_piasters', v_total, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_quotation(
  uuid, uuid, uuid, int, text, uuid, text, text, uuid, boolean, bigint, bigint,
  int, timestamptz, timestamptz, jsonb, text
) from public, anon;
grant execute on function public.rpc_sync_quotation(
  uuid, uuid, uuid, int, text, uuid, text, text, uuid, boolean, bigint, bigint,
  int, timestamptz, timestamptz, jsonb, text
) to authenticated;

-- ---------------------------------------------------------------------------
-- Inventory counted adjustment.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_inventory_adjustment(
  p_client_tx_uuid uuid,
  p_adjustment_id uuid,
  p_doc_number text,
  p_branch_id uuid,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.inventory_adjustments%rowtype;
  v_item jsonb;
  v_product_id uuid;
  v_delta numeric(14,3);
  v_wac bigint;
  v_value bigint;
  v_seq bigint;
  v_entry_id uuid;
  v_lines int := 0;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.inventory_adjustments
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'adjustment_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_inventory_ops') then
      raise exception 'Permission denied: can_inventory_ops';
    end if;
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Adjustment needs at least one item';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.inventory_adjustments (
    id, client_tx_uuid, doc_number, branch_id, doc_type, status, created_by,
    client_created_at, sync_seq
  ) values (
    p_adjustment_id, p_client_tx_uuid, p_doc_number, p_branch_id, 'adjustment',
    'posted', v_uid, coalesce(p_client_created_at, now()), v_seq
  );

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('inventory_adjustment', p_adjustment_id, p_branch_id,
    'تسوية جرد مخزون', v_uid)
  returning id into v_entry_id;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_delta := (v_item->>'delta_qty')::numeric(14,3);
    if v_delta = 0 then
      raise exception 'Adjustment delta cannot be zero';
    end if;

    insert into public.inventory_adjustment_items (
      adjustment_id, product_id, expected_qty, counted_qty, delta_qty, reason
    ) values (
      p_adjustment_id, v_product_id,
      (v_item->>'expected_qty')::numeric,
      (v_item->>'counted_qty')::numeric,
      v_delta, v_item->>'reason'
    );

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;
    select wac_piasters into v_wac from public.branch_stock
    where branch_id = p_branch_id and product_id = v_product_id for update;

    update public.branch_stock
    set quantity = quantity + v_delta, updated_at = now()
    where branch_id = p_branch_id and product_id = v_product_id
      and quantity + v_delta >= 0;
    if not found then
      raise exception 'Adjustment would make stock negative';
    end if;

    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_product_id, v_delta,
      'adjustment', p_adjustment_id);

    v_value := round(abs(v_delta) * v_wac)::bigint;
    if v_value > 0 then
      if v_delta < 0 then
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '5201', v_value, 0),
               (v_entry_id, '1301', 0, v_value);
      else
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '1301', v_value, 0),
               (v_entry_id, '5201', 0, v_value);
      end if;
      v_lines := v_lines + 1;
    end if;
  end loop;

  if v_lines = 0 then
    delete from public.journal_entries where id = v_entry_id;
  end if;

  return jsonb_build_object('status', 'committed',
    'adjustment_id', p_adjustment_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_inventory_adjustment(
  uuid, uuid, text, uuid, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_inventory_adjustment(
  uuid, uuid, text, uuid, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Set assembly / disassembly.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_set_conversion(
  p_client_tx_uuid uuid,
  p_conversion_id uuid,
  p_conversion_number text,
  p_branch_id uuid,
  p_direction text,
  p_set_product_id uuid,
  p_quantity numeric,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.set_conversions%rowtype;
  v_item jsonb;
  v_product_id uuid;
  v_qty numeric(14,3);
  v_signed numeric(14,3);
  v_seq bigint;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;
  if p_direction not in ('assembly', 'disassembly') then
    raise exception 'Invalid conversion direction';
  end if;

  select * into v_existing from public.set_conversions
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'conversion_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Conversion needs items';
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.set_conversions (
    id, client_tx_uuid, conversion_number, branch_id, direction,
    set_product_id, quantity, employee_id, status, client_created_at, sync_seq
  ) values (
    p_conversion_id, p_client_tx_uuid, p_conversion_number, p_branch_id,
    p_direction, p_set_product_id, p_quantity, v_uid, 'posted',
    coalesce(p_client_created_at, now()), v_seq
  );

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    if v_qty <= 0 then raise exception 'Invalid conversion quantity'; end if;
    v_signed := case
      when v_item->>'role' = 'set' then
        case when p_direction = 'disassembly' then -v_qty else v_qty end
      else
        case when p_direction = 'disassembly' then v_qty else -v_qty end
    end;

    insert into public.set_conversion_items (
      conversion_id, product_id, role, quantity, sync_seq
    ) values (
      p_conversion_id, v_product_id,
      case when v_item->>'role' = 'set' then 'set' else 'component' end,
      abs(v_signed), v_seq
    );

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;
    update public.branch_stock
    set quantity = quantity + v_signed, updated_at = now()
    where branch_id = p_branch_id and product_id = v_product_id
      and quantity + v_signed >= 0;
    if not found then
      raise exception 'Conversion would make stock negative for %', v_product_id;
    end if;

    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_product_id, v_signed,
      case when p_direction = 'disassembly' then 'set_disassembly' else 'set_assembly' end,
      p_conversion_id);
  end loop;

  return jsonb_build_object('status', 'committed',
    'conversion_id', p_conversion_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_set_conversion(
  uuid, uuid, text, uuid, text, uuid, numeric, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_set_conversion(
  uuid, uuid, text, uuid, text, uuid, numeric, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Branch stock transfer (dispatch / receive) with 1302 in-transit journals.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_branch_transfer(
  p_action text,
  p_client_tx_uuid uuid,
  p_transfer_id uuid,
  p_sync_protocol_version int default 1,
  p_transfer_number text default null,
  p_from_branch_id uuid default null,
  p_to_branch_id uuid default null,
  p_created_by uuid default null,
  p_client_created_at timestamptz default null,
  p_received_by uuid default null,
  p_received_at timestamptz default null,
  p_items jsonb default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.branch_transfers%rowtype;
  v_transfer public.branch_transfers%rowtype;
  v_item jsonb;
  v_item_id uuid;
  v_product_id uuid;
  v_qty numeric(14,3);
  v_cost bigint;
  v_total_cost bigint := 0;
  v_seq bigint;
  v_entry_id uuid;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  if p_action = 'dispatch' then
    select * into v_existing from public.branch_transfers
    where client_tx_uuid = p_client_tx_uuid;
    if found then
      return jsonb_build_object('status', 'already_committed',
        'transfer_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
    end if;
    if v_profile.role <> 'owner' then
      if v_profile.branch_id is distinct from p_from_branch_id then
        raise exception 'Branch mismatch';
      end if;
      if not private.user_has_flag('can_inventory_ops') then
        raise exception 'Permission denied: can_inventory_ops';
      end if;
    end if;
    if p_from_branch_id = p_to_branch_id then
      raise exception 'Cannot transfer to the same branch';
    end if;
    if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
      raise exception 'Transfer needs items';
    end if;

    v_seq := nextval('public.sync_seq');
    insert into public.branch_transfers (
      id, client_tx_uuid, transfer_number, from_branch_id, to_branch_id,
      created_by, status, created_at, sync_seq
    ) values (
      p_transfer_id, p_client_tx_uuid, p_transfer_number, p_from_branch_id,
      p_to_branch_id, v_uid, 'in_transit',
      coalesce(p_client_created_at, now()), v_seq
    );

    for v_item in select * from jsonb_array_elements(p_items)
    loop
      v_item_id := coalesce((v_item->>'item_id')::uuid, gen_random_uuid());
      v_product_id := (v_item->>'product_id')::uuid;
      v_qty := (v_item->>'quantity')::numeric(14,3);
      if v_qty <= 0 then raise exception 'Invalid transfer quantity'; end if;
      v_cost := coalesce((v_item->>'unit_cost_piasters')::bigint, 0);

      insert into public.branch_transfer_items (
        id, transfer_id, product_id, quantity
      ) values (v_item_id, p_transfer_id, v_product_id, v_qty);
      if v_cost > 0 then
        insert into public.branch_transfer_item_costs (
          transfer_item_id, unit_cost_piasters, sync_seq
        ) values (v_item_id, v_cost, v_seq)
        on conflict (transfer_item_id) do update
        set unit_cost_piasters = excluded.unit_cost_piasters,
            sync_seq = excluded.sync_seq;
      end if;
      v_total_cost := v_total_cost + round(v_qty * v_cost)::bigint;

      update public.branch_stock
      set quantity = quantity - v_qty, updated_at = now()
      where branch_id = p_from_branch_id and product_id = v_product_id
        and quantity - v_qty >= 0;
      if not found then
        raise exception 'Insufficient stock in the source branch for %', v_product_id;
      end if;
      insert into public.stock_movements (
        client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
      ) values (p_client_tx_uuid, p_from_branch_id, v_product_id, -v_qty,
        'transfer_out', p_transfer_id);
    end loop;

    if v_total_cost > 0 then
      insert into public.journal_entries (
        reference_type, reference_id, branch_id, description, created_by
      ) values ('branch_transfer', p_transfer_id, p_from_branch_id,
        'صرف تحويل مخزون بين الفروع', v_uid)
      returning id into v_entry_id;
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '1302', v_total_cost, 0),
             (v_entry_id, '1301', 0, v_total_cost);
    end if;

    return jsonb_build_object('status', 'committed', 'action', 'dispatch',
      'transfer_id', p_transfer_id, 'total_cost_piasters', v_total_cost,
      'sync_seq', v_seq);
  end if;

  if p_action = 'receive' then
    select * into v_transfer from public.branch_transfers
    where id = p_transfer_id for update;
    if not found then raise exception 'Transfer not found'; end if;
    if v_transfer.status = 'received' then
      return jsonb_build_object('status', 'already_committed',
        'transfer_id', v_transfer.id, 'sync_seq', v_transfer.sync_seq);
    end if;
    if v_transfer.status <> 'in_transit' then
      raise exception 'Transfer is not in transit';
    end if;
    if v_transfer.to_branch_id is distinct from p_to_branch_id then
      raise exception 'Transfer is addressed to another branch';
    end if;
    if v_profile.role <> 'owner'
       and v_profile.branch_id is distinct from p_to_branch_id then
      raise exception 'Branch mismatch';
    end if;

    for v_item in
      select to_jsonb(i) from public.branch_transfer_items i
      where i.transfer_id = p_transfer_id
    loop
      v_item_id := (v_item->>'id')::uuid;
      v_product_id := (v_item->>'product_id')::uuid;
      v_qty := (v_item->>'quantity')::numeric(14,3);
      select coalesce(unit_cost_piasters, 0) into v_cost
      from public.branch_transfer_item_costs
      where transfer_item_id = v_item_id;
      v_total_cost := v_total_cost + round(v_qty * coalesce(v_cost, 0))::bigint;

      insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
      values (p_to_branch_id, v_product_id, 0, 0)
      on conflict (branch_id, product_id) do nothing;
      update public.branch_stock
      set quantity = quantity + v_qty, updated_at = now()
      where branch_id = p_to_branch_id and product_id = v_product_id;
      insert into public.stock_movements (
        client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
      ) values (p_client_tx_uuid, p_to_branch_id, v_product_id, v_qty,
        'transfer_in', p_transfer_id);
    end loop;

    v_seq := nextval('public.sync_seq');
    update public.branch_transfers
    set status = 'received', received_by = v_uid,
        received_at = coalesce(p_received_at, now()), sync_seq = v_seq
    where id = p_transfer_id;

    if v_total_cost > 0 then
      insert into public.journal_entries (
        reference_type, reference_id, branch_id, description, created_by
      ) values ('branch_transfer', p_transfer_id, p_to_branch_id,
        'استلام تحويل مخزون بين الفروع', v_uid)
      returning id into v_entry_id;
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '1301', v_total_cost, 0),
             (v_entry_id, '1302', 0, v_total_cost);
    end if;

    return jsonb_build_object('status', 'committed', 'action', 'receive',
      'transfer_id', p_transfer_id, 'total_cost_piasters', v_total_cost,
      'sync_seq', v_seq);
  end if;

  raise exception 'Invalid transfer action';
end $$;

revoke all on function public.rpc_sync_branch_transfer(
  text, uuid, uuid, int, text, uuid, uuid, uuid, timestamptz, uuid, timestamptz, jsonb
) from public, anon;
grant execute on function public.rpc_sync_branch_transfer(
  text, uuid, uuid, int, text, uuid, uuid, uuid, timestamptz, uuid, timestamptz, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Purchase return: stock out, WAC recalculation, AP or cash settlement.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_purchase_return(
  p_client_tx_uuid uuid,
  p_return_id uuid,
  p_return_number text,
  p_original_purchase_id uuid,
  p_branch_id uuid,
  p_supplier_id uuid,
  p_shift_id uuid,
  p_refund_cash boolean,
  p_reason text,
  p_client_created_at timestamptz,
  p_sync_protocol_version int,
  p_items jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.purchase_returns%rowtype;
  v_purchase public.purchases%rowtype;
  v_shift public.cashbox_shifts%rowtype;
  v_item jsonb;
  v_pitem public.purchase_items%rowtype;
  v_product_id uuid;
  v_qty numeric(14,3);
  v_cost bigint;
  v_line_total bigint;
  v_total bigint := 0;
  v_old_qty numeric(14,3);
  v_old_wac bigint;
  v_new_qty numeric(14,3);
  v_new_wac bigint;
  v_old_value bigint;
  v_raw_value bigint;
  v_inv_credited bigint;
  v_variance bigint;
  v_seq bigint;
  v_entry_id uuid;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.purchase_returns
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'return_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner' then
    if v_profile.branch_id is distinct from p_branch_id then
      raise exception 'Branch mismatch';
    end if;
    if not private.user_has_flag('can_purchase') then
      raise exception 'Permission denied: can_purchase';
    end if;
  end if;
  select * into v_purchase from public.purchases
  where id = p_original_purchase_id;
  if not found then raise exception 'Original purchase not found'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Purchase return needs items';
  end if;

  if p_refund_cash then
    if p_shift_id is not null then
      select * into v_shift from public.cashbox_shifts
      where id = p_shift_id for update;
    else
      select * into v_shift from public.cashbox_shifts
      where branch_id = p_branch_id and status = 'open'
      order by opened_at limit 1 for update;
    end if;
    if not found then raise exception 'Open a shift first'; end if;
    if v_shift.status <> 'open' then raise exception 'Cashbox shift is not open'; end if;
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.purchase_returns (
    id, client_tx_uuid, return_number, original_purchase_id, branch_id,
    supplier_id, shift_id, payment_method, reason, status, total_piasters,
    created_by, sync_seq
  ) values (
    p_return_id, p_client_tx_uuid, p_return_number, p_original_purchase_id,
    p_branch_id, p_supplier_id, case when p_refund_cash then v_shift.id else null end,
    case when p_refund_cash then 'cash' else null end, p_reason, 'posted', 0,
    v_uid, v_seq
  );

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('purchase_return', p_return_id, p_branch_id, 'مرتجع مشتريات', v_uid)
  returning id into v_entry_id;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select * into v_pitem from public.purchase_items
    where id = (v_item->>'purchase_item_id')::uuid
      and purchase_id = p_original_purchase_id
    for update;
    if not found then
      -- Fallback for server-generated purchase item ids (offline items keep
      -- their local ids in rpc_sync_purchase): match on product and quantity.
      select * into v_pitem from public.purchase_items
      where purchase_id = p_original_purchase_id
        and product_id = (v_item->>'product_id')::uuid
        and quantity = (v_item->>'quantity')::numeric(14,3)
      for update;
    end if;
    if not found then raise exception 'Purchase item not found'; end if;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    if v_qty <= 0 then raise exception 'Invalid return quantity'; end if;
    if v_pitem.returned_qty + v_qty > v_pitem.quantity then
      raise exception 'Return quantity exceeds the purchased quantity';
    end if;
    v_cost := coalesce(nullif((v_item->>'unit_cost_piasters')::bigint, 0),
      v_pitem.net_unit_cost_piasters);
    v_line_total := coalesce(nullif((v_item->>'line_total_piasters')::bigint, 0),
      round(v_qty * v_cost)::bigint);
    v_product_id := coalesce(v_pitem.product_id, (v_item->>'product_id')::uuid);

    update public.purchase_items
    set returned_qty = returned_qty + v_qty, sync_seq = v_seq
    where purchase_items.id = v_pitem.id;

    select quantity, wac_piasters into v_old_qty, v_old_wac
    from public.branch_stock
    where branch_id = p_branch_id and product_id = v_product_id
    for update;
    if not found then raise exception 'Branch stock row missing'; end if;
    if v_old_qty < v_qty then
      raise exception 'Return quantity exceeds the branch stock';
    end if;

    v_old_value := round(v_old_qty * v_old_wac)::bigint;
    v_new_qty := v_old_qty - v_qty;
    v_raw_value := v_old_value - v_line_total;
    if (v_new_qty <= 0 and v_raw_value <> 0) or v_raw_value < 0 then
      v_inv_credited := v_old_value;
      v_variance := v_line_total - v_old_value;
      v_new_wac := 0;
    else
      v_inv_credited := v_line_total;
      v_variance := 0;
      v_new_wac := case when v_new_qty > 0
        then round(v_raw_value / v_new_qty)::bigint else 0 end;
    end if;

    update public.branch_stock
    set quantity = v_new_qty, wac_piasters = v_new_wac, updated_at = now()
    where branch_id = p_branch_id and product_id = v_product_id;

    insert into public.purchase_return_items (
      return_id, original_purchase_item_id, product_id, quantity,
      unit_cost_piasters, line_total_piasters, sync_seq
    ) values (
      p_return_id, v_pitem.id, v_product_id, v_qty, v_cost, v_line_total, v_seq
    );

    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_product_id, -v_qty,
      'purchase_return', p_return_id);

    if v_inv_credited > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '1301', 0, v_inv_credited);
    end if;
    if v_variance > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '5102', 0, v_variance);
    elsif v_variance < 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '5102', -v_variance, 0);
    end if;

    v_total := v_total + v_line_total;
  end loop;

  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id,
    case when p_refund_cash then '1101' else '2101' end,
    v_total, 0);

  if p_refund_cash then
    insert into public.cashbox_movements (
      client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
      direction, amount_piasters, source_type, source_id, created_at
    ) values (
      p_client_tx_uuid, p_branch_id, v_shift.id, v_uid, 'cash',
      'in', v_total, 'purchase_return', p_return_id,
      coalesce(p_client_created_at, now())
    );
  elsif p_supplier_id is not null then
    update public.suppliers
    set balance_piasters = balance_piasters - v_total, last_activity_at = now()
    where id = p_supplier_id;
  end if;

  update public.purchase_returns
  set total_piasters = v_total
  where id = p_return_id;

  return jsonb_build_object('status', 'committed', 'return_id', p_return_id,
    'total_piasters', v_total, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_purchase_return(
  uuid, uuid, text, uuid, uuid, uuid, uuid, boolean, text, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_purchase_return(
  uuid, uuid, text, uuid, uuid, uuid, uuid, boolean, text, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Shared: the branch's open shift (opens a zero-cash one, like the client).
-- ---------------------------------------------------------------------------
create or replace function private.ensure_open_shift(
  p_branch_id uuid,
  p_employee_id uuid,
  p_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  select s.id into v_id from public.cashbox_shifts s
  where s.branch_id = p_branch_id and s.status = 'open'
  order by s.opened_at limit 1;
  if v_id is null then
    insert into public.cashbox_shifts (
      branch_id, opened_by, status, opening_cash_piasters, opened_at, sync_seq
    ) values (
      p_branch_id, p_employee_id, 'open', 0, coalesce(p_at, now()),
      nextval('public.sync_seq')
    ) returning id into v_id;
  end if;
  return v_id;
end $$;

revoke all on function private.ensure_open_shift(uuid, uuid, timestamptz) from public, anon;
grant execute on function private.ensure_open_shift(uuid, uuid, timestamptz) to authenticated;

-- ---------------------------------------------------------------------------
-- Sale (standard and deposit reservation).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_sale(
  p_client_tx_uuid uuid,
  p_invoice_number text,
  p_branch_id uuid,
  p_sync_protocol_version int default 1,
  p_customer_id uuid default null,
  p_sale_type text default null,
  p_discount_piasters bigint default 0,
  p_paid_piasters bigint default 0,
  p_customer_credit_applied_piasters bigint default 0,
  p_client_total_piasters bigint default null,
  p_client_created_at timestamptz default null,
  p_payment_method text default 'cash',
  p_services jsonb default null,
  p_items jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.sales_invoices%rowtype;
  v_customer public.customers%rowtype;
  v_shift_id uuid;
  v_invoice_id uuid := gen_random_uuid();
  v_entry_id uuid;
  v_seq bigint;
  v_item jsonb;
  v_product_id uuid;
  v_qty numeric(14,3);
  v_price bigint;
  v_line_total bigint;
  v_subtotal bigint := 0;
  v_discount bigint;
  v_goods bigint;
  v_plumber bigint := 0;
  v_delivery bigint := 0;
  v_plumber_id uuid;
  v_driver_id uuid;
  v_transport text := 'none';
  v_total bigint;
  v_cash bigint;
  v_gross_remaining bigint;
  v_credit bigint := 0;
  v_remaining bigint;
  v_cogs bigint := 0;
  v_old_qty numeric(14,3);
  v_wac bigint;
  v_sale_type text;
  v_at timestamptz;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.sales_invoices
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'invoice_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Sale needs items';
  end if;

  v_sale_type := coalesce(nullif(p_sale_type, ''), 'standard');
  if v_sale_type not in ('standard', 'deposit_reservation') then
    raise exception 'Invalid sale type';
  end if;
  v_at := coalesce(p_client_created_at, now());

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::numeric(14,3);
    v_price := (v_item->>'unit_price_piasters')::bigint;
    if v_qty <= 0 or v_price < 0 then raise exception 'Invalid sale item'; end if;
    v_subtotal := v_subtotal + round(v_qty * v_price)::bigint;
  end loop;
  v_discount := least(greatest(coalesce(p_discount_piasters, 0), 0), v_subtotal);
  v_goods := v_subtotal - v_discount;

  if p_services is not null then
    v_plumber := greatest(0, coalesce((p_services->>'plumber_commission_piasters')::bigint, 0));
    v_delivery := greatest(0, coalesce((p_services->>'delivery_fee_piasters')::bigint, 0));
    v_plumber_id := nullif(p_services->>'plumber_id', '')::uuid;
    v_driver_id := nullif(p_services->>'driver_id', '')::uuid;
    v_transport := coalesce(nullif(p_services->>'transport_status', ''), 'none');
  end if;
  v_total := v_goods + v_plumber + v_delivery;

  if p_payment_method = 'customer_credit' then
    v_cash := 0;
  else
    v_cash := least(greatest(coalesce(p_paid_piasters, 0), 0), v_total);
  end if;
  v_gross_remaining := v_total - v_cash;

  if p_customer_id is not null then
    select * into v_customer from public.customers
    where id = p_customer_id for update;
    if not found then raise exception 'Customer not found'; end if;
    v_credit := least(greatest(0, -v_customer.balance_piasters), v_gross_remaining);
  elsif v_gross_remaining > 0 then
    raise exception 'An unpaid sale requires a customer';
  end if;
  v_remaining := v_gross_remaining - v_credit;

  if v_cash > 0 then
    v_shift_id := private.ensure_open_shift(p_branch_id, v_uid, v_at);
  end if;

  v_seq := nextval('public.sync_seq');
  insert into public.sales_invoices (
    id, client_tx_uuid, invoice_number, branch_id, customer_id, employee_id,
    sale_type, status, subtotal_piasters, discount_piasters, total_piasters,
    paid_piasters, remaining_piasters, client_created_at, sync_seq
  ) values (
    v_invoice_id, p_client_tx_uuid, p_invoice_number, p_branch_id,
    p_customer_id, v_uid, v_sale_type, 'posted', v_subtotal, v_discount,
    v_total, v_cash + v_credit, v_remaining, v_at, v_seq
  );

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    v_price := (v_item->>'unit_price_piasters')::bigint;
    v_line_total := round(v_qty * v_price)::bigint;

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;
    select quantity, wac_piasters into v_old_qty, v_wac
    from public.branch_stock
    where branch_id = p_branch_id and product_id = v_product_id
    for update;

    if v_sale_type = 'standard' then
      if v_old_qty < v_qty then
        raise exception 'Insufficient stock for %', v_product_id;
      end if;
      update public.branch_stock
      set quantity = quantity - v_qty, updated_at = now()
      where branch_id = p_branch_id and product_id = v_product_id;
      insert into public.stock_movements (
        client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
      ) values (p_client_tx_uuid, p_branch_id, v_product_id, -v_qty,
        'sale', v_invoice_id);
    end if;
    v_cogs := v_cogs + round(v_qty * v_wac)::bigint;

    insert into public.sales_invoice_items (
      invoice_id, product_id, quantity, unit_price_piasters, line_total_piasters,
      cost_piasters_at_sale, sync_seq
    ) values (
      v_invoice_id, v_product_id, v_qty, v_price, v_line_total, v_wac, v_seq
    );
  end loop;

  if v_plumber > 0 then
    insert into public.sales_invoice_services (
      invoice_id, service_type, plumber_id, amount_piasters, commission_type,
      commission_fixed_piasters, sync_seq
    ) values (
      v_invoice_id, 'plumber', v_plumber_id, v_plumber, 'fixed', v_plumber, v_seq
    );
  end if;
  if v_delivery > 0 then
    insert into public.sales_invoice_services (
      invoice_id, service_type, driver_id, transport_status, amount_piasters,
      commission_type, sync_seq
    ) values (
      v_invoice_id, 'delivery', v_driver_id, v_transport, v_delivery,
      'none', v_seq
    );
  end if;

  if v_cash > 0 then
    insert into public.cashbox_movements (
      client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
      direction, amount_piasters, source_type, source_id, created_at
    ) values (
      p_client_tx_uuid, p_branch_id, v_shift_id, v_uid, p_payment_method,
      'in', v_cash, 'sale', v_invoice_id, v_at
    );
  end if;

  if p_customer_id is not null then
    update public.customers
    set balance_piasters = balance_piasters + v_gross_remaining,
        last_activity_at = now(), sync_seq = v_seq
    where id = p_customer_id;
  end if;

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('sale', v_invoice_id, p_branch_id, 'فاتورة مبيعات', v_uid)
  returning id into v_entry_id;

  if v_cash > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id,
      case when p_payment_method = 'cash' then '1101' else '1102' end,
      v_cash, 0);
  end if;
  if v_gross_remaining > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1201', v_gross_remaining, 0);
  end if;
  if v_sale_type = 'deposit_reservation' then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2201', 0, v_total);
  else
    if v_goods > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '4101', 0, v_goods);
    end if;
    if v_plumber > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '2202', 0, v_plumber);
    end if;
    if v_delivery > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id,
        case when v_transport = 'done' then '2203' else '2204' end, 0, v_delivery);
    end if;
    if v_cogs > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '5101', v_cogs, 0),
             (v_entry_id, '1301', 0, v_cogs);
    end if;
  end if;

  return jsonb_build_object('status', 'committed', 'invoice_id', v_invoice_id,
    'total_piasters', v_total, 'paid_piasters', v_cash + v_credit,
    'remaining_piasters', v_remaining, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_sale(
  uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz,
  text, jsonb, jsonb
) from public, anon;
grant execute on function public.rpc_sync_sale(
  uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz,
  text, jsonb, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Sales return: stock back, cash refund or AR reduction, mirror journal.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_sale_return(
  p_client_tx_uuid uuid,
  p_return_number text,
  p_original_invoice_id uuid,
  p_branch_id uuid,
  p_refund_payment_method text default 'cash',
  p_reason text default null,
  p_client_created_at timestamptz default null,
  p_sync_protocol_version int default 1,
  p_items jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.sales_returns%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_item jsonb;
  v_original public.sales_invoice_items%rowtype;
  v_qty numeric(14,3);
  v_total bigint := 0;
  v_cost bigint := 0;
  v_refund bigint;
  v_debt bigint;
  v_refund_account text;
  v_shift_id uuid;
  v_return_id uuid := gen_random_uuid();
  v_entry_id uuid;
  v_seq bigint;
  v_at timestamptz;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  select * into v_existing from public.sales_returns
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'return_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;

  select * into v_invoice from public.sales_invoices
  where id = p_original_invoice_id for update;
  if not found then raise exception 'Original invoice not found'; end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Return needs items';
  end if;

  v_at := coalesce(p_client_created_at, now());
  v_refund_account := case
    when p_refund_payment_method = 'cash' then '1101'
    when p_refund_payment_method in ('bank_transfer', 'instapay', 'mobile_wallet', 'card') then '1102'
    else null end;
  if v_refund_account is not null then
    v_shift_id := private.ensure_open_shift(p_branch_id, v_uid, v_at);
  end if;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select * into v_original from public.sales_invoice_items
    where id = (v_item->>'original_item_id')::uuid
      and invoice_id = p_original_invoice_id
    for update;
    if not found then raise exception 'Original invoice item not found'; end if;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    if v_qty <= 0 then raise exception 'Invalid return quantity'; end if;
    if v_original.returned_qty + v_qty > v_original.quantity then
      raise exception 'Return quantity exceeds the sold quantity';
    end if;

    update public.sales_invoice_items
    set returned_qty = returned_qty + v_qty
    where sales_invoice_items.id = v_original.id;

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_original.product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;
    update public.branch_stock
    set quantity = quantity + v_qty, updated_at = now()
    where branch_id = p_branch_id and product_id = v_original.product_id;
    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_original.product_id, v_qty,
      'sale_return', v_return_id);

    v_total := v_total + round(v_qty * v_original.unit_price_piasters)::bigint;
    v_cost := v_cost + round(v_qty * v_original.cost_piasters_at_sale)::bigint;
  end loop;

  v_refund := case when v_refund_account is null then 0
    else least(v_total, greatest(0, v_invoice.paid_piasters)) end;
  v_debt := v_total - v_refund;
  v_seq := nextval('public.sync_seq');

  insert into public.sales_returns (
    id, client_tx_uuid, return_number, original_invoice_id,
    receiving_branch_id, shift_id, employee_id, reason, status,
    refund_payment_method, total_return_piasters, sync_seq
  ) values (
    v_return_id, p_client_tx_uuid, p_return_number, p_original_invoice_id,
    p_branch_id, v_shift_id, v_uid, coalesce(p_reason, 'return'), 'posted',
    coalesce(p_refund_payment_method, 'cash'), v_total, v_seq
  );

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select * into v_original from public.sales_invoice_items
    where id = (v_item->>'original_item_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    insert into public.sales_return_items (
      return_id, original_item_id, product_id, quantity, unit_refund_piasters,
      net_unit_refund_piasters, sync_seq
    ) values (
      v_return_id, v_original.id, v_original.product_id, v_qty,
      v_original.unit_price_piasters, v_original.unit_price_piasters, v_seq
    );
  end loop;

  update public.sales_invoices
  set remaining_piasters = greatest(0, remaining_piasters - v_debt),
      paid_piasters = greatest(0, paid_piasters - v_refund),
      sync_seq = v_seq
  where id = p_original_invoice_id;

  if v_invoice.customer_id is not null and v_debt > 0 then
    update public.customers
    set balance_piasters = balance_piasters - v_debt,
        last_activity_at = now(), sync_seq = v_seq
    where id = v_invoice.customer_id;
  end if;

  if v_refund > 0 and v_shift_id is not null then
    insert into public.cashbox_movements (
      client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
      direction, amount_piasters, source_type, source_id, created_at
    ) values (
      p_client_tx_uuid, p_branch_id, v_shift_id, v_uid,
      coalesce(p_refund_payment_method, 'cash'), 'out', v_refund,
      'sale_return', v_return_id, v_at
    );
  end if;

  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('sale_return', v_return_id, p_branch_id, 'مرتجع مبيعات', v_uid)
  returning id into v_entry_id;

  insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
  values (v_entry_id, '4102', v_total, 0);
  if v_refund > 0 and v_refund_account is not null then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, v_refund_account, 0, v_refund);
  end if;
  if v_debt > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1201', 0, v_debt);
  end if;
  if v_cost > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1301', v_cost, 0),
           (v_entry_id, '5101', 0, v_cost);
  end if;

  return jsonb_build_object('status', 'committed', 'return_id', v_return_id,
    'total_return_piasters', v_total, 'cash_refund_piasters', v_refund,
    'debt_reduced_piasters', v_debt, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_sale_return(
  uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb
) from public, anon;
grant execute on function public.rpc_sync_sale_return(
  uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb
) to authenticated;

-- ---------------------------------------------------------------------------
-- Deposit delivery: goods leave the store, deposit revenue is recognized.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_delivery(
  p_client_tx_uuid uuid,
  p_delivery_id uuid,
  p_invoice_id uuid,
  p_branch_id uuid,
  p_client_created_at timestamptz default null,
  p_items jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_existing public.deliveries%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_item jsonb;
  v_original public.sales_invoice_items%rowtype;
  v_qty numeric(14,3);
  v_revenue bigint := 0;
  v_cogs bigint := 0;
  v_deposit bigint;
  v_entry_id uuid;
  v_seq bigint;
  v_at timestamptz;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;

  select * into v_existing from public.deliveries
  where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object('status', 'already_committed',
      'delivery_id', v_existing.id, 'sync_seq', v_existing.sync_seq);
  end if;

  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;
  select * into v_invoice from public.sales_invoices
  where id = p_invoice_id for update;
  if not found then raise exception 'Invoice not found'; end if;
  if v_invoice.sale_type <> 'deposit_reservation' then
    raise exception 'Only deposit reservations are delivered manually';
  end if;
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Delivery needs items';
  end if;

  v_at := coalesce(p_client_created_at, now());
  v_seq := nextval('public.sync_seq');
  insert into public.deliveries (
    id, client_tx_uuid, invoice_id, branch_id, employee_id, status,
    delivery_date, sync_seq
  ) values (
    p_delivery_id, p_client_tx_uuid, p_invoice_id, p_branch_id, v_uid,
    'posted', v_at, v_seq
  );

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select * into v_original from public.sales_invoice_items
    where id = (v_item->>'invoice_item_id')::uuid
      and invoice_id = p_invoice_id
    for update;
    if not found then raise exception 'Invoice item not found'; end if;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    if v_qty <= 0 then raise exception 'Invalid delivery quantity'; end if;
    if v_original.delivered_qty + v_original.cancelled_qty + v_qty
       > v_original.quantity then
      raise exception 'Delivery quantity exceeds the ordered quantity';
    end if;

    update public.sales_invoice_items
    set delivered_qty = delivered_qty + v_qty
    where sales_invoice_items.id = v_original.id;

    update public.branch_stock
    set quantity = quantity - v_qty, updated_at = now()
    where branch_id = p_branch_id and product_id = v_original.product_id
      and quantity - v_qty >= 0;
    if not found then
      raise exception 'Insufficient stock for delivery of %', v_original.product_id;
    end if;
    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_original.product_id, -v_qty,
      'sale', p_delivery_id);

    insert into public.delivery_items (
      delivery_id, invoice_item_id, product_id, quantity, unit_price_piasters,
      sync_seq
    ) values (
      p_delivery_id, v_original.id, v_original.product_id, v_qty,
      v_original.unit_price_piasters, v_seq
    );

    v_revenue := v_revenue + round(v_qty * v_original.unit_price_piasters)::bigint;
    v_cogs := v_cogs + round(v_qty * v_original.cost_piasters_at_sale)::bigint;
  end loop;

  v_deposit := greatest(0, v_invoice.paid_piasters);
  insert into public.journal_entries (
    reference_type, reference_id, branch_id, description, created_by
  ) values ('delivery', p_delivery_id, p_branch_id, 'تسليم حجز', v_uid)
  returning id into v_entry_id;

  if v_deposit >= v_revenue then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2201', v_revenue, 0);
  else
    if v_deposit > 0 then
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '2201', v_deposit, 0);
    end if;
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1201', v_revenue - v_deposit, 0);
  end if;
  if v_revenue > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '4101', 0, v_revenue);
  end if;
  if v_cogs > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '5101', v_cogs, 0),
           (v_entry_id, '1301', 0, v_cogs);
  end if;

  return jsonb_build_object('status', 'committed', 'delivery_id', p_delivery_id,
    'recognized_revenue_piasters', v_revenue, 'cogs_piasters', v_cogs,
    'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_delivery(uuid, uuid, uuid, uuid, timestamptz, jsonb)
  from public, anon;
grant execute on function public.rpc_sync_delivery(uuid, uuid, uuid, uuid, timestamptz, jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Deposit cancellation: release the undelivered reservation and refund.
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_deposit_cancel(
  p_invoice_id uuid,
  p_branch_id uuid,
  p_reason text default null,
  p_refund_payment_method text default 'cash',
  p_client_created_at timestamptz default null,
  p_items jsonb default '[]'::jsonb
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_item jsonb;
  v_original public.sales_invoice_items%rowtype;
  v_qty numeric(14,3);
  v_refund bigint;
  v_account text;
  v_shift_id uuid;
  v_entry_id uuid;
  v_seq bigint;
  v_at timestamptz;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;

  select * into v_invoice from public.sales_invoices
  where id = p_invoice_id for update;
  if not found then raise exception 'Invoice not found'; end if;
  if v_invoice.sale_type <> 'deposit_reservation' then
    raise exception 'Only deposit reservations can be cancelled here';
  end if;
  if v_invoice.status = 'cancelled' then
    return jsonb_build_object('status', 'already_committed',
      'invoice_id', p_invoice_id);
  end if;
  if v_profile.role <> 'owner'
     and v_profile.branch_id is distinct from p_branch_id then
    raise exception 'Branch mismatch';
  end if;

  v_at := coalesce(p_client_created_at, now());
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    select * into v_original from public.sales_invoice_items
    where id = (v_item->>'invoice_item_id')::uuid
      and invoice_id = p_invoice_id
    for update;
    if not found then continue; end if;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    if v_qty <= 0 then raise exception 'Invalid cancel quantity'; end if;
    update public.sales_invoice_items
    set cancelled_qty = cancelled_qty + v_qty
    where sales_invoice_items.id = v_original.id
      and delivered_qty + cancelled_qty + v_qty <= quantity;
    if not found then raise exception 'Cancel quantity exceeds the reservation'; end if;
  end loop;

  v_refund := greatest(0, v_invoice.paid_piasters);
  v_account := case
    when p_refund_payment_method = 'cash' then '1101'
    when p_refund_payment_method in ('bank_transfer', 'instapay', 'mobile_wallet', 'card') then '1102'
    else null end;
  if v_refund > 0 and v_account is not null then
    v_shift_id := private.ensure_open_shift(p_branch_id, v_uid, v_at);
    insert into public.cashbox_movements (
      branch_id, shift_id, employee_id, payment_method, direction,
      amount_piasters, source_type, source_id, created_at
    ) values (
      p_branch_id, v_shift_id, v_uid, coalesce(p_refund_payment_method, 'cash'),
      'out', v_refund, 'deposit_cancel', p_invoice_id, v_at
    );
  end if;

  v_seq := nextval('public.sync_seq');
  update public.sales_invoices
  set status = 'cancelled', remaining_piasters = 0, sync_seq = v_seq
  where id = p_invoice_id;

  if v_refund > 0 and v_account is not null then
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('deposit_cancel', p_invoice_id, p_branch_id, 'إلغاء حجز', v_uid)
    returning id into v_entry_id;
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2201', v_refund, 0),
           (v_entry_id, v_account, 0, v_refund);
  end if;

  return jsonb_build_object('status', 'committed', 'invoice_id', p_invoice_id,
    'refund_piasters', v_refund, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_deposit_cancel(uuid, uuid, text, text, timestamptz, jsonb)
  from public, anon;
grant execute on function public.rpc_sync_deposit_cancel(uuid, uuid, text, text, timestamptz, jsonb)
  to authenticated;

-- ---------------------------------------------------------------------------
-- Generic document reversal (invoice cancel and treasury documents).
-- ---------------------------------------------------------------------------
create or replace function public.rpc_sync_document_reversal(
  p_client_tx_uuid uuid,
  p_branch_id uuid,
  p_sync_protocol_version int default 1,
  p_document_type text default null,
  p_original_document_id uuid default null,
  p_reversal_document_id uuid default null,
  p_reason text default null,
  p_client_created_at timestamptz default null,
  p_refund_payment_method text default null,
  p_original_invoice_id uuid default null,
  p_reversal_invoice_id uuid default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_invoice public.sales_invoices%rowtype;
  v_item public.sales_invoice_items%rowtype;
  v_movement public.cashbox_movements%rowtype;
  v_refund bigint;
  v_balance_reduced bigint;
  v_entry_id uuid;
  v_original_entry uuid;
  v_seq bigint;
  v_table text;
  v_status text;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;

  -- ---- Invoice reversal ---------------------------------------------------
  if p_original_invoice_id is not null then
    select * into v_invoice from public.sales_invoices
    where id = p_original_invoice_id for update;
    if not found then raise exception 'Invoice not found'; end if;
    if v_invoice.status = 'reversed' then
      return jsonb_build_object('status', 'already_committed',
        'invoice_id', v_invoice.id);
    end if;
    if v_profile.role <> 'owner'
       and v_profile.branch_id is distinct from v_invoice.branch_id then
      raise exception 'Branch mismatch';
    end if;

    v_refund := case when v_invoice.paid_piasters > 0 then v_invoice.paid_piasters else 0 end;
    v_balance_reduced := case
      when v_invoice.paid_piasters = 0 then v_invoice.remaining_piasters else 0 end;

    for v_movement in
      select * from public.cashbox_movements m
      where m.source_id = v_invoice.id and m.source_type = 'sale'
    loop
      insert into public.cashbox_movements (
        client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
        direction, amount_piasters, source_type, source_id, created_at
      ) values (
        p_client_tx_uuid, v_movement.branch_id, v_movement.shift_id, v_uid,
        v_movement.payment_method,
        case when v_movement.direction = 'in' then 'out' else 'in' end,
        v_movement.amount_piasters, 'invoice_cancel', p_reversal_invoice_id,
        coalesce(p_client_created_at, now())
      );
    end loop;

    update public.sales_invoices
    set status = 'reversed', remaining_piasters = 0
    where id = v_invoice.id;

    -- Goods come back into the branch exactly as the sale took them out.
    for v_item in
      select * from public.sales_invoice_items
      where invoice_id = v_invoice.id
    loop
      insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
      values (v_invoice.branch_id, v_item.product_id, 0, 0)
      on conflict (branch_id, product_id) do nothing;
      update public.branch_stock
      set quantity = quantity + v_item.quantity, updated_at = now()
      where branch_id = v_invoice.branch_id
        and product_id = v_item.product_id;
      insert into public.stock_movements (
        client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
      ) values (
        p_client_tx_uuid, v_invoice.branch_id, v_item.product_id,
        v_item.quantity, 'reversal',
        coalesce(p_reversal_invoice_id, v_invoice.id)
      );
    end loop;

    if v_invoice.customer_id is not null and v_balance_reduced > 0 then
      update public.customers
      set balance_piasters = balance_piasters - v_balance_reduced
      where id = v_invoice.customer_id;
    end if;

    -- Mirror the stored sale journal.
    select e.id into v_original_entry from public.journal_entries e
    where e.reference_id = v_invoice.id and e.reference_type = 'sale'
    order by e.created_at desc limit 1;
    if v_original_entry is not null then
      insert into public.journal_entries (
        reference_type, reference_id, branch_id, description, created_by
      ) values (
        'sale_reversal', coalesce(p_reversal_invoice_id, v_invoice.id),
        v_invoice.branch_id, 'عكس فاتورة مبيعات', v_uid
      ) returning id into v_entry_id;
      insert into public.journal_lines (
        entry_id, account_code, debit_piasters, credit_piasters
      )
      select v_entry_id, l.account_code, l.credit_piasters, l.debit_piasters
      from public.journal_lines l
      where l.entry_id = v_original_entry
        and (l.debit_piasters > 0 or l.credit_piasters > 0);
    end if;

    return jsonb_build_object('status', 'committed', 'invoice_id', v_invoice.id,
      'refund_piasters', v_refund, 'balance_reduced_piasters', v_balance_reduced);
  end if;

  -- ---- Treasury document reversal ----------------------------------------
  v_table := case p_document_type
    when 'expense' then 'expenses'
    when 'cashbox_transfer' then 'cashbox_transfers'
    when 'plumber_payout' then 'plumber_payouts'
    when 'driver_payout' then 'driver_payouts'
    when 'owner_withdrawal' then 'owner_withdrawals'
    when 'owner_reimbursement' then 'owner_reimbursements'
    else null end;
  if v_table is null or p_original_document_id is null then
    raise exception 'Unsupported document type for reversal';
  end if;
  if p_document_type like 'owner%' and v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  if p_document_type = 'expense'
     and v_profile.role <> 'owner' and not private.user_has_flag('can_expense') then
    raise exception 'Permission denied: can_expense';
  end if;
  if p_document_type = 'cashbox_transfer'
     and v_profile.role <> 'owner' and not private.user_has_flag('can_transfer_cashbox') then
    raise exception 'Permission denied: can_transfer_cashbox';
  end if;
  if p_document_type in ('plumber_payout', 'driver_payout')
     and v_profile.role <> 'owner' and not private.user_has_flag('can_payout') then
    raise exception 'Permission denied: can_payout';
  end if;

  execute format('select status from public.%I where id = $1 for update',
                 v_table) into v_status using p_original_document_id;
  if v_status is null then raise exception 'Document not found'; end if;
  if v_status <> 'posted' then
    return jsonb_build_object('status', 'already_committed',
      'document_id', p_original_document_id);
  end if;

  execute format('update public.%I set status = ''reversed'' where id = $1',
                 v_table) using p_original_document_id;

  for v_movement in
    select * from public.cashbox_movements m
    where m.source_id = p_original_document_id
  loop
    insert into public.cashbox_movements (
      client_tx_uuid, branch_id, shift_id, employee_id, payment_method,
      direction, amount_piasters, source_type, source_id, created_at
    ) values (
      p_client_tx_uuid, v_movement.branch_id, v_movement.shift_id, v_uid,
      v_movement.payment_method,
      case when v_movement.direction = 'in' then 'out' else 'in' end,
      v_movement.amount_piasters, v_movement.source_type || '_reversal',
      coalesce(p_reversal_document_id, p_original_document_id),
      coalesce(p_client_created_at, now())
    );
    if v_movement.payment_method = 'cash'
       and v_movement.source_type in ('owner_withdrawal', 'salary_expense', 'owner_reimbursement') then
      update public.cashbox_shifts
      set owner_cashout_total_piasters =
        greatest(0, owner_cashout_total_piasters - v_movement.amount_piasters)
      where id = v_movement.shift_id;
    end if;
  end loop;

  if p_document_type = 'plumber_payout' then
    update public.plumbers set balance_piasters =
      coalesce(balance_piasters, 0) + (
        select amount_piasters from public.plumber_payouts
        where id = p_original_document_id)
    where id = (select plumber_id from public.plumber_payouts
                where id = p_original_document_id);
  elsif p_document_type = 'driver_payout' then
    update public.drivers set balance_piasters =
      coalesce(balance_piasters, 0) + (
        select amount_piasters from public.driver_payouts
        where id = p_original_document_id)
    where id = (select driver_id from public.driver_payouts
                where id = p_original_document_id);
  end if;

  select e.id into v_original_entry from public.journal_entries e
  where e.reference_id = p_original_document_id
    and e.reference_type = p_document_type
  order by e.created_at desc limit 1;
  if v_original_entry is not null then
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    )
    select p_document_type || '_reversal',
           coalesce(p_reversal_document_id, p_original_document_id),
           e.branch_id, 'عكس ' || e.description, v_uid
    from public.journal_entries e where e.id = v_original_entry
    returning id into v_entry_id;
    insert into public.journal_lines (
      entry_id, account_code, debit_piasters, credit_piasters
    )
    select v_entry_id, l.account_code, l.credit_piasters, l.debit_piasters
    from public.journal_lines l
    where l.entry_id = v_original_entry
      and (l.debit_piasters > 0 or l.credit_piasters > 0);
  end if;

  v_seq := nextval('public.sync_seq');
  return jsonb_build_object('status', 'committed',
    'document_type', p_document_type,
    'document_id', p_original_document_id, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_sync_document_reversal(
  uuid, uuid, int, text, uuid, uuid, text, timestamptz, text, uuid, uuid
) from public, anon;
grant execute on function public.rpc_sync_document_reversal(
  uuid, uuid, int, text, uuid, uuid, text, timestamptz, text, uuid, uuid
) to authenticated;
