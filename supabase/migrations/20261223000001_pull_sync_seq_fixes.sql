-- Pull sync_seq fixes.
--
-- branch_stock is pulled by the client but never had a sync_seq column, so the
-- transport fell back to bootstrap mode and re-read the same page forever.
-- sales_invoices had the column but no trigger, so updates (payments, returns)
-- never reached other PCs.

alter table public.branch_stock add column if not exists sync_seq bigint;

update public.branch_stock
set sync_seq = nextval('public.sync_seq')
where sync_seq is null;

create index if not exists idx_branch_stock_sync_seq
  on public.branch_stock (sync_seq);

drop trigger if exists trg_branch_stock_sync_seq on public.branch_stock;
create trigger trg_branch_stock_sync_seq
  before insert or update on public.branch_stock
  for each row execute function public.touch_sync_seq();

drop trigger if exists trg_sales_invoices_sync_seq on public.sales_invoices;
create trigger trg_sales_invoices_sync_seq
  before insert or update on public.sales_invoices
  for each row execute function public.touch_sync_seq();
