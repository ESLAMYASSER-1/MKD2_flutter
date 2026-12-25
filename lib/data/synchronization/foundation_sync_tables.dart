/// Returns the ordered list of remote tables this workstation should pull
/// during sync, respecting parent-before-child foreign-key dependencies and
/// strict role-based security boundaries.
List<String> foundationSyncTables({
  required bool isOwner,
  required bool canPurchase,
}) {
  return <String>[
    // Reference & directory data (parents)
    'branches',
    'user_profiles',
    'invoice_settings',
    'products',
    'branch_stock',
    'customers',
    'suppliers',
    'plumbers',
    'drivers',
    'expense_categories',
    'cashbox_shifts',

    // Sales & customer money flows
    'quotations',
    'quotation_items',
    'sales_invoices',
    'sales_invoice_items',
    'sales_payments',
    'payment_allocations',
    'sales_returns',
    'sales_return_items',
    'deliveries',
    'delivery_items',
    'installment_schedules',

    // Inventory movements & transfers
    'branch_transfers',
    'branch_transfer_items',
    'inventory_adjustments',
    'inventory_adjustment_items',
    'set_conversions',
    'set_conversion_items',
    'stock_movements',

    // Purchases (Owner or can_purchase)
    if (isOwner || canPurchase) ...[
      'purchases',
      'purchase_items',
      'purchase_returns',
      'purchase_return_items',
      'supplier_payments',
      'supplier_payment_allocations',
    ],

    // Treasury & ledger
    'expenses',
    'cashbox_transfers',
    'cashbox_movements',
    'plumber_payouts',
    'driver_payouts',
    'journal_entries',
    'journal_lines',

    // Owner-only financial & conflict audit tables
    if (isOwner) ...[
      'owner_reimbursements',
      'sync_conflicts',
    ],
  ];
}
