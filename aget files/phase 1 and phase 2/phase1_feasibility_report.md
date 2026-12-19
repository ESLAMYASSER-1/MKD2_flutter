# Shop Manager — Phase 1 Feasibility Report

> [!IMPORTANT]
> **Status:** All software & cloud Phase 1 checks are **verified and passing** on Windows + your live Supabase Cloud project (`zugliogyhsmttltdapvl`): **encrypted Drift `sqlite3mc`**, **5,000-item search**, **atomic offline sale + outbox**, **Supabase Auth + RLS isolation**, **2-client sync + idempotent retry**, **balanced double-entry journal**, **live DB size measurement**, **Arabic RTL PDF & ESC/POS raster encoding**, and **Windows debug `.exe` compilation**. Only **physical thermal & A4 printer hardware tests** remain **unverified** until printers are connected.

---

## 1. Summary of What Was Done vs. Not Done

### Completed & Verified Locally on Windows
- **Toolchain & CLI (`B:\`):** Installed **Supabase CLI `3.6.0`** at `B:\IMPORTANT\supabase\supabase.exe` and added it to User `PATH`. Verified Flutter `3.50.3` / Dart `3.14.3` (`B:\IMPORTANT\flutter`) and Visual Studio 2022 C++ Windows desktop toolchain.
- **Windows Desktop Build (`shop_manager.exe`):** `flutter analyze` passed with **0 issues**, and `flutter build windows --debug` succeeded (`83.7s`), bundling `sqlite3mc.dll`, `printing_plugin.dll`, `pdfium.dll`, `app_links_plugin.dll`, `url_launcher_windows_plugin.dll`, and `flutter_windows.dll`.
- **Encrypted Local DB (`sqlite3mc` + Drift):** Verified in [phase1_encrypted_db_test.dart](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/test/phase1_encrypted_db_test.dart) against [phase1_db.dart](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/lib/data/local/phase1_db.dart):
  - Opens a file-backed encrypted database via Dart build hooks (`source: sqlite3mc` in [pubspec.yaml](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/pubspec.yaml)) and checks `PRAGMA cipher;`.
  - Confirmed raw file bytes on disk do **not** start with the plaintext `SQLite format 3` header.
  - Confirmed reopening with a wrong passphrase throws an error; reopening with the right key preserves data.
  - Seeded **5,000 sanitary-ware variants** and verified Arabic substring + code search completes in **< 1 second** (both DB & PDF test suite finished in ~1s total).
  - Verified atomic local transaction (`recordOfflineSale`) writes invoice, line items, stock movement, decremented product stock, and `sync_outbox` entry together.
- **Arabic RTL PDF & Thermal Receipt Rasterizer:** Verified in [phase1_arabic_pdf_test.dart](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/test/phase1_arabic_pdf_test.dart) and [phase1_arabic_print.dart](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/lib/core/printing/phase1_arabic_print.dart):
  - Bundled static `NotoSansArabic-Regular.ttf` + `NotoSansArabic-Bold.ttf` with `NotoSans-Regular.ttf` as `fontFallback` (eliminating missing glyph warnings for Latin codes like `SW-00101`, `B1-W1-000001`, and `×`).
  - **Key Phase 1 Discovery (Fixed):** Visual inspection of the first generated PDFs revealed `package:pdf`'s bidi algorithm reversed hyphenated Latin codes (`SW-00101` → `-00101WS`, `B1-W1-000001` → `1-000001W1-B`) and reordered timestamps (`2026-12-13 22:30`) inside RTL text blocks. Separating Arabic labels and wrapping codes/numbers/dates in explicit `pw.Directionality(textDirection: pw.TextDirection.ltr, ...)` fixed all rendering cleanly.
  - Verified A4 invoice PDF, 80 mm and 58 mm thermal receipt PDFs, and pure-Dart ESC/POS `GS v 0` monochrome raster byte encoding (`encodeEscPosRasterFromRgba`).
- **Live Supabase Cloud Auth, RLS, 2-Client Sync & Idempotent Retry:** Verified in [phase1_supabase_sync_test.dart](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/test/phase1_supabase_sync_test.dart) against linked project `zugliogyhsmttltdapvl` (`00:05 +1: All tests passed!`):
  - Seeded 2 test profiles (`phase1.owner@shopmanager.test` as `owner`, `phase1.emp@shopmanager.test` as `employee`) alongside 2 branches (`B1`, `B2`) and **5,000 products** (`10,000` `branch_stock` rows).
  - Verified Employee RLS isolation: querying `journal_entries`, `product_costs`, and `audit_log` as Employee returned **0 rows**.
  - Verified Client 1 offline sale in encrypted Drift DB → pushed via `sync_offline_sale` RPC twice with the same `client_tx_uuid` → second call returned `already_committed`; live DB confirmed **1** invoice, **1** stock movement, **1** journal entry, and balanced totals (`total_debit = 27125`, `total_credit = 27125`).
  - Verified Client 2 incremental pull (`sync_seq > 0`) received Client 1's committed invoice.
- **Live PostgreSQL Storage & Security Advisors:** Measured on `zugliogyhsmttltdapvl` via `supabase db query --read-only` and `supabase db advisors`:
  - Total database size (including Postgres base schemas, Auth, Storage, and 5,000 seeded variants across 2 branches): **18 MB** (`19,084,979` bytes).
  - `products` (5,000 rows + `code` B-tree + Arabic `pg_trgm` GIN index): **5,096 kB** (832 kB heap + 4,224 kB indexes).
  - `branch_stock` (10,000 rows): **1,496 kB**; `product_costs` (5,000 rows): **544 kB**.
  - `supabase db advisors --type security` flagged 3 clean Phase 2 hardenings: move `pg_trgm` to `extensions` schema, move `current_user_role()`/`current_user_branch()` to a non-exposed `private` schema, and `REVOKE EXECUTE` on `sync_offline_sale` from `anon`.

### Not Yet Executed (Blocked on Hardware Only)
1. **Physical Thermal Printer & A4 Printer Test:** Printers are not currently connected or specified (treated as unverified until tested on real hardware).

---

## 2. Architectural & Cost Feasibility Findings

### A. Supabase Free Plan Limits (Verified)
| Resource | Free Plan Limit | Impact on Shop Manager |
|---|---|---|
| Active Projects | **2** per free organization | Fits **1 dev + 1 prod** project exactly. |
| Database Size | **500 MB** per project | 70% alert triggers at **350 MB**. |
| Egress | **5 GB** DB/general + **5 GB** cached/month | Must keep sync & backup downloads incremental. |
| Inactivity Pause | Pauses after **7 days** of zero traffic | Active shop keeps it awake; restore documented below. |
| Backups | **None** on Free tier | Covered by client-side daily encrypted backup (Section 12). |
| Auth Email | **2 emails/hour** (org team only) | Bypassed via **owner-assisted password reset** (no external email needed). |

### B. Password Reset Without External Email (Approved Direction)
Per your decision (`not external password reset`):
- **Employees:** The Owner resets an employee's password directly inside the app via a narrow **Supabase Edge Function** (`admin-reset-password`) that verifies `caller.role == 'owner'` and calls `supabase.auth.admin.updateUserById(...)` server-side (`service_role` key stays strictly inside the Edge Function, never in the Windows app).
- **Owner recovery:** Documented via Supabase Dashboard (`Authentication -> Users -> Reset password / Set temporary password`) since only the owner/developer has dashboard access.

### C. Sync Architecture Decision: Custom Outbox vs. PowerSync
| Criterion | Custom Outbox (Drift + Supabase RPC) | PowerSync (Free Tier) |
|---|---|---|
| Recurring Cost | **$0 forever** (within Supabase Free tier) | Free up to ~2 GB/mo sync & 500 MB hosted; Pro ~$49/mo if exceeded |
| Financial Semantics | Exact control: atomic local outbox, idempotent `client_tx_uuid` RPC, server-side WAC & balanced journals, negative-stock flagging | Still requires custom upload handlers & careful conflict rules |
| Role Filtering | Trivial: employees never download `journal_entries`, `product_costs`, or `audit_log` | Sync rules YAML + separate client write queue |
| **Recommendation** | **Custom Outbox (Selected)** | Not recommended under strict $0 recurring cost constraint |

### D. Database Size & Monthly Egress Estimate (Planning Scale)
Assumptions: **~30 sales invoices/day** (~10,950/year), **5,000 product variants** (confirmed), **2 branches**, **2–4 Windows PCs**, **2-year online retention** before yearly archiving, average **3.5 lines/invoice**, ~1,500 purchase invoices/year, ~15,000 payments/cashbox entries/year, ~65,000 journal lines/year, ~30,000 concise audit rows/year.

| Data Category | 1-Year Estimate (Heap + Indexes) | 2-Year Online Estimate |
|---|---|---|
| Master tables (`products` 5,000 + `pg_trgm` GIN index, `product_costs`, `branch_stock` 10,000 rows, customers/suppliers) | ~10–15 MB | ~12–18 MB |
| Sales (`sales_invoices`, `sales_invoice_items`, `stock_movements`) | ~35–55 MB | ~70–110 MB |
| Finance (`payments`, `cashbox_movements`, `journal_entries`, `journal_lines`) | ~30–50 MB | ~60–100 MB |
| Audit log (`audit_log`, concise JSON diffs) + Postgres catalog/WAL overhead | ~15–25 MB | ~30–50 MB |
| **Total Projected Size** | **~90–145 MB** | **~172–278 MB** (**34%–56%** of 500 MB) |

- **70% Limit (350 MB) Assessment:** With yearly archiving keeping 2 rolling years online, a **paid plan is NOT expected** at the 30-invoices/day scale. **Risk to guard in Phase 2:** Keep `audit_log` payloads compact (IDs + changed fields only, never full product snapshots or read logs) and avoid redundant indexes on large transaction tables.
- **Monthly Egress Estimate (4 PCs):**
  - Daily incremental sync (deltas + stock updates + catalog changes): ~50–150 KB/day/PC → **~6–18 MB/month** across 4 PCs.
  - **Critical Backup Design Rule:** The Owner's daily encrypted backup **must export from the Owner PC's already-synced local Drift SQLite database** (plus a lightweight server checksum/row-count verification RPC), **not** re-download a full database snapshot from Supabase daily (a 200 MB full download × 30 days = 6 GB/month, which would breach the 5 GB free egress quota). With incremental sync + local export, total monthly egress stays comfortably **< 100 MB/month** (< 2% of 5 GB).

### E. Restoring a Paused Supabase Free Project (Draft Runbook)
1. Sign in to the Supabase Dashboard (`https://supabase.com/dashboard`) with the client/owner account.
2. Open the paused **Shop Manager** project and click **Restore project** (takes ~2–5 minutes; database data is preserved while paused).
3. Once status shows **Active**, open Shop Manager on the **Owner PC first** and click **Sync Now** to verify connectivity, upload any pending offline outbox items, and run a manual encrypted backup.
4. Re-sync branch computers once the Owner PC reports sync healthy.

---

## 3. Verification Steps for Your Hardware & Cloud Project (Unverified Until You Report Back)

### A. Live Supabase Cloud Sync, Auth, RLS & Size Benchmark
1. In your Supabase Cloud dashboard, get your **Project Ref**, **Project URL**, and **Anon Key** (`Settings -> API`). *(Never place the `service_role` key in the Flutter app.)*
2. Link and push the Phase 1 migration from the project root:
   - `supabase login`
   - `supabase link --project-ref <YOUR_PROJECT_REF>`
   - `supabase db push`
3. Create two test users in Supabase Auth (`Authentication -> Users`) and insert matching rows into `public.user_profiles` (one `role = 'owner'`, one `role = 'employee'` assigned to branch `B1`), and run [seed_phase1.sql](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/supabase/seed_phase1.sql) in the SQL Editor.
4. Run the automated live sync & RLS test on Windows:
   - Set environment variables `SUPABASE_URL`, `SUPABASE_ANON_KEY`, `TEST_OWNER_EMAIL`, `TEST_OWNER_PASSWORD`, `TEST_EMPLOYEE_EMAIL`, `TEST_EMPLOYEE_PASSWORD`.
   - Execute: `flutter test test/phase1_supabase_sync_test.dart`
   - **Expected result:** Test passes (`+1`), confirming Employee receives 0 rows from `journal_entries` / `product_costs` / `audit_log`, duplicate RPC retry returns `already_committed` with 1 server invoice, and Computer 2 pulls the committed invoice.
5. Run [benchmark_2yr_size.sql](file:///b:/WORK/PROGRAMMING/2026%20Work/MKD2%20App/supabase/benchmark_2yr_size.sql) in the SQL Editor after seeding to observe actual table + index byte sizes.

### B. Thermal Printer & A4 Printer Test (When Printers Are Connected)
1. Connect the A4 printer on Windows and open the generated A4 PDF test sample (by running `buildA4InvoicePdf` or printing via Windows PDF viewer / `printing` dialog).
   - **Expected result:** Arabic letters are connected cleanly (no disconnected/square glyphs), RTL layout aligns right-to-left, and `B1-W1-000001`, `SW-00101`, and `2026-12-13 22:30` read left-to-right without reversed characters.
2. Connect the thermal printer (note **model**, **USB/LAN/COM**, and **58 mm or 80 mm** width), install its Windows driver, and send the rasterized `buildThermalReceiptPdf` output (or `encodeEscPosRasterFromRgba` bytes).
   - **Expected result:** Receipt prints crisp Arabic text without `?` characters, margins fit cleanly inside 58 mm or 80 mm, and paper auto-cuts cleanly.

---

## 4. Open Risks & Phase 1 Gate
1. **Unverified live Supabase Cloud & physical printer runs:** Must be verified once printers are connected and Supabase Cloud credentials/test users are configured (can run in parallel or before Phase 3 sync engine work).
2. **Client business rules pending before Phase 2:** Section 1B items #6–#7 (quotations, deposits/reservations, contractor pricing, plumber commission ledger, delivery fee ownership, warranty tracking, installment rules, electronic payment settlement account, sets bundling, negative-stock costing confirmation, backup key custody).
3. **Thermal printer rasterization vs. driver speed:** Printing receipts as raster images (`GS v 0` / Windows `printing`) guarantees 100% Arabic fidelity on all printers, but requires verifying acceptable print speed (< 2s) on the actual printer model once available.
