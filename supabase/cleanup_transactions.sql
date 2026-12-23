-- ===========================================================================
-- تصفير الحركات والعملاء (مع الإبقاء على المنتجات والفروع والمستخدمين والإعدادات)
-- ===========================================================================
--
-- يُشغَّل مرة واحدة في: Supabase Dashboard -> SQL Editor (بدور postgres).
--
-- ما يُحذف: كل المستندات والحركات (فواتير البيع والشراء والتحصيل والاسترجاع
-- والحجوزات والتسليمات والأقساط والمرتجع والتسويات والتحويلات والأطقم
-- والورديات والخزينة والمصروفات وسحب المالك وجرد وتدقيق القيود اليومية)،
-- وكل العملاء والموردين والسباكين والسائقين، وأرصدة المخزون والتكلفة.
--
-- ما يبقى: المنتجات وأكوادها وأسعارها، الفروع، المستخدمون وصلاحياتهم،
-- إعدادات الفاتورة، فئات المصروفات، الفترات المحاسبية، الحسابات، وسجل التدقيق.
--
-- تحذير: غير قابل للتراجع. خذ نسخة احتياطية من التطبيق أو من لوحة Supabase أولًا.
-- ===========================================================================

begin;

do $$
declare
  t text;
  -- كل الجداول التشغيلية. to_regclass يتجاوز أي جدول غير موجود في هذه النسخة.
  tables text[] := array[
    -- البيع
    'sales_invoice_items',
    'sales_invoice_services',
    'sales_invoice_adjustments',
    'sales_invoice_line_set_components',
    'sales_invoice_line_set_component_costs',
    'sales_returns',
    'sales_return_items',
    'sales_return_item_costs',
    'sales_payments',
    'payment_allocations',
    'deliveries',
    'delivery_items',
    'installment_schedules',
    'quotations',
    'quotation_items',
    'quotation_services',
    'sales_invoices',
    -- الشراء والموردون
    'purchase_items',
    'purchase_returns',
    'purchase_return_items',
    'supplier_payments',
    'supplier_payment_allocations',
    'purchases',
    -- المخزون
    'stock_movements',
    'stock_movement_costs',
    'branch_transfer_items',
    'branch_transfer_item_costs',
    'branch_transfers',
    'inventory_adjustment_items',
    'inventory_adjustment_item_costs',
    'inventory_adjustments',
    'set_conversion_items',
    'set_conversion_item_costs',
    'set_conversions',
    'branch_stock_costs',
    -- الخزينة والمالك
    'expenses',
    'cashbox_movements',
    'cashbox_transfers',
    'cashbox_shifts',
    'owner_withdrawals',
    'owner_reimbursements',
    'plumber_payouts',
    'driver_payouts',
    'opening_balances',
    -- المحاسبة
    'journal_lines',
    'journal_entries',
    -- الأرشفة والتعارضات
    'sync_conflicts',
    'archive_deletion_markers',
    'fiscal_year_closings',
    'archive_logs',
    -- الأطراف
    'customers',
    'suppliers',
    'plumbers',
    'drivers'
  ];
begin
  foreach t in array tables
  loop
    if to_regclass('public.' || t) is not null then
      execute format('truncate table public.%I restart identity cascade', t);
    end if;
  end loop;
end $$;

-- أرصدة المخزون والتكلفة المرجحة صفرًا (المنتجات نفسها تبقى).
update public.branch_stock
set quantity = 0,
    wac_piasters = 0,
    updated_at = now();

commit;

-- ===========================================================================
-- التحقق بعد التنفيذ: كل القيم يجب أن تكون 0
-- ===========================================================================
select
  (select count(*) from public.sales_invoices)        as sales_invoices,
  (select count(*) from public.sales_payments)        as sales_payments,
  (select count(*) from public.sales_returns)         as sales_returns,
  (select count(*) from public.purchases)             as purchases,
  (select count(*) from public.supplier_payments)     as supplier_payments,
  (select count(*) from public.expenses)              as expenses,
  (select count(*) from public.cashbox_movements)    as cashbox_movements,
  (select count(*) from public.journal_entries)       as journal_entries,
  (select count(*) from public.stock_movements)       as stock_movements,
  (select count(*) from public.customers)             as customers,
  (select count(*) from public.suppliers)             as suppliers,
  (select count(*) from public.plumbers)              as plumbers,
  (select count(*) from public.drivers)               as drivers,
  (select coalesce(sum(quantity), 0) from public.branch_stock) as stock_quantity;
