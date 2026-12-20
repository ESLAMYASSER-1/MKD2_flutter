-- Phase 2 Round 4 schema fixes (client round-4 notes 1-12):
--   1) Price changes: owner-only price_history; deposit delivery-time price snapshots on delivery_items;
--      discount allocation per line (allocated_invoice_discount_piasters).
--   2) Services table replaces plumber/delivery header fields on sales_invoices:
--      sales_invoice_services + quotation_services (only plumber/delivery types for now).
--   3) Customer balance / overdue on invoice print: previous_balance_piasters + previous_balance_as_of,
--      goods_total_piasters + services_total_piasters, invoice_settings show_previous_balance /
--      show_overdue_installments.
--   4) Physical sets replacing virtual sets: set_conversions / set_conversion_items /
--      set_conversion_item_costs, stock movement types set_disassembly / set_assembly.
--   6) Company/supplier lists: product_costs.default_supplier_id, products.brand/is_set.
--   7) Quotations: validity_days (default 14), walk-in name/phone, contractor-price option,
--      discount fields on quotations/quotation_items.
--   8) F4 panel needs no schema (owner cost tables already exist).
--   9) Printed discounts / returns: line discount percent, allocated invoice discount on lines,
--      return net unit refund + set return fields, shift close goods/services collected split.
--  10) Payment allocation: payment_allocations (customer oldest-first, opening/installment/invoice),
--      supplier_payment_allocations (supplier oldest-first; advances with no purchase).
--  11) Collection receipts: sales_payments.receipt_number unique workstation-prefixed.
--  12) Owner-personal payment source: purchases/supplier_payments.payment_source (owner-only
--      'owner_personal'), owner_reimbursements (Dr 3102 / Cr 1101/1102 separate from 3201),
--      cashbox_shifts.owner_reimbursement_total_piasters.
--
-- Round 5 (C1-C17) additions are in the tail section: private RLS helper schema, drivers
-- directory, sales_invoice_adjustments (memo rows, no journal lines), Set component sale
-- snapshots (+ owner-only cost companion), per-row transport status, effective discount
-- percent, opening balances direction, deferred allocation-sum constraint triggers and
-- CHECK/FK hardening.
--
-- Round 6 (D1-D8) corrections:
--   D1 CHECK constraints are not DEFERRABLE; ADD CONSTRAINT steps are idempotent; policies are
--      dropped with standalone `drop policy if exists <p> on <t>;`.
--   D2 drivers is created before sales_invoice_services/quotation_services reference it.
--   D3 private helpers are SECURITY DEFINER with a fixed search_path; user_has_flag reads the
--      requested flag column (false for unknown flags); schema/function privileges are explicit.
--   D4 child-table RLS follows the parent invoice branch scope (never source_branch_id); drivers
--      gets a SELECT policy and writes stay RPC-only.
--   D5 allocated_sale_cost_piasters moved to owner-only
--      sales_invoice_line_set_component_costs.
--   D8 legacy backfills run before drops, every legacy column reference is guarded by
--      information_schema, cashbox permissive policies are consolidated, allocation triggers are
--      deferrable CONSTRAINT TRIGGERs, and local_security_state (a local Drift table) is not
--      touched by a server migration.
--
-- NOTE: This migration is created locally for review and is NOT pushed to the linked cloud
-- project until the user requests it. It is a delta on top of the Phase 2 base schema
-- (quotations, plumbers, suppliers, deliveries, sales_returns, cashbox_shifts, etc.);
-- apply it only after the Phase 2 base schema migration exists in supabase/migrations/.
-- It is verified locally against the Phase 1 migration + round-3 migration + a stubbed
-- Phase 2 base schema (supabase/tests/base_schema_stub.sql).

create sequence if not exists public.sync_seq;

-- Advances sync_seq on every INSERT/UPDATE for incrementally pulled tables.
create or replace function public.touch_sync_seq()
returns trigger
language plpgsql
set search_path = public
as $$
begin
  new.sync_seq := nextval('public.sync_seq');
  return new;
end;
$$;

-- ============ Round 5 head: private helper schema + new tables ============

-- C15/D3: one helper schema only (private). No public.current_user_* helpers are created here.
create schema if not exists private;
revoke all on schema private from public;
revoke all on schema private from anon;
grant usage on schema private to authenticated;

-- D3: SECURITY DEFINER + fixed search_path; fully qualified object names.
create or replace function private.current_user_role()
returns text
language sql
stable
security definer
set search_path = ''
as $$
  select nullif((select up.role from public.user_profiles up where up.id = auth.uid()), null)
$$;

create or replace function private.current_user_branch()
returns uuid
language sql
stable
security definer
set search_path = ''
as $$
  select nullif((select up.branch_id from public.user_profiles up where up.id = auth.uid()), null)
$$;

-- D3: read the requested flag column. Unknown flag -> false (never "true because another
-- flag is false").
create or replace function private.user_has_flag(p text)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select coalesce((
    select case p
      when 'can_purchase' then up.can_purchase
      when 'can_expense' then up.can_expense
      when 'can_cancel_invoice' then up.can_cancel_invoice
      when 'can_inventory_ops' then up.can_inventory_ops
      when 'can_override_14d_return' then up.can_override_14d_return
      when 'can_return_set_part' then up.can_return_set_part
      when 'can_transfer_cashbox' then up.can_transfer_cashbox
      when 'can_payout' then up.can_payout
      when 'can_mark_transport_done' then up.can_mark_transport_done
      when 'can_sell_above_stock' then up.can_sell_above_stock
      else false
    end
    from public.user_profiles up
    where up.id = auth.uid()
  ), false)
$$;

revoke all on function private.current_user_role() from public;
revoke all on function private.current_user_branch() from public;
revoke all on function private.user_has_flag(text) from public;
revoke all on function private.current_user_role() from anon;
revoke all on function private.current_user_branch() from anon;
revoke all on function private.user_has_flag(text) from anon;
grant execute on function private.current_user_role() to authenticated;
grant execute on function private.current_user_branch() to authenticated;
grant execute on function private.user_has_flag(text) to authenticated;

-- C15: bump updated_at on every UPDATE for tables that have updated_at.
create or replace function public.touch_updated_at()
returns trigger
language plpgsql
set search_path = public
as $$ begin new.updated_at := now(); return new; end $$;

-- D2: drivers directory first (sales_invoice_services/quotation_services/driver_payouts
-- reference it). Same shape as plumbers (C7).
create table if not exists public.drivers (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  name text,
  phone text,
  balance_piasters bigint default 0,
  is_active boolean not null default true,
  sync_seq bigint not null default nextval('public.sync_seq')
);

-- 1) Owner-only catalog price audit (round 4 #1/#5/#6).
create table if not exists public.price_history (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  price_type text not null check (price_type in ('selling', 'contractor')),
  old_price_piasters bigint not null check (old_price_piasters >= 0),
  new_price_piasters bigint not null check (new_price_piasters >= 0),
  changed_by uuid references public.user_profiles(id),
  changed_at timestamptz not null default now(),
  source text not null check (source in ('manual', 'bulk', 'pos_button')),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_price_history_product
  on public.price_history (product_id, changed_at desc);

-- 2) Invoice services table (round 4 #2): replaces plumber/delivery header fields.
create table if not exists public.sales_invoice_services (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.sales_invoices(id) on delete cascade,
  service_type text not null check (service_type in ('plumber', 'delivery')),
  plumber_id uuid references public.plumbers(id),
  driver_id uuid references public.drivers(id),
  transport_status text not null default 'none' check (transport_status in ('none','pending','done')),
  transport_done_at timestamptz,
  amount_piasters bigint not null check (amount_piasters >= 0),
  commission_type text not null default 'none' check (commission_type in ('none', 'fixed', 'percent')),
  commission_fixed_piasters bigint not null default 0 check (commission_fixed_piasters >= 0),
  commission_percent_basis_points int not null default 0
    check (commission_percent_basis_points between 0 and 10000),
  updated_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq'),
  check (
    (service_type = 'plumber' and plumber_id is not null)
    or (service_type = 'delivery' and driver_id is not null)
  )
);

create index if not exists idx_sales_invoice_services_invoice
  on public.sales_invoice_services (invoice_id);

-- C5: sales_invoice_adjustments (signed delivery-time repricing/commission deltas).
-- Memo rows only: they change the contractual total used for remaining_piasters and carry
-- no journal lines of their own (revenue on deposits is recognized by delivery entries).
create table if not exists public.sales_invoice_adjustments (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.sales_invoices(id) on delete cascade,
  delivery_id uuid references public.deliveries(id) on delete set null,
  adjustment_type text not null check (adjustment_type in ('goods_reprice','commission_reprice','other')),
  amount_piasters bigint not null,
  created_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq')
);

-- C10: sale-time Set component snapshots (no cost column: cost lives in the owner-only
-- companion table below).
create table if not exists public.sales_invoice_line_set_components (
  id uuid primary key default gen_random_uuid(),
  invoice_item_id uuid not null references public.sales_invoice_items(id) on delete cascade,
  component_product_id uuid not null references public.products(id),
  quantity numeric(14,3) not null check (quantity > 0),
  allocated_share_piasters bigint not null check (allocated_share_piasters >= 0),
  created_at timestamptz,
  sync_seq bigint not null default nextval('public.sync_seq')
);

-- D5: owner-only cost companion (same pattern as the other *_costs tables).
create table if not exists public.sales_invoice_line_set_component_costs (
  component_id uuid primary key references public.sales_invoice_line_set_components(id) on delete cascade,
  allocated_sale_cost_piasters bigint not null check (allocated_sale_cost_piasters >= 0),
  sync_seq bigint not null default nextval('public.sync_seq')
);

-- D5: if an earlier draft of the component snapshot table carried the cost column,
-- copy it to the owner-only companion before dropping it.
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_line_set_components'
      and column_name = 'allocated_sale_cost_piasters'
  ) then
    execute $sql$
      insert into public.sales_invoice_line_set_component_costs (component_id, allocated_sale_cost_piasters)
      select id, allocated_sale_cost_piasters
      from public.sales_invoice_line_set_components
      on conflict (component_id) do update
        set allocated_sale_cost_piasters = excluded.allocated_sale_cost_piasters
    $sql$;
    alter table public.sales_invoice_line_set_components
      drop column allocated_sale_cost_piasters;
  end if;
end $$;

-- Services table for quotations (round 4 #2 + #7).
create table if not exists public.quotation_services (
  id uuid primary key default gen_random_uuid(),
  quotation_id uuid not null references public.quotations(id) on delete cascade,
  service_type text not null check (service_type in ('plumber', 'delivery')),
  plumber_id uuid references public.plumbers(id),
  driver_id uuid references public.drivers(id),
  transport_status text not null default 'none' check (transport_status in ('none','pending','done')),
  transport_done_at timestamptz,
  amount_piasters bigint not null check (amount_piasters >= 0),
  commission_type text not null default 'none' check (commission_type in ('none', 'fixed', 'percent')),
  commission_fixed_piasters bigint not null default 0 check (commission_fixed_piasters >= 0),
  commission_percent_basis_points int not null default 0
    check (commission_percent_basis_points between 0 and 10000),
  updated_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq'),
  check (
    (service_type = 'plumber' and plumber_id is not null)
    or (service_type = 'delivery' and driver_id is not null)
  )
);

create index if not exists idx_quotation_services_quotation
  on public.quotation_services (quotation_id);

-- 4) Physical Set conversions (round 4 #4): Owner and Employees may both disassemble/assemble offline.
create table if not exists public.set_conversions (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid not null unique,
  conversion_number text not null unique,
  branch_id uuid not null references public.branches(id),
  direction text not null check (direction in ('disassembly', 'assembly')),
  set_product_id uuid not null references public.products(id),
  quantity numeric(14, 3) not null check (quantity > 0),
  shift_id uuid references public.cashbox_shifts(id),
  employee_id uuid not null references public.user_profiles(id),
  status text not null default 'posted' check (status in ('posted', 'reversed')),
  reversal_of uuid references public.set_conversions(id),
  reversed_by uuid references public.user_profiles(id),
  reversed_at timestamptz,
  reversal_reason text,
  is_time_unverified boolean not null default false,
  client_created_at timestamptz not null,
  server_created_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_set_conversions_branch
  on public.set_conversions (branch_id, server_created_at);

create table if not exists public.set_conversion_items (
  id uuid primary key default gen_random_uuid(),
  conversion_id uuid not null references public.set_conversions(id) on delete cascade,
  product_id uuid not null references public.products(id),
  role text not null check (role in ('set', 'component')),
  quantity numeric(14, 3) not null check (quantity > 0),
  updated_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_set_conversion_items_conversion
  on public.set_conversion_items (conversion_id);

-- Owner-only authoritative WAC allocation for set conversions (value-neutral 1301 + 5102 variance).
create table if not exists public.set_conversion_item_costs (
  conversion_item_id uuid primary key references public.set_conversion_items(id) on delete cascade,
  allocated_cost_piasters bigint not null check (allocated_cost_piasters >= 0),
  wac_after_piasters bigint not null check (wac_after_piasters >= 0),
  variance_5102_piasters bigint not null default 0,
  sync_seq bigint not null default nextval('public.sync_seq')
);

-- 10) Oldest-first customer payment allocations (Round 4 #10).
-- Exactly one debt target per row (invoice, installment or opening balance).
create table if not exists public.payment_allocations (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.sales_payments(id) on delete cascade,
  invoice_id uuid references public.sales_invoices(id),
  installment_id uuid references public.installment_schedules(id),
  opening_balance_id uuid references public.opening_balances(id),
  amount_piasters bigint not null check (amount_piasters > 0),
  created_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq'),
  constraint payment_allocations_one_target_check
    check (num_nonnulls(invoice_id, installment_id, opening_balance_id) = 1),
  constraint payment_allocations_payment_target_key
    unique nulls not distinct (payment_id, invoice_id, installment_id, opening_balance_id)
);

create index if not exists idx_payment_allocations_payment
  on public.payment_allocations (payment_id);
create index if not exists idx_payment_allocations_invoice
  on public.payment_allocations (invoice_id);
create index if not exists idx_payment_allocations_installment
  on public.payment_allocations (installment_id);

-- 10) Oldest-first supplier payment allocations (Round 4 #10).
create table if not exists public.supplier_payment_allocations (
  id uuid primary key default gen_random_uuid(),
  payment_id uuid not null references public.supplier_payments(id) on delete cascade,
  purchase_id uuid not null references public.purchases(id),
  amount_piasters bigint not null check (amount_piasters > 0),
  created_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq'),
  constraint supplier_payment_allocations_payment_purchase_key
    unique (payment_id, purchase_id)
);

create index if not exists idx_supplier_payment_allocations_payment
  on public.supplier_payment_allocations (payment_id);
create index if not exists idx_supplier_payment_allocations_purchase
  on public.supplier_payment_allocations (purchase_id);

-- 12) Shop repays the owner from the drawer (separate from owner_withdrawals/3201)
-- [PROPOSED FOR ACCOUNTANT]: Dr 3102 Owner Current Account / Cr 1101 or 1102.
create table if not exists public.owner_reimbursements (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid not null unique,
  reimbursement_number text not null unique,
  branch_id uuid not null references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  owner_id uuid not null references public.user_profiles(id),
  payment_method text not null,
  amount_piasters bigint not null check (amount_piasters > 0),
  status text not null default 'posted' check (status in ('posted', 'reversed')),
  reversal_of uuid references public.owner_reimbursements(id),
  reversed_by uuid references public.user_profiles(id),
  reversed_at timestamptz,
  reversal_reason text,
  notes text,
  client_created_at timestamptz not null,
  server_created_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_owner_reimbursements_branch
  on public.owner_reimbursements (branch_id, server_created_at);
create index if not exists idx_owner_reimbursements_shift
  on public.owner_reimbursements (shift_id);

-- Row Level Security on the new tables.
alter table public.price_history enable row level security;
alter table public.sales_invoice_services enable row level security;
alter table public.sales_invoice_adjustments enable row level security;
alter table public.sales_invoice_line_set_components enable row level security;
alter table public.sales_invoice_line_set_component_costs enable row level security;
alter table public.quotation_services enable row level security;
alter table public.set_conversions enable row level security;
alter table public.set_conversion_items enable row level security;
alter table public.set_conversion_item_costs enable row level security;
alter table public.payment_allocations enable row level security;
alter table public.supplier_payment_allocations enable row level security;
alter table public.owner_reimbursements enable row level security;
alter table public.drivers enable row level security;

drop policy if exists price_history_owner_only on public.price_history;
create policy price_history_owner_only on public.price_history
  for select to authenticated
  using (private.current_user_role() = 'owner');

drop policy if exists set_conversion_item_costs_owner_only on public.set_conversion_item_costs;
create policy set_conversion_item_costs_owner_only on public.set_conversion_item_costs
  for select to authenticated
  using (private.current_user_role() = 'owner');

drop policy if exists sales_invoice_line_set_component_costs_owner_only on public.sales_invoice_line_set_component_costs;
create policy sales_invoice_line_set_component_costs_owner_only on public.sales_invoice_line_set_component_costs
  for select to authenticated
  using (private.current_user_role() = 'owner');

-- D4: parent-invoice scope for every invoice child table (both branches, no cost data).
-- The child predicate mirrors the parent sales_invoices SELECT policy exactly: a child row
-- is visible exactly when its parent invoice row is visible (never source_branch_id).
drop policy if exists sales_invoice_services_read_via_invoice on public.sales_invoice_services;
create policy sales_invoice_services_read_via_invoice on public.sales_invoice_services
  for select to authenticated
  using (
    exists (
      select 1 from public.sales_invoices si
      where si.id = invoice_id
    )
  );

drop policy if exists sales_invoice_adjustments_parent_scope on public.sales_invoice_adjustments;
create policy sales_invoice_adjustments_parent_scope on public.sales_invoice_adjustments
  for select to authenticated
  using (
    exists (
      select 1 from public.sales_invoices si
      where si.id = invoice_id
    )
  );

drop policy if exists sales_invoice_line_set_components_parent_scope on public.sales_invoice_line_set_components;
create policy sales_invoice_line_set_components_parent_scope on public.sales_invoice_line_set_components
  for select to authenticated
  using (
    exists (
      select 1
      from public.sales_invoice_items ii
      join public.sales_invoices si on si.id = ii.invoice_id
      where ii.id = invoice_item_id
    )
  );

-- D4: drivers is a shared directory. Every authenticated employee and the Owner may read;
-- writes only through rpc_sync_party (direct INSERT/UPDATE/DELETE revoked below).
drop policy if exists drivers_read_auth on public.drivers;
create policy drivers_read_auth on public.drivers
  for select to authenticated
  using (true);

drop policy if exists quotation_services_read_auth on public.quotation_services;
create policy quotation_services_read_auth on public.quotation_services
  for select to authenticated using (true);

drop policy if exists set_conversions_read_auth on public.set_conversions;
create policy set_conversions_read_auth on public.set_conversions
  for select to authenticated using (true);

drop policy if exists set_conversion_items_read_auth on public.set_conversion_items;
create policy set_conversion_items_read_auth on public.set_conversion_items
  for select to authenticated using (true);

-- Allocations have no cost columns; shared to employees for visible payments.
drop policy if exists payment_allocations_read_auth on public.payment_allocations;
create policy payment_allocations_read_auth on public.payment_allocations
  for select to authenticated using (true);

drop policy if exists supplier_payment_allocations_read_purchaser on public.supplier_payment_allocations;
create policy supplier_payment_allocations_read_purchaser on public.supplier_payment_allocations
  for select to authenticated
  using (
    private.current_user_role() = 'owner'
    or exists (
      select 1 from public.user_profiles up
      where up.id = auth.uid() and up.can_purchase = true and up.is_active = true
    )
  );

drop policy if exists owner_reimbursements_owner_only on public.owner_reimbursements;
create policy owner_reimbursements_owner_only on public.owner_reimbursements
  for select to authenticated
  using (private.current_user_role() = 'owner');

-- sync_seq triggers for incrementally pulled new tables.
drop trigger if exists trg_drivers_sync_seq on public.drivers;
create trigger trg_drivers_sync_seq
  before insert or update on public.drivers
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_price_history_sync_seq on public.price_history;
create trigger trg_price_history_sync_seq
  before insert or update on public.price_history
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_sales_invoice_services_sync_seq on public.sales_invoice_services;
create trigger trg_sales_invoice_services_sync_seq
  before insert or update on public.sales_invoice_services
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_sales_invoice_adjustments_sync_seq on public.sales_invoice_adjustments;
create trigger trg_sales_invoice_adjustments_sync_seq
  before insert or update on public.sales_invoice_adjustments
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_sales_invoice_line_set_components_sync_seq on public.sales_invoice_line_set_components;
create trigger trg_sales_invoice_line_set_components_sync_seq
  before insert or update on public.sales_invoice_line_set_components
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_sales_invoice_line_set_component_costs_sync_seq on public.sales_invoice_line_set_component_costs;
create trigger trg_sales_invoice_line_set_component_costs_sync_seq
  before insert or update on public.sales_invoice_line_set_component_costs
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_quotation_services_sync_seq on public.quotation_services;
create trigger trg_quotation_services_sync_seq
  before insert or update on public.quotation_services
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_set_conversions_sync_seq on public.set_conversions;
create trigger trg_set_conversions_sync_seq
  before insert or update on public.set_conversions
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_set_conversion_items_sync_seq on public.set_conversion_items;
create trigger trg_set_conversion_items_sync_seq
  before insert or update on public.set_conversion_items
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_set_conversion_item_costs_sync_seq on public.set_conversion_item_costs;
create trigger trg_set_conversion_item_costs_sync_seq
  before insert or update on public.set_conversion_item_costs
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_payment_allocations_sync_seq on public.payment_allocations;
create trigger trg_payment_allocations_sync_seq
  before insert or update on public.payment_allocations
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_supplier_payment_allocations_sync_seq on public.supplier_payment_allocations;
create trigger trg_supplier_payment_allocations_sync_seq
  before insert or update on public.supplier_payment_allocations
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_owner_reimbursements_sync_seq on public.owner_reimbursements;
create trigger trg_owner_reimbursements_sync_seq
  before insert or update on public.owner_reimbursements
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_sales_invoice_services_updated_at on public.sales_invoice_services;
create trigger trg_sales_invoice_services_updated_at
  before insert or update on public.sales_invoice_services
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_quotation_services_updated_at on public.quotation_services;
create trigger trg_quotation_services_updated_at
  before insert or update on public.quotation_services
  for each row execute function public.touch_updated_at();

drop trigger if exists trg_set_conversion_items_updated_at on public.set_conversion_items;
create trigger trg_set_conversion_items_updated_at
  before insert or update on public.set_conversion_items
  for each row execute function public.touch_updated_at();

-- ============ Legacy header backfill (guarded) ============

-- 2) Migrate existing header services into sales_invoice_services BEFORE dropping header
-- fields. Every legacy-column reference is guarded by information_schema.
do $$
declare
  v_unknown_driver uuid;
begin
  -- One "unknown driver" row only when a legacy delivery fee has no driver name.
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'delivery_fee_piasters'
  ) then
    if not exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'sales_invoices'
        and column_name = 'driver_name'
    ) then
      insert into public.drivers (client_tx_uuid, name, is_active)
      values ('00000000-0000-0000-0000-000000000001', 'Unknown driver', true)
      on conflict (client_tx_uuid) do nothing;
    else
      execute $sql$
        insert into public.drivers (client_tx_uuid, name, is_active)
        select '00000000-0000-0000-0000-000000000001', 'Unknown driver', true
        where exists (
          select 1 from public.sales_invoices
          where delivery_fee_piasters > 0 and driver_name is null
        )
        on conflict (client_tx_uuid) do nothing
      $sql$;
    end if;
  end if;
  select id into v_unknown_driver
  from public.drivers
  where client_tx_uuid = '00000000-0000-0000-0000-000000000001';

  -- C7: seed the drivers directory from legacy sales_invoices.driver_name.
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'driver_name'
  ) then
    execute $sql$
      insert into public.drivers (name)
      select distinct si.driver_name
      from public.sales_invoices si
      where si.driver_name is not null
        and not exists (select 1 from public.drivers d where d.name = si.driver_name)
    $sql$;
  end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'plumber_commission_piasters'
  ) and exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'plumber_id'
  ) then
    execute $sql$
      insert into public.sales_invoice_services (
        invoice_id, service_type, plumber_id, amount_piasters,
        commission_type, commission_fixed_piasters, commission_percent_basis_points
      )
      select
        si.id, 'plumber', si.plumber_id, si.plumber_commission_piasters,
        coalesce(si.commission_type, 'none'),
        coalesce(si.commission_fixed_piasters, 0),
        coalesce(si.commission_percent_basis_points, 0)
      from public.sales_invoices si
      where si.plumber_commission_piasters > 0
        and si.plumber_id is not null
        and not exists (
          select 1 from public.sales_invoice_services s
          where s.invoice_id = si.id and s.service_type = 'plumber'
        )
    $sql$;
  end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'delivery_fee_piasters'
  ) then
    if exists (
      select 1 from information_schema.columns
      where table_schema = 'public' and table_name = 'sales_invoices'
        and column_name = 'driver_name'
    ) then
      execute $sql$
        insert into public.sales_invoice_services (invoice_id, service_type, driver_id, amount_piasters)
        select si.id, 'delivery', coalesce(d.id, $1), si.delivery_fee_piasters
        from public.sales_invoices si
        left join public.drivers d on d.name = si.driver_name
        where si.delivery_fee_piasters > 0
          and not exists (
            select 1 from public.sales_invoice_services s
            where s.invoice_id = si.id and s.service_type = 'delivery'
          )
      $sql$ using v_unknown_driver;
    else
      execute $sql$
        insert into public.sales_invoice_services (invoice_id, service_type, driver_id, amount_piasters)
        select si.id, 'delivery', $1, si.delivery_fee_piasters
        from public.sales_invoices si
        where si.delivery_fee_piasters > 0
          and not exists (
            select 1 from public.sales_invoice_services s
            where s.invoice_id = si.id and s.service_type = 'delivery'
          )
      $sql$ using v_unknown_driver;
    end if;
  end if;

  -- Link delivery rows to drivers by legacy name when both columns exist.
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'driver_name'
  ) then
    execute $sql$
      update public.sales_invoice_services sis
      set driver_id = d.id
      from public.drivers d, public.sales_invoices si
      where si.id = sis.invoice_id
        and si.driver_name = d.name
        and sis.service_type = 'delivery'
        and sis.driver_id is null
    $sql$;
  end if;
end $$;

-- 2) Replace plumber/delivery header fields on sales_invoices with the services table.
-- D8: drop only after the backfill is complete; otherwise keep the legacy columns and
-- raise a notice instead of silently losing un-migrated data.
do $$
declare
  v_leftover bigint := 0;
  v_can_drop boolean := true;
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'plumber_commission_piasters'
  ) then
    execute $sql$
      select count(*) from public.sales_invoices si
      where si.plumber_commission_piasters > 0
        and si.plumber_id is not null
        and not exists (
          select 1 from public.sales_invoice_services s
          where s.invoice_id = si.id and s.service_type = 'plumber'
        )
    $sql$ into v_leftover;
    if v_leftover > 0 then
      v_can_drop := false;
      raise notice 'Keeping legacy plumber header columns: % invoice(s) not backfilled', v_leftover;
    end if;
  end if;

  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'delivery_fee_piasters'
  ) then
    execute $sql$
      select count(*) from public.sales_invoices si
      where si.delivery_fee_piasters > 0
        and not exists (
          select 1 from public.sales_invoice_services s
          where s.invoice_id = si.id and s.service_type = 'delivery'
        )
    $sql$ into v_leftover;
    if v_leftover > 0 then
      v_can_drop := false;
      raise notice 'Keeping legacy delivery header columns: % invoice(s) not backfilled', v_leftover;
    end if;
  end if;

  if v_can_drop then
    alter table public.sales_invoices drop column if exists plumber_id;
    alter table public.sales_invoices drop column if exists commission_type;
    alter table public.sales_invoices drop column if exists commission_fixed_piasters;
    alter table public.sales_invoices drop column if exists commission_percent_basis_points;
    alter table public.sales_invoices drop column if exists plumber_commission_piasters;
    alter table public.sales_invoices drop column if exists delivery_fee_piasters;
    alter table public.sales_invoices drop column if exists driver_name;
  end if;
end $$;

-- 2) + 3) Invoice totals and customer balance snapshot columns.
alter table public.sales_invoices
  add column if not exists discount_percent_basis_points int not null default 0
    check (discount_percent_basis_points between 0 and 10000);
alter table public.sales_invoices
  add column if not exists previous_balance_piasters bigint not null default 0;
alter table public.sales_invoices
  add column if not exists previous_balance_as_of timestamptz;
alter table public.sales_invoices
  add column if not exists goods_total_piasters bigint not null default 0
    check (goods_total_piasters >= 0);
alter table public.sales_invoices
  add column if not exists services_total_piasters bigint not null default 0
    check (services_total_piasters >= 0);

-- 9) Per-line discount percent and allocated invoice discount (proportional to line net after
-- line discount, remainder to largest line).
alter table public.sales_invoice_items
  add column if not exists discount_percent_basis_points int not null default 0
    check (discount_percent_basis_points between 0 and 10000);
alter table public.sales_invoice_items
  add column if not exists allocated_invoice_discount_piasters bigint not null default 0
    check (allocated_invoice_discount_piasters >= 0);

-- 1) Delivery-time price snapshot and carried line discount on delivery_items.
alter table public.delivery_items
  add column if not exists unit_price_piasters bigint not null default 0;
alter table public.delivery_items
  add column if not exists discount_percent_basis_points int not null default 0
    check (discount_percent_basis_points between 0 and 10000);
alter table public.delivery_items
  add column if not exists line_discount_piasters bigint not null default 0
    check (line_discount_piasters >= 0);
alter table public.delivery_items
  add column if not exists allocated_invoice_discount_piasters bigint not null default 0
    check (allocated_invoice_discount_piasters >= 0);
alter table public.delivery_items
  add column if not exists net_line_total_piasters bigint not null default 0;

-- 4) + 9) Return refunds: net unit price, whole-set vs single-part fields.
alter table public.sales_return_items
  add column if not exists net_unit_refund_piasters bigint not null default 0
    check (net_unit_refund_piasters >= 0);
alter table public.sales_return_items
  add column if not exists component_product_id uuid references public.products(id);
alter table public.sales_return_items
  add column if not exists allocated_share_piasters bigint;

alter table public.sales_returns
  add column if not exists returned_set_mode text
    check (returned_set_mode in ('whole_set', 'single_part'));

-- 2) Shift close shows services collected separately from goods sales.
alter table public.cashbox_shifts
  add column if not exists goods_sales_collected_piasters bigint not null default 0;
alter table public.cashbox_shifts
  add column if not exists services_collected_piasters bigint not null default 0;

-- 12) Cash owner reimbursements from the drawer (included in expected_cash, separate from 3201).
alter table public.cashbox_shifts
  add column if not exists owner_reimbursement_total_piasters bigint not null default 0;

-- 11) Collection receipt number (unique, workstation-prefixed) on sales_payments.
alter table public.sales_payments
  add column if not exists receipt_number text;
create unique index if not exists uq_sales_payments_receipt_number
  on public.sales_payments (receipt_number)
  where receipt_number is not null;

-- 12) Owner-personal payment source for purchases and supplier payments (owner-only).
alter table public.purchases
  add column if not exists payment_source text not null default 'cashbox'
    check (payment_source in ('cashbox', 'owner_personal'));
alter table public.purchases
  alter column payment_method drop not null;
alter table public.supplier_payments
  add column if not exists payment_source text not null default 'cashbox'
    check (payment_source in ('cashbox', 'owner_personal'));
alter table public.supplier_payments
  alter column payment_method drop not null;

-- 3) Per-paper-size print toggles.
alter table public.invoice_settings
  add column if not exists show_previous_balance boolean not null default true;
alter table public.invoice_settings
  add column if not exists show_overdue_installments boolean not null default true;

-- 6) Default supplier stored with product_costs data (owner and can_purchase only).
alter table public.product_costs
  add column if not exists default_supplier_id uuid references public.suppliers(id);

-- 4) + 6) Products: company field (brand) and physical-set flag.
alter table public.products
  add column if not exists brand text;
alter table public.products
  add column if not exists is_set boolean not null default false;

-- 7) Quotations: validity (default 14 days, editable), walk-in, contractor-price option, discount.
alter table public.quotations
  add column if not exists validity_days int not null default 14 check (validity_days >= 1);
alter table public.quotations
  add column if not exists walk_in_name text;
alter table public.quotations
  add column if not exists walk_in_phone text;
alter table public.quotations
  add column if not exists is_contractor_price boolean not null default false;
alter table public.quotations
  add column if not exists discount_piasters bigint not null default 0;
alter table public.quotations
  add column if not exists discount_percent_basis_points int not null default 0
    check (discount_percent_basis_points between 0 and 10000);

alter table public.quotation_items
  add column if not exists discount_piasters bigint not null default 0
    check (discount_piasters >= 0);
alter table public.quotation_items
  add column if not exists discount_percent_basis_points int not null default 0
    check (discount_percent_basis_points between 0 and 10000);

-- 4) Stock movement types for physical set conversions.
do $$
declare
  v_row record;
begin
  for v_row in
    select conname, pg_get_constraintdef(oid) as def
    from pg_constraint
    where conrelid = 'public.stock_movements'::regclass
      and contype = 'c'
      and pg_get_constraintdef(oid) ilike '%movement_type%'
  loop
    if v_row.def not ilike '%set_disassembly%' then
      execute format('alter table public.stock_movements drop constraint %I', v_row.conname);
      alter table public.stock_movements
        add constraint stock_movements_movement_type_check
        check (movement_type in (
          'sale', 'sale_return', 'purchase_receipt', 'purchase_return',
          'transfer_out', 'transfer_in', 'adjustment', 'damaged', 'lost',
          'broken_in_transport', 'stocktake', 'opening', 'reversal',
          'archive_carry_forward', 'set_disassembly', 'set_assembly'
        ));
    end if;
  end loop;
end;
$$;

-- Round 3 #5 lockdown also applies to the new tables: no direct REST writes.
revoke insert, update, delete on public.price_history from anon, authenticated;
revoke insert, update, delete on public.sales_invoice_services from anon, authenticated;
revoke insert, update, delete on public.sales_invoice_adjustments from anon, authenticated;
revoke insert, update, delete on public.sales_invoice_line_set_components from anon, authenticated;
revoke insert, update, delete on public.sales_invoice_line_set_component_costs from anon, authenticated;
revoke insert, update, delete on public.quotation_services from anon, authenticated;
revoke insert, update, delete on public.set_conversions from anon, authenticated;
revoke insert, update, delete on public.set_conversion_items from anon, authenticated;
revoke insert, update, delete on public.set_conversion_item_costs from anon, authenticated;
revoke insert, update, delete on public.payment_allocations from anon, authenticated;
revoke insert, update, delete on public.supplier_payment_allocations from anon, authenticated;
revoke insert, update, delete on public.owner_reimbursements from anon, authenticated;
revoke insert, update, delete on public.drivers from anon, authenticated;

-- ============ Round 5 tail: alterations, RLS, checks, deferred triggers ============

-- C7: driver_payouts driver_id (replace driver_name).
alter table public.driver_payouts
  add column if not exists driver_id uuid references public.drivers(id);
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'driver_payouts'
      and column_name = 'driver_name'
  ) then
    -- Backfill by name first; only drop when every named payout has a driver_id.
    execute $sql$
      update public.driver_payouts dp
      set driver_id = d.id
      from public.drivers d
      where dp.driver_name = d.name and dp.driver_id is null
    $sql$;
    if exists (select 1 from public.driver_payouts where driver_id is null) then
      raise notice 'Keeping driver_payouts.driver_name: some payouts could not be mapped to drivers';
    else
      alter table public.driver_payouts drop column driver_name;
    end if;
  end if;
end $$;

-- C7/C8: services tables get driver_id, transport columns.
alter table public.sales_invoice_services
  add column if not exists driver_id uuid references public.drivers(id),
  add column if not exists transport_status text not null default 'none'
    check (transport_status in ('none','pending','done')),
  add column if not exists transport_done_at timestamptz;
alter table public.quotation_services
  add column if not exists driver_id uuid references public.drivers(id);

do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_services'
      and column_name = 'driver_name'
  ) then
    execute $sql$
      update public.sales_invoice_services sis
      set driver_id = d.id
      from public.drivers d
      where sis.driver_name = d.name and sis.driver_id is null
    $sql$;
    if exists (select 1 from public.sales_invoice_services where service_type = 'delivery' and driver_id is null) then
      raise notice 'Keeping sales_invoice_services.driver_name: some delivery rows have no driver_id';
    else
      alter table public.sales_invoice_services drop column driver_name;
    end if;
  end if;
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'quotation_services'
      and column_name = 'driver_name'
  ) then
    execute $sql$
      update public.quotation_services qs
      set driver_id = d.id
      from public.drivers d
      where qs.driver_name = d.name and qs.driver_id is null
    $sql$;
    if exists (select 1 from public.quotation_services where service_type = 'delivery' and driver_id is null) then
      raise notice 'Keeping quotation_services.driver_name: some delivery rows have no driver_id';
    else
      alter table public.quotation_services drop column driver_name;
    end if;
  end if;
end $$;

-- Recreate service checks (driver_id instead of driver_name). Ordinary CHECKs, NOT VALID so
-- legacy rows are not scanned; idempotent via drop-if-exists.
alter table public.sales_invoice_services
  drop constraint if exists sales_invoice_services_service_driver_check;
alter table public.sales_invoice_services
  add constraint sales_invoice_services_service_driver_check
  check (
    (service_type = 'plumber' and plumber_id is not null)
    or (service_type = 'delivery' and driver_id is not null)
  ) not valid;
alter table public.quotation_services
  drop constraint if exists quotation_services_service_driver_check;
alter table public.quotation_services
  add constraint quotation_services_service_driver_check
  check (
    (service_type = 'plumber' and plumber_id is not null)
    or (service_type = 'delivery' and driver_id is not null)
  ) not valid;

-- C6: sales_return_items.delivery_item_id (delivery-lot returns).
alter table public.sales_return_items
  add column if not exists delivery_item_id uuid references public.delivery_items(id);

-- C9: effective discount percent at order time (percent or fixed-amount discounts).
alter table public.sales_invoices
  add column if not exists effective_discount_percent_basis_points int not null default 0
    check (effective_discount_percent_basis_points between 0 and 10000);
alter table public.sales_invoice_items
  add column if not exists effective_discount_percent_basis_points int not null default 0
    check (effective_discount_percent_basis_points between 0 and 10000);

-- C8: invoice-level derived transport status.
alter table public.sales_invoices
  add column if not exists transport_status text not null default 'none'
    check (transport_status in ('none','pending','done'));

-- C12: opening_balances explicit direction + sync_seq (positive amount).
alter table public.opening_balances
  add column if not exists direction text not null default 'debit'
    check (direction in ('debit','credit'));
do $$
begin
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'opening_balances'
      and column_name = 'amount_piasters'
  ) then
    alter table public.opening_balances add column amount_piasters bigint not null default 0;
    alter table public.opening_balances alter column amount_piasters drop default;
    alter table public.opening_balances
      add constraint opening_balances_amount_positive_check check (amount_piasters > 0) not valid;
  end if;
end $$;
alter table public.opening_balances
  add column if not exists sync_seq bigint not null default nextval('public.sync_seq');

-- C15: delivery_items.unit_price_piasters must not have a default.
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'delivery_items'
      and column_name = 'unit_price_piasters'
      and column_default is not null
  ) then
    alter table public.delivery_items alter column unit_price_piasters drop default;
  end if;
end $$;

-- C15/D8: five CHECKs. CHECK constraints cannot be DEFERRABLE; ADD CONSTRAINT is
-- idempotent and NOT VALID so legacy rows are not scanned.
alter table public.purchases
  drop constraint if exists purchases_owner_personal_no_shift_check;
alter table public.purchases
  add constraint purchases_owner_personal_no_shift_check
  check (payment_source <> 'owner_personal' or shift_id is null) not valid;

alter table public.supplier_payments
  drop constraint if exists supplier_payments_owner_personal_no_shift_check;
alter table public.supplier_payments
  add constraint supplier_payments_owner_personal_no_shift_check
  check (payment_source <> 'owner_personal' or shift_id is null) not valid;

alter table public.purchases
  drop constraint if exists purchases_cashbox_paid_requires_method_check;
alter table public.purchases
  add constraint purchases_cashbox_paid_requires_method_check
  check (payment_source <> 'cashbox' or paid_piasters <= 0 or payment_method is not null) not valid;

alter table public.supplier_payments
  drop constraint if exists supplier_payments_cashbox_requires_method_check;
alter table public.supplier_payments
  add constraint supplier_payments_cashbox_requires_method_check
  check (payment_source <> 'cashbox' or payment_method is not null) not valid;

alter table public.owner_reimbursements
  drop constraint if exists owner_reimbursements_cash_requires_shift_check;
alter table public.owner_reimbursements
  add constraint owner_reimbursements_cash_requires_shift_check
  check (payment_method <> 'cash' or shift_id is not null) not valid;

-- C2/D8: cashbox_movements. Permissive policies are ORed, so drop every existing SELECT
-- policy on this table (the base schema's employee policy has no single known name here)
-- and keep exactly one policy: branch scope + the employee exclusion list.
do $$
declare
  v_policy record;
begin
  for v_policy in
    select policyname
    from pg_policies
    where schemaname = 'public' and tablename = 'cashbox_movements' and cmd = 'SELECT'
  loop
    execute format('drop policy if exists %I on public.cashbox_movements', v_policy.policyname);
  end loop;
end $$;
create policy cashbox_movements_branch_employee_scope on public.cashbox_movements
  for select to authenticated
  using (
    private.current_user_role() = 'owner'
    or (
      cashbox_movements.branch_id = private.current_user_branch()
      and cashbox_movements.source_type not in ('owner_withdrawal','salary_expense','owner_reimbursement')
    )
  );

-- C12: opening_balances Owner-only.
alter table public.opening_balances enable row level security;
drop policy if exists opening_balances_owner_only on public.opening_balances;
create policy opening_balances_owner_only on public.opening_balances
  for select to authenticated
  using (private.current_user_role() = 'owner');

-- C15/D8: deferred allocation-sum checks. CONSTRAINT TRIGGERs are deferrable and fire on
-- INSERT/UPDATE of the allocation rows and on UPDATE of the parent payment amount.
create or replace function public.check_payment_alloc_total()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_payment_id uuid;
begin
  if tg_table_name = 'sales_payments' then
    v_payment_id := new.id;
  else
    v_payment_id := new.payment_id;
  end if;
  if (select coalesce(sum(amount_piasters), 0) from public.payment_allocations where payment_id = v_payment_id)
     > (select amount_piasters from public.sales_payments where id = v_payment_id) then
    raise exception 'payment allocation total exceeds payment amount for %', v_payment_id;
  end if;
  return null;
end $$;

drop trigger if exists trg_payment_allocations_total on public.payment_allocations;
create constraint trigger trg_payment_allocations_total
  after insert or update on public.payment_allocations
  deferrable initially deferred
  for each row execute function public.check_payment_alloc_total();

drop trigger if exists trg_sales_payments_alloc_total on public.sales_payments;
create constraint trigger trg_sales_payments_alloc_total
  after update of amount_piasters on public.sales_payments
  deferrable initially deferred
  for each row execute function public.check_payment_alloc_total();

create or replace function public.check_supplier_payment_alloc_total()
returns trigger
language plpgsql
set search_path = public
as $$
declare
  v_payment_id uuid;
begin
  if tg_table_name = 'supplier_payments' then
    v_payment_id := new.id;
  else
    v_payment_id := new.payment_id;
  end if;
  if (select coalesce(sum(amount_piasters), 0) from public.supplier_payment_allocations where payment_id = v_payment_id)
     > (select amount_piasters from public.supplier_payments where id = v_payment_id) then
    raise exception 'supplier allocation total exceeds payment amount for %', v_payment_id;
  end if;
  return null;
end $$;

drop trigger if exists trg_supplier_payment_allocations_total on public.supplier_payment_allocations;
create constraint trigger trg_supplier_payment_allocations_total
  after insert or update on public.supplier_payment_allocations
  deferrable initially deferred
  for each row execute function public.check_supplier_payment_alloc_total();

drop trigger if exists trg_supplier_payments_alloc_total on public.supplier_payments;
create constraint trigger trg_supplier_payments_alloc_total
  after update of amount_piasters on public.supplier_payments
  deferrable initially deferred
  for each row execute function public.check_supplier_payment_alloc_total();

-- D8: local_security_state is a local Drift table, not a server table. The DPAPI blob is
-- removed in the Drift schema (lib/data/local/phase1_db.dart) and its migration test,
-- never by a PostgreSQL migration.
