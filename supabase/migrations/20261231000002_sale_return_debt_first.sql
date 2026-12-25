-- Follow-up migration so remote environments that already applied
-- 20261231000001 receive the debt-first rpc_sync_sale_return fix.
create or replace function public.rpc_sync_sale_return(
  p_client_tx_uuid uuid,
  p_return_number text,
  p_original_invoice_id uuid,
  p_branch_id uuid,
  p_refund_payment_method text default 'cash',
  p_reason text default null,
  p_client_created_at timestamptz default null,
  p_sync_protocol_version int default 1,
  p_items jsonb default '[]'::jsonb,
  p_return_id uuid default null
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
  v_line_net bigint;
  v_prev_returned_value bigint;
  v_item_refund bigint;
  v_unit_refund bigint;
  v_total bigint := 0;
  v_cost bigint := 0;
  v_refund bigint := 0;
  v_debt bigint := 0;
  v_return_id uuid := coalesce(p_return_id, gen_random_uuid());
  v_shift_id uuid;
  v_entry_id uuid;
  v_seq bigint;
  v_row_stock_seq bigint;
  v_stock_seq bigint := 0;
  v_refund_account text;
  v_item_ids uuid[] := '{}';
  v_product_ids uuid[] := '{}';
  v_quantities numeric(14,3)[] := '{}';
  v_unit_refunds bigint[] := '{}';
  v_idx int;
  v_at timestamptz;
begin
  perform private.acquire_sync_lock();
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
  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Return needs items';
  end if;

  select * into v_invoice from public.sales_invoices
  where id = p_original_invoice_id for update;
  if not found then raise exception 'Original invoice not found'; end if;
  if v_invoice.status in ('reversed', 'cancelled') then
    raise exception 'Cannot return against a % invoice', v_invoice.status;
  end if;

  v_at := coalesce(p_client_created_at, now());
  if not coalesce(v_profile.can_override_14d_return, false)
     and v_profile.role <> 'owner'
     and v_at > v_invoice.client_created_at + interval '14 days' then
    raise exception 'Return exceeds 14 days without can_override_14d_return permission';
  end if;

  v_refund_account := case
    when p_refund_payment_method = 'cash' then '1101'
    when p_refund_payment_method in ('bank_transfer', 'instapay', 'mobile_wallet', 'card') then '1102'
    else null end;
  if v_refund_account is not null then
    v_shift_id := private.ensure_open_shift(p_branch_id, v_uid, v_at);
  end if;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::numeric(14,3);
    if v_qty <= 0 then raise exception 'Invalid return quantity'; end if;

    select * into v_original from public.sales_invoice_items
    where id = (v_item->>'original_item_id')::uuid
      and invoice_id = p_original_invoice_id
    for update;
    if not found and (v_item->>'product_id') is not null then
      select * into v_original from public.sales_invoice_items
      where invoice_id = p_original_invoice_id
        and product_id = (v_item->>'product_id')::uuid
        and (quantity - returned_qty) >= v_qty
      order by abs(quantity - v_qty) asc, id asc
      limit 1
      for update;
    end if;
    if not found then raise exception 'Original invoice item not found'; end if;
    if v_original.returned_qty + v_qty > v_original.quantity then
      raise exception 'Return quantity exceeds the sold quantity';
    end if;

    v_line_net := greatest(
      0,
      v_original.line_total_piasters - coalesce(
        nullif(v_original.allocated_invoice_discount_piasters, 0),
        case when v_invoice.subtotal_piasters > 0 and v_invoice.discount_piasters > 0
             then round(v_original.line_total_piasters::numeric * v_invoice.discount_piasters / v_invoice.subtotal_piasters)::bigint
             else 0 end
      )
    );
    if v_original.returned_qty + v_qty = v_original.quantity then
      v_prev_returned_value := round(v_original.returned_qty * v_line_net::numeric / nullif(v_original.quantity, 0))::bigint;
      v_item_refund := greatest(0, v_line_net - v_prev_returned_value);
    else
      v_item_refund := round(v_qty * v_line_net::numeric / nullif(v_original.quantity, 0))::bigint;
    end if;
    v_unit_refund := case when v_qty > 0 then round(v_item_refund::numeric / v_qty)::bigint else 0 end;

    update public.sales_invoice_items
    set returned_qty = returned_qty + v_qty
    where sales_invoice_items.id = v_original.id;

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_original.product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;
    update public.branch_stock
    set quantity = quantity + v_qty, updated_at = now()
    where branch_id = p_branch_id and product_id = v_original.product_id
    returning sync_seq into v_row_stock_seq;
    v_stock_seq := greatest(v_stock_seq, coalesce(v_row_stock_seq, 0));
    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (p_client_tx_uuid, p_branch_id, v_original.product_id, v_qty,
      'sale_return', v_return_id);

    v_total := v_total + v_item_refund;
    v_cost := v_cost
      + round(v_qty * coalesce(v_original.cost_piasters_at_sale, 0))::bigint;

    v_item_ids := array_append(v_item_ids, v_original.id);
    v_product_ids := array_append(v_product_ids, v_original.product_id);
    v_quantities := array_append(v_quantities, v_qty);
    v_unit_refunds := array_append(v_unit_refunds, v_unit_refund);
  end loop;

  v_debt := least(v_total, greatest(0, v_invoice.remaining_piasters));
  v_refund := case when v_refund_account is null then 0
    else least(v_total - v_debt, greatest(0, v_invoice.paid_piasters)) end;
  if v_refund_account is null then
    v_debt := v_total;
  end if;

  insert into public.sales_returns (
    id, client_tx_uuid, return_number, original_invoice_id,
    receiving_branch_id, shift_id, employee_id, reason, status,
    refund_payment_method, total_return_piasters,
    debt_reduced_piasters, cash_refund_piasters,
    client_created_at, server_created_at
  ) values (
    v_return_id, p_client_tx_uuid, p_return_number, p_original_invoice_id,
    p_branch_id, v_shift_id, v_uid, coalesce(p_reason, 'return'), 'posted',
    coalesce(p_refund_payment_method, 'cash'), v_total,
    v_debt, v_refund,
    v_at, now()
  )
  returning sync_seq into v_seq;

  for v_idx in 1 .. coalesce(array_length(v_item_ids, 1), 0)
  loop
    insert into public.sales_return_items (
      return_id, original_item_id, product_id, quantity, unit_refund_piasters,
      net_unit_refund_piasters
    ) values (
      v_return_id, v_item_ids[v_idx], v_product_ids[v_idx],
      v_quantities[v_idx], v_unit_refunds[v_idx], v_unit_refunds[v_idx]
    );
  end loop;

  update public.sales_invoices
  set remaining_piasters = greatest(0, remaining_piasters - v_debt),
      paid_piasters = greatest(0, paid_piasters - v_refund)
  where id = p_original_invoice_id;

  if v_invoice.customer_id is not null and v_debt > 0 then
    update public.customers
    set balance_piasters = balance_piasters - v_debt,
        last_activity_at = now()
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

  if not v_profile.is_active then
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'deactivated_user_op', p_branch_id, v_uid,
      jsonb_build_object('return_id', v_return_id, 'original_invoice_id', p_original_invoice_id)
    );
  end if;

  return jsonb_build_object('status', 'committed', 'return_id', v_return_id,
    'total_return_piasters', v_total, 'cash_refund_piasters', v_refund,
    'debt_reduced_piasters', v_debt,
    'stock_sync_seq', nullif(v_stock_seq, 0),
    'sync_seq', currval('public.sync_seq'));
end $$;

revoke all on function public.rpc_sync_sale_return(uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb, uuid) from public;
grant execute on function public.rpc_sync_sale_return(uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb, uuid) to authenticated;
