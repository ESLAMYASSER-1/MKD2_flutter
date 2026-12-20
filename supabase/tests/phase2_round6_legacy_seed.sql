-- Round-6 legacy seed data. Run AFTER base_schema_stub.sql and BEFORE the
-- round-4 migration, so the migration's guarded backfills are exercised on real
-- legacy rows. Fixed UUIDs are reused by phase2_round6_live_test.sql.

insert into auth.users (id, email) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'owner@example.test'),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'emp1@example.test'),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'emp2@example.test'),
  ('aaaaaaaa-0000-0000-0000-000000000004', 'purchaser@example.test')
on conflict (id) do nothing;

insert into public.branches (id, code, name) values
  ('11111111-1111-1111-1111-111111111111', 'B1', 'Branch 1'),
  ('22222222-2222-2222-2222-222222222222', 'B2', 'Branch 2')
on conflict (id) do nothing;

insert into public.user_profiles (
  id, full_name, role, branch_id, email,
  can_purchase, can_expense, can_cancel_invoice, can_inventory_ops,
  can_override_14d_return, can_return_set_part, can_transfer_cashbox,
  can_payout, can_mark_transport_done, can_sell_above_stock
) values
  ('aaaaaaaa-0000-0000-0000-000000000001', 'Owner', 'owner',
   '11111111-1111-1111-1111-111111111111', 'owner@example.test',
   true, true, true, true, true, true, true, true, true, true),
  ('aaaaaaaa-0000-0000-0000-000000000002', 'Employee 1', 'employee',
   '11111111-1111-1111-1111-111111111111', 'emp1@example.test',
   false, true, false, true, false, true, false, true, false, true),
  ('aaaaaaaa-0000-0000-0000-000000000003', 'Employee 2', 'employee',
   '22222222-2222-2222-2222-222222222222', 'emp2@example.test',
   false, false, false, false, false, false, false, false, false, false),
  ('aaaaaaaa-0000-0000-0000-000000000004', 'Purchaser', 'employee',
   '11111111-1111-1111-1111-111111111111', 'purchaser@example.test',
   true, false, false, false, false, false, false, false, false, false)
on conflict (id) do nothing;

insert into public.customers (id, name) values
  ('cccccccc-0000-0000-0000-000000000001', 'Customer 1')
on conflict (id) do nothing;

insert into public.suppliers (id, name) values
  ('dddddddd-0000-0000-0000-000000000001', 'Supplier 1')
on conflict (id) do nothing;

insert into public.plumbers (id, name) values
  ('eeeeeeee-0000-0000-0000-000000000001', 'Plumber 1')
on conflict (id) do nothing;

insert into public.products (
  id, code, name, selling_price_piasters, contractor_price_piasters
) values
  ('bbbbbbbb-0000-0000-0000-000000000001', 'P1', 'Product 1', 10000, 9000)
on conflict (id) do nothing;

-- Legacy invoice headers: plumber/delivery fields that the migration moves to
-- sales_invoice_services, and driver_name that seeds the drivers directory.
insert into public.sales_invoices (
  id, client_tx_uuid, invoice_number, branch_id, employee_id,
  subtotal_piasters, total_piasters, paid_piasters, client_created_at,
  plumber_id, commission_type, commission_fixed_piasters,
  commission_percent_basis_points, plumber_commission_piasters,
  delivery_fee_piasters, driver_name
) values
  ('33333333-3333-3333-3333-333333333331', '33333333-3333-3333-3333-333333333340',
   'LEG-1', '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-0000-0000-0000-000000000001',
   10000, 17000, 17000, now(),
   'eeeeeeee-0000-0000-0000-000000000001', 'percent', 0, 1000, 2000, 5000, 'Ali'),
  ('33333333-3333-3333-3333-333333333332', '33333333-3333-3333-3333-333333333341',
   'LEG-2', '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-0000-0000-0000-000000000001',
   10000, 13000, 13000, now(),
   null, null, null, null, null, 3000, null)
on conflict (id) do nothing;

insert into public.deliveries (id, invoice_id, branch_id, employee_id, delivery_date)
values ('44444444-4444-4444-4444-444444444441',
        '33333333-3333-3333-3333-333333333331',
        '11111111-1111-1111-1111-111111111111',
        'aaaaaaaa-0000-0000-0000-000000000001', now())
on conflict (id) do nothing;

-- unit_price_piasters intentionally left to its legacy DEFAULT 0.
insert into public.delivery_items (id, delivery_id, product_id, quantity)
values ('44444444-4444-4444-4444-444444444442',
        '44444444-4444-4444-4444-444444444441',
        'bbbbbbbb-0000-0000-0000-000000000001', 1)
on conflict (id) do nothing;

insert into public.driver_payouts (
  id, payout_number, driver_name, branch_id, employee_id, amount_piasters
) values
  ('55555555-5555-5555-5555-555555555551', 'DP-1', 'Ali',
   '11111111-1111-1111-1111-111111111111',
   'aaaaaaaa-0000-0000-0000-000000000001', 1000)
on conflict (id) do nothing;
