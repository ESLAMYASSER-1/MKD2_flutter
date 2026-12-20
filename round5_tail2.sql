
-- C3: remove the DPAPI key blob column from local_security_state (blob is stored
-- only in a protected file outside the encrypted DB).
do $$
begin
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'local_security_state'
      and column_name = 'local_db_key_dpapi_blob'
  ) then
    alter table public.local_security_state drop column local_db_key_dpapi_blob;
  end if;
end $$;

-- sync_seq triggers for the new round-5 tables (drivers, sales_invoice_adjustments,
-- sales_invoice_line_set_components).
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

-- Row Level Security enabled on new tables that need policies.
alter table public.drivers enable row level security;
alter table public.sales_invoice_adjustments enable row level security;
alter table public.sales_invoice_line_set_components enable row level security;
alter table public.sales_invoice_adjustments
  drop policy if exists sales_invoice_adjustments_parent_scope on public.sales_invoice_adjustments;
create policy sales_invoice_adjustments_parent_scope on public.sales_invoice_adjustments
  for select to authenticated
  using (
    exists (
      select 1 from public.sales_invoices si
      where si.id = invoice_id
        and (private.current_user_role() = 'owner' or si.branch_id = private.current_user_branch())
    )
  );
alter table public.sales_invoice_line_set_components
  drop policy if exists sales_invoice_line_set_components_parent_scope on public.sales_invoice_line_set_components;
create policy sales_invoice_line_set_components_parent_scope on public.sales_invoice_line_set_components
  for select to authenticated
  using (
    exists (
      select 1 from public.sales_invoice_items ii
      where ii.id = invoice_item_id
        and (private.current_user_role() = 'owner' or ii.source_branch_id = private.current_user_branch())
    )
  );
