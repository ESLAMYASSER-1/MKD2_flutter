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

## Validation

- `flutter test --no-pub` -> `+417 ~2: All tests passed!`
- `flutter analyze --no-pub` -> `No issues found!`

## Remaining before delivery

- Server sync RPCs for the local outbox events (only `sync_offline_sale` and
  `rpc_upsert_product` exist). This needs a live PostgreSQL/Supabase project
  because the local PostgreSQL install has no SQL modules and Docker is not
  running, so the SQL test harness cannot execute here.
- Phase 6: installers, manuals, real restore test, security review and pilot.

(The idle-lock controller test was pinned to a fixed activity time; it was
wall-clock dependent and failed after 10:11 UTC.)

## Phase 4 status: COMPLETE

Product add/edit (Owner online-only), customer picker, printer selection /
margins / reprint marks, deposit-reservation and return flows, product filters
and the return search are all implemented and tested. The remaining shell
sections (inventory, purchases, customers, finance, reports, employees,
settings) are the next feature areas.

