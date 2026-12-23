-- Services must reach the plumber/driver accounts.
--
-- The sale journal credited 2202/2203-2204 and the customer was charged, but
-- the party balances used by payouts and the directory were never touched, so
-- a commission existed only in the journal. The sale now credits them and the
-- invoice reversal takes them back.
--
-- Replaces rpc_sync_sale (20261225) and rpc_sync_document_reversal (20261226)
-- with the same signatures, so privileges are preserved.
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
  p_items jsonb default '[]'::jsonb,
  p_invoice_id uuid default null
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
  v_invoice_id uuid := coalesce(p_invoice_id, gen_random_uuid());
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
      -- Approved rule (spec §4): a sale that already happened is always
      -- accepted, even when this makes stock negative. The shortage is
      -- visible as negative stock and alerts the Owner; it is never a reason
      -- to reject an offline sale forever.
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

  -- The plumber commission and the delivery fee are debts of the store to
  -- those parties (2202/2203-2204): mirror them into the party accounts so
  -- payouts and the party directory stay consistent.
  if v_plumber > 0 and v_plumber_id is not null then
    update public.plumbers
    set balance_piasters = balance_piasters + v_plumber
    where id = v_plumber_id;
  end if;
  if v_delivery > 0 and v_driver_id is not null then
    update public.drivers
    set balance_piasters = coalesce(balance_piasters, 0) + v_delivery
    where id = v_driver_id;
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

    -- Take back the plumber/driver payables the sale created.
    update public.plumbers p
    set balance_piasters = p.balance_piasters - s.total
    from (
      select plumber_id, sum(amount_piasters) as total
      from public.sales_invoice_services
      where invoice_id = v_invoice.id and service_type = 'plumber'
        and plumber_id is not null
      group by plumber_id
    ) s
    where p.id = s.plumber_id;
    update public.drivers d
    set balance_piasters = coalesce(d.balance_piasters, 0) - s.total
    from (
      select driver_id, sum(amount_piasters) as total
      from public.sales_invoice_services
      where invoice_id = v_invoice.id and service_type = 'delivery'
        and driver_id is not null
      group by driver_id
    ) s
    where d.id = s.driver_id;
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