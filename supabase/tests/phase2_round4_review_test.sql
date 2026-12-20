-- Phase 2 Round 4 SQL acceptance tests (run in Supabase SQL Editor / psql against
-- a database with the Phase 2 base schema + round-4 migration applied; does not
-- modify production rows).
--
-- Covers client round-4 notes 1-12 schema delta:
--   #1 Price changes / delivery-time pricing snapshot.
--   #2 Services table replacing plumber/delivery header fields.
--   #3 Customer balance snapshot, goods/services totals, print toggles.
--   #4 Physical Set conversions + owner-only set conversion cost table.
--   #6 default_supplier_id stored with product_costs; products.brand/is_set.
--   #7 Quotation validity/walk-in/contractor/discount + quotation_services.
--   #9 Per-line discount allocation, return net refund, shift-close services split.
--  #10 payment_allocations + supplier_payment_allocations (oldest-first allocation).
--  #11 sales_payments.receipt_number unique workstation-prefixed receipt number.
--  #12 purchases/supplier_payments.payment_source (owner_personal), owner_reimbursements,
--      cashbox_shifts.owner_reimbursement_total_piasters.

do $$
declare
  v_missing text;
  v_count int;
  v_def text;
  v_has_insert boolean;
begin
  -- New Round-4 tables exist.
  select string_agg(t, ', ')
    into v_missing
  from unnest(array[
    'price_history',
    'sales_invoice_services',
    'quotation_services',
    'set_conversions',
    'set_conversion_items',
    'set_conversion_item_costs',
    'payment_allocations',
    'supplier_payment_allocations',
    'owner_reimbursements',
    'drivers',
    'sales_invoice_adjustments',
    'sales_invoice_line_set_components'
  ]) as t
  where to_regclass(format('public.%I', t)) is null;
  if v_missing is not null then
    raise exception 'Missing Round-4 tables: %', v_missing;
  end if;

  -- #1 Price history audit columns (owner-only source check).
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'price_history'
      and column_name in ('product_id', 'price_type', 'old_price_piasters', 'new_price_piasters', 'changed_by', 'changed_at', 'source')
    having count(*) = 7
  ) then
    raise exception 'price_history is missing required audit columns';
  end if;

  -- #2 Services table replaces plumber/delivery header fields on sales_invoices.
  select string_agg(column_name, ', ')
    into v_missing
  from information_schema.columns
  where table_schema = 'public' and table_name = 'sales_invoices'
    and column_name in (
      'plumber_id', 'commission_type', 'commission_fixed_piasters',
      'commission_percent_basis_points', 'plumber_commission_piasters',
      'delivery_fee_piasters'
    );
  if v_missing is not null then
    raise exception 'Legacy plumber/delivery header columns still on sales_invoices: %', v_missing;
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_services'
      and column_name in ('invoice_id', 'service_type', 'plumber_id', 'driver_id', 'transport_status', 'transport_done_at', 'amount_piasters', 'commission_type', 'commission_fixed_piasters', 'commission_percent_basis_points', 'sync_seq')
    having count(*) = 11
  ) then
    raise exception 'sales_invoice_services is missing required service/commission columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'quotation_services'
      and column_name in ('quotation_id', 'service_type', 'plumber_id', 'driver_id', 'amount_piasters', 'sync_seq')
    having count(*) = 6
  ) then
    raise exception 'quotation_services is missing required service columns';
  end if;

  -- #3 Customer balance snapshot, goods/services totals, print toggles.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name in ('previous_balance_piasters', 'previous_balance_as_of', 'goods_total_piasters', 'services_total_piasters')
    having count(*) = 4
  ) then
    raise exception 'sales_invoices missing balance snapshot / goods & services totals';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'invoice_settings'
      and column_name in ('show_previous_balance', 'show_overdue_installments')
    having count(*) = 2
  ) then
    raise exception 'invoice_settings missing show_previous_balance / show_overdue_installments';
  end if;

  -- #4 Physical Set conversion tables and stock movement types.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'set_conversions'
      and column_name in ('client_tx_uuid', 'conversion_number', 'branch_id', 'direction', 'set_product_id', 'quantity', 'employee_id', 'status', 'sync_seq')
    having count(*) = 9
  ) then
    raise exception 'set_conversions missing required conversion columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'set_conversion_items'
      and column_name in ('conversion_id', 'product_id', 'role', 'quantity', 'sync_seq')
    having count(*) = 5
  ) then
    raise exception 'set_conversion_items missing required item columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'set_conversion_item_costs'
      and column_name in ('conversion_item_id', 'allocated_cost_piasters', 'wac_after_piasters', 'variance_5102_piasters', 'sync_seq')
    having count(*) = 5
  ) then
    raise exception 'set_conversion_item_costs missing required cost columns';
  end if;

  select pg_get_constraintdef(oid)
    into v_def
  from pg_constraint
  where conrelid = 'public.stock_movements'::regclass
    and contype = 'c'
    and pg_get_constraintdef(oid) ilike '%movement_type%'
  limit 1;
  if v_def is null
     or v_def not ilike '%set_disassembly%'
     or v_def not ilike '%set_assembly%' then
    raise exception 'stock_movements check constraint missing set_disassembly/set_assembly: %', v_def;
  end if;

  -- #6 Products company/brand + physical is_set flag; default_supplier_id on product_costs.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'products'
      and column_name in ('brand', 'is_set')
    having count(*) = 2
  ) then
    raise exception 'products missing brand / is_set columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'product_costs'
      and column_name = 'default_supplier_id'
  ) then
    raise exception 'product_costs missing default_supplier_id';
  end if;

  -- #7 Quotation validity/walk-in/contractor/discount + item line discounts.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'quotations'
      and column_name in ('validity_days', 'walk_in_name', 'walk_in_phone', 'is_contractor_price', 'discount_piasters', 'discount_percent_basis_points')
    having count(*) = 6
  ) then
    raise exception 'quotations missing Round-4 validity/walk-in/contractor/discount columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'quotation_items'
      and column_name in ('discount_piasters', 'discount_percent_basis_points')
    having count(*) = 2
  ) then
    raise exception 'quotation_items missing line discount columns';
  end if;

  -- #9 Per-line discount allocation, delivery snapshot, return refunds, shift-close split.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_items'
      and column_name in ('discount_percent_basis_points', 'allocated_invoice_discount_piasters')
    having count(*) = 2
  ) then
    raise exception 'sales_invoice_items missing line discount / allocated invoice discount';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'delivery_items'
      and column_name in ('unit_price_piasters', 'discount_percent_basis_points', 'line_discount_piasters', 'allocated_invoice_discount_piasters', 'net_line_total_piasters')
    having count(*) = 5
  ) then
    raise exception 'delivery_items missing delivery-time price snapshot / discount allocation columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_return_items'
      and column_name in ('net_unit_refund_piasters', 'component_product_id', 'allocated_share_piasters')
    having count(*) = 3
  ) then
    raise exception 'sales_return_items missing net unit refund / set part return columns';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_returns'
      and column_name = 'returned_set_mode'
  ) then
    raise exception 'sales_returns missing returned_set_mode';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'cashbox_shifts'
      and column_name in ('goods_sales_collected_piasters', 'services_collected_piasters', 'owner_reimbursement_total_piasters')
    having count(*) = 3
  ) then
    raise exception 'cashbox_shifts missing goods/services collected split or owner_reimbursement_total_piasters';
  end if;

  -- #10 Customer & supplier payment allocation tables (one target per customer
  -- allocation row; unique per payment/target for idempotent retries).
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'payment_allocations'
      and column_name in ('payment_id', 'invoice_id', 'installment_id', 'opening_balance_id', 'amount_piasters', 'sync_seq')
    having count(*) = 6
  ) then
    raise exception 'payment_allocations missing required allocation columns';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.payment_allocations'::regclass
      and conname = 'payment_allocations_one_target_check'
  ) then
    raise exception 'payment_allocations missing one-target check constraint';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.payment_allocations'::regclass
      and conname = 'payment_allocations_payment_target_key'
  ) then
    raise exception 'payment_allocations missing unique payment/target constraint';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'supplier_payment_allocations'
      and column_name in ('payment_id', 'purchase_id', 'amount_piasters', 'sync_seq')
    having count(*) = 4
  ) then
    raise exception 'supplier_payment_allocations missing required allocation columns';
  end if;

  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.supplier_payment_allocations'::regclass
      and conname = 'supplier_payment_allocations_payment_purchase_key'
  ) then
    raise exception 'supplier_payment_allocations missing unique payment/purchase constraint';
  end if;

  -- #11 Collection receipt number on sales_payments (unique workstation-prefixed).
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_payments'
      and column_name = 'receipt_number'
  ) then
    raise exception 'sales_payments missing receipt_number';
  end if;

  if to_regclass('public.uq_sales_payments_receipt_number') is null then
    raise exception 'Missing unique receipt_number index uq_sales_payments_receipt_number';
  end if;

  -- #12 Owner-personal payment source on purchases and supplier payments.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'purchases'
      and column_name = 'payment_source'
  ) then
    raise exception 'purchases missing payment_source';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'supplier_payments'
      and column_name = 'payment_source'
  ) then
    raise exception 'supplier_payments missing payment_source';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'owner_reimbursements'
      and column_name in ('client_tx_uuid', 'reimbursement_number', 'branch_id', 'shift_id', 'owner_id', 'payment_method', 'amount_piasters', 'status', 'reversal_of', 'sync_seq')
    having count(*) = 10
  ) then
    raise exception 'owner_reimbursements missing required reimbursement columns';
  end if;

  -- RLS enabled on all new tables.
  select string_agg(c.relname, ', ')
    into v_missing
  from pg_class c
  join pg_namespace n on n.oid = c.relnamespace
  where n.nspname = 'public'
    and c.relname in (
      'price_history', 'sales_invoice_services', 'quotation_services',
      'set_conversions', 'set_conversion_items', 'set_conversion_item_costs',
      'payment_allocations', 'supplier_payment_allocations', 'owner_reimbursements'
    )
    and not c.relrowsecurity;
  if v_missing is not null then
    raise exception 'RLS not enabled on Round-4 tables: %', v_missing;
  end if;

  -- Owner-only policies on cost/audit/reimbursement tables.
  select count(*)
    into v_count
  from pg_policies
  where schemaname = 'public'
    and tablename in ('price_history', 'set_conversion_item_costs', 'owner_reimbursements')
    and cmd = 'SELECT';
  if v_count < 3 then
    raise exception 'Missing owner-only SELECT policies on price_history / set_conversion_item_costs / owner_reimbursements';
  end if;

  -- sync_seq triggers exist on incrementally pulled new tables.
  select string_agg(t, ', ')
    into v_missing
  from unnest(array[
    'price_history', 'sales_invoice_services', 'quotation_services',
    'set_conversions', 'set_conversion_items', 'set_conversion_item_costs',
    'payment_allocations', 'supplier_payment_allocations', 'owner_reimbursements',
    'drivers', 'sales_invoice_adjustments', 'sales_invoice_line_set_components'
  ]) as t
  where not exists (
    select 1 from pg_trigger tg
    where tg.tgrelid = format('public.%I', t)::regclass
      and not tg.tgisinternal
      and tg.tgname = format('trg_%s_sync_seq', t)
  );
  if v_missing is not null then
    raise exception 'Missing sync_seq triggers on Round-4 tables: %', v_missing;
  end if;

  -- Direct writes still revoked for anon/authenticated on the new tables.
  select bool_or(has_table_privilege('authenticated', format('public.%I', t), 'INSERT'))
    into v_has_insert
  from unnest(array[
    'price_history', 'sales_invoice_services', 'quotation_services',
    'set_conversions', 'set_conversion_items', 'set_conversion_item_costs',
    'payment_allocations', 'supplier_payment_allocations', 'owner_reimbursements',
    'drivers', 'sales_invoice_adjustments', 'sales_invoice_line_set_components'
  ]) as t;
  if v_has_insert then
    raise exception 'Direct INSERT still granted to authenticated on a Round-4 table';
  end if;

  raise notice 'Phase 2 Round 4 schema/RLS/sync_seq checks passed.';
end
$$;
-- Round 5 (C1-C17) SQL review assertions appended to the round-4 review test.
do $$
declare
  v_missing text;
  v_count int;
  v_col text;
begin
  -- C7/C5/C10 new tables.
  select string_agg(t, ', ')
    into v_missing
  from unnest(array[
    'drivers', 'sales_invoice_adjustments', 'sales_invoice_line_set_components'
  ]) as t
  where to_regclass(format('public.%I', t)) is null;
  if v_missing is not null then
    raise exception 'Missing Round-5 tables: %', v_missing;
  end if;

  -- C7: services tables use driver_id, not driver_name; per-row transport columns.
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_services'
      and column_name = 'driver_name'
  ) then raise exception 'sales_invoice_services still has driver_name (C7)'; end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_services'
      and column_name in ('driver_id', 'transport_status', 'transport_done_at')
  ) then raise exception 'sales_invoice_services missing driver_id/transport_status/transport_done_at (C7/C8)'; end if;
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'quotation_services'
      and column_name = 'driver_name'
  ) then raise exception 'quotation_services still has driver_name (C7)'; end if;

  -- C6: sales_return_items.delivery_item_id.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_return_items'
      and column_name = 'delivery_item_id'
  ) then raise exception 'sales_return_items missing delivery_item_id (C6)'; end if;

  -- C9: effective discount percent columns.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name in ('sales_invoices','sales_invoice_items')
      and column_name = 'effective_discount_percent_basis_points'
  ) then raise exception 'missing effective_discount_percent_basis_points (C9)'; end if;

  -- C8: invoice transport_status column.
  if not exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoices'
      and column_name = 'transport_status'
  ) then raise exception 'sales_invoices missing transport_status (C8)'; end if;

  -- C12: opening_balances direction / amount / sync_seq.
  select count(*)
    into v_count
  from information_schema.columns
  where table_schema = 'public' and table_name = 'opening_balances'
    and column_name in ('direction', 'amount_piasters', 'sync_seq');
  if v_count <> 3 then
    raise exception 'opening_balances missing direction/amount_piasters/sync_seq (C12): % of 3', v_count;
  end if;

  -- C15: delivery_items.unit_price_piasters has no default.
  select column_default into v_col
  from information_schema.columns
  where table_schema = 'public' and table_name = 'delivery_items'
    and column_name = 'unit_price_piasters';
  if v_col is not null and v_col <> '' then
    raise exception 'delivery_items.unit_price_piasters still has a default: %', v_col;
  end if;

  -- C15: CHECKs.
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.purchases'::regclass
      and conname = 'purchases_owner_personal_no_shift_check'
  ) then raise exception 'purchases owner_personal_no_shift_check missing (C15)'; end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.supplier_payments'::regclass
      and conname = 'supplier_payments_owner_personal_no_shift_check'
  ) then raise exception 'supplier_payments owner_personal_no_shift_check missing (C15)'; end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.owner_reimbursements'::regclass
      and conname = 'owner_reimbursements_cash_requires_shift_check'
  ) then raise exception 'owner_reimbursements cash requires shift check missing (C15)'; end if;

  -- C15/D8: set_conversions.shift_id FK to cashbox_shifts is declared inside CREATE TABLE.
  select count(*)
    into v_count
  from pg_constraint
  where conrelid = 'public.set_conversions'::regclass
    and contype = 'f'
    and confrelid = 'public.cashbox_shifts'::regclass
    and conname = 'set_conversions_shift_id_fkey';
  if v_count < 1 then raise exception 'set_conversions.shift_id FK to cashbox_shifts missing (C15)'; end if;

  -- C15/D3: one helper schema (private) with SECURITY DEFINER + fixed search_path.
  if to_regnamespace('private') is null then raise exception 'private schema missing (C15)'; end if;
  if not exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private' and p.proname in ('current_user_role','current_user_branch','user_has_flag')
  ) then raise exception 'private helper functions missing (C15)'; end if;
  if exists (
    select 1 from pg_proc p join pg_namespace n on n.oid = p.pronamespace
    where n.nspname = 'private'
      and p.proname in ('current_user_role','current_user_branch','user_has_flag')
      and (not p.prosecdef or p.proconfig is null)
  ) then raise exception 'private helper functions are not SECURITY DEFINER with fixed search_path (D3)'; end if;
  -- Round-4 policies must use private.* helpers only.
  if exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename in ('sales_invoice_services','sales_invoice_adjustments','sales_invoice_line_set_components','drivers','opening_balances','cashbox_movements')
      and coalesce(qual, '') like '%public.current_user_%'
  ) then raise exception 'Round-4 policy still uses public.current_user_* (C15/D4)'; end if;

  -- C15: updated_at bump triggers for tables with updated_at.
  if not exists (
    select 1 from pg_trigger tg
    join pg_class c on c.oid = tg.tgrelid
    where c.relname = 'sales_invoice_services'
      and tg.tgname = 'trg_sales_invoice_services_updated_at'
      and not tg.tgisinternal
  ) then raise exception 'missing trg_sales_invoice_services_updated_at'; end if;
  if not exists (
    select 1 from pg_trigger tg
    join pg_class c on c.oid = tg.tgrelid
    where c.relname = 'quotation_services'
      and tg.tgname = 'trg_quotation_services_updated_at'
      and not tg.tgisinternal
  ) then raise exception 'missing trg_quotation_services_updated_at'; end if;
  if not exists (
    select 1 from pg_trigger tg
    join pg_class c on c.oid = tg.tgrelid
    where c.relname = 'set_conversion_items'
      and tg.tgname = 'trg_set_conversion_items_updated_at'
      and not tg.tgisinternal
  ) then raise exception 'missing trg_set_conversion_items_updated_at'; end if;

  -- sync_seq triggers for the new round-5 tables.
  if not exists (
    select 1 from pg_trigger tg
    join pg_class c on c.oid = tg.tgrelid
    where c.relname = 'drivers' and tg.tgname = 'trg_drivers_sync_seq' and not tg.tgisinternal
  ) then raise exception 'missing trg_drivers_sync_seq'; end if;
  if not exists (
    select 1 from pg_trigger tg
    join pg_class c on c.oid = tg.tgrelid
    where c.relname = 'sales_invoice_adjustments' and tg.tgname = 'trg_sales_invoice_adjustments_sync_seq' and not tg.tgisinternal
  ) then raise exception 'missing trg_sales_invoice_adjustments_sync_seq'; end if;
  if not exists (
    select 1 from pg_trigger tg
    join pg_class c on c.oid = tg.tgrelid
    where c.relname = 'sales_invoice_line_set_components' and tg.tgname = 'trg_sales_invoice_line_set_components_sync_seq' and not tg.tgisinternal
  ) then raise exception 'missing trg_sales_invoice_line_set_components_sync_seq'; end if;

  -- C15: deferred allocation-sum triggers.
  if not exists (
    select 1 from pg_trigger where tgname = 'trg_payment_allocations_total' and not tgisinternal
  ) then raise exception 'missing trg_payment_allocations_total'; end if;
  if not exists (
    select 1 from pg_trigger where tgname = 'trg_supplier_payment_allocations_total' and not tgisinternal
  ) then raise exception 'missing trg_supplier_payment_allocations_total'; end if;

  -- C2: employee RLS excludes owner_reimbursement from cashbox_movements;
  -- C12: opening_balances owner-only.
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'cashbox_movements'
      and coalesce(qual, with_check) like '%owner_reimbursement%'
  ) then raise exception 'cashbox_movements RLS does not exclude owner_reimbursement (C2)'; end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'opening_balances'
      and qual like '%current_user_role() = ''owner''%'
  ) then raise exception 'opening_balances not owner-only (C12)'; end if;

  raise notice 'Phase 2 Round 5 schema/RLS/sync_seq/checks passed.';
end
$$;

-- Round 6 (D1-D8) SQL review assertions.
do $$
declare
  v_count int;
  v_policy_count int;
  v_bad text;
begin
  -- D1: no CHECK constraint may be DEFERRABLE.
  select count(*) into v_count
  from pg_constraint
  where connamespace = 'public'::regnamespace
    and contype = 'c'
    and condeferrable;
  if v_count > 0 then
    raise exception 'D1: % CHECK constraint(s) are DEFERRABLE', v_count;
  end if;

  -- D2: drivers exists and sales_invoice_services references it.
  if to_regclass('public.drivers') is null then
    raise exception 'D2: drivers table missing';
  end if;
  if not exists (
    select 1 from pg_constraint
    where conrelid = 'public.sales_invoice_services'::regclass
      and contype = 'f' and confrelid = 'public.drivers'::regclass
  ) then
    raise exception 'D2: sales_invoice_services has no FK to drivers';
  end if;

  -- D4: drivers SELECT policy; invoice child policies follow the invoice branch.
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'drivers' and cmd = 'SELECT'
  ) then
    raise exception 'D4: drivers has no SELECT policy';
  end if;
  select count(*) into v_count
  from pg_policies
  where schemaname = 'public'
    and tablename in ('sales_invoice_services','sales_invoice_adjustments','sales_invoice_line_set_components')
    and cmd = 'SELECT'
    and qual like '%sales_invoices%';
  if v_count < 3 then
    raise exception 'D4: child policies do not all follow the parent invoice scope (%)', v_count;
  end if;
  if exists (
    select 1 from pg_policies
    where schemaname = 'public'
      and tablename in ('sales_invoice_services','sales_invoice_adjustments','sales_invoice_line_set_components')
      and coalesce(qual, '') like '%source_branch_id%'
  ) then
    raise exception 'D4: child policy uses source_branch_id';
  end if;

  -- D5: cost column is not on the employee-readable table; owner-only companion exists.
  if exists (
    select 1 from information_schema.columns
    where table_schema = 'public' and table_name = 'sales_invoice_line_set_components'
      and column_name = 'allocated_sale_cost_piasters'
  ) then
    raise exception 'D5: cost column still on sales_invoice_line_set_components';
  end if;
  if to_regclass('public.sales_invoice_line_set_component_costs') is null then
    raise exception 'D5: sales_invoice_line_set_component_costs missing';
  end if;
  if not exists (
    select 1 from pg_policies
    where schemaname = 'public' and tablename = 'sales_invoice_line_set_component_costs'
      and cmd = 'SELECT' and qual like '%current_user_role() = ''owner''%'
  ) then
    raise exception 'D5: component costs table is not owner-only';
  end if;

  -- D8: exactly one SELECT policy on cashbox_movements (permissive policies are ORed).
  select count(*) into v_policy_count
  from pg_policies
  where schemaname = 'public' and tablename = 'cashbox_movements' and cmd = 'SELECT';
  if v_policy_count <> 1 then
    raise exception 'D8: cashbox_movements has % SELECT policies (expected 1)', v_policy_count;
  end if;

  -- D8: allocation triggers are deferrable CONSTRAINT TRIGGERs on both allocations and parents.
  select string_agg(t.tgname, ', ') into v_bad
  from pg_trigger t
  where t.tgname in (
      'trg_payment_allocations_total', 'trg_sales_payments_alloc_total',
      'trg_supplier_payment_allocations_total', 'trg_supplier_payments_alloc_total'
    )
    and (t.tgisinternal or not t.tgdeferrable or not t.tginitdeferred or t.tgconstraint = 0);
  if v_bad is not null then
    raise exception 'D8: allocation trigger(s) not deferrable constraint triggers: %', v_bad;
  end if;
  if (select count(*) from pg_trigger
      where tgname in (
        'trg_payment_allocations_total', 'trg_sales_payments_alloc_total',
        'trg_supplier_payment_allocations_total', 'trg_supplier_payments_alloc_total'
      )) <> 4 then
    raise exception 'D8: expected 4 allocation constraint triggers';
  end if;

  raise notice 'Phase 2 Round 6 (D1-D8) SQL checks passed.';
end
$$;
