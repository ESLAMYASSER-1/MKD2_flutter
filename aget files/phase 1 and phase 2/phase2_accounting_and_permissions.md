# Phase 2 Design — Part 3: Chart of Accounts, Accounting Rules & Permissions Matrix

> [!NOTE]
> **Accountant Review Applied:** This revision incorporates all 6 accountant review decisions (cross-branch source WAC COGS, plumber installed/not-installed return logic, return-before-delivery refund, purchase return WAC & `5102` cleanup, shrinkage/transfer/cashbox-movement templates, and `3301` Retained Earnings annual closing before archiving).

---

## 1. Chart of Accounts (COA)

| Code | Arabic Account Name | English Account Name | Type | Normal Balance | Notes |
|---|---|---|---|---|---|
| `1101` | الخزينة النقدية للفرع (نقدي) | Branch Cashbox — Physical Cash | Asset | Debit | Single branch cashbox; **only `1101` physical cash is counted at shift closing** |
| `1102` | الخزينة النقدية للفرع (مدفوعات إلكترونية) | Branch Cashbox — Electronic Methods | Asset | Debit | Broken down by `payment_method` (bank transfer, InstaPay, wallets, cards) |
| `1109` | معلق مرتجعات ومبالغ تحت الفحص | Return & Cash Conflict Suspense | Asset (Clearing) | Debit | Records cash that physically left drawer on a conflicting offline return until Owner resolves |
| `1201` | ذمم العملاء (المبيعات الآجلة) | Accounts Receivable — Customers | Asset | Debit | Party sub-ledger by `customer_id` |
| `1301` | مخزون البضاعة (بسعر التكلفة المرجح) | Merchandise Inventory (WAC) | Asset | Debit | Valued per variant per branch |
| `1302` | بضاعة بالطريق (تحويلات بين الفروع) | Inventory in Transit (Inter-branch) | Asset | Debit | Cleared when destination confirms transfer receipt |
| `2101` | ذمم الموردين | Accounts Payable — Suppliers | Liability | Credit | Party sub-ledger by `supplier_id` |
| `2201` | عربون وحجوزات عملاء (إيراد غير مكتسب) | Customer Deposits / Unearned Revenue | Liability | Credit | **Not revenue until goods delivered** |
| `2202` | مستحقات عمولات السباكين | Plumber Commissions Payable | Liability | Credit | **Not store revenue**; sub-ledger per named `plumber_id` (can go negative if reversed after payout, deducting from future commissions) |
| `2203` | مستحقات التوصيل (أجرة السائقين) | Delivery Fees Payable (Drivers) | Liability | Credit | **Not store revenue**; pass-through collected for driver, paid from cashbox |
| `3101` | رأس المال / أرصدة افتتاحية | Owner Capital & Opening Equity | Equity | Credit | Offset for owner-entered opening balances |
| `3201` | مسحوبات المالك | Owner Withdrawals (Drawings) | Equity (Contra) | Debit | **Never** an operating expense |
| `3301` | الأرباح المحتجزة (الأرباح المرحلة) | Retained Earnings | Equity | Credit | Target of the mandatory annual year-end closing entry before archiving |
| `4101` | إيرادات المبيعات | Sales Revenue | Revenue | Credit | Net of invoice discount |
| `4102` | مردودات ومسموحات المبيعات | Sales Returns | Revenue (Contra) | Debit | Keeps gross sales and returns separately reportable |
| `5101` | تكلفة البضاعة المباعة | Cost of Goods Sold (COGS) | COGS | Debit | Authoritative WAC at server commit order |
| `5102` | تسوية فروق تكلفة المخزون | Inventory Cost Variance Adjustment | COGS | Debit/Credit | Negative-stock replenishment variance and purchase-return zero/negative value cleanup |
| `5201` | عجز / زيادة جرد وتالف وفقد | Inventory Shrinkage, Damage & Stocktake Diff | Expense / COGS | Debit/Credit | Damaged, lost, broken in transport, stocktake variance |
| `6101` | مصروفات تشغيلية — إيجار | Operating Expense — Rent | Expense | Debit | |
| `6102` | مصروفات تشغيلية — مرتبات | Operating Expense — Salaries | Expense | Debit | |
| `6103` | مصروفات تشغيلية — كهرباء ومياه ومرافق | Operating Expense — Utilities | Expense | Debit | |
| `6104` | مصروفات تشغيلية — نقل وصيانة وأخرى | Operating Expense — Transport, Maint & Other | Expense | Debit | Configurable categories map to `6101–6109` |
| `6105` | عمولات سباكين متحملة على المرتجعات | Absorbed Plumber Commissions (Returns) | Expense | Debit | `[PROPOSED FOR ACCOUNTANT]` Used when plumber installed/keeps commission and store bears it instead of deducting from customer |
| `6201` | فروق جرد الصندوق (عجز/زيادة الوردية) | Cashbox Shift Over / Short | Expense / Other | Debit/Credit | Physical cash count difference on shift close |

---

## 2. Automated Double-Entry Journal Templates

### 2.1 Standard Sale (Same-Branch Stock)
- **Debit** `1101` Cash / `1102` Electronic Cashbox: `paid_piasters` (split by `payment_method`)
- **Debit** `1201` Accounts Receivable: `remaining_piasters` (if `> 0`)
- **Credit** `4101` Sales Revenue: `net_goods_total_piasters` (`subtotal - discount`)
- **Credit** `2203` Delivery Fees Payable (Drivers): `delivery_fee_piasters` (if `> 0`)
- **Credit** `2202` Plumber Commissions Payable (`party_id = plumber_id`): `plumber_commission_piasters` (if `> 0`)
- **Debit** `5101` COGS / **Credit** `1301` Inventory: `SUM(qty × branch_wac)`

### 2.2 Cross-Branch Sale (Per-Line `sales_invoice_items.source_branch_id`)
For any invoice line where `line.source_branch_id` (e.g. `B2`) differs from the invoicing branch (`B1`), COGS **must equal the exact cost transferred from the source branch (`B2` `branch_stock_costs.wac_piasters`)**. `B1`'s existing WAC is **never** used for COGS and **never** recalculated by the cross-branch transfer:
1. **Auto Internal Transfer (`B2 -> B1`, `transfer_cost = SUM(qty × B2.wac_piasters)`):**
   - Source Branch `B2`: **Debit** `1302` Inventory in Transit (`transfer_cost`) / **Credit** `1301` Inventory (`B2`) (`transfer_cost`)
   - Invoicing Branch `B1`: **Debit** `1301` Inventory (`B1`) (`transfer_cost`) / **Credit** `1302` Inventory in Transit (`transfer_cost`)
   *(No WAC recalculation occurs on `B1`; `B1` physical stock nets to unchanged.)*
2. **Sale & Exact Source-WAC COGS (`B1`):**
   - Same revenue / cash / AR / `2202` / `2203` lines as 2.1, and:
   - **Debit** `5101` COGS (`B1`) / **Credit** `1301` Inventory (`B1`): **`transfer_cost`** (exact `B2` source WAC).

### 2.3 Customer Deposit / Reservation & Partial-Delivery Cancellation (Confirmed Decision)
1. **On Deposit Creation:**
   - **Debit** `1101`/`1102` Cashbox: `deposit_paid` / **Credit** `2201` Customer Deposits: `deposit_paid`.
   - `branch_stock.reserved_qty` increases immediately; cross-branch transfers do **not** run yet (they run at delivery time).
2. **On Each Partial Delivery (`deliveries` + `delivery_items`):**
   - Cross-branch lines transfer from source branch at delivery time (`B2 -> B1` via `1302` at `B2` source WAC).
   - Delivered goods valued at **invoice price after discounts** (`V_deliv`). Plumber commission recognized proportionally (`C_deliv = round(total_comm × V_deliv / V_total_goods)`). Delivery fee (`2203`) recognized when delivery completes (`delivery_status = 'done'`).
   - **Debit** `2201` Deposits (up to remaining deposit) + `1101`/`1102` (any new payment) + `1201` AR (if unpaid balance on delivered goods) / **Credit** `4101` Revenue (`V_deliv`) + `2202` Plumber (`C_deliv`) + `2203` Driver (`delivery_done ? fee : 0`); **Debit** `5101` COGS / **Credit** `1301` Inventory (`delivered_cost`).
3. **On Cancellation After Partial Delivery:**
   - Release `reserved_qty` for all undelivered quantities. Pending delivery fee is not counted; completed delivery fee is not refunded. Plumber commission applies **only to delivered goods**, following the *"did the plumber install?"* rule (`installed` -> kept or `6105` store-borne; `not installed` -> reversed via `Dr 2202`).
   - **Customer-deductible commission (`customer_chargeable_comm`):** `C_deliv` **only** when `did_plumber_install == true` AND `commission_bearer == 'customer_deduction'`. When `did_plumber_install == true` AND `commission_bearer == 'store_expense'` (`6105`), the store bears `C_deliv` and the customer is **NOT** deducted that commission (`customer_chargeable_comm = 0`).
   - `refund = total_paid - (V_deliv + delivery_done_fee + customer_chargeable_comm)`. If `refund >= 0`, refund cash (`Cr 1101`); if `refund < 0`, refund `0` and keep `abs(refund)` as customer debt (`1201 AR`).

   **Balanced Example A — Refund Case (`700 EGP` paid, `400 EGP` goods delivered, pending delivery):**
   - Order: `1,000` goods (cost `700`), `100` plumber comm (10%), `50` delivery (`pending`). Paid deposit: `700` (`Dr 1101: 700 / Cr 2201: 700`).
   - Partial Delivery 1 (`400` goods, cost `280`, delivery still `pending`, `C_deliv = 40`):
     - `Dr 2201 Deposits: 440` / `Cr 4101 Revenue: 400` + `Cr 2202 Plumber: 40` (Debits `440` = Credits `440`)
     - `Dr 5101 COGS: 280` / `Cr 1301 Inventory: 280` (Remaining `2201` = `260`)
   - Cancel remaining `600` (plumber installed delivered `400` = Yes, customer deduction):
     - `earned = 400 + 0 (pending) + 40 = 440`; `refund = 700 - 440 = 260`:
     - **`Dr 2201 Deposits: 260` / `Cr 1101 Cash: 260`** (`2201` = `0`, Debits `260` = Credits `260`).

   **Balanced Example B — Debt Case (`300 EGP` paid, `400 EGP` goods delivered, delivery `done` `50`):**
   - Same order; Paid deposit: `300` (`Dr 1101: 300 / Cr 2201: 300`).
   - Partial Delivery 1 (`400` goods, cost `280`, delivery `done` `50`, `C_deliv = 40`; `earned = 400 + 50 + 40 = 490`):
     - **`Dr 2201 Deposits: 300` + `Dr 1201 AR: 190` / `Cr 4101 Revenue: 400` + `Cr 2203 Driver: 50` + `Cr 2202 Plumber: 40`** (Debits `490` = Credits `490`)
     - `Dr 5101 COGS: 280` / `Cr 1301 Inventory: 280`
   - Cancel remaining `600` (plumber installed = Yes, `customer_deduction`): `refund = 300 - 490 = -190` → **Refund `0`**, **`190` stays Customer Debt (`1201 AR`)** (`2201` = `0`, balanced!). *(If `did_plumber_install = No`, reverse `C_deliv`: `Dr 2202: 40 / Cr 1201 AR: 40`, reducing debt to `150`.)*

   **Balanced Example C — Store Bears `6105` Case (`700 EGP` paid, `400 EGP` delivered, `40` commission absorbed by store):**
   - Same `1,000` order; Paid deposit: `700` (`Dr 1101: 700 / Cr 2201: 700`). Partial Delivery 1 delivers `400` goods (cost `280`), delivery still `pending`, `C_deliv = 40` (`Dr 2201: 440 / Cr 4101: 400 + Cr 2202: 40`; `Dr 5101: 280 / Cr 1301: 280`; remaining `2201` = `260`).
   - Cancel remaining `600` (`did_plumber_install = Yes`, **`commission_bearer = 'store_expense'` (`6105`)**):
     - `customer_chargeable_comm = 0`, so `refund = 700 - (400 + 0 + 0) = 300`:
     - **`Dr 2201 Deposits: 260` + `Dr 6105 Plumber Commission Borne by Store: 40` / `Cr 1101 Cash: 300`** (`2201` = `0`, Debits `300` = Credits `300`, customer receives full `300` while plumber keeps `40` in `2202`).

### 2.4 Sales Return (Plumber Installed Prompt & Delivery Status Check)
At return time, the UI **must** prompt *"هل قام السباك بتركيب البضاعة؟ / Did the plumber install the goods?"* whenever the invoice has plumber commission (`> 0`), and checks `delivery_status`:
- **Goods Revenue Return:** **Debit** `4102` Sales Returns (`goods_return_piasters`).
- **Plumber Commission Rule (Replaces earlier proportional rule):**
  - **If `did_plumber_install == true` (Installed):** Plumber keeps the commission (`0` debit to `2202`). The employee chooses `kept_commission_bearer` and **must enter a reason**:
    - **Option A (`customer_deduction` — Deduct from customer refund):** Customer receives only `goods_return_piasters` (`Dr 4102 goods_return / Cr 1201 or 1101 goods_return`).
    - **Option B (`store_expense` — Store bears the commission) `[PROPOSED FOR ACCOUNTANT]`:** Customer receives `goods_return_piasters + kept_commission_piasters`, and the store absorbs the commission (`Dr 4102 goods_return + Dr 6105 absorbed_commission / Cr 1201 or 1101 goods_return + kept_commission`). Shown explicitly in the Owner's Daily Report.
  - **If `did_plumber_install == false` (Not Installed):** **Debit** `2202` Plumber Commissions Payable (`party_id = plumber_id`): `reversed_commission_piasters`, increasing the customer's return credit/refund (`goods_return + reversed_commission`). If the plumber was already paid, `plumbers.balance_piasters` goes negative (deducted automatically from future commissions and shown as a debit adjustment line on the plumber's statement).
- **Delivery Fee Rule:**
  - **If `delivery_status == 'pending'` (Not Delivered Yet):** **Debit** `2203` Delivery Fees Payable (`delivery_fee_piasters`), refunded/credited to customer.
  - **If `delivery_status == 'done'` (Already Delivered):** `0` debit to `2203`; delivery fee is **not refunded**.
- **Settlement Side (Credit):**
  - **Credit** `1201` Accounts Receivable: `debt_reduced_piasters` *(for installment invoices, unpaid installments are reduced starting from the **end of the schedule** first)*.
  - **Credit** `1101` Physical Cashbox: `cash_refund_piasters` *(excess after debt reduction, strictly `<= total_actually_paid`)*.
- **Inventory Cost Restoration & WAC Recalculation (Receiving Branch):**
  - **Debit** `1301` Inventory (at receiving branch) / **Credit** `5101` COGS: `SUM(qty × original_sale_cost_piasters)`.
  - Recalculate receiving branch `branch_stock_costs.wac_piasters` with the returned goods at their `original_sale_cost_piasters` (settling any negative stock via `5102` first).
- **Conflicting Return Where Cash Already Left Drawer (`1109` Suspense):**
  - If an offline duplicate/over-qty return cannot restore stock/revenue, do **not** drop the cash outflow: post **`Dr 1109` Return & Cash Conflict Suspense / `Cr 1101` Physical Cash** (`cash_refund_piasters`) and queue for Owner review.

### 2.5 Purchase Receipt & Purchase Return
- **Purchase Receipt (`status = 'received'`):**
  - Allocate `purchases.discount_piasters` proportionally (remainder-safe in piasters) across `purchase_items` to compute `net_unit_cost_piasters` **before** updating WAC.
  - **Debit** `1301` Inventory (`net_purchase_cost`) / **Credit** `1101`/`1102` (`paid`, per `payment_method` + `shift_id`) + `2101` Accounts Payable (`remaining`).
  - If `old_qty < 0`, negative-stock deficit settles first (posting cost difference to `5102` COGS variance); remaining positive qty gets weighted average cost using `net_unit_cost_piasters`.
- **Purchase Return:**
  - **Stock guard:** Block returning more than **`branch_stock.quantity - branch_stock.reserved_qty`** (unreserved available stock) or remaining unreturned purchase quantity.
  - Let `credit_inv = returned_qty × original_net_unit_cost`, `old_value = old_qty × old_wac`, `rem_qty = old_qty - returned_qty`, `rem_value = old_value - credit_inv`.
  - **Normal case (`rem_qty > 0` and `rem_value >= 0`):**
    - **Debit** `2101` Accounts Payable (or `1101` Cashbox refund): `credit_inv`
    - **Credit** `1301` Inventory: `credit_inv`
    - Recalculate `new_wac = round_half_up(rem_value / rem_qty)`.
  - **Edge case (`rem_qty == 0` with `rem_value != 0`, OR `rem_qty > 0` with `rem_value < 0`):**
    - Clamp `1301` Inventory credit to `old_value` (`new_value = 0`, `new_wac = 0`) and post `variance = credit_inv - old_value` to **`5102`** so Inventory never holds a non-zero value at zero quantity or a negative inventory value:
      - **Debit** `2101` AP / `1101` Cash: `credit_inv`
      - **Credit** `1301` Inventory: `old_value`
      - If `variance > 0` (credit side shortfall): **Credit** `5102` (`variance`)
      - If `variance < 0` (debit side shortfall, e.g., `rem_qty == 0` and `old_value > credit_inv`): **Debit** `5102` (`abs(variance)`)

### 2.6 Inventory Adjustments, Normal Transfers & Cashbox Movements
1. **Damaged, Lost, Broken in Transport, and Stocktake Differences (`5201` / `1301`):**
   - **Shortage / Damaged / Lost (`delta_qty < 0`):**
     - **Debit** `5201` Inventory Shrinkage, Damage & Stocktake Diff (`abs(delta_qty) × branch_wac`)
     - **Credit** `1301` Inventory (`abs(delta_qty) × branch_wac`)
   - **Stocktake Overage (`delta_qty > 0`):**
     - **Debit** `1301` Inventory (`delta_qty × unit_cost`)
     - **Credit** `5201` Inventory Shrinkage, Damage & Stocktake Diff (`delta_qty × unit_cost`)
     *(If `old_qty < 0`, deficit settles first via `5102`.)*
2. **Normal Inter-Branch Transfer via `1302`, Completed on Receipt:**
   - **Dispatch (`from_branch_id`, `status = 'in_transit'`):**
     - **Debit** `1302` Inventory in Transit (`SUM(qty × from_branch.wac)`)
     - **Credit** `1301` Inventory (`from_branch`) (`SUM(qty × from_branch.wac)`)
   - **Receipt Confirmation (`to_branch_id`, `status = 'received'`):**
     - **Debit** `1301` Inventory (`to_branch`) (`SUM(qty × transfer_unit_cost)`)
     - **Credit** `1302` Inventory in Transit (`SUM(qty × transfer_unit_cost)`)
     *(Recalculates `to_branch` WAC on receipt, settling any negative stock at `to_branch` first via `5102`.)*
3. **Money Movement Between `1101` (Cash) and `1102` (Electronic):**
   - **Cash → Electronic (Deposit drawer cash to bank/wallet):**
     - **Debit** `1102` Branch Cashbox — Electronic (`amount_piasters`)
     - **Credit** `1101` Branch Cashbox — Physical Cash (`amount_piasters`)
   - **Electronic → Cash (Withdraw/settle electronic funds into drawer):**
     - **Debit** `1101` Branch Cashbox — Physical Cash (`amount_piasters`)
     - **Credit** `1102` Branch Cashbox — Electronic (`amount_piasters`)

### 2.7 Payments, Expenses, Withdrawals, Shift Variance, Reversals & Opening Balances
- **Customer Debt Collection:** Debit `1101`/`1102` / Credit `1201` AR.
- **Supplier Payment:** Debit `2101` AP / Credit `1101`/`1102`.
- **Plumber Payout:** Debit `2202` (`party_id = plumber_id`) / Credit `1101`/`1102`.
- **Driver Delivery Fee Payout:** Debit `2203` / Credit `1101`/`1102`.
- **Expense:** Debit `61xx` / Credit `1101`/`1102`.
- **Owner Withdrawal:** Debit `3201` / Credit `1101`/`1102`.
- **Shift Close Cash Count Variance (`counted - expected`):**
  - `expected_cash = opening_cash + cash_inflows - non_confidential_cash_outflows - owner_cashout_total_piasters`.
  - Employees see only the single opaque aggregate `owner_cashout_total_piasters` (`"مسحوبات وإدارة المالك / Owner cash-out"` = cash salaries + cash owner withdrawals combined, zero names/categories/lines). If an owner cash-out arrives after shift close, server recalculates `expected_cash` and `difference_piasters`, posts an adjustment variance entry (`6201`), and alerts the Owner.
  - Shortage (`< 0`): Debit `6201` / Credit `1101`; Overage (`> 0`): Debit `1101` / Credit `6201`.
- **Cancellation by Reversal (All Posted Documents):** Applies to `sales_invoices`, `sales_returns`, `sales_payments`, `purchases`, `purchase_returns`, `supplier_payments`, `expenses` (with `payment_method`), `plumber_payouts`, `driver_payouts`, `cashbox_transfers`, `branch_transfers` (pre-receipt), **`owner_withdrawals`**, **`inventory_adjustments`**, **`deliveries`**, and `opening_balances`. Creates a linked counter-document (`reversal_of = original.id`), reverses party/cashbox/stock balances (and for `deliveries`, decrements `delivered_qty`, restores `reserved_qty` when deposit-backed, and reverses recognized `4101` revenue / `5101` COGS / `1301` inventory / `2203` delivery / `2202` commission), and posts an exact **mirror negated journal entry** (`debit <-> credit` for every original line) in the current open period (`is_late_period_adjustment = true` if original was locked), recording `reversed_by` + timestamp + `reversal_reason`.
  - **Template — Owner Withdrawal Reversal (`owner_withdrawals`):** `Dr 1101 Cash (or 1102 Electronic)` / `Cr 3201 Owner Drawings` (also recalculates branch shift `owner_cashout_total_piasters` if cash).
  - **Template — Inventory Adjustment Reversal (`inventory_adjustments`):** Mirror of original (`shortage/damage` original `Dr 5201 / Cr 1301` becomes `Dr 1301 Inventory / Cr 5201 Inventory Losses & Gains`; `surplus` original `Dr 1301 / Cr 5201` becomes `Dr 5201 / Cr 1301`) and restores stock delta.
  - **Template — Delivery Reversal (`deliveries`):** Strictly for standalone deposit/partial deliveries (`sale_type = 'deposit_reservation'`); **do NOT allow reversing the automatic delivery of an immediate `standard` sale** (reverse the `sales_invoice` instead). Posts the **exact mirror** (`debit <-> credit`) of the original delivery journal entry (for example, original `Dr 2201 + Dr 1201 / Cr 4101 + Cr 2202 + Cr 2203` & `Dr 5101 / Cr 1301` reverses as `Dr 4101 + Dr 2202 + Dr 2203 / Cr 2201 + Cr 1201` & `Dr 1301 Inventory / Cr 5101 COGS` — no `6103`, no `Dr 2203 / Cr 2203`), decrements `delivered_qty`, and restores `reserved_qty`.
- **Opening Balances (`3101`):** Inventory (`Dr 1301 / Cr 3101`), Cashbox (`Dr 1101 / Cr 3101`), Customer AR & Opening Installments (`Dr 1201 / Cr 3101`), Supplier AP (`Dr 3101 / Cr 2101`), Plumber Payable (`Dr 3101 / Cr 2202`).
- **Period Locking:** Documents dated in a locked month post in the earliest open month (`is_late_period_adjustment = true`).

### 2.8 Year-End Closing (`3301`) & Archive Carry-Forward (Mandatory Before Archiving)
1. **Year-End Closing (`3301` Retained Earnings — One Entry Per Branch Per Year, `exclude_from_period_reports = true`):**
   - Must run for every active branch (`B1`, `B2`, ...) before archiving any fiscal year (`fiscal_year_closings PRIMARY KEY (fiscal_year, branch_id)`).
   - For each `(fiscal_year, branch_id)`, zero out every P&L account (`Dr 4101`, `Cr 4102`/`5101`/`5102`/`5201`/`61xx`/`6201`), post net profit/loss to **`3301` Retained Earnings** on that branch's closing entry, and tag the closing entry **`exclude_from_period_reports = true`** so period P&L / Income Statement reports for closed years still show their real revenue, COGS, expenses, and net profit!
2. **Archive Carry-Forward Journal Entry & Stock Movements (Carrying `1xxx`/`2xxx`/`3xxx` Including `3301`, Archiving Closing Entries With Zero Double-Counting):**
   - **Archive the Closing Entry & Resolve FK:** Archive and delete that fiscal year's `year_end_closing` journal entries alongside the eligible closed document chains; resolve `fiscal_year_closings.closing_entry_id` FK cleanly (`closing_entry_id` nullable `ON DELETE SET NULL`, preserving `original_closing_entry_id` and setting `archive_log_id`).
   - **Carry-Forward Journal (`1xxx`, `2xxx`, `3xxx` including `3301`, `exclude_from_period_reports = true`):**
     - Carry forward **ALL balance sheet & equity accounts (`1xxx`, `2xxx`, `31xx`, `32xx`, `3301`)** per `(branch_id, account_code, party_type, party_id)` with `exclude_from_period_reports = true` and **zero `4xxx`/`5xxx`/`6xxx` lines** in the carry-forward entry.
     - **Avoid counting profit twice in `3301`:** Because the archived closing entry carries `Cr 3301 = Full Year Profit` alongside `4xxx..6xxx` closing lines equal to `-Full Year Profit`:
       - When summing archived rows per branch, any archived operational P&L (`4xxx..6xxx`) cancels the closed chains' portion of the closing entry's `4xxx..6xxx` lines!
       - Any remaining archived closing P&L offset corresponds solely to **retained unarchived open chains from that archived year** whose own `4xxx`/`5xxx`/`6xxx` rows are still live on the books, so carry-forward `3301` becomes `Closing_3301 + Net(Archived_P&L)` = **exact archived-chains net profit (`1xxx..3xxx` balance)** — NEVER doubling profit in `3301`!
     - **Worked Numeric Example (`B1`, 2022 Archived With 1 Closed Sale + 1 Retained Open Sale):**
       - *Transactions in 2022:*
         1. Opening Balance: `Dr 1101 Cash: 50,000` + `Dr 1301 Inv: 50,000` / `Cr 3101 Capital: 100,000`
         2. **Closed Sale 1 (`2022-06-10`, paid in cash):** `Dr 1101: 40,000 / Cr 4101: 40,000`; `Dr 5101: 25,000 / Cr 1301: 25,000` *(profit = `15,000`)*
         3. **Retained Open Sale 2 (`2022-11-20`, `10,000` AR still unpaid -> retained!):** `Dr 1101: 20,000 + Dr 1201 AR: 10,000 / Cr 4101: 30,000`; `Dr 5101: 18,000 / Cr 1301: 18,000` *(profit = `12,000`)*
         4. **2022 Year-End Closing (`B1`, `2022-12-31`, `exclude_from_period_reports = true`):** `Dr 4101: 70,000 / Cr 5101: 43,000 + Cr 3301 Retained Earnings: 27,000`
       - *Trial Balance **BEFORE** Archiving (Net Balances):*
         - `1101`: `Dr 110,000` | `1201`: `Dr 10,000` | `1301`: `Dr 7,000` | `3101`: `Cr 100,000` | `3301`: `Cr 27,000` | `4101`: `0` | `5101`: `0`
         - **Total Debits = `127,000` == Total Credits = `127,000`** *(2022 Period P&L report excluding closing entry shows Revenue `70,000`, COGS `43,000`, Net Profit `27,000`)*.
       - *Archive 2022 (`Opening + Closed Sale 1 + 2022 Closing Entry` archived; `Retained Open Sale 2` stays live; `fiscal_year_closings.closing_entry_id = NULL`, `archive_log_id` set):*
         - **Carried-Forward Journal (`exclude_from_period_reports = true`, `1xxx`/`2xxx`/`3xxx` only):**
           `Dr 1101 Cash: 90,000` + `Dr 1301 Inv: 25,000` / `Cr 3101 Capital: 100,000` + `Cr 3301 Retained Earnings: 15,000` *(Debits `115,000` == Credits `115,000`; note `3301` = `27,000` closing minus `12,000` profit still sitting in live Retained Open Sale 2, so profit is **never double-counted**, and when Sale 2 later settles & archives, its `12,000` P&L adds `Cr 12,000` bringing `3301` to exact `27,000`!)*.
       - *Trial Balance **AFTER** Archiving (`Carry-Forward + Retained Open Sale 2`):*
         - `1101`: `90,000 + 20,000 = Dr 110,000` | `1201`: `Dr 10,000` | `1301`: `25,000 - 18,000 = Dr 7,000`
         - `3101`: `Cr 100,000` | `3301`: `Cr 15,000` | `4101` (Retained Sale 2): `Cr 30,000` | `5101` (Retained Sale 2): `Dr 18,000`
         - **Total Debits = `145,000` (`110k+10k+7k+18k`) == Total Credits = `145,000` (`100k+15k+30k`)**; total Equity = `100,000 + 15,000 + (30,000 - 18,000) = 127,000` == Total Assets `127,000`!
   - **Carry-Forward Stock Movements:** Per `(branch_id, product_id)`, insert one `archive_carry_forward` `stock_movements` row (`delta_qty = SUM(deleted movements)`) + `stock_movement_costs` so `branch_stock.quantity == SUM(stock_movements.delta_qty)` always holds.

---

## 3. Permissions & Security Enforcement Matrix

| Capability | Owner | Employee (Default) | Employee (With Owner Flag) | Enforcement Layer |
|---|---|---|---|---|
| POS Sales, Quotations, Deposits, Print | Yes | Yes (own branch + sell from other branch) | — | RLS + RPC `branch_id` / active user |
| Discounts (no max limit) | Yes | Yes (**reason mandatory if > 10%**) | — | Local UI + Server RPC rejects >10% without reason |
| Sales Returns (`<= 14 days` from `return.client_created_at`, linked, refund `<= paid`) | Yes | Yes (**same-branch offline OK; cross-branch requires internet**) | — | Local UI + Server RPC validates link, qty `<= sold`, paid cap, 14d date |
| Sales Returns (`> 14 days` on return date) | Yes | **No** | Yes (`can_override_14d_return`) | Server RPC checks role/flag; offline completed actions flagged for review |
| Add / Edit Products & Sets | **Yes (Online Only)** | **NO** | **NO** | Online-only `owner` RPC (`rpc_upsert_product`); blocked offline |
| Return Single Part of a Sold Set | Yes | **No** | Yes (`can_return_set_part`) | Local UI + Server RPC checks `parent_set_product_id` & owner role/flag |
| Customer Payment Collection (either branch) | Yes | Yes (needs synced invoice for cross-branch) | — | Server RPC |
| Product Search & Cross-Branch Stock Qty View | Yes | Yes | — | RLS `SELECT` on `products` & `branch_stock` |
| Open / Close Own Branch Shift (physical cash count) | Yes | Yes | — | Partial unique index (1 open shift/branch) + RPC |
| Purchases, Suppliers & Purchase Prices | Yes | **No** | Yes (`can_purchase`) | RLS on `product_costs`, `purchases`, `purchase_items` |
| Operating Expenses (Non-Confidential) | Yes | **No** | Yes (`can_expense`) | RLS hides `is_confidential_to_owner` categories (e.g., Salaries); RPC checks `can_expense` |
| Salaries & Confidential Payroll Expenses | Yes | **NEVER** (sees only aggregated shift `owner_cashout_total_piasters`) | **NEVER** (sees only aggregated shift `owner_cashout_total_piasters`) | RLS excludes confidential salary rows from `expenses` & `cashbox_movements`; `cashbox_shifts` exposes only opaque `owner_cashout_total_piasters` |
| Document Reversals (Invoices, Payments, Expenses, Payouts, Transfers, Purchases, Returns, **Owner Withdrawals**, **Inventory Adjustments**, **Deliveries**) | Yes | **No** | Yes (`can_cancel_invoice` for invoices; Owner for financial/delivery/adjustment reversals) | Server RPC checks role/flag + writes `audit_log` |
| Stock Transfers, Adjustments, Stocktake, Damaged | Yes | **No** | Yes (`can_inventory_ops`) | Server RPC checks role/flag |
| Cashbox `1101` <-> `1102` Transfers | Yes | **No** | Yes (`can_transfer_cashbox` or Owner) | Server RPC |
| **Sell Above Locally Known Stock (Zero Stock)** | **NO** | **NO** | **NO (No override)** | Local POS strictly blocks; only concurrent offline sync can create server shortage |
| **See Profit, Margins, WAC, Item Costs (in Stock, Invoices, Movements, Transfers, Returns)** | Yes | **NEVER** | **NEVER** (purchaser sees only `product_costs` & purchase docs) | Separate `*_costs` tables protected by `current_user_role() = 'owner'` RLS; never synced to employees |
| **View Journal Entries, Audit Log, Conflict Queue** | Yes | **NEVER** | **NEVER** | RLS `current_user_role() = 'owner'` |
| **Owner Withdrawals, Year-End Closing, Archiving, Backups, User Mgmt, Period Lock, Opening Balances** | Yes | **NEVER** | **NEVER** | RLS + Edge Function (`owner` check) |

### Abuse Protection Rules (Automated & Daily Owner Report)
1. Every return requires non-empty `reason`; every discount `> 10%` requires non-empty `discount_reason`.
2. When any line is sold below `branch_stock_costs.wac_piasters` (or `default_purchase_price_piasters`), server sets `below_cost_flagged = true` and alerts the Owner **without exposing cost to the employee**.
3. Daily Owner Abuse Report summarizes per employee: total & % of discounts, all returns with reasons (including `did_plumber_install`, `kept_commission_bearer`, and store-borne `6105` amounts + reasons), cancellations/reversals, below-cost sales, `is_time_unverified` backward-clock incidents & unverified documents, and shift cash-count variances.
