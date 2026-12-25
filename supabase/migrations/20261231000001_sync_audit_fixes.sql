-- =============================================================================
-- Sync Audit & Repair Migration (2026-12-31)
-- Fixes:
--   1. Idempotent GRANT SELECT fixes + owner-only cost table/column isolation
--      (sales_invoice_item_costs + revoke wac_piasters & cost_piasters_at_sale).
--   2. Complete RLS coverage across owner-only, branch-scoped & operational tables.
--   3. sync_seq + unique index + BEFORE INSERT/UPDATE touch_sync_seq triggers on
--      all remaining operational/pullable tables.
--   4. Commit-ordered advisory lock (private.acquire_sync_lock) across touch_sync_seq
--      and write RPCs to eliminate concurrent sync_seq gaps during pulls.
--   5. Hardened RPCs returning post-trigger sync_seq (including already_committed):
--      - rpc_sync_sale (deactivated user flag, locked period flag, quotation
--        double-conversion conflict, reserved_qty on deposit_reservation, line discount)
--      - rpc_sync_delivery (releases branch_stock.reserved_qty)
--      - rpc_sync_deposit_cancel (p_client_tx_uuid idempotency, partial delivery
--        refund cap = max(0, paid - delivered_value), releases reserved_qty)
--      - rpc_sync_sale_return (p_return_id + invoice discount pro-rating)
--      - rpc_sync_document_reversal (returns positive sync_seq + updates reversal)
--      - rpc_sync_party (p_client_tx_uuid idempotent retry for opening balance)
--      - rpc_sync_shift_open_close (records PC2 opening cash movement on merge)
--      - rpc_sync_payment, rpc_sync_plumber_driver_payout, rpc_sync_installments
--      - rpc_sync_invoice_settings (adds a3, a6, letter)
--      - rpc_resolve_sync_conflict & rpc_daily_sync_audit
-- =============================================================================

-- Ensure expected columns exist on tables across both stub and full schemas.
alter table public.sales_invoices
  add column if not exists converted_from_quotation_id uuid,
  add column if not exists reversal_of uuid,
  add column if not exists is_time_unverified boolean not null default false,
  add column if not exists late_period_flagged boolean not null default false,
  add column if not exists requires_owner_review boolean not null default false,
  add column if not exists review_reason text;

alter table public.quotations
  add column if not exists converted_invoice_id uuid;

alter table public.sync_conflicts
  add column if not exists client_tx_uuid uuid,
  add column if not exists conflict_type text,
  add column if not exists branch_id uuid,
  add column if not exists actor_id uuid,
  add column if not exists payload jsonb not null default '{}'::jsonb,
  add column if not exists status text not null default 'pending',
  add column if not exists resolution_notes text,
  add column if not exists resolved_by uuid,
  add column if not exists resolved_at timestamptz;

alter table public.plumbers
  add column if not exists client_tx_uuid uuid;
alter table public.drivers
  add column if not exists client_tx_uuid uuid;
create unique index if not exists idx_plumbers_client_tx_uuid
  on public.plumbers (client_tx_uuid) where client_tx_uuid is not null;
create unique index if not exists idx_drivers_client_tx_uuid
  on public.drivers (client_tx_uuid) where client_tx_uuid is not null;

-- ===========================================================================
-- 1. Synchronization Advisory Lock & Conflict Helpers
-- ===========================================================================
create or replace function private.acquire_sync_lock()
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  -- Global commit-order lock shared by all sync write RPCs & touch_sync_seq().
  -- Always acquired at RPC entry BEFORE taking table row locks so deadlocks
  -- between sync_seq assignment and FOR UPDATE row locks cannot occur.
  perform pg_advisory_xact_lock(hashtext('mkd2_sync_commit_order'));
end $$;

create or replace function public.touch_sync_seq()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  perform pg_advisory_xact_lock(hashtext('mkd2_sync_commit_order'));
  new.sync_seq := nextval('public.sync_seq');
  return new;
end;
$$;

create or replace function private.record_sync_conflict(
  p_client_tx_uuid uuid,
  p_conflict_type text,
  p_branch_id uuid,
  p_actor_id uuid,
  p_payload jsonb default '{}'::jsonb
)
returns void
language plpgsql
security definer
set search_path = public
as $$
begin
  if p_client_tx_uuid is not null and exists (
    select 1 from public.sync_conflicts c
    where c.client_tx_uuid = p_client_tx_uuid
      and c.conflict_type = p_conflict_type
  ) then
    return;
  end if;
  insert into public.sync_conflicts (
    client_tx_uuid, conflict_type, branch_id, actor_id, payload, status, created_at
  ) values (
    p_client_tx_uuid, p_conflict_type, p_branch_id, p_actor_id,
    coalesce(p_payload, '{}'::jsonb), 'pending', now()
  );
end $$;

-- ===========================================================================
-- 2. Cost Isolation: sales_invoice_item_costs + branch_stock_costs triggers
-- ===========================================================================
create table if not exists public.sales_invoice_item_costs (
  item_id uuid primary key references public.sales_invoice_items(id) on delete cascade,
  unit_cost_piasters bigint not null default 0,
  line_cost_piasters bigint not null default 0,
  sync_seq bigint not null default nextval('public.sync_seq')
);

insert into public.sales_invoice_item_costs (item_id, unit_cost_piasters, line_cost_piasters)
select
  i.id,
  greatest(0, coalesce(i.cost_piasters_at_sale, 0)),
  greatest(0, round(i.quantity * coalesce(i.cost_piasters_at_sale, 0))::bigint)
from public.sales_invoice_items i
on conflict (item_id) do nothing;

insert into public.branch_stock_costs (branch_id, product_id, wac_piasters, updated_at)
select bs.branch_id, bs.product_id, greatest(0, coalesce(bs.wac_piasters, 0)), bs.updated_at
from public.branch_stock bs
on conflict (branch_id, product_id) do update
set wac_piasters = excluded.wac_piasters,
    updated_at = excluded.updated_at;

create or replace function private.mirror_branch_stock_cost()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.branch_stock_costs (branch_id, product_id, wac_piasters, updated_at)
  values (new.branch_id, new.product_id, greatest(0, coalesce(new.wac_piasters, 0)), coalesce(new.updated_at, now()))
  on conflict (branch_id, product_id) do update
  set wac_piasters = excluded.wac_piasters,
      updated_at = excluded.updated_at;
  return new;
end $$;

drop trigger if exists trg_branch_stock_mirror_cost on public.branch_stock;
create trigger trg_branch_stock_mirror_cost
  after insert or update of wac_piasters on public.branch_stock
  for each row execute function private.mirror_branch_stock_cost();

create or replace function private.mirror_sales_invoice_item_cost()
returns trigger
language plpgsql
security definer
set search_path = public
as $$
begin
  insert into public.sales_invoice_item_costs (item_id, unit_cost_piasters, line_cost_piasters)
  values (
    new.id,
    greatest(0, coalesce(new.cost_piasters_at_sale, 0)),
    greatest(0, round(new.quantity * coalesce(new.cost_piasters_at_sale, 0))::bigint)
  )
  on conflict (item_id) do update
  set unit_cost_piasters = excluded.unit_cost_piasters,
      line_cost_piasters = excluded.line_cost_piasters;
  return new;
end $$;

drop trigger if exists trg_sales_invoice_items_mirror_cost on public.sales_invoice_items;
create trigger trg_sales_invoice_items_mirror_cost
  after insert or update of cost_piasters_at_sale, quantity on public.sales_invoice_items
  for each row execute function private.mirror_sales_invoice_item_cost();

-- ===========================================================================
-- 3. Complete sync_seq Column, Unique Index, and Trigger Coverage
-- ===========================================================================
do $$
declare
  v_table text;
  v_tables text[] := array[
    'expenses', 'quotations', 'quotation_items', 'quotation_services',
    'branch_transfers', 'branch_transfer_items',
    'deliveries', 'delivery_items',
    'inventory_adjustments', 'inventory_adjustment_items',
    'set_conversions', 'set_conversion_items', 'set_conversion_item_costs',
    'cashbox_transfers', 'plumber_payouts', 'driver_payouts',
    'owner_reimbursements', 'owner_withdrawals',
    'stock_movements', 'stock_movement_costs', 'sync_conflicts',
    'accounts', 'accounting_periods', 'fiscal_year_closings',
    'app_config', 'workstation_counters', 'product_set_components',
    'product_costs', 'branch_stock_costs', 'sales_invoice_item_costs',
    'branch_transfer_item_costs', 'inventory_adjustment_item_costs',
    'sales_invoice_services', 'sales_invoice_adjustments',
    'sales_invoice_line_set_components', 'sales_invoice_line_set_component_costs'
  ];
begin
  foreach v_table in array v_tables loop
    if to_regclass(format('public.%I', v_table)) is null then
      continue;
    end if;

    execute format(
      'alter table public.%I add column if not exists sync_seq bigint',
      v_table
    );
    execute format(
      'update public.%I set sync_seq = nextval(''public.sync_seq'') where sync_seq is null',
      v_table
    );
    execute format(
      'alter table public.%I alter column sync_seq set default nextval(''public.sync_seq''), alter column sync_seq set not null',
      v_table
    );
    execute format(
      'create unique index if not exists %I on public.%I (sync_seq)',
      'idx_' || v_table || '_sync_seq',
      v_table
    );
    execute format(
      'drop trigger if exists %I on public.%I',
      'trg_' || v_table || '_sync_seq',
      v_table
    );
    execute format(
      'create trigger %I before insert or update on public.%I for each row execute function public.touch_sync_seq()',
      'trg_' || v_table || '_sync_seq',
      v_table
    );
  end loop;
end $$;

-- ===========================================================================
-- 4. Grants & Strict RLS Policies (Zero Employee Access to Cost/Owner Data)
-- ===========================================================================
do $$
declare
  v_table text;
  v_owner_tables text[] := array[
    'product_costs', 'branch_stock_costs', 'sales_invoice_item_costs',
    'stock_movement_costs', 'branch_transfer_item_costs',
    'inventory_adjustment_item_costs', 'set_conversion_item_costs',
    'sales_invoice_line_set_component_costs', 'price_history',
    'owner_withdrawals', 'owner_reimbursements', 'sync_conflicts',
    'fiscal_year_closings', 'audit_log'
  ];
  v_read_auth text[] := array[
    'accounts', 'accounting_periods', 'app_config', 'workstation_counters',
    'product_set_components', 'customers', 'suppliers', 'plumbers', 'drivers',
    'invoice_settings', 'archive_deletion_markers', 'archive_logs'
  ];
  v_branch_scoped text[] := array[
    'cashbox_shifts', 'cashbox_transfers', 'deliveries',
    'inventory_adjustments', 'set_conversions', 'quotations',
    'sales_payments', 'sales_returns', 'installment_schedules',
    'plumber_payouts', 'driver_payouts', 'stock_movements'
  ];
  v_purchase_branch text[] := array[
    'purchases', 'purchase_returns', 'supplier_payments'
  ];
begin
  -- Grant SELECT on all tables except column-restricted tables first.
  for v_table in
    select tablename from pg_tables where schemaname = 'public'
  loop
    if v_table not in ('branch_stock', 'sales_invoice_items') then
      execute format('grant select on public.%I to authenticated', v_table);
    end if;
    if v_table in ('drivers', 'sales_invoice_services') then
      execute format('grant select on public.%I to anon', v_table);
    else
      execute format('revoke all on public.%I from anon', v_table);
    end if;
  end loop;

  -- Column-level SELECT only (excludes wac_piasters & cost_piasters_at_sale).
  revoke all on public.branch_stock from anon;
  revoke select on public.branch_stock from authenticated;
  grant select (branch_id, product_id, quantity, updated_at, reserved_qty, sync_seq)
    on public.branch_stock to authenticated;

  revoke all on public.sales_invoice_items from anon;
  revoke select on public.sales_invoice_items from authenticated;
  grant select (
    id, invoice_id, product_id, quantity, unit_price_piasters, line_total_piasters,
    parent_set_product_id, allocated_set_price_piasters, source_branch_id,
    delivered_qty, cancelled_qty, returned_qty, manual_price_override,
    list_unit_price_piasters, discount_piasters, warranty_months,
    warranty_start_date, warranty_end_date, updated_at, sync_seq,
    discount_percent_basis_points, allocated_invoice_discount_piasters,
    effective_discount_percent_basis_points
  ) on public.sales_invoice_items to authenticated;

  -- Owner-only tables
  foreach v_table in array v_owner_tables loop
    if to_regclass(format('public.%I', v_table)) is null then continue; end if;
    execute format('alter table public.%I enable row level security', v_table);
    execute format('drop policy if exists %I on public.%I', v_table || '_owner_only', v_table);
    execute format(
      'create policy %I on public.%I for select to authenticated using (private.current_user_role() = ''owner'')',
      v_table || '_owner_only', v_table
    );
  end loop;

  -- Authenticated reference/master tables
  foreach v_table in array v_read_auth loop
    if to_regclass(format('public.%I', v_table)) is null then continue; end if;
    execute format('alter table public.%I enable row level security', v_table);
    execute format('drop policy if exists %I on public.%I', v_table || '_read_auth', v_table);
    execute format(
      'create policy %I on public.%I for select to authenticated using (true)',
      v_table || '_read_auth', v_table
    );
  end loop;

  -- Branch-scoped tables (Owner reads all branches; employee reads own branch)
  foreach v_table in array v_branch_scoped loop
    if to_regclass(format('public.%I', v_table)) is null then continue; end if;
    execute format('alter table public.%I enable row level security', v_table);
    if v_table = 'sales_returns' then
      execute format('drop policy if exists %I on public.%I', v_table || '_branch_scope', v_table);
      execute format(
        'create policy %I on public.%I for select to authenticated using (private.current_user_role() = ''owner'' or receiving_branch_id = private.current_user_branch())',
        v_table || '_branch_scope', v_table
      );
    else
      execute format('drop policy if exists %I on public.%I', v_table || '_branch_scope', v_table);
      execute format(
        'create policy %I on public.%I for select to authenticated using (private.current_user_role() = ''owner'' or branch_id = private.current_user_branch())',
        v_table || '_branch_scope', v_table
      );
    end if;
  end loop;

  -- Purchase / Supplier payment headers: Owner or can_purchase in matching branch
  foreach v_table in array v_purchase_branch loop
    if to_regclass(format('public.%I', v_table)) is null then continue; end if;
    execute format('alter table public.%I enable row level security', v_table);
    execute format('drop policy if exists %I on public.%I', v_table || '_purchase_scope', v_table);
    execute format(
      'create policy %I on public.%I for select to authenticated using (private.current_user_role() = ''owner'' or (private.user_has_flag(''can_purchase'') and branch_id = private.current_user_branch()))',
      v_table || '_purchase_scope', v_table
    );
  end loop;
end $$;

-- Expense categories & expenses (hide confidential owner expenses from employees)
alter table public.expense_categories enable row level security;
drop policy if exists expense_categories_read_scope on public.expense_categories;
create policy expense_categories_read_scope on public.expense_categories
  for select to authenticated
  using (private.current_user_role() = 'owner' or is_confidential_to_owner = false);

alter table public.expenses enable row level security;
drop policy if exists expenses_read_scope on public.expenses;
create policy expenses_read_scope on public.expenses
  for select to authenticated
  using (
    private.current_user_role() = 'owner'
    or (
      branch_id = private.current_user_branch()
      and exists (
        select 1 from public.expense_categories ec
        where ec.id = expenses.category_id and ec.is_confidential_to_owner = false
      )
    )
  );

-- Branch transfers (visible to owner, sender, or receiver branch)
alter table public.branch_transfers enable row level security;
drop policy if exists branch_transfers_branch_scope on public.branch_transfers;
create policy branch_transfers_branch_scope on public.branch_transfers
  for select to authenticated
  using (
    private.current_user_role() = 'owner'
    or from_branch_id = private.current_user_branch()
    or to_branch_id = private.current_user_branch()
  );

alter table public.branch_transfer_items enable row level security;
drop policy if exists branch_transfer_items_parent_scope on public.branch_transfer_items;
create policy branch_transfer_items_parent_scope on public.branch_transfer_items
  for select to authenticated
  using (
    exists (
      select 1 from public.branch_transfers bt
      where bt.id = branch_transfer_items.transfer_id
        and (
          private.current_user_role() = 'owner'
          or bt.from_branch_id = private.current_user_branch()
          or bt.to_branch_id = private.current_user_branch()
        )
    )
  );

-- Child line tables scoped through parent header
alter table public.quotation_items enable row level security;
drop policy if exists quotation_items_parent_scope on public.quotation_items;
create policy quotation_items_parent_scope on public.quotation_items
  for select to authenticated
  using (exists (
    select 1 from public.quotations q
    where q.id = quotation_items.quotation_id
      and (private.current_user_role() = 'owner' or q.branch_id = private.current_user_branch())
  ));

alter table public.delivery_items enable row level security;
drop policy if exists delivery_items_parent_scope on public.delivery_items;
create policy delivery_items_parent_scope on public.delivery_items
  for select to authenticated
  using (exists (
    select 1 from public.deliveries d
    where d.id = delivery_items.delivery_id
      and (private.current_user_role() = 'owner' or d.branch_id = private.current_user_branch())
  ));

alter table public.sales_return_items enable row level security;
drop policy if exists sales_return_items_parent_scope on public.sales_return_items;
create policy sales_return_items_parent_scope on public.sales_return_items
  for select to authenticated
  using (exists (
    select 1 from public.sales_returns sr
    where sr.id = sales_return_items.return_id
      and (private.current_user_role() = 'owner' or sr.receiving_branch_id = private.current_user_branch())
  ));

alter table public.inventory_adjustment_items enable row level security;
drop policy if exists inventory_adjustment_items_parent_scope on public.inventory_adjustment_items;
create policy inventory_adjustment_items_parent_scope on public.inventory_adjustment_items
  for select to authenticated
  using (exists (
    select 1 from public.inventory_adjustments ia
    where ia.id = inventory_adjustment_items.adjustment_id
      and (private.current_user_role() = 'owner' or ia.branch_id = private.current_user_branch())
  ));

alter table public.set_conversion_items enable row level security;
drop policy if exists set_conversion_items_parent_scope on public.set_conversion_items;
create policy set_conversion_items_parent_scope on public.set_conversion_items
  for select to authenticated
  using (exists (
    select 1 from public.set_conversions sc
    where sc.id = set_conversion_items.conversion_id
      and (private.current_user_role() = 'owner' or sc.branch_id = private.current_user_branch())
  ));

alter table public.purchase_items enable row level security;
drop policy if exists purchase_items_parent_scope on public.purchase_items;
create policy purchase_items_parent_scope on public.purchase_items
  for select to authenticated
  using (exists (
    select 1 from public.purchases p
    where p.id = purchase_items.purchase_id
      and (private.current_user_role() = 'owner'
           or (private.user_has_flag('can_purchase') and p.branch_id = private.current_user_branch()))
  ));

alter table public.purchase_return_items enable row level security;
drop policy if exists purchase_return_items_parent_scope on public.purchase_return_items;
create policy purchase_return_items_parent_scope on public.purchase_return_items
  for select to authenticated
  using (exists (
    select 1 from public.purchase_returns pr
    where pr.id = purchase_return_items.return_id
      and (private.current_user_role() = 'owner'
           or (private.user_has_flag('can_purchase') and pr.branch_id = private.current_user_branch()))
  ));

-- ===========================================================================
-- 5. Hardened Write RPCs
-- ===========================================================================

-- 5a. rpc_sync_invoice_settings: accept supported paper sizes + advisory lock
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
  perform private.acquire_sync_lock();
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  if p_paper_size not in ('a3', 'a4', 'a5', 'a6', 'letter', 'thermal80', 'thermal58') then
    raise exception 'Unsupported paper size';
  end if;

  insert into public.invoice_settings (
    id, branch_id, paper_size, store_name, header_text, footer_text,
    show_previous_balance, show_overdue_installments, updated_at
  ) values (
    p_id, p_branch_id, p_paper_size, p_store_name, p_header_text, p_footer_text,
    coalesce(p_show_previous_balance, true),
    coalesce(p_show_overdue_installments, true),
    coalesce(p_updated_at, now())
  )
  on conflict (id) do update set
    branch_id = excluded.branch_id,
    paper_size = excluded.paper_size,
    store_name = excluded.store_name,
    header_text = excluded.header_text,
    footer_text = excluded.footer_text,
    show_previous_balance = excluded.show_previous_balance,
    show_overdue_installments = excluded.show_overdue_installments,
    updated_at = excluded.updated_at
  returning sync_seq into v_seq;

  return jsonb_build_object('status', 'committed', 'id', p_id, 'sync_seq', v_seq);
end $$;

-- 5b. rpc_sync_party: idempotent p_client_tx_uuid retry protection
drop function if exists public.rpc_sync_party(text, uuid, text, text, text, text, bigint, boolean, bigint);
create or replace function public.rpc_sync_party(
  party_type text,
  id uuid,
  name text,
  phone text default null,
  address text default null,
  notes text default null,
  credit_limit_piasters bigint default null,
  is_contractor boolean default null,
  opening_balance_piasters bigint default null,
  p_client_tx_uuid uuid default null,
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
  v_party_id uuid := id;
  v_name text := btrim(coalesce(name, ''));
  v_phone text := nullif(btrim(coalesce(phone, '')), '');
  v_address text := nullif(btrim(coalesce(address, '')), '');
  v_notes text := nullif(btrim(coalesce(notes, '')), '');
  v_credit_limit bigint := credit_limit_piasters;
  v_is_contractor boolean := is_contractor;
  v_opening bigint := opening_balance_piasters;
  v_seq bigint;
  v_branch_id uuid;
  v_entry_id uuid;
  v_is_new boolean := false;
  v_current public.customers%rowtype;
  v_sup public.suppliers%rowtype;
  v_plumber public.plumbers%rowtype;
  v_driver public.drivers%rowtype;
begin
  perform private.acquire_sync_lock();
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where user_profiles.id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;
  if party_type not in ('customer', 'supplier', 'plumber', 'driver') then
    raise exception 'Invalid party type';
  end if;
  if v_party_id is null then raise exception 'Party id is required'; end if;
  if v_name = '' then raise exception 'Party name is required'; end if;
  if coalesce(v_opening, 0) < 0 then
    raise exception 'Opening balance cannot be negative';
  end if;
  if v_opening is not null and v_opening <> 0 and v_profile.role <> 'owner' then
    raise exception 'Opening balances are Owner-only';
  end if;

  if party_type = 'customer' then
    if p_client_tx_uuid is not null then
      select * into v_current from public.customers
      where customers.client_tx_uuid = p_client_tx_uuid;
      if found then
        return jsonb_build_object('status', 'already_committed',
          'party_type', party_type, 'id', v_current.id, 'sync_seq', v_current.sync_seq);
      end if;
    end if;

    select * into v_current from public.customers where customers.id = v_party_id for update;
    if found then
      if v_profile.role <> 'owner' and (
        (v_credit_limit is not null and v_credit_limit <> v_current.credit_limit_piasters)
        or (v_is_contractor is not null and v_is_contractor <> v_current.is_contractor)
      ) then
        raise exception 'Protected customer fields are Owner-only';
      end if;
      update public.customers
      set name = coalesce(nullif(v_name, ''), customers.name),
          phone = coalesce(v_phone, customers.phone),
          address = coalesce(v_address, customers.address),
          notes = coalesce(v_notes, customers.notes),
          credit_limit_piasters = coalesce(v_credit_limit, customers.credit_limit_piasters),
          is_contractor = coalesce(v_is_contractor, customers.is_contractor),
          client_tx_uuid = coalesce(customers.client_tx_uuid, p_client_tx_uuid),
          last_activity_at = now()
      where customers.id = v_party_id
      returning sync_seq into v_seq;
    else
      if v_profile.role <> 'owner' and (
        coalesce(v_credit_limit, 0) <> 0 or coalesce(v_is_contractor, false)
      ) then
        raise exception 'Protected customer fields are Owner-only';
      end if;
      v_is_new := true;
      insert into public.customers (
        id, client_tx_uuid, name, phone, address, notes, credit_limit_piasters,
        is_contractor, balance_piasters, last_activity_at
      ) values (
        v_party_id, p_client_tx_uuid, v_name, v_phone, v_address, v_notes,
        coalesce(v_credit_limit, 0), coalesce(v_is_contractor, false), 0, now()
      )
      returning sync_seq into v_seq;
    end if;

  elsif party_type = 'supplier' then
    if p_client_tx_uuid is not null then
      select * into v_sup from public.suppliers
      where suppliers.client_tx_uuid = p_client_tx_uuid;
      if found then
        return jsonb_build_object('status', 'already_committed',
          'party_type', party_type, 'id', v_sup.id, 'sync_seq', v_sup.sync_seq);
      end if;
    end if;

    perform 1 from public.suppliers where suppliers.id = v_party_id for update;
    if found then
      update public.suppliers
      set name = v_name, phone = v_phone, address = v_address, notes = v_notes,
          client_tx_uuid = coalesce(suppliers.client_tx_uuid, p_client_tx_uuid),
          last_activity_at = now()
      where suppliers.id = v_party_id
      returning sync_seq into v_seq;
    else
      v_is_new := true;
      insert into public.suppliers (
        id, client_tx_uuid, name, phone, address, notes, balance_piasters, last_activity_at
      ) values (
        v_party_id, p_client_tx_uuid, v_name, v_phone, v_address, v_notes, 0, now()
      )
      returning sync_seq into v_seq;
    end if;

  elsif party_type = 'plumber' then
    if p_client_tx_uuid is not null then
      select * into v_plumber from public.plumbers
      where plumbers.client_tx_uuid = p_client_tx_uuid;
      if found then
        return jsonb_build_object('status', 'already_committed',
          'party_type', party_type, 'id', v_plumber.id, 'sync_seq', v_plumber.sync_seq);
      end if;
    end if;

    select * into v_plumber from public.plumbers where plumbers.id = v_party_id for update;
    if found then
      update public.plumbers
      set name = v_name,
          phone = coalesce(v_phone, plumbers.phone),
          notes = coalesce(v_notes, plumbers.notes),
          client_tx_uuid = coalesce(plumbers.client_tx_uuid, p_client_tx_uuid)
      where plumbers.id = v_party_id
      returning sync_seq into v_seq;
    else
      v_is_new := true;
      insert into public.plumbers (id, client_tx_uuid, name, phone, notes, balance_piasters, is_active)
      values (v_party_id, p_client_tx_uuid, v_name, v_phone, v_notes, 0, true)
      returning sync_seq into v_seq;
    end if;

  else
    if p_client_tx_uuid is not null then
      select * into v_driver from public.drivers
      where drivers.client_tx_uuid = p_client_tx_uuid;
      if found then
        return jsonb_build_object('status', 'already_committed',
          'party_type', party_type, 'id', v_driver.id, 'sync_seq', v_driver.sync_seq);
      end if;
    end if;

    select * into v_driver from public.drivers where drivers.id = v_party_id for update;
    if found then
      update public.drivers
      set name = v_name,
          phone = coalesce(v_phone, drivers.phone),
          client_tx_uuid = coalesce(drivers.client_tx_uuid, p_client_tx_uuid)
      where drivers.id = v_party_id
      returning sync_seq into v_seq;
    else
      v_is_new := true;
      insert into public.drivers (id, client_tx_uuid, name, phone, balance_piasters, is_active)
      values (v_party_id, p_client_tx_uuid, v_name, v_phone, 0, true)
      returning sync_seq into v_seq;
    end if;
  end if;

  if v_is_new and coalesce(v_opening, 0) > 0 then
    v_branch_id := coalesce(
      v_profile.branch_id,
      (select b.id from public.branches b order by b.code limit 1)
    );
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('opening_balance', v_party_id, v_branch_id, 'رصيد افتتاحي', v_uid)
    returning journal_entries.id into v_entry_id;

    if party_type = 'customer' then
      update public.customers
      set balance_piasters = balance_piasters + v_opening
      where customers.id = v_party_id
      returning sync_seq into v_seq;
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '1201', v_opening, 0),
             (v_entry_id, '3101', 0, v_opening);
    elsif party_type = 'supplier' then
      update public.suppliers
      set balance_piasters = balance_piasters + v_opening
      where suppliers.id = v_party_id
      returning sync_seq into v_seq;
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '3101', v_opening, 0),
             (v_entry_id, '2101', 0, v_opening);
    elsif party_type = 'plumber' then
      update public.plumbers
      set balance_piasters = coalesce(balance_piasters, 0) + v_opening
      where plumbers.id = v_party_id
      returning sync_seq into v_seq;
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '3101', v_opening, 0),
             (v_entry_id, '2202', 0, v_opening);
    else
      update public.drivers
      set balance_piasters = coalesce(balance_piasters, 0) + v_opening
      where drivers.id = v_party_id
      returning sync_seq into v_seq;
      insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
      values (v_entry_id, '3101', v_opening, 0),
             (v_entry_id, '2203', 0, v_opening);
    end if;
  end if;

  if not v_profile.is_active then
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'deactivated_user_op', v_profile.branch_id, v_uid,
      jsonb_build_object('party_type', party_type, 'party_id', v_party_id)
    );
  end if;

  return jsonb_build_object('status', 'committed', 'party_type', party_type,
    'id', v_party_id, 'sync_seq', currval('public.sync_seq'));
end $$;

revoke all on function public.rpc_sync_party(text, uuid, text, text, text, text, bigint, boolean, bigint, uuid, timestamptz, int) from public;
grant execute on function public.rpc_sync_party(text, uuid, text, text, text, text, bigint, boolean, bigint, uuid, timestamptz, int) to authenticated;

-- 5c. rpc_sync_shift_open_close: record PC2 opening cash movement when merged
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
  perform private.acquire_sync_lock();
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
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
      -- Second offline PC on the same branch drawer merges into the canonical
      -- open shift without double-counting opening cash already in the drawer.
      insert into public.cashbox_shifts (
        id, client_tx_uuid, branch_id, opened_by, status,
        merged_into_shift_id, opening_cash_piasters, opened_at
      ) values (
        p_shift_id, p_client_tx_uuid, p_branch_id, v_uid, 'merged',
        v_open.id, 0, coalesce(p_opened_at, now())
      )
      returning sync_seq into v_seq;

      return jsonb_build_object(
        'status', 'merged',
        'shift_id', p_shift_id,
        'canonical_shift_id', v_open.id,
        'sync_seq', currval('public.sync_seq')
      );
    end if;

    insert into public.cashbox_shifts (
      id, client_tx_uuid, branch_id, opened_by, status,
      opening_cash_piasters, opened_at
    ) values (
      p_shift_id, p_client_tx_uuid, p_branch_id, v_uid, 'open',
      coalesce(p_opening_cash_piasters, 0), coalesce(p_opened_at, now())
    )
    returning sync_seq into v_seq;
    return jsonb_build_object(
      'status', 'committed',
      'shift_id', p_shift_id,
      'canonical_shift_id', p_shift_id,
      'sync_seq', v_seq
    );
  end if;

  select * into v_shift from public.cashbox_shifts
  where id = p_shift_id
  for update;
  if not found then raise exception 'Cashbox shift not found'; end if;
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
      services_collected_piasters = v_services
  where id = v_shift.id
  returning sync_seq into v_seq;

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
    'sync_seq', currval('public.sync_seq')
  );
end $$;

-- 5d. rpc_sync_sale: advisory lock, deactivated user / locked period / quotation
--     double-conversion conflicts, reserved_qty on deposits, line discounts.
drop function if exists public.rpc_sync_sale(
  uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz, text, jsonb, jsonb, uuid
);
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
  p_invoice_id uuid default null,
  p_converted_from_quotation_id uuid default null,
  p_is_time_unverified boolean default false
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
  v_quote public.quotations%rowtype;
  v_shift_id uuid;
  v_invoice_id uuid := coalesce(p_invoice_id, gen_random_uuid());
  v_entry_id uuid;
  v_seq bigint;
  v_item jsonb;
  v_product_id uuid;
  v_qty numeric(14,3);
  v_price bigint;
  v_line_disc bigint;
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
  v_shortage boolean := false;
  v_locked_period boolean := false;
  v_needs_review boolean := false;
  v_review_reasons text[] := array[]::text[];
begin
  perform private.acquire_sync_lock();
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
    v_line_disc := greatest(0, coalesce((v_item->>'discount_piasters')::bigint, 0));
    if v_qty <= 0 or v_price < 0 then raise exception 'Invalid sale item'; end if;
    v_subtotal := v_subtotal + greatest(0, round(v_qty * v_price)::bigint - v_line_disc);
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

  -- Check deactivated user, locked period, quotation conflict, totals mismatch
  if not v_profile.is_active then
    v_needs_review := true;
    v_review_reasons := array_append(v_review_reasons, 'deactivated_user_op');
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'deactivated_user_op', p_branch_id, v_uid,
      jsonb_build_object('invoice_id', v_invoice_id, 'invoice_number', p_invoice_number)
    );
  end if;

  if exists (
    select 1 from public.accounting_periods ap
    where ap.year_month = to_char(v_at at time zone 'UTC', 'YYYY-MM')
      and ap.is_locked = true
  ) then
    v_locked_period := true;
    v_needs_review := true;
    v_review_reasons := array_append(v_review_reasons, 'locked_period_backdated');
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'locked_period_backdated', p_branch_id, v_uid,
      jsonb_build_object('invoice_id', v_invoice_id, 'client_created_at', v_at)
    );
  end if;

  if p_converted_from_quotation_id is not null then
    select * into v_quote from public.quotations
    where id = p_converted_from_quotation_id for update;
    if found then
      if v_quote.status = 'converted' and v_quote.converted_invoice_id is distinct from v_invoice_id then
        v_needs_review := true;
        v_review_reasons := array_append(v_review_reasons, 'quotation_already_converted');
        perform private.record_sync_conflict(
          p_client_tx_uuid, 'quotation_already_converted', p_branch_id, v_uid,
          jsonb_build_object(
            'quotation_id', p_converted_from_quotation_id,
            'existing_invoice_id', v_quote.converted_invoice_id,
            'new_invoice_id', v_invoice_id
          )
        );
      else
        update public.quotations
        set status = 'converted', converted_invoice_id = v_invoice_id
        where id = v_quote.id;
      end if;
    end if;
  end if;

  if coalesce(p_is_time_unverified, false) then
    v_needs_review := true;
    v_review_reasons := array_append(v_review_reasons, 'unverified_clock');
  end if;

  if v_cash > 0 then
    v_shift_id := private.ensure_open_shift(p_branch_id, v_uid, v_at);
  end if;

  insert into public.sales_invoices (
    id, client_tx_uuid, invoice_number, branch_id, customer_id, employee_id,
    sale_type, status, subtotal_piasters, discount_piasters, total_piasters,
    paid_piasters, remaining_piasters, converted_from_quotation_id,
    late_period_flagged, is_time_unverified, requires_owner_review,
    review_reason, totals_mismatch_flagged, client_created_at
  ) values (
    v_invoice_id, p_client_tx_uuid, p_invoice_number, p_branch_id,
    p_customer_id, v_uid, v_sale_type, 'posted', v_subtotal, v_discount,
    v_total, v_cash + v_credit, v_remaining, p_converted_from_quotation_id,
    v_locked_period, coalesce(p_is_time_unverified, false), v_needs_review,
    nullif(array_to_string(v_review_reasons, ','), ''),
    (p_client_total_piasters is not null and p_client_total_piasters <> v_total),
    v_at
  )
  returning sync_seq into v_seq;

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric(14,3);
    v_price := (v_item->>'unit_price_piasters')::bigint;
    v_line_disc := greatest(0, coalesce((v_item->>'discount_piasters')::bigint, 0));
    v_line_total := greatest(0, round(v_qty * v_price)::bigint - v_line_disc);

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;

    select quantity, wac_piasters into v_old_qty, v_wac
    from public.branch_stock
    where branch_id = p_branch_id and product_id = v_product_id
    for update;

    if v_sale_type = 'standard' then
      if v_old_qty - v_qty < 0 then
        v_shortage := true;
      end if;
      update public.branch_stock
      set quantity = quantity - v_qty, updated_at = now()
      where branch_id = p_branch_id and product_id = v_product_id;
      insert into public.stock_movements (
        client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
      ) values (p_client_tx_uuid, p_branch_id, v_product_id, -v_qty,
        'sale', v_invoice_id);
    else
      -- Deposit reservation reserves stock on the shelf without removing physical units yet.
      update public.branch_stock
      set reserved_qty = reserved_qty + v_qty, updated_at = now()
      where branch_id = p_branch_id and product_id = v_product_id;
    end if;
    v_cogs := v_cogs + round(v_qty * v_wac)::bigint;

    insert into public.sales_invoice_items (
      invoice_id, product_id, quantity, unit_price_piasters, discount_piasters,
      line_total_piasters, cost_piasters_at_sale,
      allocated_invoice_discount_piasters
    ) values (
      v_invoice_id, v_product_id, v_qty, v_price, v_line_disc, v_line_total, v_wac,
      case when v_subtotal > 0 and v_discount > 0
           then round(v_line_total::numeric * v_discount / v_subtotal)::bigint
           else 0 end
    );
  end loop;

  if v_shortage then
    update public.sales_invoices
    set stock_shortage_flagged = true,
        requires_owner_review = true,
        review_reason = coalesce(review_reason || ',', '') || 'stock_shortage'
    where id = v_invoice_id;
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'stock_shortage', p_branch_id, v_uid,
      jsonb_build_object('invoice_id', v_invoice_id, 'invoice_number', p_invoice_number)
    );
  end if;

  if v_plumber > 0 then
    insert into public.sales_invoice_services (
      invoice_id, service_type, plumber_id, amount_piasters, commission_type,
      commission_fixed_piasters
    ) values (
      v_invoice_id, 'plumber', v_plumber_id, v_plumber, 'fixed', v_plumber
    );
  end if;
  if v_delivery > 0 then
    insert into public.sales_invoice_services (
      invoice_id, service_type, driver_id, transport_status, amount_piasters,
      commission_type
    ) values (
      v_invoice_id, 'delivery', v_driver_id, v_transport, v_delivery, 'none'
    );
  end if;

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
        last_activity_at = now()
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
    'remaining_piasters', v_remaining, 'sync_seq', currval('public.sync_seq'));
end $$;

revoke all on function public.rpc_sync_sale(uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz, text, jsonb, jsonb, uuid, uuid, boolean) from public;
grant execute on function public.rpc_sync_sale(uuid, text, uuid, int, uuid, text, bigint, bigint, bigint, bigint, timestamptz, text, jsonb, jsonb, uuid, uuid, boolean) to authenticated;

-- 5e. rpc_sync_delivery: releases reserved_qty & updates sales_invoices sync_seq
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
  perform private.acquire_sync_lock();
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
  insert into public.deliveries (
    id, client_tx_uuid, invoice_id, branch_id, employee_id, status, delivery_date
  ) values (
    p_delivery_id, p_client_tx_uuid, p_invoice_id, p_branch_id, v_uid, 'posted', v_at
  )
  returning sync_seq into v_seq;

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
    set quantity = quantity - v_qty,
        reserved_qty = greatest(0, reserved_qty - v_qty),
        updated_at = now()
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
      delivery_id, invoice_item_id, product_id, quantity, unit_price_piasters
    ) values (
      p_delivery_id, v_original.id, v_original.product_id, v_qty,
      v_original.unit_price_piasters
    );

    v_revenue := v_revenue + round(v_qty * v_original.unit_price_piasters)::bigint;
    v_cogs := v_cogs + round(v_qty * v_original.cost_piasters_at_sale)::bigint;
  end loop;

  if not v_profile.is_active then
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'deactivated_user_op', p_branch_id, v_uid,
      jsonb_build_object('delivery_id', p_delivery_id, 'invoice_id', p_invoice_id)
    );
  end if;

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
    'sync_seq', currval('public.sync_seq'));
end $$;

-- 5f. rpc_sync_deposit_cancel: p_client_tx_uuid idempotency, partial delivery
--     refund cap = max(0, paid - delivered_value), reserved_qty release
drop function if exists public.rpc_sync_deposit_cancel(uuid, uuid, text, text, timestamptz, jsonb);
create or replace function public.rpc_sync_deposit_cancel(
  p_invoice_id uuid,
  p_branch_id uuid,
  p_reason text default null,
  p_refund_payment_method text default 'cash',
  p_client_created_at timestamptz default null,
  p_items jsonb default '[]'::jsonb,
  p_client_tx_uuid uuid default null,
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
  v_invoice public.sales_invoices%rowtype;
  v_item jsonb;
  v_original public.sales_invoice_items%rowtype;
  v_qty numeric(14,3);
  v_delivered_value bigint := 0;
  v_refund bigint;
  v_account text;
  v_shift_id uuid;
  v_entry_id uuid;
  v_seq bigint;
  v_at timestamptz;
begin
  perform private.acquire_sync_lock();
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  if p_client_tx_uuid is not null and exists (
    select 1 from public.cashbox_movements m
    where m.client_tx_uuid = p_client_tx_uuid and m.source_type = 'deposit_cancel'
  ) then
    select * into v_invoice from public.sales_invoices where id = p_invoice_id;
    return jsonb_build_object('status', 'already_committed',
      'invoice_id', p_invoice_id, 'sync_seq', coalesce(v_invoice.sync_seq, 0));
  end if;

  select * into v_invoice from public.sales_invoices
  where id = p_invoice_id for update;
  if not found then raise exception 'Invoice not found'; end if;
  if v_invoice.sale_type <> 'deposit_reservation' then
    raise exception 'Only deposit reservations can be cancelled here';
  end if;
  if v_invoice.status = 'cancelled' then
    return jsonb_build_object('status', 'already_committed',
      'invoice_id', p_invoice_id, 'sync_seq', v_invoice.sync_seq);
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

    update public.branch_stock
    set reserved_qty = greatest(0, reserved_qty - v_qty),
        updated_at = now()
    where branch_id = p_branch_id and product_id = v_original.product_id;
  end loop;

  -- Only the unconsumed excess of paid deposit over delivered goods can be refunded.
  select coalesce(sum(
    round(
      i.delivered_qty * greatest(0, i.line_total_piasters - coalesce(i.allocated_invoice_discount_piasters, 0))::numeric
      / nullif(i.quantity, 0)
    )::bigint
  ), 0)
  into v_delivered_value
  from public.sales_invoice_items i
  where i.invoice_id = p_invoice_id;

  v_refund := greatest(0, v_invoice.paid_piasters - v_delivered_value);
  v_account := case
    when p_refund_payment_method = 'cash' then '1101'
    when p_refund_payment_method in ('bank_transfer', 'instapay', 'mobile_wallet', 'card') then '1102'
    else null end;
  if v_refund > 0 and v_account is not null then
    v_shift_id := private.ensure_open_shift(p_branch_id, v_uid, v_at);
    insert into public.cashbox_movements (
      client_tx_uuid, branch_id, shift_id, employee_id, payment_method, direction,
      amount_piasters, source_type, source_id, created_at
    ) values (
      coalesce(p_client_tx_uuid, gen_random_uuid()),
      p_branch_id, v_shift_id, v_uid, coalesce(p_refund_payment_method, 'cash'),
      'out', v_refund, 'deposit_cancel', p_invoice_id, v_at
    );
  end if;

  update public.sales_invoices
  set status = 'cancelled', remaining_piasters = 0
  where id = p_invoice_id
  returning sync_seq into v_seq;

  if v_refund > 0 and v_account is not null then
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('deposit_cancel', p_invoice_id, p_branch_id, 'إلغاء حجز', v_uid)
    returning id into v_entry_id;
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '2201', v_refund, 0),
           (v_entry_id, v_account, 0, v_refund);
  end if;

  if not v_profile.is_active then
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'deactivated_user_op', p_branch_id, v_uid,
      jsonb_build_object('invoice_id', p_invoice_id)
    );
  end if;

  return jsonb_build_object('status', 'committed', 'invoice_id', p_invoice_id,
    'refund_piasters', v_refund, 'sync_seq', currval('public.sync_seq'));
end $$;

revoke all on function public.rpc_sync_deposit_cancel(uuid, uuid, text, text, timestamptz, jsonb, uuid, int) from public;
grant execute on function public.rpc_sync_deposit_cancel(uuid, uuid, text, text, timestamptz, jsonb, uuid, int) to authenticated;

-- 5g. rpc_sync_sale_return: pro-rate invoice discount + p_return_id + sync_seq
drop function if exists public.rpc_sync_sale_return(uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb);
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

    -- Net line revenue after both line discount and pro-rated invoice discount.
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
    where branch_id = p_branch_id and product_id = v_original.product_id;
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

  -- Confirmed rule: on a credit/partial-credit invoice, reduce debt first, then
  -- refund cash only for any excess over remaining debt (capped at paid).
  v_debt := least(v_total, greatest(0, v_invoice.remaining_piasters));
  v_refund := case when v_refund_account is null then 0
    else least(v_total - v_debt, greatest(0, v_invoice.paid_piasters)) end;
  -- If cash refund is disabled/null and return exceeds remaining debt, keep
  -- credit on the customer account only up to v_debt.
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
    'debt_reduced_piasters', v_debt, 'sync_seq', currval('public.sync_seq'));
end $$;

revoke all on function public.rpc_sync_sale_return(uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb, uuid) from public;
grant execute on function public.rpc_sync_sale_return(uuid, text, uuid, uuid, text, text, timestamptz, int, jsonb, uuid) to authenticated;

-- 5h. rpc_sync_document_reversal: always returns positive sync_seq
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
  v_doc_seq bigint;
begin
  perform private.acquire_sync_lock();
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if coalesce(p_sync_protocol_version, 0) < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  if p_original_invoice_id is not null then
    select * into v_invoice from public.sales_invoices
    where id = p_original_invoice_id for update;
    if not found then raise exception 'Invoice not found'; end if;
    if v_invoice.status = 'reversed' then
      return jsonb_build_object('status', 'already_committed',
        'invoice_id', v_invoice.id, 'sync_seq', v_invoice.sync_seq);
    end if;
    if v_profile.role <> 'owner'
       and v_profile.branch_id is distinct from v_invoice.branch_id then
      raise exception 'Branch mismatch';
    end if;
    if exists (select 1 from public.payment_allocations pa
               where pa.invoice_id = v_invoice.id) then
      raise exception 'Invoice has collections; settle them first';
    end if;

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
    where id = v_invoice.id
    returning sync_seq into v_seq;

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

    if not v_profile.is_active then
      perform private.record_sync_conflict(
        p_client_tx_uuid, 'deactivated_user_op', v_invoice.branch_id, v_uid,
        jsonb_build_object('original_invoice_id', v_invoice.id)
      );
    end if;

    return jsonb_build_object('status', 'committed', 'invoice_id', v_invoice.id,
      'refund_piasters', v_refund, 'balance_reduced_piasters', v_balance_reduced,
      'sync_seq', currval('public.sync_seq'));
  end if;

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

  execute format('select status, sync_seq from public.%I where id = $1 for update',
                 v_table) into v_status, v_doc_seq using p_original_document_id;
  if v_status is null then raise exception 'Document not found'; end if;
  if v_status <> 'posted' then
    return jsonb_build_object('status', 'already_committed',
      'document_id', p_original_document_id, 'sync_seq', coalesce(v_doc_seq, 0));
  end if;

  execute format('update public.%I set status = ''reversed'' where id = $1 returning sync_seq',
                 v_table) into v_seq using p_original_document_id;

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

  return jsonb_build_object('status', 'committed',
    'document_type', p_document_type,
    'document_id', p_original_document_id, 'sync_seq', currval('public.sync_seq'));
end $$;

-- 5i. rpc_sync_payment, rpc_sync_installments, rpc_sync_plumber_driver_payout:
--     add acquire_sync_lock() + always return sync_seq + deactivated user flag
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
  perform private.acquire_sync_lock();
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
  select max(s.sync_seq) into v_seq from public.installment_schedules s
  where s.invoice_id = p_invoice_id;
  if v_seq is not null then
    return jsonb_build_object('status', 'already_committed',
      'invoice_id', p_invoice_id, 'sync_seq', v_seq);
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

  for v_item in select * from jsonb_array_elements(p_items)
  loop
    insert into public.installment_schedules (
      invoice_id, branch_id, customer_id, installment_no, due_date,
      amount_piasters, paid_piasters, status
    ) values (
      p_invoice_id, p_branch_id, p_customer_id,
      (v_item->>'installment_no')::int,
      (v_item->>'due_date')::timestamptz::date,
      (v_item->>'amount_piasters')::bigint, 0, 'pending'
    )
    returning sync_seq into v_seq;
  end loop;

  return jsonb_build_object('status', 'committed', 'invoice_id', p_invoice_id,
    'sync_seq', currval('public.sync_seq'));
end $$;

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
  v_applied bigint;
  v_balance bigint;
  v_seq bigint;
  v_entry_id uuid;
begin
  perform private.acquire_sync_lock();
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

  select * into v_customer from public.customers where id = p_customer_id for update;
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

  insert into public.sales_payments (
    id, client_tx_uuid, receipt_number, customer_id, branch_id, shift_id,
    employee_id, payment_method, amount_piasters, direction, status,
    created_at
  ) values (
    p_payment_id, p_client_tx_uuid, p_receipt_number, p_customer_id, p_branch_id,
    v_shift.id, v_uid, p_payment_method, p_amount_piasters, 'inflow', 'posted',
    coalesce(p_client_created_at, now())
  )
  returning sync_seq into v_seq;

  if jsonb_typeof(p_allocations) = 'array' then
    for v_alloc in select * from jsonb_array_elements(p_allocations)
    loop
      v_invoice_id := (v_alloc->>'invoice_id')::uuid;
      v_amount := (v_alloc->>'amount_piasters')::bigint;
      insert into public.payment_allocations (payment_id, invoice_id, amount_piasters)
      values (p_payment_id, v_invoice_id, v_amount);
      update public.sales_invoices
      set remaining_piasters = remaining_piasters - v_amount,
          paid_piasters = paid_piasters + v_amount
      where id = v_invoice_id;
    end loop;
  end if;

  v_applied := greatest(0, least(v_customer.balance_piasters, p_amount_piasters));
  v_balance := v_customer.balance_piasters - p_amount_piasters;
  update public.customers
  set balance_piasters = v_balance, last_activity_at = now()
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

  if not v_profile.is_active then
    perform private.record_sync_conflict(
      p_client_tx_uuid, 'deactivated_user_op', p_branch_id, v_uid,
      jsonb_build_object('payment_id', p_payment_id)
    );
  end if;

  return jsonb_build_object('status', 'committed', 'payment_id', p_payment_id,
    'allocated_piasters', v_allocated, 'customer_balance', v_balance,
    'sync_seq', currval('public.sync_seq'));
end $$;

-- 5j. Owner Conflict Resolution & Daily Count Audit RPCs
create or replace function public.rpc_resolve_sync_conflict(
  p_conflict_id uuid,
  p_status text,
  p_notes text default null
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
  perform private.acquire_sync_lock();
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles where id = v_uid;
  if not found or v_profile.role <> 'owner' then
    raise exception 'Permission denied: Owner only';
  end if;
  if p_status not in ('resolved', 'dismissed', 'pending') then
    raise exception 'Invalid resolution status';
  end if;

  update public.sync_conflicts
  set status = p_status,
      resolution_notes = coalesce(p_notes, resolution_notes),
      resolved_by = case when p_status = 'pending' then null else v_uid end,
      resolved_at = case when p_status = 'pending' then null else now() end
  where id = p_conflict_id
  returning sync_seq into v_seq;

  if not found then
    raise exception 'Conflict not found';
  end if;

  return jsonb_build_object('status', 'committed', 'conflict_id', p_conflict_id,
    'resolution', p_status, 'sync_seq', v_seq);
end $$;

revoke all on function public.rpc_resolve_sync_conflict(uuid, text, text) from public;
grant execute on function public.rpc_resolve_sync_conflict(uuid, text, text) to authenticated;

create or replace function public.rpc_daily_sync_audit()
returns jsonb
language plpgsql
security invoker
set search_path = public
as $$
declare
  v_result jsonb;
begin
  -- Runs with caller's RLS scope so counts match what this user is allowed to pull.
  select jsonb_build_object(
    'products', (select count(*) from public.products),
    'branch_stock', (select count(*) from public.branch_stock),
    'customers', (select count(*) from public.customers),
    'suppliers', (select count(*) from public.suppliers),
    'sales_invoices', (select count(*) from public.sales_invoices),
    'sales_payments', (select count(*) from public.sales_payments),
    'sales_returns', (select count(*) from public.sales_returns),
    'purchases', (select count(*) from public.purchases),
    'expenses', (select count(*) from public.expenses),
    'cashbox_shifts', (select count(*) from public.cashbox_shifts),
    'cashbox_movements', (select count(*) from public.cashbox_movements),
    'quotations', (select count(*) from public.quotations),
    'branch_transfers', (select count(*) from public.branch_transfers)
  ) into v_result;
  return v_result;
end $$;

revoke all on function public.rpc_daily_sync_audit() from public;
grant execute on function public.rpc_daily_sync_audit() to authenticated;
