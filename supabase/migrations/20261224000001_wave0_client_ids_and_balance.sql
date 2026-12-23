-- Wave 0 fixes (on top of 20261222000001_phase5_treasury_sync.sql):
--
-- 1) rpc_sync_sale kept generating its own invoice id. Follow-up documents
--    (sales return, delivery, deposit cancel, invoice reversal) are queued with
--    the *local* invoice id, so the server could never find the invoice and
--    rejected them permanently. The RPC now accepts the client id (defaulting
--    to a generated one for old clients) and the app sends it.
-- 2) rpc_sync_payment subtracted both the applied and the unallocated part of a
--    payment from the customer balance (100 owed, 150 paid with no allocation
--    stored -150 instead of -50).

drop function if exists public.rpc_sync_sale(
  uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz,
  text, jsonb, jsonb);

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
  text, jsonb, jsonb, uuid) from public, anon;
grant execute on function public.rpc_sync_sale(
  uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz,
  text, jsonb, jsonb, uuid) to authenticated;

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
  v_balance := v_customer.balance_piasters - p_amount_piasters;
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
  uuid, uuid, text, uuid, uuid, bigint, text, timestamptz, int, jsonb) from public, anon;
grant execute on function public.rpc_sync_payment(
  uuid, uuid, text, uuid, uuid, bigint, text, timestamptz, int, jsonb) to authenticated;