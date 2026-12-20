-- Round-5 tail fragment (kept in sync with the tail of
-- supabase/migrations/20261220000001_phase2_round4_schema_fixes.sql).
--
-- D8: there is no DROP COLUMN on public.local_security_state here. It is a local
-- Drift table; the DPAPI blob column is removed in the Drift schema
-- (lib/data/local/phase1_db.dart) and its migration test, not in server SQL.

-- sync_seq triggers for the new round-5 tables (drivers, sales_invoice_adjustments,
-- sales_invoice_line_set_components, sales_invoice_line_set_component_costs).
drop trigger if exists trg_drivers_sync_seq on public.drivers;
create trigger trg_drivers_sync_seq
  before insert or update on public.drivers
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

-- Row Level Security enabled on new tables that need policies.
alter table public.drivers enable row level security;
alter table public.sales_invoice_adjustments enable row level security;
alter table public.sales_invoice_line_set_components enable row level security;
alter table public.sales_invoice_line_set_component_costs enable row level security;

-- D4: drivers is a shared directory; reads for every authenticated user, writes RPC-only.
drop policy if exists drivers_read_auth on public.drivers;
create policy drivers_read_auth on public.drivers
  for select to authenticated
  using (true);

-- D4: parent-invoice scope (same predicate as the sales_invoices SELECT policy).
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

-- D5: Set component cost is Owner-only in its own companion table.
drop policy if exists sales_invoice_line_set_component_costs_owner_only on public.sales_invoice_line_set_component_costs;
create policy sales_invoice_line_set_component_costs_owner_only on public.sales_invoice_line_set_component_costs
  for select to authenticated
  using (private.current_user_role() = 'owner');
