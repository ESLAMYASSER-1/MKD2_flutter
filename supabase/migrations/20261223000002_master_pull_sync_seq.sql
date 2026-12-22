-- Master tables pulled by the client (branch and employee names, pickers,
-- invoice settings, categories) need a non-null, trigger-maintained sync_seq,
-- otherwise incremental pulls never see them.

do $$
declare
  t text;
begin
  foreach t in array array[
    'branches', 'user_profiles', 'invoice_settings', 'customers',
    'suppliers', 'plumbers', 'drivers', 'expense_categories'
  ]
  loop
    execute format('alter table public.%I add column if not exists sync_seq bigint', t);
    execute format(
      'update public.%I set sync_seq = nextval(''public.sync_seq'') where sync_seq is null',
      t);
    execute format('create index if not exists %I on public.%I (sync_seq)',
      'idx_' || t || '_sync_seq', t);
    execute format('drop trigger if exists %I on public.%I',
      'trg_' || t || '_sync_seq', t);
    execute format(
      'create trigger %I before insert or update on public.%I '
      'for each row execute function public.touch_sync_seq()',
      'trg_' || t || '_sync_seq', t);
  end loop;
end $$;
