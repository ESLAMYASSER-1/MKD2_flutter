-- Phase 2 Round 3 schema fixes:
-- 1) Archive foreign keys (Round 3 #4):
--    - fiscal_year_closings has composite PK (fiscal_year, branch_id).
--    - archive_logs stores (fiscal_year, branch_id) with a plain index and NO FK to
--      fiscal_year_closings (fixes invalid FK against composite PK and circular reference).
--    - The only FK between them is fiscal_year_closings.archive_log_id -> archive_logs(id)
--      ON DELETE SET NULL; the archive RPC validates the matching closing row exists.
-- 2) One root archive deletion marker per archived chain with cascade_rules (Round 3 #11).
-- 3) Direct table writes locked down for anon/authenticated; writes only via SECURITY DEFINER
--    RPCs with fixed search_path (Round 3 #5).

-- Shared sync_seq sequence used by all synced tables' BEFORE INSERT OR UPDATE triggers.
create sequence if not exists public.sync_seq;

-- Archive audit trail (one row per archived branch/year).
create table if not exists public.archive_logs (
  id uuid primary key default gen_random_uuid(),
  fiscal_year int not null,
  branch_id uuid not null references public.branches(id),
  cutoff_date date not null,
  chains_archived_count int not null default 0,
  rows_deleted_count int not null default 0,
  archive_location_1 text not null,
  archive_location_2 text not null,
  archive_sha256 text not null,
  verified_readable boolean not null default false,
  carried_forward_snapshot jsonb not null default '{}'::jsonb,
  approved_by uuid references auth.users(id),
  executed_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_archive_logs_fiscal_year_branch
  on public.archive_logs (fiscal_year, branch_id);

-- Year-end closing per branch/year. Composite PK; only FK direction is to archive_logs
-- (NO circular FK from archive_logs back to fiscal_year_closings).
create table if not exists public.fiscal_year_closings (
  fiscal_year int not null,
  branch_id uuid not null references public.branches(id),
  closing_entry_id uuid references public.journal_entries(id) on delete set null,
  original_closing_entry_id uuid not null,
  archive_log_id uuid references public.archive_logs(id) on delete set null,
  net_profit_piasters bigint not null default 0,
  closed_by uuid references auth.users(id),
  closed_at timestamptz not null default now(),
  primary key (fiscal_year, branch_id)
);

-- One marker per archived chain root (NOT one per deleted row).
create table if not exists public.archive_deletion_markers (
  id uuid primary key default gen_random_uuid(),
  archive_log_id uuid not null references public.archive_logs(id) on delete cascade,
  root_table text not null,
  root_record_id uuid not null,
  root_client_tx_uuid uuid,
  cascade_rules jsonb not null default '{}'::jsonb,
  deleted_at timestamptz not null default now(),
  sync_seq bigint not null default nextval('public.sync_seq'),
  unique (root_table, root_record_id)
);

-- Round 3 #5: no direct REST writes by anon or authenticated on ANY public table.
-- Clients only SELECT through RLS; every write goes through a SECURITY DEFINER RPC
-- with a fixed `set search_path = public`.
revoke insert, update, delete on all tables in schema public from anon, authenticated;

alter default privileges in schema public
  revoke insert, update, delete on tables from anon, authenticated;
