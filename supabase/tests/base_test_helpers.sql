-- Test-only helpers that used to live inside base_schema_stub.sql.
-- The party RPC proves that drivers/plumbers writes stay RPC-only.
create or replace function public.rpc_sync_party(
  p_kind text,
  p_name text,
  p_phone text default null
)
returns uuid
language plpgsql
security definer
set search_path = public
as $$
declare
  v_id uuid;
begin
  if auth.uid() is null then
    raise exception 'Unauthorized';
  end if;
  if p_kind = 'driver' then
    insert into public.drivers (name, phone) values (p_name, p_phone) returning id into v_id;
  elsif p_kind = 'plumber' then
    insert into public.plumbers (name, phone) values (p_name, p_phone) returning id into v_id;
  else
    raise exception 'Unsupported party kind %', p_kind;
  end if;
  return v_id;
end $$;

revoke all on function public.rpc_sync_party(text, text, text) from public;
grant execute on function public.rpc_sync_party(text, text, text) to authenticated;
