-- Phase 1 Seed: 2 branches and 5,000 sanitary-ware variants
insert into public.branches (id, code, name)
values
  ('11111111-1111-4111-8111-111111111101', 'B1', 'الفرع الرئيسي'),
  ('11111111-1111-4111-8111-111111111102', 'B2', 'الفرع الثاني')
on conflict (code) do nothing;

insert into public.products (id, code, name, category, unit, selling_price_piasters, contractor_price_piasters)
select
  gen_random_uuid(),
  'SW-' || lpad(i::text, 5, '0'),
  case (i % 5)
    when 0 then 'خلاط حوض ديورافيت كروم موديل ' || i
    when 1 then 'قاعدة تواليت إيديال ستاندرد أبيض موديل ' || i
    when 2 then 'حوض حمام خزف 60 سم موديل ' || i
    when 3 then 'طقم دش عمود ستانلس موديل ' || i
    else 'سيفون دفن وإكسسوارات موديل ' || i
  end,
  case (i % 5)
    when 0 then 'خلاطات'
    when 1 then 'مراحيض'
    when 2 then 'أحواض'
    when 3 then 'دش'
    else 'إكسسوارات'
  end,
  'قطعة',
  (15000 + (i % 500) * 500)::bigint,
  (13500 + (i % 500) * 450)::bigint
from generate_series(1, 5000) as s(i)
on conflict (code) do nothing;

insert into public.product_costs (product_id, default_purchase_price_piasters)
select id, (selling_price_piasters * 75 / 100)::bigint
from public.products
on conflict (product_id) do nothing;

insert into public.branch_stock (branch_id, product_id, quantity, wac_piasters)
select b.id, p.id, 12.000, pc.default_purchase_price_piasters
from public.branches b
cross join public.products p
join public.product_costs pc on pc.product_id = p.id
on conflict (branch_id, product_id) do nothing;
