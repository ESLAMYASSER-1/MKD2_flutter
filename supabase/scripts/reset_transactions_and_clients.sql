-- =============================================================================
-- Reset All Transactions and Clients (PostgreSQL / Supabase)
--
-- WARNING:
--   - This permanently deletes ALL transactional history, journal entries,
--     cashbox shifts/movements, stock movements, sync conflicts, and clients.
--   - Master/config tables are PRESERVED:
--       branches, user_profiles, products, product_costs,
--       product_set_components, accounts, app_config, invoice_settings,
--       expense_categories, workstation_counters.
--   - branch_stock quantities and reserved quantities are reset to 0.
--   - Take a full backup before running in production.
--   - To dry-run first, replace `commit;` at the bottom with `rollback;`.
-- =============================================================================

begin;

-- 1) Delete all transactional, ledger, stock-movement, and conflict tables
--    (CASCADE handles child/cost tables cleanly in any FK order).
truncate table
  public.sync_conflicts,
  public.audit_log,
  public.archive_deletion_markers,
  public.archive_logs,
  public.fiscal_year_closings,
  public.accounting_periods,
  public.journal_lines,
  public.journal_entries,
  public.stock_movement_costs,
  public.stock_movements,
  public.cashbox_movements,
  public.cashbox_transfers,
  public.owner_withdrawals,
  public.owner_reimbursements,
  public.expenses,
  public.plumber_payouts,
  public.driver_payouts,
  public.cashbox_shifts,
  public.payment_allocations,
  public.sales_payments,
  public.installment_schedules,
  public.delivery_items,
  public.deliveries,
  public.sales_return_items,
  public.sales_returns,
  public.sales_invoice_line_set_component_costs,
  public.sales_invoice_line_set_components,
  public.sales_invoice_services,
  public.sales_invoice_adjustments,
  public.sales_invoice_item_costs,
  public.sales_invoice_items,
  public.sales_invoices,
  public.quotation_services,
  public.quotation_items,
  public.quotations,
  public.supplier_payment_allocations,
  public.supplier_payments,
  public.purchase_return_items,
  public.purchase_returns,
  public.purchase_items,
  public.purchases,
  public.branch_transfer_item_costs,
  public.branch_transfer_items,
  public.branch_transfers,
  public.inventory_adjustment_item_costs,
  public.inventory_adjustment_items,
  public.inventory_adjustments,
  public.set_conversion_item_costs,
  public.set_conversion_items,
  public.set_conversions,
  public.opening_balances,
  public.price_history
  restart identity cascade;

-- 2) Clear optional default_supplier_id on product_costs so product cost catalog
--    rows are preserved when suppliers are deleted.
update public.product_costs
set default_supplier_id = null
where default_supplier_id is not null;

-- 3) Delete clients (and optionally suppliers/plumbers/drivers) without CASCADE
--    so catalog tables like product_costs are never wiped.
delete from public.customers;
delete from public.suppliers;
delete from public.plumbers;
delete from public.drivers;

-- 3) Reset branch stock quantities to zero (keeps product/branch rows).
update public.branch_stock
set quantity = 0,
    reserved_qty = 0,
    wac_piasters = 0,
    updated_at = now();

update public.branch_stock_costs
set wac_piasters = 0,
    updated_at = now();

-- 4) Reset workstation sync timestamps (optional; forces fresh client pulls).
update public.workstation_counters
set last_sync_at = null;

commit;
