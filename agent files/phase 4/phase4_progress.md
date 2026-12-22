# Phase 4 — One Complete Flow (progress)

Scope (Shop_Manager_Prompt_v4.md §18.4): product -> stock -> sales invoice ->
cashbox -> journal entry -> print, working offline.

## Round 1 (this round)

- **Checkout use case** `lib/features/sales/application/pos_checkout_service.dart`
  - Atomic Drift transaction: stock guard (server qty + unconfirmed local
    deltas) -> invoice + items -> stock movements + `local_stock_deltas` ->
    cashbox shift/movement -> (Owner device only) journal entry/lines ->
    `sync_sale` outbox event with `goods_physically_moved = true`.
  - Totals: line rounding half-up, invoice discount, services total,
    paid/remaining, change; overpayment returns change and only the total is
    retained in the drawer.
  - Overselling blocks the whole transaction.
- **Standard sale journal** `AccountingJournalEngine.buildStandardSale`
  (1101/1102, 1201, 4101, 2202, 2203/2204, 5101/1301; balanced check).
- **POS UI** `lib/features/sales/presentation/pos_page.dart`
  - Product search, cart +/- , discount/paid fields, payment method, checkout,
    receipt dialog with thermal 80mm PDF print through the existing Arabic
    generator (`Printing.layoutPdf`).
  - Wired into the Sales section of the foundation shell when the local DB is
    available.
- **Sync appliers**: `products` and `sales_invoices` pull appliers; the table
  gateway falls back to one bootstrap full pull on a base schema without
  `sync_seq`.
- **Tests** `test/phase4_pos_checkout_test.dart`: full flow, rollback on
  oversell, partial payment AR, change, employee device (no journal), done
  transport + plumber parties.

## Round 2 (this round)

- **Product add/edit UI (Owner online-only)**
  - `lib/features/products/application/product_catalog_service.dart`:
    `ProductCatalogService` validates the draft, rejects a duplicate local
    `code`, and pushes changes through the online `rpc_upsert_product` RPC
    (never writes the catalog offline). Transient server errors map to
    `OfflineFailure`; constraint/validation errors to `ValidationFailure`.
    On success the returned server row is mirrored into `local_products`
    (and the Owner-only default purchase price into `local_product_costs`).
  - `lib/features/products/presentation/products_page.dart`: searchable
    catalog for every signed-in user; "منتج جديد"/edit open a full editor
    dialog (code, name, category, unit, selling/contractor/purchase price,
    brand, manufacturer, model, color, size, description, min stock, warranty,
    Set/active switches). Save is disabled for employees and while offline,
    with an Arabic banner explaining why.
  - Wired into the Products section of the shell through
    `FoundationController.remoteRpc` (`SupabaseRpcGateway` in `main.dart`).
- **Customer picker**
  - `lib/features/sales/presentation/customer_picker.dart`: searchable dialog
    (name or phone) with a cash-customer option and a "عميل جديد" shortcut;
    the POS screen now uses it instead of the long dropdown, and the receipt
    prints the selected customer name.
- **Tests**: `test/phase4_products_test.dart` (permission, offline, transient
  error, duplicate code, RPC success + local mirror + costs, edit keeps id,
  search) and `test/phase4_customer_picker_test.dart` (filter + selection,
  cash option).

## Round 3 (this round)

- **Printer selection, margins and reprint marks**
  - `lib/core/printing/print_preferences.dart`: `PrintPreferences`
    (printer url/name, thermal margin in mm, last layout, per-invoice print
    counters capped at the 200 most recent invoices) persisted as JSON by
    `PrintPreferencesStore` in the app data directory (printer names are
    workstation-local, never synced).
  - `Phase1ArabicPdfGenerator.buildThermalReceiptPdf(marginMm:)` and a
    red "إعادة طباعة - نسخة N" banner on thermal receipts and A4 headers
    (`Phase1InvoiceDocumentData.reprintCopy`).
  - POS print dialog: available printers from `Printing.listPrinters()` with
    the saved/default selection, margin field for thermal layouts, original vs
    reprint indicator; direct printing through `Printing.directPrintPdf` with a
    fallback to the system dialog. `PosCheckoutResult.toPrintData` carries the
    reprint index.
- **Tests** `test/phase4_printing_test.dart`: preferences JSON round-trip,
  margin clamping, copy numbering, counter trimming, store load/save and
  corrupt-file fallback, and margin/reprint PDF differences.

## Round 4 (this round)

- **Sales returns on the POS** `lib/features/sales/application/pos_return_service.dart`
  - Validates each line against sold - already returned quantities with
    `evaluateSalesReturnPolicy` (impossible quantity and cross-branch-offline
    rejected, >14 days only flagged).
  - Atomic transaction: `sales_returns` + items, `+qty` stock movement and
    local delta, returned-qty update on the invoice item, cash refund out of
    the cashbox, invoice debt reduction, Owner journal (`buildSalesReturn`) and
    `sync_sale_return` outbox event.
- **Deposit / reservation** `lib/features/sales/application/pos_deposit_service.dart`
  - `createDeposit`: reserves stock (`reserved_delta`, no physical movement),
    creates a `deposit_reservation` invoice, books the deposit to `2201`, and
    queues `sync_sale` with `goods_physically_moved = false`.
  - `deliver`: releases reservation + moves goods, writes `deliveries` /
    `delivery_items`, starts per-line warranty, posts deposit delivery
    recognition, queues `sync_delivery`.
  - `cancel`: releases the undelivered reservation, refunds the unearned
    deposit (or keeps the excess as customer debt) via
    `cancelDepositAfterPartialDelivery`, queues `sync_deposit_cancel`.
  - `openDeposits` lists reservations that still have open quantities.
- **POS screen** `lib/features/sales/presentation/pos_returns_deposits.dart`:
  "حجز بعربون" (deposit from cart), "استرجاع" (invoice search -> per-line
  return quantities -> refund method -> result summary) and "الحجوزات"
  (open reservations with deliver / cancel-the-rest actions), wired into
  `PosPage`.
- **Tests** `test/phase4_returns_deposits_test.dart`: return refunds and
  restocks, impossible quantity, 14-day flag, cross-branch offline rejection;
  deposit reservation invariant, oversell block, delivery release/movement,
  cancellation refund and reservation release.

## Round 5 (this round)

- **Product filters everywhere products are filtered**
  - `lib/features/products/domain/product_filter.dart`: `ProductFilter`
    (company/brand, supplier, category, model; null = all) with pure
    `matches` and per-field builders.
  - `lib/features/products/presentation/product_filter_bar.dart`: shared
    dropdown row used by both screens; supplier is hidden where cost rows are
    not available (employee PCs).
  - `ProductCatalogService.search` applies the filters in SQL (supplier via
    `local_product_costs.default_supplier_id`), plus `distinctBrands`,
    `distinctCategories`, `distinctModels`, `suppliers` and `supplierByProduct`.
  - POS catalog and the products page both show the filter bar; the POS
    filters the loaded catalog in place (works offline).
- **Return search**
  - The return dialog now matches the invoice number **or** a customer's name
    or phone (customer ids resolved from the local customers table), and the
    invoice list shows the customer name.
- **Tests**: filter combinations (brand/category/model/supplier and combined),
  distinct option lists, supplier mapping, and `ProductFilter.matches`.

## Round 6 (this round)

- **Credit sales** `PosCheckoutService`
  - `customer_credit` is now a real payment method: no cash retained, the
    whole total stays as `1201` AR on the invoice, the customer's balance grows
    by the unpaid total, and the sale requires a customer. Cash/card sales are
    unchanged.
- **Customer credit payment** `lib/features/sales/application/pos_credit_payment_service.dart`
  - Records `sales_payments`, allocates to open invoices oldest-first
    (`payment_allocations`, invoice remaining reduced), lowers the customer
    balance (overpayment stays as customer credit), writes the cashbox inflow,
    the Owner journal (`Dr cash / Cr 1201` with the customer party) and a
    `sync_payment` outbox event.
- **Plumber / driver services on the POS**
  - Services dialog (plumber + commission, driver + delivery fee + transport
    status) feeding `PosSaleServices` into checkout (already journaled as
    `2202`/`2203`/`2204`), with the services total shown in the cart.
- **POS UI** `pos_returns_deposits.dart` / `pos_services_and_payments.dart`:
  "آجل (حساب العميل)" payment option, "خدمات" and "تحصيل" buttons.
- **Invoice lookup + reprint** `lib/features/sales/presentation/pos_invoice_lookup.dart`
  - Search by invoice number, customer name or phone; the picked invoice is
    reprinted through the same print options (printer, margins, reprint mark).
    Printing was refactored to work from `Phase1InvoiceDocumentData` so a past
    invoice and a just-completed sale share the same pipeline.
  - Invoice **cancellation/reversal** is not part of this round (it needs the
    document-reversal accounting flow and a permission-aware action).
- **Tests**: credit sale AR/balance/no-cash + customer requirement, payment
  allocation oldest-first, overpayment credit, invalid amount/customer.

## Round 7 (this round)

- **Receipt identity fields**
  - The POS resolves real names from the local mirrors instead of printing
    ids: branch (`code - name` from `local_branches`), employee
    (`full_name`/`username` from `local_user_profiles`) and the store name
    from `local_invoice_settings` (branch-specific row first, then the
    branch-less row).
- **Customer balance on the invoice**
  - `Phase1InvoiceDocumentData` gained `previousBalancePiasters` /
    `currentBalancePiasters` with a `balanceLabels` rule: previous + current
    when the invoice changed the balance, otherwise one "رصيد العميل" line.
    Printed on A4/A5 (under customer/employee) and on thermal receipts.
  - The POS captures the balance before checkout and shows the post-sale
    balance (credit sales add the unpaid total); invoice reprints show the
    customer's current balance.

## Round 8 (this round)

- **Invoice cancellation (reversal)** `lib/features/sales/application/pos_invoice_cancel_service.dart`
  - Permission-gated (`Owner` or `can_cancel_invoice`); deposits are cancelled
    from the reservations screen, already-reversed invoices and invoices with
    returns are blocked.
  - Posts a linked counter-document (`reversal_of`, negative mirrored totals),
    returns stock (`+qty` movement and delta), refunds the cash taken (or
    reverses the customer balance for credit sales), clears the original's
    remaining and marks it `reversed`, mirrors the Owner journal
    (`buildDocumentReversal`) and queues `sync_document_reversal`.
  - The invoice lookup dialog now offers reprint or cancel; the POS asks for a
    reason/refund method and shows the result. `can_cancel_invoice` is passed
    from the session permissions.
- **Tests** `test/phase4_invoice_cancel_test.dart`: full reversal (stock, cash,
  mirrored journal, outbox), permission, double cancel, blocked with returns,
  credit-sale balance reversal.
- **Return search by item**: the return dialog now matches the search text
  against product name/code too, so it lists every invoice containing that
  item (combined with customer name/phone/invoice number), and each invoice
  row shows a short item summary.

## Round 9 (this round)

- **Customers screen** (the `customers` section is no longer a placeholder)
  - `lib/features/customers/application/customer_directory_service.dart`:
    search by name/phone, create/edit (mirrored to the server with a
    `sync_party` outbox event; edits never reset the balance), per-customer
    invoices and payments.
  - `lib/features/customers/presentation/customers_page.dart`: master-detail
    list with balances, add/edit dialog (name, phone, address, credit limit,
    notes, contractor), invoice and payment history, and a "تحصيل" action that
    reuses the credit-payment dialog with the customer preselected.
  - Wired into the shell for the customers section.
- **Tests** `test/phase4_customers_test.dart`: save + outbox payload, edit
  keeps balance, validation, search, history.
- **Multi-condition invoice search**: shared `searchLocalInvoices` helper
  (`invoice number`, `customer/phone`, `item`) combined with AND in both the
  return dialog and the invoice lookup, each with separate fields and an item
  search inside the selected invoice.

## Round 10 (this round)

- **Shared printing** `lib/features/sales/presentation/invoice_printing.dart`:
  `ReceiptLayout`, the print-options dialog (printer, thermal margin,
  reprint mark) and direct/system printing were extracted from the POS so any
  screen prints identically. `printPaymentReceipt` prints the new thermal
  collection receipt (`Phase1PaymentReceiptPdf`, reprint-counted).
- **Shared invoice actions** `invoice_actions.dart`: printable document from a
  stored invoice, print, and the cancel (reversal) confirmation flow;
  `Phase1InvoiceDocumentData.documentTitle` allows "مرتجع مبيعات" documents.
- **Customers screen**
  - Tapping an invoice opens its details (items, totals, remaining) with
    print / return / cancel actions (cancel needs `can_cancel_invoice`).
  - Returns are listed per customer, open in a detail dialog and can be
    printed (reusing the shared print options).
  - After a collection the receipt can be printed, and the customer's returns
    are part of the history.
  - The return dialog accepts `initialInvoice` so it opens on the chosen
    invoice.
- **Tests**: customer returns history and the payment receipt PDF.

## Round 11 (this round)

- **Suppliers** (the second half of «العملاء والموردون»)
  - `lib/features/suppliers/application/supplier_directory_service.dart`:
    search by name/phone, create/edit with a `sync_party` outbox event
    (`party_type: supplier`), opening balance only on create, payment history.
  - `lib/features/suppliers/presentation/suppliers_page.dart`: master-detail
    directory with balances («له» for credits), add/edit dialog and supplier
    payments.
  - `lib/features/parties/presentation/parties_page.dart`: the customers
    section is now two tabs (العملاء / الموردون); the shell renders it.
- **Tests** `test/phase4_suppliers_test.dart`: save + outbox payload, opening
  balance and edit behavior, validation, search, payment history.

## Round 12 (this round)

- **Inventory screen** (the `inventory` section is no longer a placeholder)
  - `lib/features/inventory/application/inventory_service.dart`:
    branch stock read model (server quantity/reserved + unconfirmed local
    deltas = effective quantity, sellable and below-min-stock flag; WAC read
    only when requested), and counted adjustments (permission `can_inventory_ops`,
    non-zero delta, required reason): adjustment document + item (+ Owner cost
    row), stock movement and local delta, Owner difference journal (only when a
    unit cost is known), and a `sync_inventory_adjustment` outbox event.
  - `lib/features/inventory/presentation/inventory_page.dart`: searchable
    stock list with reserved/min-stock info and a counted-adjustment dialog.
  - Wired into the shell for the inventory section.
- **Tests** `test/phase4_inventory_test.dart`: effective stock math and
  min-stock flag, cost visibility, decrease/increase adjustments, document /
  movement / outbox / journal rows, and the rejection cases.

## Round 13 (this round)

- **Purchases screen** (the `purchases` section is no longer a placeholder)
  - `lib/features/purchases/application/purchase_service.dart`: received
    purchase invoice - proportional invoice-discount allocation into net unit
    costs (`allocatePurchaseDiscount`), net unit costs per line, stock-in
    movement and local delta, cash out for the paid part, supplier payable for
    the rest, Owner journal (`Dr 1301 / Cr cash + Cr 2101`) and a
    `sync_purchase` outbox event; purchase list with number search.
  - `lib/features/purchases/presentation/purchases_page.dart`: purchase list
    and an entry dialog (supplier, product search, lines with quantity/cost,
    discount, paid, payment method).
  - Wired into the shell (`can_purchase` gates creation).
- **Tests** `test/phase4_purchases_test.dart`: totals and discount allocation,
  stock, cashbox, payable, journal, fully paid case, employee device, invalid
  input, list search.

## Round 14 (this round)

- **Supplier payments and purchase history in the supplier screen**
  - `lib/features/purchases/application/supplier_payment_service.dart`:
    supplier payment allocated oldest-first against open purchases
    (`total - paid - allocations`), `supplier_payments` +
    `supplier_payment_allocations`, cashbox out, Owner journal
    (`Dr 2101 / Cr cash`, supplier party) and a `sync_supplier_payment` event.
  - Suppliers page shows the supplier's purchases (total, paid, open) and
    payments, and has a "دفعة للمورد" action (`can_purchase`).
- **Purchase invoice printing**
  - Each purchase row prints through the shared print options
    (`documentTitle: 'فاتورة مشتريات'`, supplier as the party, net unit costs
    per line) with the real branch/employee names.
- **Tests** `test/phase4_supplier_payment_test.dart`: oldest-first allocation,
  overpayment, invalid amount/supplier.

## Round 15 (this round)

- **Payment receipt in every size**
  - `buildPaymentReceiptA4Pdf` (A4/A5, compact metrics for A5) next to the
    thermal receipt; the collection receipt now goes through the same print
    options dialog as invoices (A4 / A5 / thermal 80 / thermal 58, printer,
    margin, reprint mark).
  - `invoice_printing.dart` was generalized around a `PdfBuilder`, so both
    invoice-shaped documents and payment receipts share one dialog and
    dispatcher.
- **Tests**: payment receipt A4/A5 rendering (and A5 differs from A4).

## Round 16 (this round)

- **Receipt print button inside the payment dialog**: after a successful
  collection the dialog itself shows «طباعة الوصل» (with the layout/printer
  options), so it is available from both the POS and the customers screen;
  the print preferences store is passed through `showCreditPaymentDialog`.
- **Supplier balance is derived**: the supplier list and detail show
  «المستحق» = open purchases (`total - paid - allocations`) next to the stored
  balance, so purchases and supplier payments are reflected immediately
  instead of a permanently zero balance.

## Round 17 (this round)

- **Supplier payment vouchers**: the payment receipt gained `title` /
  `partyCaption` («وصل دفعة مورد» / «المورد»); the supplier screen shows a
  «طباعة الوصل» action after a payment and a print icon on every payment row
  (all four sizes, through the shared print options).
- **Inventory filters**: the stock list now has the same full filter bar as the
  other screens (company/brand, supplier, category, model); `InventoryService.stock`
  applies them in SQL (supplier via `product_costs`), and supplier options come
  from the local supplier table.
- **Tests**: inventory filter combinations.

## Round 18 (this round)

- **Products screen stock is the real stock**: the list shows the effective
  branch quantity (server branch stock + unconfirmed deltas, the same number as
  the inventory screen) via `ProductCatalogService.effectiveStockFor`, instead
  of the stale `products.stock_qty` column.
- **Sets (الأطقم)**
  - The product editor, when «طقم» is on, has a recipe section: search the
    existing catalog, add components with a quantity per Set, remove lines.
    The recipe is stored in `product_set_components`
    (`saveSetComponents`/`setComponents`).
  - `lib/features/inventory/application/set_conversion_service.dart`:
    assemble (components -> Set) or disassemble (Set -> components) using the
    Phase 2 block rules (`evaluateSetAssembly` / `evaluateSetDisassembly`) and
    the C11 delta builder. Writes `set_conversions` + items, stock movements
    and local deltas per product, and a `sync_set_conversion` outbox event.
  - Inventory screen: «تحويل طقم» dialog (Set picker with its recipe preview,
    direction, quantity).
- **Tests**: effective stock per product, recipe save/replace, disassembly +
    re-assembly stock math, missing recipe and short-component blocks.

## Round 19 (this round)

- **Assembly shortages list every short component**: the conversion service
  compares the scaled recipe with the effective sellable stock and reports
  "name: available X, required Y" per component instead of a generic message.
- **Sale shortage hints at disassembling a Set**: `StockShortage` carries
  `setHints` - the Sets that contain the sold product and currently have
  stock - and the POS error message shows «يمكن تفكيك الطقم: ... (متاح N)».
- **Tests**: detailed assembly shortage message and the stocked-set hint on a
  blocked sale.

## Round 20 (this round)

- **Return after collection refunds the whole settled amount**: a customer
  payment reduced the invoice `remaining` but never increased `paid`, and the
  return refund is capped at `paid`. Payment allocations now also increase the
  invoice's `paid_piasters`, keeping `paid + remaining = total`. Worked case:
  660 goods - 30 discount, 600 paid at sale + 30 collected -> return refunds
  630, not 600.
- **Tests**: settled-invoice return scenario.

## Round 21 (this round)

- **Reports screen** (the `reports` section is no longer a placeholder)
  - `lib/features/reports/application/daily_report_service.dart`: one-day,
    one-branch summary from the local mirror - sales (count/total/paid/
    remaining), deposits paid, reversals, returns (+cash refund), customer
    collections, purchases (+paid), cashbox in/out and net cash, and the top
    products by sales value.
  - `reports_page.dart`: day picker, metric cards and the best-selling list.
- **Tests** `test/phase4_reports_test.dart`: aggregation scoped to the branch
  and day, top-product ordering, empty day.

## Round 22 (this round)

- **Customer credit is no longer lost on collection**: the stored balance is
  reduced by the payment (never below an existing credit) and any unallocated
  excess is kept as credit:
  `balance - max(0, min(balance, amount)) - excess`. The customers list now
  shows the open-invoice debt and the credit balance side by side instead of
  hiding one behind the other.
- **Tests**: an existing credit survives a fully allocated payment.

## Round 23 (this round)

- **Treasury screen** (`lib/features/treasury/...`; the `finance` section is no
  longer a placeholder)
  - `TreasuryService`:
    - Shifts: one open shift per branch, open with opening cash, close with a
      physical cash count. Expected cash = opening + non-confidential cash flow
      - the opaque owner cash-out total; closing stores expected/counted/
      difference, electronic totals per method and the goods/services collected
      split (C13 proportional split of each sale payment), and posts the `6201`
      variance entry on the Owner device.
    - Expenses (`can_expense`): category confidentiality (Owner-only rows),
      `61xx` account from the category name (`expenseAccountForCategory`,
      default `6104`), cashbox movement, Owner journal mirror and
      `sync_expense`.
    - Internal `1101 <-> 1102` transfers (`can_transfer_cashbox`, balanced
      entry, `sync_cashbox_transfer`).
    - Plumber / driver payouts (`can_payout`): `2202`/`2203` with the party,
      party balance reduced, `sync_plumber_driver_payout`.
    - Owner withdrawals and reimbursements (Owner only): `3201`/`3102`,
      opaque owner cash-out updated for cash, `sync_owner_withdrawal` /
      `sync_owner_reimbursement`.
    - Every treasury document requires an open shift and writes its document
      row, cashbox movement, journal mirror and outbox event in one
      transaction.
  - `TreasuryPage` wired into the shell: shift tab (live drawer summary,
    statement, shift history), expenses, transfers, payouts and an Owner-only
    tab with proper dialog lifecycle.
  - Employee reads hide owner cash-outs and confidential expenses even when
    the local mirror still has the rows.
- **Accounting templates**: `buildExpenseEntry`,
  `buildOwnerWithdrawalEntry`, `buildOwnerReimbursementEntry`,
  `buildPlumberPayoutEntry`, `buildDriverPayoutEntry`,
  `buildShiftVarianceEntry`, plus the `6101-6104` constants and
  `expenseAccountForCategory`.
- **Tests**: `test/phase4_treasury_test.dart` (shift merge guard, close
  variance both ways, expense permission/confidentiality/shift, transfer,
  owner cash-outs, payouts, goods/services split, employee visibility, account
  mapping) and `test/phase4_treasury_page_test.dart` (renders every tab and
  opens a shift from the UI).
- **Deferred to the next treasury round**: document reversals, branch-to-branch
  cash transfers, expense category management, shift merging UI and vault
  printing.

## Round 24 (this round)

- **Treasury document reversals** `TreasuryService.reverseDocument`
  - Reverses posted expenses, cashbox transfers, plumber/driver payouts and
    Owner withdrawals/reimbursements: the original is marked `reversed`
    (by/at/reason), its cashbox movements are mirrored (`<type>_reversal`,
    opposite direction, attached to the open shift), party balances are
    restored on payout reversal, and the Owner journal is mirrored from the
    stored original entry (rebuilt from the document when the device has no
    journal rows).
  - Owner cash-out reversals reduce the opaque
    `owner_cashout_total_piasters`; the shift summary nets the owner buckets so
    a reversed withdrawal reads `0` again.
  - One `sync_document_reversal` outbox event per reversal (`p_document_type`,
    `p_original_document_id`, `p_reversal_document_id`, `p_reason`).
  - Gates: `can_expense`, `can_transfer_cashbox`, `can_payout`, Owner-only for
    owner documents (confidential expense reversal is Owner-only); the reason
    is required and a double reversal is blocked.
- **Treasury UI**: undo action on every posted row (expense, transfer, payout,
  owner), a `معكوس` status, and a confirmation dialog that requires the reason.
- **Tests**: expense reversal restores cash and mirrors the `6101/1101` entry
  (+ idempotency and reason), owner withdrawal reversal resets the opaque total
  and mirrors `3201`, payout reversal restores the plumber balance, transfer
  reversal mirrors both legs (net zero), permission blocks.

## Round 25 (this round)

- **One cashbox shift for the whole branch**
  `lib/data/local/local_cashbox_shift_resolver.dart`
  - POS checkout, deposits/deliveries/cancellations, returns, credit
    payments, invoice cancellation, purchases and supplier payments now attach
    to the branch's existing open shift instead of opening a new shift per
    operation (a zero-cash shift is still opened automatically when none
    exists, so the POS keeps working before the treasury is opened). Explicit
    `shiftId`s are honored.
  - This makes the treasury drawer summary, expected cash and shift close
    cover every document of the branch instead of one fragment per operation.
- **Tests** `test/phase4_cashbox_shift_integration_test.dart`: resolver reuse
  per branch (and isolation across branches), two POS sales on one shift, and
  POS + purchase attaching to a treasury-opened shift with the expected cash
  summary.

## Round 26 (this round)

- **Purchase returns** `lib/features/purchases/application/purchase_return_service.dart`
  - Validates the returned quantity against `purchase_items.returned_qty` and the
    branch's effective sellable stock (cumulative per product), then in one
    transaction writes `purchase_returns` + items, out stock movements and
    negative local deltas, updates the returned quantity, reduces the supplier
    balance (or refunds cash into the open shift), mirrors the Owner journal
    via `buildPurchaseReturn` (including `5102` variance) and queues
    `sync_purchase_return`.
  - UI: a return action on every purchase row with a per-line quantity dialog,
    settlement choice (supplier account / cash refund) and reason.
- **Tests** `test/phase5_purchase_returns_test.dart`: AP reduction + journal,
  cash refund into the shift, purchased-quantity cap, stock cap, employee
  device without journal.

## Round 27 (this round)

- **Branch stock transfers** `lib/features/inventory/application/branch_transfer_service.dart`
  - Dispatch validates source != destination and the source branch's sellable
    stock, stores the transfer (`in_transit`), items and (Owner) item costs,
    writes out movements + negative deltas, posts the `1302` dispatch journal
    and queues `sync_branch_transfer` (dispatch).
  - Receive is addressed to one branch, writes destination movements + deltas,
    marks the transfer received exactly once, posts the receive journal and
    queues the receive event.
  - UI in the inventory screen: dispatch dialog (destination branch, product
    search, quantities) and a transfers dialog with receive actions.
- **Tests** `test/phase5_branch_transfers_test.dart`: dispatch, receive once,
  same-branch and oversell blocks, employee device, filtered listing.

## Round 28 (this round)

- **Quotations** `lib/features/sales/application/quotation_service.dart`
  - Create validates and stores a priced offer (no stock movement) + one
    `sync_quotation` outbox event; search by quote number/customer/walk-in;
    cancel an open offer.
  - Conversion re-prices at the CURRENT local catalog prices (contractor price
    when requested), goes through `PosCheckoutService` so invoice/stock/outbox
    stay atomic, then marks the quotation converted and back-links the invoice.
  - UI: quotations page opened from the POS with list/search, create and
    convert dialogs.
- **Tests** `test/phase5_quotations_test.dart`: totals/validation, search,
  current-price conversion (quoted price differs), contractor pricing,
  oversell leaves the offer open, partial payment requires a customer,
  converted offers cannot be converted or cancelled again.

## Round 29 (this round)

- **Period report** `lib/features/reports/application/period_report_service.dart`
  - Date-range branch report: sales, returns, collections, purchases,
    expenses, deposits, cancellations, cash in/out and per-method net, COGS
    and gross/net profit proxy when Owner cost data exists, top products, slow
    movers, customer/supplier debt totals, inventory value and branch
    comparison.
  - The reports screen now has from/to date pickers, all metric cards, cash
    distribution chips, branch comparison, best sellers and slow movers.
- **Tests** `test/phase5_reports_test.dart`: full aggregation for one day
  (range filtering, debts, COGS/profit, cash by method, slow movers, branch
  comparison) and a two-day range.

## Round 30 (this round)

- **In-app notifications** `lib/features/notifications/...`
  - `NotificationService` scans the local mirror and returns severity-sorted
    alerts: negative stock (critical), products under their minimum stock,
    failed sync outbox rows (critical) or pending ones (info), database size at
    the 70% alert / hard limit, overdue installments (remaining amount summed
    for the branch) and overdue backups (Owner-only, from
    `local_security_state.last_backup_at`).
  - `NotificationsPanel` on the dashboard lists the alerts with a refresh
    action and reads the encrypted database file size.
  - A successful backup now records `lastBackupAt`, so the backup alert clears
    after the next backup.
- **Tests** `test/phase5_notifications_test.dart`: healthy database, low vs
  negative stock, failed vs pending sync, database size warning/critical,
  branch-scoped overdue installments, Owner-only backup alert.

## Round 31 (this round)

- **Employees section** (no longer a placeholder)
  - `EmployeeDirectoryService`: search across the mirrored profiles, permission
    states, Owner-only updates of the 10 permission flags / branch / active
    flag with one `sync_user_profile` outbox event, and the workstation-local
    idle-lock PIN (PBKDF2 hash via `PinCredential`, never queued).
  - `EmployeesPage`: searchable directory with role/branch/permission counts,
    an editor dialog with permission switches (Owner row read-only), branch,
    active flag and PIN set/clear.
- **Tests** `test/phase5_employees_test.dart`: search, permission update +
  outbox payload, non-Owner rejection, self-deactivation block, PIN
  hash/verify/clear, permission state mirror, unknown employee.

## Round 32 (this round)

- **Settings section** (no longer a placeholder)
  - `SettingsService`: invoice settings resolved branch row -> branch-less row
    -> defaults and saved with `sync_invoice_settings`; branches; expense
    categories (add/toggle with `sync_expense_category`); accounting periods;
    about (schema/workstation from the local security state).
  - `SettingsPage`: invoice form, branch list, category management with
    confidentiality, periods, app info, and an entry to the opening balances.
- **Tests** `test/phase5_settings_test.dart`: fallback chain, save + outbox,
  invalid paper size, category add/toggle/validation/ordering, periods, about,
  and widget tests for the 800px layout and a real save.

## Round 33 (this round)

- **Installments** `lib/features/sales/application/installment_service.dart`
  - `createPlan`: validated against the invoice (posted, same customer,
    remaining, no existing plan) and splits the remaining amount monthly with
    the remainder on the last row, queueing one `sync_installments` event.
  - `allocateForInvoice`: fills pending rows earliest-first; the customer
    collection service now calls it for every invoice allocation, so a payment
    keeps the plan in step.
  - `forCustomer` (pending/paid/overdue totals) and `pendingForBranch`.
  - UI: installments page opened from the POS (overdue highlighting + plan
    dialog); collections are done from the normal collection dialog.
- **Tests** `test/phase5_installments_test.dart`: split and due dates,
  validation, earliest-first allocation, collection integration, overdue
  summary.

## Round 34 (this round)

- **Opening balances** `lib/features/opening_balances/...`
  - Owner-only entry for inventory (with a movement + effective delta),
    cashbox (1101/1102), customer (debit/credit), supplier (debit/credit) and
    plumber payables: one `localOpeningBalances` row per entry, the matching
    opening journal against `3101`, party balance mirror updates, and one
    `sync_opening_balance` outbox event.
  - `OpeningBalancesPage` with a type selector, pickers, direction/payment
    method, live journal preview and the posted list; opened from Settings.
- **Tests** `test/phase5_opening_balances_test.dart`: every journal template,
  party balances, inventory movement + effective stock, Owner-only
  rejection, validation, outbox payload, listing.

## Round 35 (this round)

- **Treasury voucher printing**
  - `Phase1PaymentReceiptData` gained voucher-friendly labels: `amountLabel`,
    `showAllocated`/`allocatedLabel`, `showBalance`/`balanceLabelOverride`,
    `signaturePartyLabel` and `footerText` (defaults keep the collection
    receipt unchanged); both the A4/A5 and thermal builders honor them.
  - Every treasury row now prints through the shared print options in all
    four sizes: expense voucher, cashbox transfer voucher, plumber/driver
    payout vouchers (with the remaining payable) and Owner
    withdrawal/reimbursement vouchers.
- **Tests**: the receipt test renders a voucher and checks the labels survive
  a reprint copy and differ from a collection receipt.

## Round 36 (this round)

- **Installments screen fix**: the page is pushed as a full route from the POS
  but had no `Scaffold`/`AppBar` of its own (unlike the quotations page), so
  there was no back button and no Material surface. It is now self-contained
  with an `AppBar`.
- **Tests** `test/phase5_installments_page_test.dart` and
  `test/phase5_installments_edge_test.dart`: creating a plan from the dialog,
  the empty-database validation message, and switching customers after
  choosing an invoice (the plan lands on the last customer chosen).

## Round 37 (this round)

- **Report export (PDF / Excel)**
  - `Phase1ReportDocumentData` (+ metric and table rows) and
    `buildReportA4Pdf` in the Arabic PDF generator: RTL A4 report with the
    store/branch identity, date range, metric cards, paginated tables and a
    page footer. Tables are authored in logical order and reversed for RTL.
  - `loadArabicPdfGenerator` loads the bundled Arabic + fallback fonts once.
  - `ReportExporter`: an Excel-ready CSV (cell escaping; the page adds the
    UTF-8 BOM) and the PDF document data built from a `PeriodReport`.
  - The reports screen has «تصدير PDF» and «تصدير Excel» actions that write
    into `Documents/MKD2 Reports` and open the file with the default app.
- **Tests** `test/phase5_report_export_test.dart`: CSV metrics/tables and
  quoted cells, PDF data shape and rendering (a changed report renders
  differently).

## Validation

- `flutter test --no-pub` -> `+422 ~2: All tests passed!`
- `flutter analyze --no-pub` -> `No issues found!`

## Round 38 (this round)

- **Local SQL validation restored**
  - Docker Desktop was installed but not running; starting it fixed the
    engine. A `postgres:16` container now runs the whole Phase 2 harness
    locally: `local_pg_bootstrap` -> phase 1 -> round 3 -> `base_schema_stub`
    -> round-6 legacy seed -> round 4, and the round-6 live test passes
    ("Phase 2 Round 6 live tests passed").
  - The local PostgreSQL installation itself is unusable (missing `lib`
    directory / `plpgsql`), so Docker is the supported path.
- **First treasury sync RPC** `public.rpc_sync_expense`
  (`supabase/migrations/20261222000001_phase5_treasury_sync.sql`)
  - Idempotent by `client_tx_uuid`; Owner or `can_expense`; employee branch
    check; confidential categories are Owner-only; resolves an offline-merged
    shift to its canonical open shift; inserts the expense, its cashbox
    movement, the `61xx` / `1101-1102` journal, and grows the opaque owner
    cash-out total for confidential cash.
  - The local expense outbox payload now carries `p_expense_account_code`.
  - `supabase/tests/phase5_treasury_sync_test.sql` covers idempotent retry,
    the cash movement and journal, `can_expense` rejection, confidential
    rejection, Owner salary posting to `6102` + owner cash-out, branch
    mismatch and anon denial.

## Round 39 (this round)

- **Shift sync RPC** `public.rpc_sync_shift_open_close`
  - Open: branch check for employees, idempotent by `client_tx_uuid`, merges a
    second offline open into the canonical open shift, otherwise opens it.
  - Close: follows merges to the canonical shift, recomputes expected cash from
    the movements (physical cash only) minus the opaque owner cash-out total,
    stores counted/expected/difference, server-computed electronic totals and
    the C13 goods/services split, records the unsynced-PC acknowledgement,
    posts the `6201` variance journal and is idempotent.
  - `supabase/tests/phase5_treasury_sync_test.sql` now also covers the merge,
    a shortage close (expected 4500, difference -500, exactly one variance
    entry), an idempotent retry and a balanced B2 close with no variance.

## Round 40 (this round)

- **Treasury and master-data sync RPCs** (all in
  `20261222000001_phase5_treasury_sync.sql`, validated in the Docker harness):
  - `rpc_sync_cashbox_transfer` (1101 <-> 1102, both movements + journal,
    `can_transfer_cashbox`).
  - `rpc_sync_owner_withdrawal` (`Dr 3201`) and
    `rpc_sync_owner_reimbursement` (`Dr 3102`), Owner only, cash grows the
    opaque owner cash-out total.
  - `rpc_sync_plumber_driver_payout`: `Dr 2202/2203`, party balance reduced,
    `can_payout`.
  - `rpc_sync_party`: customer/supplier upsert, protected customer fields
    Owner-only, Owner opening balance journal (`1201/2101` against `3101`).
  - `rpc_sync_user_profile`: Owner-only permission/branch/active edit (role
    never changes, no self-deactivation).
  - `rpc_sync_invoice_settings` (adds the missing `header_text`/`footer_text`
    columns idempotently) and `rpc_sync_expense_category`, Owner only.
  - `rpc_sync_opening_balance`: inventory/cashbox/customer/supplier/plumber
    opening journals + mirror updates + inventory movement.
  - `rpc_sync_installments`: validated plan insert, idempotent per invoice.
- **Tests**: `phase5_treasury_sync_test.sql` now also covers transfer
  permission and journal, owner cash-outs, plumber/driver payouts and balances,
  party opening balances and protected fields, employee permission edits,
  invoice settings, category toggle, cashbox opening balance and installment
  idempotency.

## Round 41 (this round)

- **Money-document sync RPCs**
  - `rpc_sync_purchase`: server-computed totals, proportional net cost per
    line, branch stock + WAC update, `purchase_receipt` movement, cash out,
    `Dr 1301 / Cr cash + Cr 2101` journal, idempotent.
  - `rpc_sync_payment`: customer collection with allocations, invoice
    remaining/paid update, customer credit excess, cashbox in,
    `Dr cash / Cr 1201`.
  - `rpc_sync_supplier_payment`: supplier payment with allocations, purchase
    paid update, supplier balance, cash out, `Dr 2101 / Cr cash`.
- **Tests** `supabase/tests/phase5_money_sync_test.sql`: purchase totals/items/
  movement/cash/journal + retry, collection allocation and credit excess,
  supplier payment allocation and balance, and `can_purchase` rejections.

## Round 42 (this round)

- **Stock-document sync RPCs**
  - `rpc_sync_quotation`: server-computed quotation totals and line totals,
    idempotent create, and a cancel action that works from just the ids.
  - `rpc_sync_inventory_adjustment`: counted adjustment document + items,
    stock update (never below zero), `adjustment` movement and the
    `5201/1301` WAC journal (entry removed when no value).
  - `rpc_sync_set_conversion`: assembly/disassembly with signed stock per
    role, negative-stock guard, `set_assembly`/`set_disassembly` movements and
    conversion items.
- **Tests** `supabase/tests/phase5_stock_docs_sync_test.sql`: quotation
  create/retry/cancel, adjustment stock + journal + negative guard, Set
  disassembly/assembly round trip + negative guard.

## Round 43 (this round)

- **Branch transfer and purchase return sync RPCs**
  - `rpc_sync_branch_transfer` (dispatch/receive): source stock guard,
    transfer + items + Owner item costs, `transfer_out` movement, `1302`
    dispatch journal; receive checks the destination branch, adds stock once,
    marks the transfer received and posts the `1302` receipt journal.
  - `rpc_sync_purchase_return`: returned quantity capped by the purchase item,
    stock out, WAC recalculation with `5102` variance, supplier payable or cash
    refund into the shift, `purchase_return` movement and journal.
- **Tests** in `phase5_money_sync_test.sql`: transfer dispatch/receive with
  stock, movements, journals and single receipt; purchase return AP reduction,
  cash refund, and the returned-quantity bookkeeping.

## Round 44 (this round)

- **Sales sync RPCs**
  - `rpc_sync_sale`: server-computed totals, stock deduction with WAC/COGS,
    plumber/delivery service rows, deposit reservations without stock movement,
    customer credit application, cashbox movement, and a balanced
    `cash + AR = revenue (+ services)` journal with `5101/1301`.
  - `rpc_sync_sale_return`: sold-quantity cap, stock back, refund vs AR
    reduction, invoice paid/remaining update, customer balance, cashbox refund,
    `4102` / `1201` / `5101/1301` mirror journal.
  - Shared `private.ensure_open_shift` opens a zero-cash branch shift like the
    client when none exists.
- **Tests** `supabase/tests/phase5_sales_sync_test.sql`: standard cash sale
  (totals, stock, balance, five journal lines, retry), credit sale consuming the
  customer credit, partial return (bookkeeping, stock, refund, journal) and the
  over-return block.

## Round 45 (this round)

- **Final sync RPCs**
  - `rpc_sync_delivery`: deposit reservation delivery, delivered-quantity cap,
    stock out, delivery rows, revenue recognition against `2201` (excess to
    `1201`) and `5101/1301` COGS.
  - `rpc_sync_deposit_cancel`: releases the undelivered reservation, refunds the
    paid deposit into the drawer, cancels the invoice and posts `2201` against
    the cash account.
  - `rpc_sync_document_reversal`: invoice reversal (stock restore, cash mirror,
    AR correction, mirrored sale journal) and the generic treasury reversal
    (status, mirrored cash movements, owner cash-out reduction, party balance
    restore, mirrored journal) with permission checks.
- **Tests** `phase5_final_docs_sync_test.sql`: delivery (idempotent, revenue
  journal), deposit cancel with refund, expense reversal (status/cash/journal)
  and invoice reversal (status, stock restore, mirrored journal).
- **Coverage**: all 26 client outbox event types now have a matching server
  RPC (`sync_offline_sale` + 25 `rpc_sync_*`).
- **Fresh-database verification**: a brand-new database was built from the
  bootstrap through every migration and all SQL suites passed (round-6 live,
  treasury, money, stock documents, sales, final documents).

## Round 46 (this round)

- **Phase 2 base schema reconstructed** as a real migration
  `20261215000001_phase2_base_schema.sql` (the original was never committed;
  only the test stub existed). It keeps the stub's tables/columns and adds the
  missing production hardening:
  - RLS enabled on every public table; writes revoked from `anon` and
    `authenticated` (documents are RPC-only).
  - Explicit SELECT policies per category: Owner-only (journal, audit,
    opening balances, owner cash-outs, costs, archive, conflicts), branch-scoped
    operational tables, authenticated catalog/party reads, confidential
    expenses/categories hidden from employees, purchaser/payout gates, and
    sales documents readable across branches per C4.
  - The test-only party RPC moved to `supabase/tests/base_test_helpers.sql`.
- **Validated from scratch**: a fresh database built from phase 1 -> round 3 ->
  the new base -> seed -> round 4 -> phase 4/5 migrations (no stub) passes every
  SQL suite (round-6 live, treasury, money, stock documents, sales, final).
- **Deployed to Supabase**: pushed the base, round-4, product-upsert and
  treasury-sync migrations to the linked MKD2 project. The remote migration
  history lists all six, the REST API exposes the new tables, and
  `rpc_sync_expense` exists with execute denied to `anon`.

## Round 47 (this round)

- **Opening balances screen fix**: the page is pushed as a full route from
  Settings but had no `Scaffold`/`AppBar` of its own, so there was no back
  button and no Material surface. It now owns a `Scaffold` (title, branch
  label, refresh action) for the owner, loading and denial states.
- **Tests** `test/phase5_opening_balances_page_test.dart`: posting a cashbox
  opening balance from the UI (row + journal), switching through every entity
  type without an exception, and the non-Owner denial.

## Round 48 (this round)

- **Sync crash on a pull UNIQUE conflict fixed**: the server assigns its own
  ids, so a sale pushed from this PC came back under another id and
  `insertOnConflictUpdate` (which only handles the primary key) failed on
  `local_sales_invoices.invoice_number/client_tx_uuid`; a product created
  offline could fail on `local_products.code` the same way.
  - The `sales_invoices` applier now reconciles on `client_tx_uuid` (then the
    invoice number) and updates the existing local row, keeping its id so
    local references stay valid.
  - The `products` applier reconciles on the unique code the same way.
- **Tests** `test/phase5_sync_pull_conflicts_test.dart` reproduce both
  `SqliteException(2067)` cases and assert one reconciled row.

## Round 49 (this round)

- **Sync progress bar**: `SyncEngine.runOnce` accepts an `onProgress` callback
  and reports a `SyncProgress` step per pushed outbox row and per pulled table
  (`fraction` clamped 0..1). `FoundationController` exposes `syncProgress`
  while the run is active, and the dashboard shows a `LinearProgressIndicator`
  with the current step label under «مزامنة الآن».
- **Tests** `test/phase5_sync_progress_test.dart`: fraction clamping and the
  monotonic step sequence ending at 100%.

## Round 50 (this round)

- **Faster, change-only pulls**
  - The pull page size went from 200 to 500 rows (fewer round trips on the
    first bootstrap pull).
  - The three pull appliers now compare the incoming server `sync_seq` with the
    stored one and skip the write when the device already has that revision
    (products, branch stock, sales invoices); a newer revision still updates.
  - The sales-invoice applier stores the pulled `sync_seq` so later pulls can
    be skipped, and tolerates a row without `client_created_at`.
- **Tests**: the pull-conflict suite now asserts that a same-revision row is
  skipped and a newer one rewrites, for both products and sales.

## Round 51 (this round)

- **Continuous sync progress**: `SyncProgress` now carries a 0..1 `value`
  instead of coarse steps. The pull reports row-level progress (every 10
  applied rows and at each page end) with a creeping fraction inside each
  table's slice, the push reports per outbox row, and the dashboard bar is
  animated with `TweenAnimationBuilder` so it moves smoothly instead of
  jumping between tables.
- **Tests**: the progress suite pulls 25 rows and asserts several row-level
  events, monotonic values and a final 100%.

## Round 52 (this round)

- **Runaway pull fixed** (the counter reaching 300,000 rows): `branch_stock`
  had no `sync_seq` on the server, so the bootstrap fallback re-assigned the
  same page forever with increasing synthetic sequences.
  - The engine now stops a table when a page applies nothing new.
  - The bootstrap fallback pages by offset (the synthetic sequence is the next
    offset) instead of re-reading the first page.
  - New migration `20261223000001_pull_sync_seq_fixes.sql`: `branch_stock`
    gains `sync_seq` (backfilled, indexed, trigger), and `sales_invoices` gets
    its missing `sync_seq` trigger so updates reach other PCs. Pushed to
    Supabase and validated in the local harness.
- **Tests**: a fake transport that always returns the same page with
  `hasMore: true` stops after exactly two calls and applies the rows once.

## Round 53 (this round)

- **False "failed sync" alert fixed**: the notification counted any outbox
  row with a retry count or old error text, including rows that had synced
  successfully afterwards. It now alerts only for rows that still need
  attention (`rejected_review`, or a pending/held row with an error). The sync
  engine also clears `retry_count` when a push finally commits.
- **Tests**: a synced row with a stale error no longer alerts, while a
  rejected row still does.

## Round 54 (this round)

- **Master-data pulls (branch/employee names, pickers, employees screen)**
  - Only three tables were pulled, so `local_branches` and
    `local_user_profiles` stayed empty: printed receipts fell back to ids and
    the employees screen showed nobody.
  - New pull appliers for `branches`, `user_profiles` (never `pin_hash`),
    `invoice_settings`, `customers`, `suppliers`, `plumbers`, `drivers` and
    `expense_categories`, all with the same-revision skip; `main.dart` pulls
    those tables.
  - Server migration `20261223000002_master_pull_sync_seq.sql` backfills
    `sync_seq`, indexes it and adds the touch trigger for those eight tables
    (pushed to Supabase).
- **Close all shifts button**
  - `TreasuryService.closeAllShifts`: merges every extra open shift of the
    branch into the earliest one (opening cash becomes an inflow, movements
    are re-linked, owner cash-outs are folded), then closes it with the counted
    cash through the normal variance flow.
  - The shift tab has «إغلاق كل الورديات» beside «إغلاق الوردية» (reusing the
    cash-count dialog) and reports the merged count and the difference.
- **Tests**: master appliers fill the mirrors, keep the local PIN and skip the
  same revision; close-all merges and computes the expected cash; no open
  shifts is rejected.

## Round 55 (this round)

- **Invoice column toggles**: the settings invoice card shows a filter chip per
  printable column (serial, code, quantity, unit price, line total, customer,
  employee, warranty). They are stored per workstation in the print
  preferences JSON (`hidden_invoice_columns`, no schema change) and applied by
  the A4/A5/A3/A6/Letter and thermal invoice builders.
- **More paper sizes**: A3, A6 and Letter join A4/A5/thermal 80/58 both in the
  settings dropdown and in the print dialog layouts (the PDF generator already
  accepts any page format).
- **Tests**: preferences round-trip/sanitization of hidden columns, A3 page
  size plus hidden-column output differences for A4 and thermal, and the
  updated settings paper-size validation.

## Round 56 (this round)

- **Invoice columns**: added a discount column and per-line warranty column
  (both toggleable in the settings, `-` when zero), populated from the stored
  invoice items on reprints and from the line discount on POS receipts.
- **Invoice layout**: the warranty line was removed from the A4 and thermal
  footers, quantities drop a trailing `.0` when they have no decimals
  (`formatQuantity`), and the invoice (lines, totals, balances) prints numbers
  without the currency suffix via `formatAmount`; payment receipts keep
  `formatEgp`.
- **Tests**: quantity/amount formatting and the hidden-column PDF differences.

## Round 57 (this round)

- **Immutable invoices**: collections and returns no longer rewrite the
  original invoice row. The receipt allocation and the return document are the
  links, and the open/settled amounts are derived
  (`invoice_balance_ledger.dart`: `openAmountOf`, `settledAmountOf`).
  - Collections allocate against the derived open amount, keep writing the
    allocation, customer balance, cashbox and journal.
  - Returns refund against the settled amount (sale payment + collections) and
    leave the invoice untouched.
  - Installment plans, customer outstanding totals and the invoice views use
    the derived amounts.
- **Linked document printing**: printing a stored invoice that has receipts or
  returns offers «الفاتورة فقط» or «الفاتورة مع المستندات المربوطة», and prints
  them together as one PDF (`buildCombinedInvoicePacket`; the page builders can
  now append to a shared `pw.Document`).
- **Tests**: the credit-payment and return tests now assert the invoice row is
  unchanged while the derived amounts settle it; the printing test asserts a
  combined packet has the invoice plus receipt pages.

## Round 58 (this round)

- **Complete return document**: one shared `returnDocument` builder (in
  `invoice_actions.dart`) used by both the standalone return print and the
  linked-document packet. It prints the «مرتجع مبيعات» title, the original
  invoice reference (`Phase1InvoiceDocumentData.referenceNote`, new and shown
  on A4 and thermal), the customer/employee, every returned line with code,
  name, quantity and unit refund, plus the refunded cash and reduced debt.
- **Tests** `test/phase5_return_document_test.dart`: title, original invoice
  note, line and totals of a stored return.

## Round 59 (this round)

- **Return screen refresh**: after «إتمام الاسترجاع» the dialog reloads the invoice items (so the returned quantity and remaining lines update) and the invoice list; previously the return was written but the screen kept its old data.
- **Print the return**: a «طباعة فاتورة الاسترجاع» button appears once the return completes and prints the complete `returnDocument` (title, original invoice reference, lines and totals) through the shared print options with the workstation preferences.
- `showReturnDialog` accepts the print preferences and both callers (POS and customers) pass them.

## Round 60 (this round)

- **The return document now explains itself to the customer**: the summary
  captions are «قيمة المرتجع / الخصم / صافي المرتجع / المسترد نقداً / المخصوم من
  الدين» (label overrides on `Phase1InvoiceDocumentData`), and the debt before
  and after the return is printed as previous/current balance. The figures are
  derived from the immutable invoice plus the stored return, so a 600 sale with
  10 discount and 30 paid shows the 30 refund and the 560 old debt.
- **Titles always print**: the thermal receipt no longer hides the title for a
  standard sale, so an invoice and its return keep their headings when printed
  together in one packet.
- Every caller (return dialog, linked packet, customers page) passes the
  before/after debt.

## Remaining before delivery

- Phase 6: installers, manuals, real restore test, security review and pilot.
- Real-device acceptance of the synced flows (the server RPCs are validated in
  the local harness and now deployed, but not yet exercised by the live app).
- Deeper sync reconciliation: pulled child rows still reference server ids, so
  a full id-mapping pass (or client-supplied ids in the RPCs) is the next step.

(The idle-lock controller test was pinned to a fixed activity time; it was
wall-clock dependent and failed after 10:11 UTC.)

## Phase 4 status: COMPLETE

Product add/edit (Owner online-only), customer picker, printer selection /
margins / reprint marks, deposit-reservation and return flows, product filters
and the return search are all implemented and tested. The remaining shell
sections (inventory, purchases, customers, finance, reports, employees,
settings) are the next feature areas.

