-- Phase 4: Owner-only online product upsert used by the POS PC.
--
-- Additive and idempotent on purpose: the round-4 migration may still be
-- pending on a project, so this file only adds what the product editor needs.
-- The RPC validates the unique code, writes the Owner-only price audit and
-- purchase cost, and returns the saved product row.

-- 1) Catalog columns written by the editor (mirrors the Phase 2 products schema).
alter table public.products add column if not exists brand text;
alter table public.products add column if not exists is_set boolean not null default false;
alter table public.products add column if not exists manufacturer text;
alter table public.products add column if not exists description text;
alter table public.products add column if not exists color text;
alter table public.products add column if not exists size text;
alter table public.products add column if not exists model text;
alter table public.products add column if not exists default_warranty_months int not null default 0
  check (default_warranty_months >= 0);
alter table public.products add column if not exists min_stock numeric(14, 3) not null default 0
  check (min_stock >= 0);

-- 2) Incremental pull support for the catalog.
alter table public.products
  add column if not exists sync_seq bigint not null default nextval('public.sync_seq');

create or replace function public.touch_sync_seq()
returns trigger
language plpgsql
as $$
begin
  new.sync_seq := nextval('public.sync_seq');
  return new;
end;
$$;

drop trigger if exists trg_products_sync_seq on public.products;
create trigger trg_products_sync_seq
  before insert or update on public.products
  for each row execute function public.touch_sync_seq();

-- 3) Owner-only catalog price audit (same shape as the round-4 migration).
create table if not exists public.price_history (
  id uuid primary key default gen_random_uuid(),
  product_id uuid not null references public.products(id) on delete cascade,
  price_type text not null check (price_type in ('selling', 'contractor')),
  old_price_piasters bigint not null check (old_price_piasters >= 0),
  new_price_piasters bigint not null check (new_price_piasters >= 0),
  changed_by uuid references public.user_profiles(id),
  changed_at timestamptz not null default now(),
  source text not null check (source in ('manual', 'bulk', 'pos_button')),
  sync_seq bigint not null default nextval('public.sync_seq')
);

create index if not exists idx_price_history_product
  on public.price_history (product_id, changed_at desc);

alter table public.price_history enable row level security;

drop policy if exists price_history_owner_only on public.price_history;
create policy price_history_owner_only on public.price_history
  for select to authenticated
  using (public.current_user_role() = 'owner');

drop trigger if exists trg_price_history_sync_seq on public.price_history;
create trigger trg_price_history_sync_seq
  before insert or update on public.price_history
  for each row execute function public.touch_sync_seq();

-- 4) Owner-only online upsert.
create or replace function public.rpc_upsert_product(
  p_product_id uuid,
  p_code text,
  p_name text,
  p_category text,
  p_unit text,
  p_selling_price_piasters bigint,
  p_contractor_price_piasters bigint,
  p_is_set boolean,
  p_brand text,
  p_manufacturer text,
  p_description text,
  p_color text,
  p_size text,
  p_model text,
  p_default_warranty_months int,
  p_min_stock numeric,
  p_is_active boolean,
  p_default_purchase_price_piasters bigint
)
returns jsonb
language plpgsql
security definer
set search_path = public
as $$
declare
  v_product public.products;
  v_old_selling bigint;
  v_old_contractor bigint;
begin
  -- Owner only, and only an active user may write.
  if public.current_user_role() is distinct from 'owner' then
    raise exception 'OWNER_REQUIRED' using errcode = '42501';
  end if;
  if not exists (
    select 1 from public.user_profiles
    where id = auth.uid() and is_active = true
  ) then
    raise exception 'ACTIVE_USER_REQUIRED' using errcode = '42501';
  end if;

  if p_code is null or btrim(p_code) = '' then
    raise exception 'VALIDATION_CODE_REQUIRED' using errcode = '22023';
  end if;
  if p_name is null or btrim(p_name) = '' then
    raise exception 'VALIDATION_NAME_REQUIRED' using errcode = '22023';
  end if;
  if p_selling_price_piasters is null or p_selling_price_piasters < 0
     or coalesce(p_contractor_price_piasters, 0) < 0
     or coalesce(p_default_purchase_price_piasters, 0) < 0 then
    raise exception 'VALIDATION_NEGATIVE_PRICE' using errcode = '22023';
  end if;
  if coalesce(p_min_stock, 0) < 0 or coalesce(p_default_warranty_months, 0) < 0 then
    raise exception 'VALIDATION_NEGATIVE_VALUE' using errcode = '22023';
  end if;

  select * into v_product from public.products where id = p_product_id for update;
  if found then
    v_old_selling := v_product.selling_price_piasters;
    v_old_contractor := v_product.contractor_price_piasters;
    update public.products set
      code = btrim(p_code),
      name = btrim(p_name),
      category = coalesce(nullif(btrim(p_category), ''), 'عام'),
      unit = coalesce(nullif(btrim(p_unit), ''), 'قطعة'),
      selling_price_piasters = p_selling_price_piasters,
      contractor_price_piasters = coalesce(p_contractor_price_piasters, 0),
      is_set = coalesce(p_is_set, false),
      brand = nullif(btrim(p_brand), ''),
      manufacturer = nullif(btrim(p_manufacturer), ''),
      description = nullif(btrim(p_description), ''),
      color = nullif(btrim(p_color), ''),
      size = nullif(btrim(p_size), ''),
      model = nullif(btrim(p_model), ''),
      default_warranty_months = coalesce(p_default_warranty_months, 0),
      min_stock = coalesce(p_min_stock, 0),
      is_active = coalesce(p_is_active, true),
      updated_at = now()
    where id = p_product_id
    returning * into v_product;

    if v_old_selling <> v_product.selling_price_piasters then
      insert into public.price_history
        (product_id, price_type, old_price_piasters, new_price_piasters, changed_by, source)
      values
        (v_product.id, 'selling', v_old_selling, v_product.selling_price_piasters, auth.uid(), 'manual');
    end if;
    if v_old_contractor <> v_product.contractor_price_piasters then
      insert into public.price_history
        (product_id, price_type, old_price_piasters, new_price_piasters, changed_by, source)
      values
        (v_product.id, 'contractor', v_old_contractor, v_product.contractor_price_piasters, auth.uid(), 'manual');
    end if;
  else
    insert into public.products
      (id, code, name, category, unit, selling_price_piasters,
       contractor_price_piasters, is_set, brand, manufacturer, description,
       color, size, model, default_warranty_months, min_stock, is_active, updated_at)
    values
      (p_product_id, btrim(p_code), btrim(p_name),
       coalesce(nullif(btrim(p_category), ''), 'عام'),
       coalesce(nullif(btrim(p_unit), ''), 'قطعة'),
       p_selling_price_piasters, coalesce(p_contractor_price_piasters, 0),
       coalesce(p_is_set, false), nullif(btrim(p_brand), ''),
       nullif(btrim(p_manufacturer), ''), nullif(btrim(p_description), ''),
       nullif(btrim(p_color), ''), nullif(btrim(p_size), ''),
       nullif(btrim(p_model), ''), coalesce(p_default_warranty_months, 0),
       coalesce(p_min_stock, 0), coalesce(p_is_active, true), now())
    returning * into v_product;
  end if;

  if p_default_purchase_price_piasters is not null then
    insert into public.product_costs
      (product_id, default_purchase_price_piasters, updated_at)
    values
      (v_product.id, p_default_purchase_price_piasters, now())
    on conflict (product_id) do update
      set default_purchase_price_piasters = excluded.default_purchase_price_piasters,
          updated_at = now();
  end if;

  return to_jsonb(v_product);
exception
  when unique_violation then
    raise exception 'PRODUCT_CODE_DUPLICATE' using errcode = '23505';
end;
$$;

revoke all on function public.rpc_upsert_product(
  uuid, text, text, text, text, bigint, bigint, boolean, text, text, text,
  text, text, text, int, numeric, boolean, bigint
) from public, anon;

grant execute on function public.rpc_upsert_product(
  uuid, text, text, text, text, bigint, bigint, boolean, text, text, text,
  text, text, text, int, numeric, boolean, bigint
) to authenticated;
