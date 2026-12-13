-- Phase 1 Feasibility Schema: Auth/RLS, Idempotent Offline Sale Sync,
-- Stock Ledger, Balanced Double-Entry Journal, and Deactivated-User Review.

create extension if not exists pgcrypto;
create extension if not exists pg_trgm;

-- 1. Branches
create table if not exists public.branches (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  created_at timestamptz not null default now()
);

-- 2. User profiles (maps Supabase auth.users -> app role & branch)
create table if not exists public.user_profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text not null,
  role text not null check (role in ('owner', 'employee')),
  branch_id uuid references public.branches(id),
  is_active boolean not null default true,
  can_sell_above_stock boolean not null default false,
  can_purchase boolean not null default false,
  created_at timestamptz not null default now()
);

-- Helper functions for RLS (security definer avoids RLS recursion)
create or replace function public.current_user_role()
returns text
language sql
stable
security definer
set search_path = public
as $$
  select role from public.user_profiles where id = auth.uid();
$$;

create or replace function public.current_user_branch()
returns uuid
language sql
stable
security definer
set search_path = public
as $$
  select branch_id from public.user_profiles where id = auth.uid();
$$;

-- 3. Products (public catalog fields without purchase cost)
create table if not exists public.products (
  id uuid primary key default gen_random_uuid(),
  code text not null unique,
  name text not null,
  category text not null default 'عام',
  unit text not null default 'قطعة',
  selling_price_piasters bigint not null check (selling_price_piasters >= 0),
  contractor_price_piasters bigint not null check (contractor_price_piasters >= 0),
  is_active boolean not null default true,
  updated_at timestamptz not null default now()
);

create index if not exists idx_products_name_trgm
  on public.products using gin (name gin_trgm_ops);

-- 4. Product purchase costs (restricted by RLS: Owner or permitted purchaser only)
create table if not exists public.product_costs (
  product_id uuid primary key references public.products(id) on delete cascade,
  default_purchase_price_piasters bigint not null check (default_purchase_price_piasters >= 0),
  updated_at timestamptz not null default now()
);

-- 5. Branch stock & weighted average cost
create table if not exists public.branch_stock (
  branch_id uuid not null references public.branches(id),
  product_id uuid not null references public.products(id),
  quantity numeric(14, 3) not null default 0,
  wac_piasters bigint not null default 0 check (wac_piasters >= 0),
  updated_at timestamptz not null default now(),
  primary key (branch_id, product_id)
);

-- 6. Sales invoices (idempotent via client_tx_uuid)
create sequence if not exists public.sync_seq;

create table if not exists public.sales_invoices (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid not null unique,
  invoice_number text not null unique,
  branch_id uuid not null references public.branches(id),
  employee_id uuid not null references public.user_profiles(id),
  subtotal_piasters bigint not null check (subtotal_piasters >= 0),
  discount_piasters bigint not null default 0 check (discount_piasters >= 0),
  tax_piasters bigint not null default 0 check (tax_piasters = 0),
  total_piasters bigint not null check (total_piasters >= 0),
  paid_piasters bigint not null check (paid_piasters >= 0),
  totals_mismatch_flagged boolean not null default false,
  stock_shortage_flagged boolean not null default false,
  requires_owner_review boolean not null default false,
  review_reason text,
  sync_protocol_version int not null default 1,
  client_created_at timestamptz not null,
  server_created_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_sales_invoices_sync_seq on public.sales_invoices(sync_seq);
create index if not exists idx_sales_invoices_branch_date on public.sales_invoices(branch_id, server_created_at);

create table if not exists public.sales_invoice_items (
  id uuid primary key default gen_random_uuid(),
  invoice_id uuid not null references public.sales_invoices(id) on delete cascade,
  product_id uuid not null references public.products(id),
  quantity numeric(14, 3) not null check (quantity > 0),
  unit_price_piasters bigint not null check (unit_price_piasters >= 0),
  line_total_piasters bigint not null check (line_total_piasters >= 0),
  cost_piasters_at_sale bigint not null default 0
);

-- 7. Stock movements ledger
create table if not exists public.stock_movements (
  id uuid primary key default gen_random_uuid(),
  client_tx_uuid uuid not null,
  branch_id uuid not null references public.branches(id),
  product_id uuid not null references public.products(id),
  delta_qty numeric(14, 3) not null,
  movement_type text not null check (movement_type in ('sale', 'purchase', 'return', 'transfer', 'adjustment', 'opening')),
  reference_id uuid not null,
  created_at timestamptz not null default now()
);

create index if not exists idx_stock_movements_branch_prod on public.stock_movements(branch_id, product_id, created_at);

-- 8. Double-entry journal (Owner only via RLS)
create table if not exists public.journal_entries (
  id uuid primary key default gen_random_uuid(),
  reference_type text not null,
  reference_id uuid not null,
  branch_id uuid not null references public.branches(id),
  description text not null,
  created_by uuid not null references public.user_profiles(id),
  created_at timestamptz not null default now()
);

create table if not exists public.journal_lines (
  id uuid primary key default gen_random_uuid(),
  entry_id uuid not null references public.journal_entries(id) on delete cascade,
  account_code text not null,
  debit_piasters bigint not null default 0 check (debit_piasters >= 0),
  credit_piasters bigint not null default 0 check (credit_piasters >= 0),
  check ((debit_piasters > 0 and credit_piasters = 0) or (credit_piasters > 0 and debit_piasters = 0))
);

-- 9. Audit log (Owner only via RLS)
create table if not exists public.audit_log (
  id uuid primary key default gen_random_uuid(),
  actor_id uuid references public.user_profiles(id),
  action text not null,
  entity_type text not null,
  entity_id uuid,
  details jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);

-- Enable Row Level Security on all tables
alter table public.branches enable row level security;
alter table public.user_profiles enable row level security;
alter table public.products enable row level security;
alter table public.product_costs enable row level security;
alter table public.branch_stock enable row level security;
alter table public.sales_invoices enable row level security;
alter table public.sales_invoice_items enable row level security;
alter table public.stock_movements enable row level security;
alter table public.journal_entries enable row level security;
alter table public.journal_lines enable row level security;
alter table public.audit_log enable row level security;

-- RLS Policies
create policy "branches_read_auth" on public.branches
  for select to authenticated using (true);

create policy "profiles_read_own_or_owner" on public.user_profiles
  for select to authenticated
  using (id = auth.uid() or public.current_user_role() = 'owner');

create policy "products_read_auth" on public.products
  for select to authenticated using (true);

create policy "product_costs_owner_or_purchaser" on public.product_costs
  for select to authenticated
  using (
    public.current_user_role() = 'owner'
    or exists (
      select 1 from public.user_profiles up
      where up.id = auth.uid() and up.can_purchase = true and up.is_active = true
    )
  );

create policy "branch_stock_read_auth" on public.branch_stock
  for select to authenticated using (true);

create policy "sales_invoices_read_branch_or_owner" on public.sales_invoices
  for select to authenticated
  using (
    public.current_user_role() = 'owner'
    or branch_id = public.current_user_branch()
  );

create policy "sales_invoice_items_read_via_invoice" on public.sales_invoice_items
  for select to authenticated
  using (
    exists (
      select 1 from public.sales_invoices si
      where si.id = invoice_id
        and (public.current_user_role() = 'owner' or si.branch_id = public.current_user_branch())
    )
  );

create policy "stock_movements_read_auth" on public.stock_movements
  for select to authenticated using (true);

-- STRICT OWNER-ONLY FINANCIAL & AUDIT TABLES (Employees get 0 rows)
create policy "journal_entries_owner_only" on public.journal_entries
  for select to authenticated
  using (public.current_user_role() = 'owner');

create policy "journal_lines_owner_only" on public.journal_lines
  for select to authenticated
  using (public.current_user_role() = 'owner');

create policy "audit_log_owner_only" on public.audit_log
  for select to authenticated
  using (public.current_user_role() = 'owner');

-- Atomic Idempotent RPC for Offline Sale Sync
create or replace function public.sync_offline_sale(
  p_client_tx_uuid uuid,
  p_invoice_number text,
  p_branch_id uuid,
  p_discount_piasters bigint,
  p_paid_piasters bigint,
  p_client_total_piasters bigint,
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
  v_existing public.sales_invoices%rowtype;
  v_invoice_id uuid;
  v_item jsonb;
  v_product_id uuid;
  v_qty numeric(14, 3);
  v_unit_price bigint;
  v_line_total bigint;
  v_subtotal bigint := 0;
  v_server_total bigint := 0;
  v_wac bigint;
  v_new_qty numeric(14, 3);
  v_total_cogs bigint := 0;
  v_shortage boolean := false;
  v_mismatch boolean := false;
  v_review boolean := false;
  v_review_reason text := null;
  v_entry_id uuid;
  v_credit_remaining bigint;
begin
  if v_uid is null then
    raise exception 'Unauthorized';
  end if;

  select * into v_profile from public.user_profiles where id = v_uid;
  if not found then
    raise exception 'User profile missing';
  end if;

  if p_sync_protocol_version < 1 then
    raise exception 'Unsupported sync protocol version';
  end if;

  -- Idempotency check: never duplicate an already-committed offline sale
  select * into v_existing from public.sales_invoices where client_tx_uuid = p_client_tx_uuid;
  if found then
    return jsonb_build_object(
      'status', 'already_committed',
      'invoice_id', v_existing.id,
      'invoice_number', v_existing.invoice_number,
      'server_created_at', v_existing.server_created_at,
      'sync_seq', v_existing.sync_seq,
      'stock_shortage_flagged', v_existing.stock_shortage_flagged,
      'requires_owner_review', v_existing.requires_owner_review
    );
  end if;

  if jsonb_typeof(p_items) <> 'array' or jsonb_array_length(p_items) = 0 then
    raise exception 'Invoice must contain at least one item';
  end if;

  if p_discount_piasters < 0 or p_paid_piasters < 0 then
    raise exception 'Negative monetary values are not allowed';
  end if;

  -- Deactivated user pending operation rule (Section 6): accept & flag for owner review
  if v_profile.is_active = false then
    v_review := true;
    v_review_reason := 'deactivated_user_pending_sync';
  end if;

  -- Compute subtotal server-side
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_qty := (v_item->>'quantity')::numeric(14, 3);
    v_unit_price := (v_item->>'unit_price_piasters')::bigint;
    if v_qty <= 0 or v_unit_price < 0 then
      raise exception 'Invalid item quantity or unit price';
    end if;
    v_line_total := round(v_qty * v_unit_price)::bigint;
    v_subtotal := v_subtotal + v_line_total;
  end loop;

  v_server_total := greatest(0, v_subtotal - p_discount_piasters);
  if v_server_total <> p_client_total_piasters then
    v_mismatch := true;
    v_review := true;
    v_review_reason := coalesce(v_review_reason || '; ', '') || 'client_server_total_mismatch';
  end if;

  -- Keep printed total authoritative on invoice if mismatched (Section 4), flag for owner
  insert into public.sales_invoices (
    client_tx_uuid, invoice_number, branch_id, employee_id,
    subtotal_piasters, discount_piasters, tax_piasters, total_piasters, paid_piasters,
    totals_mismatch_flagged, stock_shortage_flagged, requires_owner_review, review_reason,
    sync_protocol_version, client_created_at
  ) values (
    p_client_tx_uuid, p_invoice_number, p_branch_id, v_uid,
    v_subtotal, p_discount_piasters, 0, p_client_total_piasters, p_paid_piasters,
    v_mismatch, false, v_review, v_review_reason,
    p_sync_protocol_version, p_client_created_at
  ) returning id into v_invoice_id;

  -- Apply stock movements & compute authoritative COGS
  for v_item in select * from jsonb_array_elements(p_items)
  loop
    v_product_id := (v_item->>'product_id')::uuid;
    v_qty := (v_item->>'quantity')::numeric(14, 3);
    v_unit_price := (v_item->>'unit_price_piasters')::bigint;
    v_line_total := round(v_qty * v_unit_price)::bigint;

    insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
    values (p_branch_id, v_product_id, 0, 0)
    on conflict (branch_id, product_id) do nothing;

    select wac_piasters, quantity - v_qty
      into v_wac, v_new_qty
    from public.branch_stock
    where branch_id = p_branch_id and product_id = v_product_id
    for update;

    if v_new_qty < 0 then
      v_shortage := true;
    end if;

    update public.branch_stock
    set quantity = v_new_qty, updated_at = now()
    where branch_id = p_branch_id and product_id = v_product_id;

    insert into public.sales_invoice_items (
      invoice_id, product_id, quantity, unit_price_piasters, line_total_piasters, cost_piasters_at_sale
    ) values (
      v_invoice_id, v_product_id, v_qty, v_unit_price, v_line_total, v_wac
    );

    insert into public.stock_movements (
      client_tx_uuid, branch_id, product_id, delta_qty, movement_type, reference_id
    ) values (
      p_client_tx_uuid, p_branch_id, v_product_id, -v_qty, 'sale', v_invoice_id
    );

    v_total_cogs := v_total_cogs + round(v_qty * v_wac)::bigint;
  end loop;

  if v_shortage then
    update public.sales_invoices
    set stock_shortage_flagged = true,
        requires_owner_review = true,
        review_reason = coalesce(review_reason || '; ', '') || 'negative_stock_shortage'
    where id = v_invoice_id;
  end if;

  -- Balanced Double-Entry Journal (Cash + Receivables = Revenue; COGS = Inventory)
  insert into public.journal_entries (reference_type, reference_id, branch_id, description, created_by)
  values ('sale', v_invoice_id, p_branch_id, 'فاتورة مبيعات رقم ' || p_invoice_number, v_uid)
  returning id into v_entry_id;

  if p_paid_piasters > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1101_CASH', least(p_paid_piasters, p_client_total_piasters), 0);
  end if;

  v_credit_remaining := greatest(0, p_client_total_piasters - p_paid_piasters);
  if v_credit_remaining > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '1201_AR', v_credit_remaining, 0);
  end if;

  if p_client_total_piasters > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values (v_entry_id, '4101_SALES_REV', 0, p_client_total_piasters);
  end if;

  if v_total_cogs > 0 then
    insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
    values
      (v_entry_id, '5101_COGS', v_total_cogs, 0),
      (v_entry_id, '1301_INVENTORY', 0, v_total_cogs);
  end if;

  if v_shortage or v_review then
    insert into public.audit_log (actor_id, action, entity_type, entity_id, details)
    values (
      v_uid,
      'sync_sale_flagged',
      'sales_invoice',
      v_invoice_id,
      jsonb_build_object(
        'stock_shortage', v_shortage,
        'requires_owner_review', v_review,
        'review_reason', v_review_reason
      )
    );
  end if;

  return jsonb_build_object(
    'status', 'committed',
    'invoice_id', v_invoice_id,
    'invoice_number', p_invoice_number,
    'server_created_at', now(),
    'stock_shortage_flagged', v_shortage,
    'requires_owner_review', v_review
  );
end;
$$;
