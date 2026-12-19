# Phase 2 Design — Part 1: Architecture & Business Rules

> [!IMPORTANT]
> **Review Scope:** This document incorporates all **client-confirmed business rules** (sets, zero-stock block, quotations, deposits, contractor pricing, plumber commissions, delivery fee, warranty, installments, and branch cashbox). Items marked **`[AWAITING ACCOUNTANT REVIEW]`** (COA, double-entry templates, negative-stock costing, and zero-tax confirmation) remain for the client's accountant sign-off before Phase 3/4 build.

---

## 1. Application Architecture (Windows Desktop, Future-Ready for Android)

### 1.1 Clean Architecture & Feature-First Structure
Matches Section 3 & Section 17 of [Shop_Manager_Prompt_v4.md](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/Shop_Manager_Prompt_v4.md):

```text
lib/
  core/
    constants/       # Currency (EGP piasters), sync protocol v1, limits (72h, 14d, 70% DB)
    errors/          # Typed Failure hierarchy (Offline, AuthExpired, ClockTamper, Validation, Conflict)
    routing/         # GoRouter routes + role/permission guards
    theme/           # Material 3 Arabic-first RTL theme, desktop spacing, keyboard shortcuts
    utils/           # Integer piaster money math, rounding helper, Arabic PDF/ESC-POS formatters
    widgets/         # Shared desktop tables, confirmation dialogs, sync status banner, empty/error states
  data/
    local/           # Encrypted Drift SQLite (sqlite3mc), DAOs, schema migrations
    remote/          # Supabase PostgREST, Auth, RPC & Edge Function wrappers
    synchronization/ # Outbox writer, push/pull worker, conflict/review mapper, version check
  domain/
    entities/        # Pure Dart immutable entities (no Flutter/Drift/Supabase imports)
    repositories/    # Abstract repository contracts
    usecases/        # Pure Dart business rules & shared rounding/validation calculations
  features/
    authentication/  # Login, 72h offline session check, personal PIN lock, idle timeout, clock guard
    dashboard/       # Owner KPIs (cached offline + data-age indicator) & alert center
    branches/        # Branch management & inter-branch transfers
    employees/       # Owner-only employee CRUD, per-employee flags, password reset Edge Function trigger
    products/        # Shared catalog, manual unique code validation, clone, variant generator, grid, sets
    inventory/       # Ledger-only stock movements, stocktaking, damaged/lost/transport, low-stock alerts
    sales/           # POS, quotations, deposits/reservations, partial delivery, returns, installments, print
    purchases/       # Supplier bills, goods receipt (stock impact), purchase returns, supplier payments
    customers/       # Shared customer directory, contractor flag, credit limit, statement, opening balance
    suppliers/       # Shared supplier directory, statement, opening balance
    finance/         # Per-branch cashbox, single branch shift open/close, cash count, COA & journal viewer
    expenses/        # Configurable categories, branch expenses, owner withdrawals (separate from expenses)
    reports/         # Sales, profit, inventory valuation, branch comparison, daily abuse report, PDF/Excel
    settings/        # Device installation short code, printer setup, period locking, backup/restore, archive
```

**Strict Dependency Rule:**
- `domain/` imports **only** Dart standard library + `core/errors` + `core/utils` (pure Dart, zero `package:flutter`, zero `drift`, zero `supabase`). This guarantees an Android app can reuse `domain/` and `data/` later without rewriting business logic.
- **Presentation (`features/*/presentation`)** reads **only** from local Drift streams/queries (via Riverpod providers) for UI display and writes **only** through `domain` usecases -> atomic Drift transaction + outbox entry.
- **Cost & Payroll Confidentiality (Replaces Earlier Accepted-Risk Note):** Employee computers **never** download or store WAC/COGS/cost tables (`branch_stock_costs`, `sales_invoice_item_costs`, `stock_movement_costs`, `branch_transfer_item_costs`, `sales_return_item_costs`, `inventory_adjustment_item_costs`), `owner_withdrawals` lines, or confidential salary `expenses` (`expense_categories.is_confidential_to_owner = true`). Instead, for shift closing only, employee PCs sync a single opaque aggregate **`cashbox_shifts.owner_cashout_total_piasters`** (`"مسحوبات وإدارة المالك / Owner cash-out"`) with zero names, categories, or individual lines. Only **Owner** computers sync **everything on the server** (all active years & all tables); employees granted `can_purchase` see only `product_costs` and purchase documents.
- **Effective Local Stock Rule:** Local sellable stock never gets overwritten blindly during sync pulls. Every device computes `effective_local_qty = server_quantity + SUM(unapplied_local_deltas)` and `effective_local_reserved = server_reserved_qty + SUM(unapplied_reserved_deltas)`, keeping a local delta for all `pending`, `rejected_review`, and `held_dependency` rows where goods physically moved **AND** for `synced` rows **until incremental pull confirms `server_sync_seq >= row.committed_server_sync_seq`**.
- **Trusted Authority Boundary:** Client `domain` computes provisional invoice totals/paid/remaining and (for Owner offline only) provisional profit (labelled `"تقديري — غير متزامن"`). **PostgreSQL RPCs / triggers + Edge Functions** alone compute authoritative weighted average cost (WAC), real profit, double-entry journals, and enforce RBAC/RLS.

---

## 2. Monetary Representation & Rounding Rules

1. **Integer Piasters Only:** All monetary columns in PostgreSQL (`bigint`) and Drift (`int`) store **piasters** (`1 EGP = 100 piasters`). Fractional quantity columns use `numeric(14, 3)` in PostgreSQL and integer **thousandths** (`int`, e.g., `1.500 = 1500`) in Drift so zero floating-point drift occurs offline.
2. **Line Total Rounding (`round_half_up`):**
   - $\text{line\_gross} = \text{round\_half\_up}\left(\frac{\text{qty\_thousandths} \times \text{unit\_price\_piasters}}{1000}\right)$
   - Standard integer arithmetic: `((qtyThousandths * unitPricePiasters) + 500) ~/ 1000` (and identical `ROUND(qty * unit_price)` in PostgreSQL for positive values).
3. **Discount Rounding Rule:**
   - **Line-level percentage discount** (if applied): `discount = ((lineGross * pctBasisPoints) + 5000) ~/ 10000` (half-up to nearest piaster).
   - **Invoice-level percentage discount**: `discount = ((subtotal * pctBasisPoints) + 5000) ~/ 10000` (half-up to nearest piaster), capped at `subtotal` (`0 <= discount <= subtotal`).
   - **Invoice-level fixed discount**: integer piasters directly, capped at `subtotal`.
4. **Invoice Totals & Payment Allocation:**
   - `total_piasters = max(0, subtotal_piasters - total_discount_piasters) + delivery_fee_piasters + plumber_commission_piasters` *(note: revenue excludes plumber commission; see Part 3 COA)*.
   - `remaining_piasters = max(0, total_piasters - paid_piasters)`.
   - Shared JSON test vectors (`test/shared/rounding_vectors.json`) will validate identical output between Dart and PostgreSQL in Phase 3/4.

---

## 3. Business & Conflict Rules

### 3.1 Product Sets (Confirmed)
1. A Set is a **virtual product** (`is_set = true`) with its own unique `code`, `selling_price_piasters`, and `contractor_price_piasters`, and **no direct physical stock row**.
2. `product_set_components` links `set_product_id -> component_product_id` + `component_qty`. Sellable stock of the Set = `floor(min(available_component_stock / component_qty))`.
3. **On sale of a Set & Price Allocation:** Local and server ledgers deduct each component's stock individually (`-component_qty`) while recording `parent_set_product_id` and `document_line_id` on the movement link. The Set's net price ($P_{\text{set}}$ after any line discount) is split proportionally across its components by standalone selling prices: $\text{share}_i = \lfloor P_{\text{set}} \cdot (q_i \cdot p_i) / S \rfloor$, assigning any rounding remainder piaster(s) to the largest component line so $\sum \text{share}_i \equiv P_{\text{set}}$.
4. **Partial Set Return Rule:** Returning an entire intact Set is permitted under standard return rules; **returning a single part/component from a sold Set requires Owner permission** (`owner` role or `can_return_set_part`). The refund value of a single returned part equals its **allocated Set share** (`unit_allocated_price × ret_qty`, not full standalone price), and restored inventory uses that component's `cost_piasters_at_sale`.

### 3.2 Stock Blocking & Negative Stock Costing (`[AWAITING ACCOUNTANT APPROVAL]`)
1. **Local Device Block (Confirmed — No Override):** On any device, **block selling when locally known available stock is zero or less than the requested quantity (`available_qty = physical_qty - reserved_deposit_qty`), with NO permission override**.
2. **Offline Shortage Acceptance (Confirmed):** If concurrent offline sales across devices/branches result in negative stock when synced to the server, the server **always accepts the completed sale**, records `stock_shortage_flagged = true`, and alerts the Owner on the shortage review screen.
3. **Provisional & Adjustment Costing (`[AWAITING ACCOUNTANT APPROVAL]`):**
   - While stock is negative, cost the deficit units using the variant's **last known `wac_piasters`** at that branch (or `product_costs.default_purchase_price_piasters` if branch WAC was `0`).
   - When replenishment arrives (Purchase Receipt / Transfer In / Stocktake Positive Adjustment), cover the negative deficit first. If `incoming_unit_cost != provisional_unit_cost_used`, **never rewrite the old sale entry**—automatically post a **visible COGS & Inventory Cost Variance Adjustment** (`5102`) in the open period and update WAC on the remaining positive stock.

### 3.3 Confirmed Sales, Deposit, Commission, Delivery & Installment Rules
1. **Quotations:** Do **not** reserve stock. Converting a quotation to a sales invoice loads items at **current catalog selling/contractor prices** (not locked quote prices).
2. **Deposits, Partial Delivery & Cancellation (Confirmed Client Decision):**
   - **Booking:** Creating a deposit reserves `reserved_qty` immediately (`Dr Cashbox / Cr 2201 Customer Deposits`). Cross-branch transfers for deposit lines execute **at delivery time** (not booking time).
   - **Partial Deliveries:** Delivered goods are valued at their **invoice price after discounts**; plumber commission is recognized proportionally across delivered goods (`delivered_goods / total_goods`); delivery fee (`2203`) is recognized once delivery actually completes (`delivery_status = 'done'`).
   - **Cancellation After Partial Delivery:**
     - **Customer-deductible commission (`customer_chargeable_comm`):** `delivered_commission` **only** when `did_plumber_install == true` AND `commission_bearer == 'customer_deduction'`. When `did_plumber_install == true` AND `commission_bearer == 'store_expense'` (`6105`), the store bears the commission and it is **NOT** deducted from the customer's refund (`customer_chargeable_comm = 0`).
     - `refund = total_paid - delivered_earned_total`, where `delivered_earned_total = delivered_goods_net_price + (delivery_done ? delivery_fee : 0) + customer_chargeable_comm`.
     - Pending delivery fee is **not** counted as delivered; completed delivery fee is **not** refunded. Plumber commission applies **only on delivered goods**, following the *"did the plumber install?"* rule (`installed` -> kept or `6105` store-borne; `not installed` -> reversed via `Dr 2202`).
     - If `refund >= 0`: refund `refund` in cash (`Cr 1101`); if `refund < 0`: refund nothing (`0`) and keep `abs(refund)` as customer debt (`1201 AR`). Release `reserved_qty` for all undelivered quantities.
3. **Purchases Discount Allocation & Return Stock Guard:** Purchase invoice discounts are allocated proportionally (remainder-safe in piasters) across `purchase_items` to compute `net_unit_cost_piasters` **before** updating WAC or processing purchase returns. Purchase returns strictly block returning more than sellable unreserved stock (`branch_stock.quantity - branch_stock.reserved_qty`).
4. **Contractor Price:** When a contractor customer is selected, `contractor_price_piasters` applies **automatically** to all items, with **manual unit-price override** allowed on the invoice.
5. **Plumber Commission:** Supports **fixed EGP amount** or **percentage** (calculated on the net goods subtotal), added to the invoice total the customer pays. Tracked in a **`plumbers` sub-ledger** with a **separate payable balance per named plumber** (`plumber_id`), settled via cashbox payout. On return, prompt *"Did the plumber install the goods?"*:
   - **Installed:** Plumber keeps commission. The employee chooses with a **mandatory reason** either: (a) **deduct it from the customer's refund**, or (b) **the store bears it** (`Dr 6105` Absorbed Plumber Commissions — proposed for Accountant review). Both appear in the Owner's Daily Report.
   - **Not installed:** Commission is reversed for returned goods; if already paid, it goes negative on the plumber's statement and is deducted from future commissions.
6. **Delivery Fee:** Collected on the customer invoice **for the driver (not store revenue)** into driver-fee payable (`2203`). If delivery is still `'pending'` on return/cancellation, refund the delivery fee and reverse `2203`; once `delivery_status = 'done'`, it is **not refunded**.
7. **Warranty & Deliveries:** Each invoice line (`sales_invoice_items`) has its own `warranty_months`, `warranty_start_date`, and `warranty_end_date` (no header warranty fields). Warranty starts on the **first delivery date of that line**. Every full or partial delivery is recorded in `deliveries` + `delivery_items` (date, employee, branch, lines, quantities; no printed delivery note required). Reversing a standalone deposit delivery posts the **exact mirror** of that delivery's journal entry; reversing the automatic delivery of an immediate `standard` sale is blocked (reverse the invoice instead). Warranties are printed per line/invoice and searchable with no claim tracking.
8. **Installments:** Interest-free schedule with **no minimum down payment and no maximum term**. On a partial or full sales return of an installment invoice, **reduce unpaid installments starting from the end of the schedule (latest due dates first)**; only any remaining excess above total unpaid debt is refunded in cash.
9. **Branch Cashbox, Owner Cash-Outs & Offline Shift Merging:** **One cashbox per branch**, broken down in UI & reports by payment method (`cash`, `bank_transfer`, `instapay`, `mobile_wallet`, `card`). At shift closing, **only physical cash is counted** (`counted_cash_piasters` vs `expected_cash_piasters` for `payment_method = 'cash'`), while electronic method totals are displayed alongside for reconciliation. Employees see **only one single aggregate line `"مسحوبات وإدارة المالك / Owner cash-out"`** (`owner_cashout_total_piasters` = sum of cash salaries + owner withdrawals for that shift), included in `expected_cash_piasters` with **zero names, categories, or individual lines**. If an owner cash-out arrives on the server *after* the shift already closed, the server updates `owner_cashout_total_piasters`, **recalculates `expected_cash_piasters` and `difference_piasters`**, posts an adjustment entry for the variance difference, and **alerts the Owner**. If two computers open a shift for the same branch while offline, the server accepts the first as `'open'`, merges the second (`status = 'merged'`, re-linking all its movements to the canonical open shift without losing anything), and alerts the Owner.

### 3.3 Sync Conflict Rules (Beyond Sales)
Spec (Section 4): *"For other conflicts (duplicate returns, transfers of unavailable stock), preserve all records and send them to review. Propose the exact rule in Phase 2."*

| Conflict Scenario | Server Action | Record & Accounting State | Owner Resolution Path |
|---|---|---|---|
| **Offline sale causes negative stock** | Accept & commit atomically; flag `stock_shortage_flagged = true` | Sale, stock movement, & provisional COGS journal posted; shortage alert raised | Transfer from other branch, stocktake correction, or record late purchase receipt |
| **Offline sale exceeds credit limit** | Accept & commit atomically; flag `credit_limit_exceeded = true` | Sale & AR journal posted; alert raised to owner | Owner reviews customer credit limit or collects payment |
| **Duplicate / over-quantity return** (two PCs return items offline exceeding sold qty) | Reject impossible return qty from restoring stock/revenue; preserve conflicting payload in `sync_conflicts`; if **cash already left the drawer**, record `Dr 1109 Suspense / Cr 1101 Cash` so drawer count stays accurate | Original return stays posted; cash outflow balanced via `1109` Suspense + review alert | Owner inspects and reclassifies `1109` (cash shortage / party debt / approved adjustment) |
| **Transfer of unavailable stock** (source branch stock < transfer qty on arrival) | Accept transfer record as `conflict_pending_review`; **do not** move stock or post transfer journal | Preserved in `pending_review` + owner alert | Owner adjusts qty to available stock, cancels transfer, or transfers after purchase |
| **Client/server total mismatch** | Accept sale keeping printed `total_piasters` (Section 4) + flag `totals_mismatch_flagged = true` | Printed total recorded; variance noted for owner review | Owner reviews & posts manual adjustment if needed |
| **Deactivated user pending op** | **Accept and commit atomically** (actions that already happened offline are never discarded) and flag `requires_owner_review = true` (`deactivated_user`) | Document, stock, cashbox, and journal posted; Owner alerted in `sync_conflicts` | Owner reviews and reverses via counter-entry if unauthorized |
| **Operation dated in locked month** | Reject mutation of locked month; commit/flag in **current open period** with `late_period_flagged = true` | Preserves original `business_date` on document; `posting_date` set to open period | Visible in Owner Late Operations report |

### 3.4 Selling From the Other Branch (Per-Line `source_branch_id`)
- Each invoice line specifies its own `source_branch_id` (allowing an invoice at `B1` to fulfill some lines from `B1` and other lines from `B2`):
  1. Invoicing branch `B1` records the sale, revenue, customer payment/AR, and cashbox inflow.
  2. For every line where `line.source_branch_id != invoice.branch_id` (e.g., `B2`), server atomically creates an internal transfer at **`B2`'s exact source WAC** (`branch_stock_costs.wac_piasters`) via `1302` Inventory in Transit.
  3. **Exact Source-WAC COGS:** `B1`'s COGS for that line equals the exact `B2` source WAC transferred; `B1`'s own WAC **must not** be used for COGS and **must not** be changed by the transfer.
  4. **Inter-branch visibility, return & collection rule:** Employees pull invoices, payments, returns, and installments of **both branches** (without costs) for the **last 2 years PLUS any invoice regardless of age that has an unpaid balance (`remaining_piasters > 0` after later payments), `status IN ('pending_delivery', 'partially_delivered')`, or unpaid installments (`installment_schedules.status IN ('pending', 'partial')`)**. Debt collection at the other branch works once synced; **returning the other branch's invoice requires an active internet connection** so live returnable quantities are verified atomically.
  5. **Catalog creation/editing:** Only the **Owner** adds or edits products, and **only while online**.

### 3.5 Security, Clock Tamper & 72-Hour Offline Rules (Section 6)
- **72-Hour Offline Limit (Protected Monotonic Clock):** Every successful online login/refresh stores an encrypted `last_online_verified_at` timestamp (verified against server time). The offline 72-hour expiration check **MUST compare `protected_now_utc - last_online_verified_at > 72 hours` using the same protected clock as rollback protection (`protected_now_utc = max(os_utc, last_known_utc_at + elapsed_monotonic_ms)`), never the raw computer clock**. When expired, POS selling and mutations lock with an Arabic prompt requiring internet login renewal.
- **Clock Rollback & Tamper Protection (UTC):**
  - Store and compare all timestamps strictly in **UTC** (`last_known_utc_at`) so daylight saving time and time zone changes have zero effect.
  - **Online:** Server UTC (`now()`) is authoritative and **resets** `last_known_utc_at = server_utc_now` (even if the OS clock had been wrongly ahead and was corrected back to real time) and clears `unverified_app_usage_ms = 0` / `is_time_unverified_mode = false`. If $|\text{client\_utc} - \text{server\_utc}| > 10\text{ minutes}$, log **`clock_skew`** in `sync_conflicts` + `audit_log` and notify the Owner.
  - **Offline:** Allow a backward clock change of **up to 5 minutes**. If the OS clock is **more than 5 minutes behind `last_known_utc_at`**:
    1. **Keep selling with a persistent warning** (no offline blocking until the 24-hour cap below).
    2. Timestamp new records using **`max(os_utc, last_known_utc_at + elapsed_monotonic_ms)`** (never earlier than `last_known_utc_at`, persisted across restarts).
    3. **Do not rewrite printed dates** on receipts/invoices.
    4. Mark all records created in this state with **`is_time_unverified = true`** (`"time unverified"`) and list them for the Owner after sync.
    5. **24-Hour Cumulative Usage Cap:** Track cumulative active app usage while in this `time_unverified` state (persisted across restarts). Once **24 cumulative hours** of app use accumulate without connecting, **require an internet connection** before allowing further offline sales.
  - Employees cannot edit invoice dates (`client_created_at` is system-generated; `server_created_at` is authoritative).
- **Idle Lock & Personal PIN:** Configurable idle timeout (default 10 minutes) locks the UI to a fast PIN unlock screen; sensitive actions and login still enforce Supabase Auth sessions.
- **Version Gate (`sync_protocol_version`):** Minimum supported protocol version stored in `app_config` on server. If a client's version is below `min_sync_protocol_version`, **server rejects uploads with `426 Upgrade Required`**, and the desktop client keeps pending outbox rows intact and prompts the owner to install the updated `ShopManager-Setup.exe`.

### 3.6 Backup, Restore & Yearly Archiving (Sections 2 & 12)
- **Daily Encrypted Owner Backup:**
  - Owner PC syncs **all** non-deleted tables on the server (every active year, `user_profiles` including `email`, permissions, `*_costs`, `journal_*`, `audit_log`). Employee devices pull 2 years of closed sales docs plus all open invoices/deposits/installments regardless of age.
  - Once per day (plus manual button), Owner PC exports a consistent snapshot of its local SQLite DB + metadata manifest (server `sync_seq`, row counts, SHA-256 checksums), encrypts it using **AES-256-GCM** with key derived via **Argon2id / PBKDF2** from a dedicated **Backup Recovery Passphrase** (distinct from login password!), and writes to:
    1. Local folder (retaining **30 daily and 12 monthly** copies), AND
    2. A **second off-device location** (USB drive or Google Drive free tier).
  - **Key Custody:** During initial setup, the Owner prints/writes down the **Backup Recovery Passphrase** (stored physically in the shop safe + password manager) so the encryption key is never lost with the device.
  - **Pre-backup warnings:** Warn the Owner when a backup is **overdue (> 24h)** or if any registered computer has **not synced recently (> 24h)**.
- **Restore Tool:** Standalone CLI/utility inside Owner Settings that connects to an empty Supabase project, runs migrations, decrypts & verifies SHA-256 backup manifest, **recreates all `auth.users` accounts with their exact original `id` UUIDs, `email` login from `user_profiles`, and temporary passwords** (preserving every historical foreign key), restores all business tables in FK order, verifies journal balance = 0 net variance, and verifies logins.
- **Yearly Archiving (Start of Year):**
  - **Retention & Archive Eligibility:** Keep the **last two years** on the server and archive older closed chains (`< Jan 1 of (current_year - 2)`). **Never archive any document chain with anything open** (open debt, active deposit/reservation, unpaid installment, active warranty, or open conflict). Archived data stays **viewable read-only inside the application**.
  - **Customers & Suppliers:** **Never delete a customer or supplier.** Hide from default search (`is_archived_hidden = true`) only those inactive for two years with a zero balance and no retained open chains, and allow 1-click restoring.
  - **Carried-Forward Ledger Integrity:** Before deleting archived rows (including that year's Year-End Closing entries), resolve `fiscal_year_closings` (`closing_entry_id` nullable `ON DELETE SET NULL`, `original_closing_entry_id`, `archive_log_id`) and insert (a) **summary `archive_carry_forward` `stock_movements`** (+ `stock_movement_costs`) per `(branch_id, product_id)` equal to the sum of archived movements so `branch_stock.quantity == SUM(stock_movements.delta_qty)` always holds, and (b) **one balanced Carried-Forward Journal Entry per branch** carrying **ALL balance sheet and equity accounts (`1xxx`, `2xxx`, `3xxx` including `3301`)**. Because each year's closing entry (`exclude_from_period_reports = true`) is archived with that year and its `4xxx..6xxx` lines offset the archived operational `4xxx..6xxx` lines, **`3301` is never double-counted** whether open chains from that year remain retained or not. Both Year-End Closing entries and Carry-Forward entries carry **`exclude_from_period_reports = true`** so closed-year and retained-year period P&L reports stay 100% accurate.
  - **Execution order:** (0) **Execute and commit Year-End Closing (`3301` Retained Earnings, one closing entry per active branch per year)** → (1) Verify all PCs synced → (2) Export & encrypt archive snapshot to **two locations** → (3) Verify SHA-256 & readability → (4) **Owner approval** → (5) Insert carried-forward stock movements & carry-forward `1xxx`/`2xxx`/`3xxx` journal entries (plus resolve `fiscal_year_closings` FK) and verify identical trial balances → (6) Delete archived chains & archived closing entries from server, emit `archive_logs` + `archive_deletion_markers` (synced to all PCs so deleted rows are removed locally and never re-uploaded), and compact local DBs.

---

## 4. Remaining Accountant Sign-Off Items (All Client Feature Rules Confirmed)

> [!NOTE]
> All 10 client business rules and the 6 Accountant Review changes in Part 3 are incorporated. Only final sign-off on:
1. **Updated Part 3 Chart of Accounts & Double-Entry Templates** (including `3301` Retained Earnings, `5102` Cost Variance, and proposed **`6105` Absorbed Plumber Commissions (Returns)** when the store bears a kept commission).
2. **Negative-Stock Provisional & Adjustment Costing Rule** (Section 3.2 above).
3. **Zero-Tax Confirmation** (Section 8 of [Shop_Manager_Prompt_v4.md](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/Shop_Manager_Prompt_v4.md)): confirm no VAT or Egyptian e-receipt obligation applies.
