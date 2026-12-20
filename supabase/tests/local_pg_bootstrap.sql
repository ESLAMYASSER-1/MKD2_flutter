-- Local PostgreSQL bootstrap for verifying the Supabase migrations without a
-- Supabase project. Creates the auth schema/roles that Supabase provides.
-- Run before the Phase 1 migration:
--   psql -v ON_ERROR_STOP=1 -f supabase/tests/local_pg_bootstrap.sql

create schema if not exists auth;

create table if not exists auth.users (
  id uuid primary key,
  email text unique,
  created_at timestamptz not null default now()
);

-- Same contract as Supabase auth.uid(): reads the JWT claims set by PostgREST
-- (request.jwt.claims) or the legacy per-claim setting.
create or replace function auth.uid()
returns uuid
language sql
stable
as $$
  select nullif(coalesce(
    current_setting('request.jwt.claim.sub', true),
    (nullif(current_setting('request.jwt.claims', true), '')::jsonb ->> 'sub')
  ), '')::uuid
$$;

do $$
begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then
    create role anon nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then
    create role authenticated nologin;
  end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then
    create role service_role nologin bypassrls;
  end if;
end $$;

grant usage on schema auth to anon, authenticated, service_role;
grant execute on function auth.uid() to anon, authenticated, service_role;
