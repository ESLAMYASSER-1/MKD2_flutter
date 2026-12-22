-- Phase 2 base schema (reconstructed).
--
-- The original Phase 2 base-schema migration was never committed to this
-- repository; for months the only complete representation was
-- supabase/tests/base_schema_stub.sql. This migration promotes that schema to
-- a real one and hardens it for production:
--
--   * the Phase 2 tables/columns the round-4 delta references,
--   * RLS enabled on every public table,
--   * writes revoked from anon/authenticated everywhere (documents are
--     written only through the sync RPCs),
--   * explicit SELECT policies per table category (Owner-only, branch-scoped,
--     authenticated read, purchaser/payout gates).
--
-- Apply order: phase 1 -> this base -> round 3 -> round 4 -> phase 4/5.
-- The round-4 migration is a delta on top of this file.
--
-- Provenance: the table definitions below are the stub's definitions, reviewed
-- against the Drift local schema and the Phase 2 documents. Policies added at
-- the end supersede the stub's illustrative policies.

-- ---------------------------------------------------------------------------
-- Phase 2 columns added to the Phase 1 tables
-- ---------------------------------------------------------------------------
alter table public.branches
  add column if not exists address text,
  add column if not exists phone text,
  add column if not exists is_active boolean not null default true,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists sync_seq bigint;

alter table public.user_profiles
  add column if not exists email text,
  add column if not exists username text,
  add column if not exists can_expense boolean not null default false,
  add column if not exists can_cancel_invoice boolean not null default false,
  add column if not exists can_inventory_ops boolean not null default false,
  add column if not exists can_override_14d_return boolean not null default false,
  add column if not exists can_return_set_part boolean not null default false,
  add column if not exists can_transfer_cashbox boolean not null default false,
  add column if not exists can_payout boolean not null default false,
  add column if not exists can_mark_transport_done boolean not null default false,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists sync_seq bigint;

alter table public.products
  add column if not exists manufacturer text,
  add column if not exists description text,
  add column if not exists color text,
  add column if not exists size text,
  add column if not exists model text,
  add column if not exists default_warranty_months int not null default 0,
  add column if not exists min_stock numeric(14,3) not null default 0,
  add column if not exists sync_seq bigint;

alter table public.product_costs
  add column if not exists sync_seq bigint;

alter table public.sales_invoices
  add column if not exists customer_id uuid,
  add column if not exists sale_type text not null default 'standard',
  add column if not exists status text not null default 'posted',
  add column if not exists converted_from_quotation_id uuid,
  add column if not exists reversal_of uuid,
  add column if not exists discount_reason text,
  add column if not exists remaining_piasters bigint not null default 0,
  add column if not exists credit_limit_exceeded_flagged boolean not null default false,
  add column if not exists below_cost_flagged boolean not null default false,
  add column if not exists late_period_flagged boolean not null default false,
  add column if not exists is_time_unverified boolean not null default false,
  -- Legacy round-3 header fields replaced by sales_invoice_services (round 4 #2).
  add column if not exists plumber_id uuid,
  add column if not exists commission_type text,
  add column if not exists commission_fixed_piasters bigint,
  add column if not exists commission_percent_basis_points int,
  add column if not exists plumber_commission_piasters bigint,
  add column if not exists delivery_fee_piasters bigint,
  add column if not exists driver_name text;

alter table public.sales_invoice_items
  add column if not exists parent_set_product_id uuid,
  add column if not exists allocated_set_price_piasters bigint,
  add column if not exists source_branch_id uuid,
  add column if not exists delivered_qty numeric(14,3) not null default 0,
  add column if not exists cancelled_qty numeric(14,3) not null default 0,
  add column if not exists returned_qty numeric(14,3) not null default 0,
  add column if not exists manual_price_override boolean not null default false,
  add column if not exists list_unit_price_piasters bigint,
  add column if not exists discount_piasters bigint not null default 0,
  add column if not exists warranty_months int not null default 0,
  add column if not exists warranty_start_date date,
  add column if not exists warranty_end_date date,
  add column if not exists updated_at timestamptz not null default now(),
  add column if not exists sync_seq bigint;

alter table public.stock_movements
  add column if not exists document_line_id uuid,
  add column if not exists reference_type text,
  add column if not exists created_by uuid references public.user_profiles(id),
  add column if not exists sync_seq bigint;

-- ---------------------------------------------------------------------------
-- Phase 2 base tables (minimal shapes used by the round-4 delta + RLS tests)
-- ---------------------------------------------------------------------------
create table if not exists public.app_config (
  id int primary key check (id = 1),
  min_sync_protocol_version int not null default 1,
  min_app_version text not null default '1.0.0',
  db_alert_pct int not null default 70,
  db_limit_bytes bigint not null default 524288000,
  commission_report_threshold_piasters bigint not null default 50000
);

create table if not exists public.invoice_settings (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid references public.branches(id),
  paper_size text not null default 'a4',
  store_name text,
  updated_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.workstation_counters (
  id uuid primary key default gen_random_uuid(),
  branch_id uuid references public.branches(id),
  workstation_code text unique,
  last_sync_at timestamptz,
  app_version text,
  sync_seq bigint
);

create table if not exists public.customers (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  name text,
  phone text,
  address text,
  notes text,
  is_contractor boolean not null default false,
  credit_limit_piasters bigint not null default 0,
  balance_piasters bigint not null default 0,
  is_archived_hidden boolean not null default false,
  last_activity_at timestamptz,
  sync_seq bigint
);

create table if not exists public.suppliers (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  name text,
  phone text,
  address text,
  notes text,
  balance_piasters bigint not null default 0,
  is_archived_hidden boolean not null default false,
  last_activity_at timestamptz,
  sync_seq bigint
);

create table if not exists public.plumbers (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  name text,
  phone text,
  notes text,
  balance_piasters bigint not null default 0,
  is_active boolean not null default true,
  sync_seq bigint
);

create table if not exists public.opening_balances (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  entity_type text not null,
  entity_id uuid,
  branch_id uuid references public.branches(id),
  quantity numeric(14,3),
  unit_cost_piasters bigint,
  effective_date date,
  status text not null default 'posted',
  reversal_of uuid,
  created_by uuid references public.user_profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.quotations (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  quote_number text unique,
  branch_id uuid references public.branches(id),
  customer_id uuid references public.customers(id),
  employee_id uuid references public.user_profiles(id),
  status text not null default 'open',
  total_piasters bigint not null default 0,
  converted_invoice_id uuid,
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.quotation_items (
  id uuid primary key default gen_random_uuid(),
  quotation_id uuid not null references public.quotations(id) on delete cascade,
  product_id uuid references public.products(id),
  quantity numeric(14,3) not null default 1,
  unit_price_piasters bigint not null default 0,
  line_total_piasters bigint not null default 0,
  updated_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.deliveries (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  invoice_id uuid references public.sales_invoices(id),
  branch_id uuid references public.branches(id),
  employee_id uuid references public.user_profiles(id),
  status text not null default 'posted',
  delivery_date timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.delivery_items (
  id uuid primary key default gen_random_uuid(),
  delivery_id uuid not null references public.deliveries(id) on delete cascade,
  invoice_item_id uuid references public.sales_invoice_items(id),
  product_id uuid references public.products(id),
  quantity numeric(14,3) not null check (quantity > 0),
  unit_price_piasters bigint not null default 0,
  updated_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.sales_payments (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  invoice_id uuid references public.sales_invoices(id),
  customer_id uuid references public.customers(id),
  branch_id uuid references public.branches(id),
  shift_id uuid,
  employee_id uuid references public.user_profiles(id),
  payment_method text,
  amount_piasters bigint not null check (amount_piasters > 0),
  direction text not null default 'inflow',
  is_deposit boolean not null default false,
  status text not null default 'posted',
  reversal_of uuid,
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.installment_schedules (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid references public.sales_invoices(id),
  opening_balance_id uuid references public.opening_balances(id),
  branch_id uuid references public.branches(id),
  customer_id uuid references public.customers(id),
  is_opening boolean not null default false,
  installment_no int not null default 1,
  due_date date,
  amount_piasters bigint not null default 0,
  paid_piasters bigint not null default 0,
  status text not null default 'pending',
  sync_seq bigint
);

create table if not exists public.sales_returns (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  return_number text unique,
  original_invoice_id uuid references public.sales_invoices(id),
  receiving_branch_id uuid references public.branches(id),
  shift_id uuid,
  employee_id uuid references public.user_profiles(id),
  reason text not null default 'return',
  status text not null default 'posted',
  refund_payment_method text not null default 'cash',
  total_return_piasters bigint not null default 0,
  sync_seq bigint
);

create table if not exists public.sales_return_items (
  id uuid primary key default gen_random_uuid(),
  return_id uuid not null references public.sales_returns(id) on delete cascade,
  original_item_id uuid references public.sales_invoice_items(id),
  product_id uuid references public.products(id),
  quantity numeric(14,3) not null check (quantity > 0),
  unit_refund_piasters bigint not null default 0,
  updated_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.purchases (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  purchase_number text unique,
  branch_id uuid references public.branches(id),
  supplier_id uuid references public.suppliers(id),
  shift_id uuid,
  employee_id uuid references public.user_profiles(id),
  status text not null default 'received',
  payment_method text,
  subtotal_piasters bigint not null default 0,
  discount_piasters bigint not null default 0,
  tax_piasters bigint not null default 0,
  total_piasters bigint not null default 0,
  paid_piasters bigint not null default 0,
  received_at timestamptz,
  client_created_at timestamptz not null default now(),
  server_created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.purchase_items (
  id uuid primary key default gen_random_uuid(),
  purchase_id uuid not null references public.purchases(id) on delete cascade,
  product_id uuid references public.products(id),
  quantity numeric(14,3) not null default 1,
  returned_qty numeric(14,3) not null default 0,
  unit_cost_piasters bigint not null default 0,
  net_unit_cost_piasters bigint not null default 0,
  line_total_piasters bigint not null default 0,
  updated_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.purchase_returns (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  return_number text unique,
  original_purchase_id uuid references public.purchases(id),
  branch_id uuid references public.branches(id),
  supplier_id uuid references public.suppliers(id),
  shift_id uuid,
  payment_method text,
  reason text,
  status text not null default 'posted',
  total_piasters bigint not null default 0,
  created_by uuid references public.user_profiles(id),
  server_created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.purchase_return_items (
  id uuid primary key default gen_random_uuid(),
  return_id uuid not null references public.purchase_returns(id) on delete cascade,
  original_purchase_item_id uuid references public.purchase_items(id),
  product_id uuid references public.products(id),
  quantity numeric(14,3) not null default 1,
  unit_cost_piasters bigint not null default 0,
  line_total_piasters bigint not null default 0,
  sync_seq bigint
);

create table if not exists public.supplier_payments (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  payment_number text unique,
  supplier_id uuid references public.suppliers(id),
  purchase_id uuid references public.purchases(id),
  branch_id uuid references public.branches(id),
  shift_id uuid,
  employee_id uuid references public.user_profiles(id),
  payment_method text,
  amount_piasters bigint not null check (amount_piasters > 0),
  status text not null default 'posted',
  notes text,
  client_created_at timestamptz not null default now(),
  server_created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.branch_transfers (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  transfer_number text unique,
  from_branch_id uuid references public.branches(id),
  to_branch_id uuid references public.branches(id),
  created_by uuid references public.user_profiles(id),
  received_by uuid references public.user_profiles(id),
  status text not null default 'in_transit',
  created_at timestamptz not null default now(),
  received_at timestamptz,
  sync_seq bigint
);

create table if not exists public.branch_transfer_items (
  id uuid primary key default gen_random_uuid(),
  transfer_id uuid not null references public.branch_transfers(id) on delete cascade,
  product_id uuid references public.products(id),
  quantity numeric(14,3) not null check (quantity > 0)
);

create table if not exists public.branch_transfer_item_costs (
  transfer_item_id uuid primary key references public.branch_transfer_items(id) on delete cascade,
  unit_cost_piasters bigint not null default 0,
  sync_seq bigint
);

create table if not exists public.cashbox_shifts (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  branch_id uuid references public.branches(id),
  opened_by uuid references public.user_profiles(id),
  closed_by uuid references public.user_profiles(id),
  status text not null default 'open',
  merged_into_shift_id uuid references public.cashbox_shifts(id),
  opening_cash_piasters bigint not null default 0,
  owner_cashout_total_piasters bigint not null default 0,
  expected_cash_piasters bigint,
  counted_cash_piasters bigint,
  difference_piasters bigint,
  electronic_totals_json jsonb not null default '{}'::jsonb,
  unsynced_pcs_acknowledged boolean not null default false,
  opened_at timestamptz not null default now(),
  closed_at timestamptz,
  sync_seq bigint
);

create table if not exists public.cashbox_movements (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid,
  branch_id uuid references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  original_local_shift_id uuid,
  employee_id uuid references public.user_profiles(id),
  payment_method text,
  direction text not null default 'in',
  amount_piasters bigint not null check (amount_piasters > 0),
  source_type text,
  source_id uuid,
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.cashbox_transfers (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  transfer_number text unique,
  branch_id uuid references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  direction text not null,
  payment_method text,
  amount_piasters bigint not null check (amount_piasters > 0),
  status text not null default 'posted',
  created_by uuid references public.user_profiles(id),
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.plumber_payouts (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  payout_number text unique,
  plumber_id uuid references public.plumbers(id),
  branch_id uuid references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  employee_id uuid references public.user_profiles(id),
  payment_method text,
  amount_piasters bigint not null check (amount_piasters > 0),
  status text not null default 'posted',
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.driver_payouts (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  payout_number text unique,
  driver_name text,
  branch_id uuid references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  employee_id uuid references public.user_profiles(id),
  invoice_id uuid references public.sales_invoices(id),
  payment_method text,
  amount_piasters bigint not null check (amount_piasters > 0),
  status text not null default 'posted',
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.expense_categories (
  id uuid primary key default gen_random_uuid(),
  name text unique,
  is_confidential_to_owner boolean not null default false,
  is_active boolean not null default true,
  updated_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.expenses (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  branch_id uuid references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  category_id uuid references public.expense_categories(id),
  employee_id uuid references public.user_profiles(id),
  payment_method text not null default 'cash',
  amount_piasters bigint not null check (amount_piasters > 0),
  status text not null default 'posted',
  notes text,
  expense_date date not null default current_date,
  server_created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.owner_withdrawals (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  branch_id uuid references public.branches(id),
  shift_id uuid references public.cashbox_shifts(id),
  owner_id uuid references public.user_profiles(id),
  amount_piasters bigint not null check (amount_piasters > 0),
  payment_method text,
  status text not null default 'posted',
  notes text,
  created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.accounts (
  code text primary key,
  name_ar text,
  name_en text,
  account_type text,
  normal_side text
);

create table if not exists public.accounting_periods (
  year_month text primary key,
  is_locked boolean not null default false,
  locked_by uuid references public.user_profiles(id),
  locked_at timestamptz
);

create table if not exists public.sync_conflicts (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid,
  conflict_type text,
  branch_id uuid references public.branches(id),
  actor_id uuid references public.user_profiles(id),
  payload jsonb not null default '{}'::jsonb,
  status text not null default 'pending',
  resolution_notes text,
  resolved_by uuid references public.user_profiles(id),
  created_at timestamptz not null default now(),
  resolved_at timestamptz
);

create table if not exists public.product_set_components (
  set_product_id uuid not null references public.products(id) on delete cascade,
  component_product_id uuid not null references public.products(id),
  quantity numeric(14,3) not null check (quantity > 0),
  updated_at timestamptz not null default now(),
  sync_seq bigint,
  primary key (set_product_id, component_product_id)
);

create table if not exists public.branch_stock_costs (
  branch_id uuid not null references public.branches(id),
  product_id uuid not null references public.products(id),
  wac_piasters bigint not null default 0,
  updated_at timestamptz not null default now(),
  sync_seq bigint,
  primary key (branch_id, product_id)
);

create table if not exists public.stock_movement_costs (
  movement_id uuid primary key references public.stock_movements(id) on delete cascade,
  unit_cost_piasters bigint not null default 0,
  sync_seq bigint
);

create table if not exists public.inventory_adjustments (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid unique,
  doc_number text unique,
  branch_id uuid references public.branches(id),
  doc_type text not null default 'adjustment',
  status text not null default 'posted',
  notes text,
  created_by uuid references public.user_profiles(id),
  client_created_at timestamptz not null default now(),
  server_created_at timestamptz not null default now(),
  sync_seq bigint
);

create table if not exists public.inventory_adjustment_items (
  id uuid primary key default gen_random_uuid(),
  adjustment_id uuid not null references public.inventory_adjustments(id) on delete cascade,
  product_id uuid references public.products(id),
  expected_qty numeric(14,3),
  counted_qty numeric(14,3),
  delta_qty numeric(14,3) not null default 0,
  reason text
);

create table if not exists public.inventory_adjustment_item_costs (
  adjustment_item_id uuid primary key references public.inventory_adjustment_items(id) on delete cascade,
  unit_cost_piasters bigint not null default 0,
  sync_seq bigint
);


-- ---------------------------------------------------------------------------
-- RLS hardening: every public table gets RLS, RPC-only writes and explicit
-- SELECT policies. Tables that already carry a Phase 1 / round-4 policy are
-- not listed again (permissive policies are ORed).
-- ---------------------------------------------------------------------------
do $$
declare
  t text;
begin
  for t in select tablename from pg_tables where schemaname = 'public'
  loop
    execute format('alter table public.%I enable row level security', t);
    execute format('revoke all on public.%I from anon, authenticated', t);
    execute format('grant select on public.%I to anon, authenticated', t);
  end loop;
end $$;

do $$
declare
  t text;
  owner_only text[] := array[
    'accounting_periods', 'archive_deletion_markers', 'archive_logs',
    'branch_stock_costs', 'branch_transfer_item_costs',
    'fiscal_year_closings', 'inventory_adjustment_item_costs',
    'owner_withdrawals', 'stock_movement_costs', 'sync_conflicts'
  ];
  read_auth text[] := array[
    'accounts', 'app_config', 'workstation_counters',
    'product_set_components', 'customers', 'suppliers', 'plumbers',
    'invoice_settings'
  ];
begin
  foreach t in array owner_only
  loop
    execute format(
      'create policy %I on public.%I for select to authenticated '
      'using (public.current_user_role() = ''owner'')',
      t || '_owner_only', t);
  end loop;
  foreach t in array read_auth
  loop
    execute format(
      'create policy %I on public.%I for select to authenticated '
      'using (auth.uid() is not null)',
      t || '_read_auth', t);
  end loop;
end $$;

-- Branch-scoped operational tables (Owner sees every branch).
do $$
declare
  pair record;
begin
  for pair in select * from (values
    ('cashbox_shifts', 'branch_id'),
    ('cashbox_transfers', 'branch_id'),
    ('sales_payments', 'branch_id'),
    ('installment_schedules', 'branch_id'),
    ('inventory_adjustments', 'branch_id'),
    ('deliveries', 'branch_id'),
    ('sales_returns', 'receiving_branch_id')
  ) as v(tbl, col)
  loop
    execute format(
      'create policy %I on public.%I for select to authenticated '
      'using (public.current_user_role() = ''owner'' '
      'or %I = public.current_user_branch())',
      pair.tbl || '_branch_scope', pair.tbl, pair.col);
  end loop;
end $$;

create policy quotations_branch_scope on public.quotations
  for select to authenticated
  using (
    public.current_user_role() = 'owner'
    or branch_id = public.current_user_branch()
  );

create policy branch_transfers_branch_scope on public.branch_transfers
  for select to authenticated
  using (
    public.current_user_role() = 'owner'
    or from_branch_id = public.current_user_branch()
    or to_branch_id = public.current_user_branch()
  );

-- Expenses: branch employees see non-confidential rows only.
create policy expenses_branch_scope on public.expenses
  for select to authenticated
  using (
    public.current_user_role() = 'owner'
    or (
      branch_id = public.current_user_branch()
      and (
        category_id is null
        or not exists (
          select 1 from public.expense_categories c
          where c.id = expenses.category_id
            and c.is_confidential_to_owner
        )
      )
    )
  );

create policy expense_categories_read on public.expense_categories
  for select to authenticated
  using (
    public.current_user_role() = 'owner'
    or not is_confidential_to_owner
  );

-- Purchasing group: Owner or a purchaser of the branch.
do $$
declare
  t text;
  purchasing text[] := array[
    'purchases', 'purchase_returns', 'supplier_payments'
  ];
begin
  foreach t in array purchasing
  loop
    execute format(
      'create policy %I on public.%I for select to authenticated '
      'using (public.current_user_role() = ''owner'' or '
      '(branch_id = public.current_user_branch() and exists ('
      'select 1 from public.user_profiles up '
      'where up.id = auth.uid() and up.can_purchase)))',
      t || '_purchaser_scope', t);
  end loop;
end $$;

-- Payouts: Owner or a cashier with can_payout on the branch.
do $$
declare
  t text;
begin
  foreach t in array array['driver_payouts', 'plumber_payouts']
  loop
    execute format(
      'create policy %I on public.%I for select to authenticated '
      'using (public.current_user_role() = ''owner'' or '
      '(branch_id = public.current_user_branch() and exists ('
      'select 1 from public.user_profiles up '
      'where up.id = auth.uid() and up.can_payout)))',
      t || '_payout_scope', t);
  end loop;
end $$;

-- Child tables follow their parent's visibility.
create policy branch_transfer_items_parent_scope on public.branch_transfer_items
  for select to authenticated
  using (exists (select 1 from public.branch_transfers t
                 where t.id = branch_transfer_items.transfer_id));

create policy inventory_adjustment_items_parent_scope on public.inventory_adjustment_items
  for select to authenticated
  using (exists (select 1 from public.inventory_adjustments a
                 where a.id = inventory_adjustment_items.adjustment_id));

create policy delivery_items_parent_scope on public.delivery_items
  for select to authenticated
  using (exists (select 1 from public.deliveries d
                 where d.id = delivery_items.delivery_id));

create policy sales_return_items_parent_scope on public.sales_return_items
  for select to authenticated
  using (exists (select 1 from public.sales_returns r
                 where r.id = sales_return_items.return_id));

create policy quotation_items_parent_scope on public.quotation_items
  for select to authenticated
  using (exists (select 1 from public.quotations q
                 where q.id = quotation_items.quotation_id));

create policy purchase_items_parent_scope on public.purchase_items
  for select to authenticated
  using (exists (select 1 from public.purchases p
                 where p.id = purchase_items.purchase_id));

create policy purchase_return_items_parent_scope on public.purchase_return_items
  for select to authenticated
  using (exists (select 1 from public.purchase_returns r
                 where r.id = purchase_return_items.return_id));

-- Sales documents are readable by every signed-in user in both branches: an
-- employee may return goods at either branch (Part 2 §3.1 / Part 4 §2.3, C4).
drop policy if exists sales_invoices_read_branch_or_owner on public.sales_invoices;
create policy sales_invoices_read_auth on public.sales_invoices
  for select to authenticated using (auth.uid() is not null);

drop policy if exists sales_invoice_items_read_via_invoice on public.sales_invoice_items;
create policy sales_invoice_items_read_auth on public.sales_invoice_items
  for select to authenticated using (auth.uid() is not null);
