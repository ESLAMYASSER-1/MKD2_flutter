-- Pull coverage for every incrementally pulled table (27 tables).
--
-- Requirements for each table the client pulls:
--  * all columns the pull appliers read must exist (mirror columns plus the
--    local-owned presentation/reversal/return metadata columns the client
--    preserves when the server sends nulls);
--  * sync_seq must be non-null, maintained by a BEFORE INSERT OR UPDATE trigger
--    that unconditionally assigns `nextval('public.sync_seq')`, and unique per
--    row across all pulled tables so a pull page boundary can never split rows
--    that share one revision (the old RPCs wrote one v_seq into several rows);
--  * the old non-unique idx_<table>_sync_seq index is replaced by a UNIQUE one.
--
-- Idempotent: safe to re-run.

create sequence if not exists public.sync_seq;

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

-- ---- Mirror columns read by the pull appliers ------------------------------

alter table public.branch_stock
  add column if not exists reserved_qty numeric(14,3) not null default 0;

alter table public.journal_entries
  add column if not exists entry_number text,
  add column if not exists business_date date,
  add column if not exists posting_date date,
  add column if not exists period_month text,
  add column if not exists is_late_period_adjustment boolean not null default false,
  add column if not exists exclude_from_period_reports boolean not null default false,
  add column if not exists reversal_of uuid,
  add column if not exists sync_seq bigint;

alter table public.journal_lines
  add column if not exists party_type text,
  add column if not exists party_id uuid,
  add column if not exists sync_seq bigint;

alter table public.sales_returns
  add column if not exists returned_set_mode text,
  add column if not exists kept_commission_bearer text,
  add column if not exists kept_commission_reason text,
  add column if not exists delivery_refunded_piasters bigint not null default 0,
  add column if not exists commission_kept_piasters bigint not null default 0,
  add column if not exists commission_reversed_piasters bigint not null default 0,
  add column if not exists debt_reduced_piasters bigint not null default 0,
  add column if not exists cash_refund_piasters bigint not null default 0,
  add column if not exists client_created_at timestamptz,
  add column if not exists server_created_at timestamptz;

alter table public.purchases
  add column if not exists reversal_of uuid,
  add column if not exists reversed_by uuid,
  add column if not exists reversed_at timestamptz,
  add column if not exists reversal_reason text;

alter table public.purchase_returns
  add column if not exists reversal_of uuid,
  add column if not exists reversed_by uuid,
  add column if not exists reversed_at timestamptz,
  add column if not exists reversal_reason text;

alter table public.supplier_payments
  add column if not exists reversal_of uuid,
  add column if not exists reversed_by uuid,
  add column if not exists reversed_at timestamptz,
  add column if not exists reversal_reason text;

-- ---- Add sync_seq and backfill missing/non-positive values ----------------

do $$
declare
  pulled text[] := array[
    'products', 'branch_stock', 'branches', 'user_profiles',
    'invoice_settings', 'customers', 'suppliers', 'plumbers', 'drivers',
    'expense_categories', 'cashbox_shifts', 'cashbox_movements',
    'sales_invoices', 'sales_invoice_items', 'sales_payments',
    'payment_allocations', 'sales_returns', 'sales_return_items',
    'installment_schedules', 'purchases', 'purchase_items',
    'purchase_returns', 'purchase_return_items', 'supplier_payments',
    'supplier_payment_allocations', 'journal_entries', 'journal_lines'
  ];
  t text;
begin
  foreach t in array pulled
  loop
    execute format(
      'alter table public.%I add column if not exists sync_seq bigint', t
    );
    execute format(
      'update public.%I set sync_seq = nextval(''public.sync_seq'') '
      'where sync_seq is null or sync_seq <= 0',
      t
    );
  end loop;
end $$;

-- ---- Deduplicate sync_seq globally across the pulled tables ----------------
--
-- Rows sharing one revision inside a table can be lost at a page boundary, and
-- the old RPCs also reused one v_seq across parent/child tables. Keep the first
-- row of each revision and give every other duplicate a fresh value. Existing
-- unique values (already past a client's cursor) are left untouched.

create temporary table if not exists pg_temp.pull_sync_seq_rows (
  table_name text not null,
  row_ctid tid not null,
  sync_seq bigint not null,
  rn bigint
);

truncate pg_temp.pull_sync_seq_rows;

do $$
declare
  pulled text[] := array[
    'products', 'branch_stock', 'branches', 'user_profiles',
    'invoice_settings', 'customers', 'suppliers', 'plumbers', 'drivers',
    'expense_categories', 'cashbox_shifts', 'cashbox_movements',
    'sales_invoices', 'sales_invoice_items', 'sales_payments',
    'payment_allocations', 'sales_returns', 'sales_return_items',
    'installment_schedules', 'purchases', 'purchase_items',
    'purchase_returns', 'purchase_return_items', 'supplier_payments',
    'supplier_payment_allocations', 'journal_entries', 'journal_lines'
  ];
  t text;
begin
  foreach t in array pulled
  loop
    execute format(
      'insert into pg_temp.pull_sync_seq_rows (table_name, row_ctid, sync_seq) '
      'select %L, ctid, sync_seq from public.%I where sync_seq is not null',
      t, t
    );
  end loop;
end $$;

update pg_temp.pull_sync_seq_rows d
set rn = r.rn
from (
  select table_name,
         row_ctid,
         row_number() over (
           partition by sync_seq order by table_name, row_ctid
         ) as rn
  from pg_temp.pull_sync_seq_rows
) r
where d.table_name = r.table_name
  and d.row_ctid = r.row_ctid;

do $$
declare
  pulled text[] := array[
    'products', 'branch_stock', 'branches', 'user_profiles',
    'invoice_settings', 'customers', 'suppliers', 'plumbers', 'drivers',
    'expense_categories', 'cashbox_shifts', 'cashbox_movements',
    'sales_invoices', 'sales_invoice_items', 'sales_payments',
    'payment_allocations', 'sales_returns', 'sales_return_items',
    'installment_schedules', 'purchases', 'purchase_items',
    'purchase_returns', 'purchase_return_items', 'supplier_payments',
    'supplier_payment_allocations', 'journal_entries', 'journal_lines'
  ];
  t text;
  v_max bigint := 0;
  v_val bigint;
  v_last bigint;
  v_called boolean;
begin
  -- Make sure fresh values land above every existing revision, so clients
  -- whose cursor is already high still receive reassigned rows.
  foreach t in array pulled
  loop
    execute format('select max(sync_seq) from public.%I', t) into v_val;
    if v_val is not null and v_val > v_max then
      v_max := v_val;
    end if;
  end loop;
  select last_value, is_called into v_last, v_called from public.sync_seq;
  if v_max > 0 and (not v_called or v_last < v_max) then
    perform setval('public.sync_seq', v_max, true);
  end if;

  foreach t in array pulled
  loop
    execute format(
      'update public.%I tbl '
      'set sync_seq = nextval(''public.sync_seq'') '
      'from pg_temp.pull_sync_seq_rows d '
      'where d.table_name = %L and d.rn > 1 and tbl.ctid = d.row_ctid',
      t, t
    );
  end loop;
end $$;

drop table if exists pg_temp.pull_sync_seq_rows;

-- ---- Defaults, NOT NULL, unique indexes and sync_seq triggers -------------

do $$
declare
  pulled text[] := array[
    'products', 'branch_stock', 'branches', 'user_profiles',
    'invoice_settings', 'customers', 'suppliers', 'plumbers', 'drivers',
    'expense_categories', 'cashbox_shifts', 'cashbox_movements',
    'sales_invoices', 'sales_invoice_items', 'sales_payments',
    'payment_allocations', 'sales_returns', 'sales_return_items',
    'installment_schedules', 'purchases', 'purchase_items',
    'purchase_returns', 'purchase_return_items', 'supplier_payments',
    'supplier_payment_allocations', 'journal_entries', 'journal_lines'
  ];
  t text;
begin
  foreach t in array pulled
  loop
    execute format(
      'alter table public.%I alter column sync_seq '
      'set default nextval(''public.sync_seq'')',
      t
    );
    execute format(
      'alter table public.%I alter column sync_seq set not null', t
    );
    -- Replace the old non-unique index with a unique one.
    execute format(
      'drop index if exists public.%I', 'idx_' || t || '_sync_seq'
    );
    execute format(
      'create unique index if not exists %I on public.%I (sync_seq)',
      'idx_' || t || '_sync_seq', t
    );
    execute format(
      'drop trigger if exists %I on public.%I',
      'trg_' || t || '_sync_seq', t
    );
    execute format(
      'create trigger %I before insert or update on public.%I '
      'for each row execute function public.touch_sync_seq()',
      'trg_' || t || '_sync_seq', t
    );
  end loop;
end $$;
