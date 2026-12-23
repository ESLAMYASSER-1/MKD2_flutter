-- Plumbers and drivers can be added/edited from the app.
--
-- rpc_sync_party handled only customers and suppliers, while plumbers and
-- drivers are server-owned and have no other write path. The two new branches
-- upsert the directory row (name/phone/notes) without touching balances.
--
-- Same signature as the version in 20261222000001, so privileges are kept.
create or replace function public.rpc_sync_party(
  party_type text,
  id uuid,
  name text,
  phone text default null,
  address text default null,
  notes text default null,
  credit_limit_piasters bigint default null,
  is_contractor boolean default null,
  opening_balance_piasters bigint default null
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_uid uuid := auth.uid();
  v_profile public.user_profiles%rowtype;
  v_party_id uuid := id;
  v_name text := name;
  v_phone text := phone;
  v_address text := address;
  v_notes text := notes;
  v_credit_limit bigint := credit_limit_piasters;
  v_is_contractor boolean := is_contractor;
  v_opening bigint := opening_balance_piasters;
  v_seq bigint;
  v_branch_id uuid;
  v_entry_id uuid;
  v_is_new boolean := false;
  v_current public.customers%rowtype;
  v_plumber public.plumbers%rowtype;
  v_driver public.drivers%rowtype;
begin
  if v_uid is null then raise exception 'Unauthorized'; end if;
  select * into v_profile from public.user_profiles up where up.id = v_uid;
  if not found then raise exception 'User profile missing'; end if;
  if party_type not in ('customer', 'supplier', 'plumber', 'driver') then
    raise exception 'Invalid party type';
  end if;
  if v_opening is not null and v_opening <> 0 and v_profile.role <> 'owner' then
    raise exception 'Opening balances are Owner-only';
  end if;

  if party_type = 'customer' then
    select * into v_current from public.customers c where c.id = v_party_id;
    if found then
      if v_profile.role <> 'owner' and (
        (v_credit_limit is not null and v_credit_limit <> v_current.credit_limit_piasters)
        or (v_is_contractor is not null and v_is_contractor <> v_current.is_contractor)
      ) then
        raise exception 'Protected customer fields are Owner-only';
      end if;
      v_seq := nextval('public.sync_seq');
      update public.customers set
        name = coalesce(v_name, public.customers.name),
        phone = v_phone,
        address = v_address,
        notes = v_notes,
        credit_limit_piasters = case when v_profile.role = 'owner'
          then coalesce(v_credit_limit, public.customers.credit_limit_piasters)
          else public.customers.credit_limit_piasters end,
        is_contractor = case when v_profile.role = 'owner'
          then coalesce(v_is_contractor, public.customers.is_contractor)
          else public.customers.is_contractor end,
        last_activity_at = now(),
        sync_seq = v_seq
      where customers.id = v_party_id;
    else
      if v_profile.role <> 'owner' and (
        coalesce(v_credit_limit, 0) <> 0 or coalesce(v_is_contractor, false)
      ) then
        raise exception 'Protected customer fields are Owner-only';
      end if;
      v_is_new := true;
      v_seq := nextval('public.sync_seq');
      insert into public.customers (
        id, name, phone, address, notes, credit_limit_piasters,
        is_contractor, balance_piasters, last_activity_at, sync_seq
      ) values (
        v_party_id, v_name, v_phone, v_address, v_notes,
        coalesce(v_credit_limit, 0), coalesce(v_is_contractor, false), 0,
        now(), v_seq
      );
    end if;
  elsif party_type = 'supplier' then
    select * into v_current from public.customers c where false;
    v_seq := nextval('public.sync_seq');
    insert into public.suppliers (
      id, name, phone, address, notes, balance_piasters, last_activity_at, sync_seq
    ) values (
      v_party_id, v_name, v_phone, v_address, v_notes, 0, now(), v_seq
    )
    on conflict (id) do update set
      name = coalesce(excluded.name, public.suppliers.name),
      phone = excluded.phone,
      address = excluded.address,
      notes = excluded.notes,
      last_activity_at = now(),
      sync_seq = excluded.sync_seq;
  elsif party_type = 'plumber' then
    select * into v_plumber from public.plumbers where plumbers.id = v_party_id;
    if found then
      update public.plumbers set
        name = coalesce(v_name, public.plumbers.name),
        phone = v_phone,
        notes = v_notes
      where plumbers.id = v_party_id;
    else
      insert into public.plumbers (id, name, phone, notes)
      values (v_party_id, v_name, v_phone, v_notes);
    end if;
  elsif party_type = 'driver' then
    select * into v_driver from public.drivers where drivers.id = v_party_id;
    if found then
      update public.drivers set
        name = coalesce(v_name, public.drivers.name),
        phone = v_phone
      where drivers.id = v_party_id;
    else
      insert into public.drivers (id, name, phone)
      values (v_party_id, v_name, v_phone);
    end if;
  end if;

  if v_opening is not null and v_opening <> 0 then
    if not v_is_new then
      raise exception 'Opening balance can only be set when the party is created';
    end if;
    v_branch_id := v_profile.branch_id;
    if v_branch_id is null then
      select b.id into v_branch_id from public.branches b order by b.code limit 1;
    end if;
    if v_branch_id is null then
      raise exception 'A branch is required for the opening balance';
    end if;
    insert into public.journal_entries (
      reference_type, reference_id, branch_id, description, created_by
    ) values ('opening_balance', v_party_id, v_branch_id, 'رصيد افتتاحي', v_uid)
    returning journal_entries.id into v_entry_id;

    if party_type = 'customer' then
      update public.customers
      set balance_piasters = balance_piasters + v_opening
      where customers.id = v_party_id;
      if v_opening > 0 then
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '1201', v_opening, 0),
               (v_entry_id, '3101', 0, v_opening);
      else
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '3101', -v_opening, 0),
               (v_entry_id, '1201', 0, -v_opening);
      end if;
    else
      update public.suppliers
      set balance_piasters = balance_piasters + v_opening
      where suppliers.id = v_party_id;
      if v_opening > 0 then
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '3101', v_opening, 0),
               (v_entry_id, '2101', 0, v_opening);
      else
        insert into public.journal_lines (entry_id, account_code, debit_piasters, credit_piasters)
        values (v_entry_id, '2101', -v_opening, 0),
               (v_entry_id, '3101', 0, -v_opening);
      end if;
    end if;
  end if;

  return jsonb_build_object('status', 'committed', 'party_type', party_type,
    'id', v_party_id, 'sync_seq', v_seq);
end $$;