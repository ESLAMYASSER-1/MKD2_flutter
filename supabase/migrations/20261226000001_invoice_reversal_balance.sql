-- Invoice cancellation balance fix (on top of 20261222000001).
--
-- The reversal only reduced the customer balance for fully unpaid (credit)
-- sales. A sale paid partly in cash was marked reversed while the customer's
-- recorded balance kept the whole AR - so after the next pull the balance went
-- back up although cash had been handed back. It now reverses
-- (total - money received) like the desktop app, and refuses to cancel an
-- invoice that already has collections (their allocation would be lost).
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
    if exists (select 1 from public.payment_allocations pa
               where pa.invoice_id = v_invoice.id) then
      raise exception 'Invoice has collections; settle them first';
    end if;

    -- Cash handed back is the mirror of the sale's cash movements (below).
    -- What must leave the customer account is everything the sale charged it:
    -- total - money actually received, exactly like the desktop app.
    v_refund := 0;
    v_balance_reduced := 0;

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
      v_refund := v_refund + v_movement.amount_piasters;
    end loop;

    v_balance_reduced := case
      when v_invoice.customer_id is not null
        then greatest(0, v_invoice.total_piasters - v_refund)
      else 0 end;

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