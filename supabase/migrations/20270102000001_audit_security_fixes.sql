-- Forward security hardening migration addressing audit findings BE-01 & BE-03.
-- Safe to apply idempotently without rewriting historical migrations.

-- BE-01: Remove accidental SELECT grants to anon on public.drivers and
-- public.sales_invoice_services.
revoke all on table public.drivers from anon;
revoke all on table public.sales_invoice_services from anon;

-- BE-03: Ensure SECURITY DEFINER sync RPCs do not retain default PUBLIC
-- execute privileges. Use a DO block so signatures are matched dynamically.
do $$
declare
  fn record;
  target_names text[] := array[
    'rpc_sync_invoice_settings',
    'rpc_sync_shift_open_close',
    'rpc_sync_delivery',
    'rpc_sync_document_reversal',
    'rpc_sync_installments',
    'rpc_sync_payment'
  ];
begin
  for fn in
    select p.oid::regprocedure as sig
    from pg_proc p
    join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'public'
      and p.proname = any(target_names)
  loop
    execute format('revoke all on function %s from public', fn.sig);
    execute format('revoke all on function %s from anon', fn.sig);
    execute format('grant execute on function %s to authenticated', fn.sig);
  end loop;
end $$;
