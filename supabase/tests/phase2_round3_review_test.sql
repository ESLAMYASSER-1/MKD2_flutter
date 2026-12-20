-- Phase 2 Round 3 SQL acceptance tests (run in Supabase SQL Editor / psql against
-- a database with migrations applied; does not modify production rows).
--
-- Covers:
--   #4 Archive foreign keys: composite PK (fiscal_year, branch_id), no archive_logs -> closings FK,
--      no circular reference, fiscal_year_closings.archive_log_id -> archive_logs(id).
--   #5 Direct REST write lockdown: anon/authenticated have no INSERT/UPDATE/DELETE on public tables.
--   #11 archive_deletion_markers stores one root marker per archived chain with cascade_rules.

do $$
declare
  v_pk_cols text;
  v_archive_logs_fk_to_closings int;
  v_closings_fk_to_archive int;
  v_missing_revoke text;
  v_markers_cols text;
begin
  -- #4: fiscal_year_closings composite primary key (fiscal_year, branch_id)
  select string_agg(a.attname, ',' order by a.attnum)
    into v_pk_cols
  from pg_index i
  join pg_attribute a on a.attrelid = i.indrelid and a.attnum = any(i.indkey)
  where i.indrelid = 'public.fiscal_year_closings'::regclass
    and i.indisprimary;
  if v_pk_cols is distinct from 'fiscal_year,branch_id' then
    raise exception 'fiscal_year_closings PK expected fiscal_year,branch_id but found %', v_pk_cols;
  end if;

  -- #4: archive_logs must NOT reference fiscal_year_closings (no circular FK)
  select count(*)
    into v_archive_logs_fk_to_closings
  from pg_constraint c
  where c.conrelid = 'public.archive_logs'::regclass
    and c.contype = 'f'
    and c.confrelid = 'public.fiscal_year_closings'::regclass;
  if v_archive_logs_fk_to_closings <> 0 then
    raise exception 'archive_logs must not have an FK to fiscal_year_closings';
  end if;

  -- #4: only FK direction is fiscal_year_closings.archive_log_id -> archive_logs(id)
  select count(*)
    into v_closings_fk_to_archive
  from pg_constraint c
  join pg_attribute a on a.attrelid = c.conrelid and a.attnum = any(c.conkey)
  where c.conrelid = 'public.fiscal_year_closings'::regclass
    and c.contype = 'f'
    and c.confrelid = 'public.archive_logs'::regclass
    and a.attname = 'archive_log_id';
  if v_closings_fk_to_archive <> 1 then
    raise exception 'fiscal_year_closings.archive_log_id -> archive_logs FK missing';
  end if;

  -- #5: anon & authenticated must not hold INSERT/UPDATE/DELETE on any public table
  select string_agg(t.table_name || ':' || p.privilege_type, ', ')
    into v_missing_revoke
  from information_schema.tables t
  cross join (values ('anon'), ('authenticated')) r(role_name)
  cross join (values ('INSERT'), ('UPDATE'), ('DELETE')) p(privilege_type)
  where t.table_schema = 'public'
    and t.table_type = 'BASE TABLE'
    and has_table_privilege(r.role_name, format('public.%I', t.table_name), p.privilege_type);
  if v_missing_revoke is not null then
    raise exception 'Direct write privileges still granted: %', v_missing_revoke;
  end if;

  -- #11: root marker shape
  select string_agg(column_name, ',' order by ordinal_position)
    into v_markers_cols
  from information_schema.columns
  where table_schema = 'public' and table_name = 'archive_deletion_markers';
  if v_markers_cols not like '%root_table%'
     or v_markers_cols not like '%root_record_id%'
     or v_markers_cols not like '%cascade_rules%' then
    raise exception 'archive_deletion_markers missing root-cascade columns: %', v_markers_cols;
  end if;

  raise notice 'Phase 2 Round 3 schema/FK/lockdown checks passed.';
end
$$;
