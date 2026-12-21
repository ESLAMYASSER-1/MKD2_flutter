# Phase 3 — Foundation Progress

Scope (Shop_Manager_Prompt_v4.md §18.3): project, design system, authentication,
permissions, branches, local database, synchronization engine.

## Round 1 (this round) — completed

- **Design system / shell**
  - `lib/core/theme/mkd_theme.dart`: Material 3, Arabic-first font, RTL.
  - `lib/app/mkd_app.dart`, `lib/app/foundation_home_page.dart`: app root and
    foundation shell; `lib/main.dart` now starts `MkdApp`.
  - Widget smoke test for the Arabic RTL shell.
- **Core foundation**
  - `lib/core/constants/app_limits.dart` (72h, 24h, 14d, sync protocol v1, DB limits).
  - `lib/core/errors/failures.dart` (sealed typed failures).
  - `lib/core/utils/protected_clock.dart` (`max(os_utc, last_known + monotonic)`).
- **Authentication / permissions foundation**
  - `lib/features/authentication/domain/permission_set.dart` (all `user_profiles`
    flags; Owner bypass; C8 transport-done is not a flag gate).
  - `app_session.dart`, `offline_session_policy.dart` (72h offline limit and
    24h unverified-clock cap on the protected clock).
- **Local database foundation (Drift schema v3)**
  - `sync_outbox` gained `depends_on_tx_uuid`, `committed_server_sync_seq`,
    `synced_applied_in_pull`, `goods_physically_moved`.
  - New `sync_cursors` (one pull cursor per table) and `local_stock_deltas`.
  - Explicit `v1 -> v3` migration test (and `local_security_state` has no DPAPI
    blob column; the blob lives in a protected file outside the encrypted DB).
- **Synchronization engine**
  - `lib/data/synchronization/sync_transport.dart`: transport abstraction
    (`push`/`pull`) with commit, transient and rejection outcomes.
  - `lib/data/synchronization/sync_engine.dart`: dependency-aware outbox push,
    retry counting, rejection -> `held_dependency`, per-table incremental pull in
    a transaction that advances the cursor only after every row applies.
  - `lib/data/local/local_stock_delta_ledger.dart`: effective local stock
    (`server + unconfirmed deltas`) and confirmation after pull.
  - Tests cover push/held/rejected/transient, ordered idempotent pull, rollback on
    applier failure, and `runOnce`.

## Round 2 (this round) — completed

- **Supabase transport**
  - `lib/data/remote/remote_gateway.dart`: transport-neutral `RemoteRpcGateway` /
    `RemoteTableGateway` + classified `RemoteException` (transient vs permanent).
  - `lib/data/remote/supabase_gateways.dart`: PostgREST/Supabase implementations
    (SQLSTATE 08/53/57/40 = retryable; others permanent).
  - `lib/data/synchronization/supabase_sync_transport.dart`: `SyncTransport`
    over RPC + incremental selects; event -> RPC naming
    (`sync_offline_sale` stays, others `rpc_<event>`), commit/rejected/transient
    mapping, ordered pull with `hasMore`.
- **Authentication**
  - `lib/features/authentication/data/auth_gateway.dart`: gateway contract +
    Supabase implementation (profile flags from `user_profiles`).
  - `lib/features/authentication/data/auth_repository.dart`: maps the server
    user to `AppSession`, records/clears online verification, keeps the 72h
    anchor.
  - `lib/data/local/local_security_state_store.dart`: Drift + in-memory stores
    for the clock/session state (no DPAPI blob column).
  - `lib/features/authentication/presentation/foundation_controller.dart`:
    session restore, sign-in/out, offline decision, sync trigger.
- **Shell wiring**
  - `FoundationHomePage` now shows a sign-in card when configured, the branch /
    session / offline / sync tiles, and sync/sign-out actions.
  - `main.dart` initializes Supabase when `SUPABASE_URL` / `SUPABASE_ANON_KEY`
    are provided. The encrypted Drift DB bootstrap is still pending, so the
    security store is in-memory in `main` for now.

## Round 3 (this round) — completed

- **DPAPI key protection**
  - `lib/core/security/windows_dpapi.dart`: Win32 `CryptProtectData` /
    `CryptUnprotectData` via `dart:ffi` (`CurrentUser` scope,
    `CRYPTPROTECT_UI_FORBIDDEN`), with `LocalFree` cleanup.
  - `lib/data/local/local_db_key_file.dart`: 256-bit random key generated at
    install, protected with DPAPI, stored as a blob in a protected file
    **outside** the encrypted DB; only the protected blob is written.
  - `lib/data/local/local_database_bootstrap.dart`: opens the encrypted Drift DB;
    fresh install creates the key + DB, a deleted/moved key file with an
    existing DB **blocks** opening (no silent re-key), a different/corrupt blob
    blocks opening.
- **Persistence + wiring**
  - `DriftSecurityStateStore` persists the last online verification and clock
    state in the encrypted DB (the in-memory store remains for tests).
  - `main.dart` now opens the encrypted DB from `%LOCALAPPDATA%\MKD2ShopManager`
    before starting Supabase/auth, and wires the sync engine with a
    `sales_invoices` pull applier (`foundation_pull_appliers.dart`).
- **Tests**: DPAPI round-trip, fresh install/reopen, deleted blob blocks,
  different key blocks, corrupted blob blocks, Drift security state round-trip.

## Round 4 (this round) — completed

- **Personal PIN credential**
  - `lib/features/authentication/domain/pin_credential.dart`: PBKDF2-HMAC-SHA256
    (120k iterations, 16-byte salt, 32-byte hash), constant-time verification,
    `pbkdf2_sha256$iterations$salt$hash` encoding, digit/length validation.
  - Only the user's own `pin_hash` is read into the session (employee PCs hold
    zero Owner PIN hash); `pin_hash` is part of the own-profile select.
- **Idle lock + session lock**
  - `idle_lock.dart`: configurable timeout (default 10 minutes), remaining time.
  - `session_lock.dart`: combines 72h offline expiry, 24h unverified-clock cap
    and idle lock into one UI decision (internet required vs PIN unlock).
  - Clock rollback warning is carried to the UI banner.
- **Controller / UI**
  - `FoundationController`: activity tracking, lock evaluation, PIN unlock
    (a PIN can never bypass the 72h/24h internet requirement), sign-out reset.
  - `LockScreen`: Arabic PIN screen, clock-tamper warning, internet-required
    state (no PIN input), sign-out; the shell renders it when locked and shows a
    persistent clock warning banner when unlocked.
  - A 30-second idle timer runs only when the app is configured.
- **Tests**: PIN hash/verify/parse, idle thresholds, session-lock reasons,
  controller unlock/expiry, and lock-screen widget behavior.

## Round 5 (this round) — completed

- **Branch context**
  - `lib/domain/entities/branch.dart`,
    `lib/domain/repositories/branch_repository.dart`,
    `lib/data/remote/supabase_branch_repository.dart`.
  - `lib/features/branches/domain/branch_context.dart`: Owner may switch
    between active branches; employees are pinned to their assigned branch.
  - `FoundationController` loads branches after restore/sign-in and exposes
    `branchContext` / `selectBranch`.
- **Routing guards**
  - `lib/app/routing/app_routes.dart`: 10 sections with `ownerOnly` /
    `requiredPermission` metadata; `evaluateRouteAccess` denies when signed out
    or locked and redirects unauthorized sections to the dashboard.
- **Shell**
  - `NavigationRail` lists only allowed sections (owner-only and flag-gated
    sections disappear for employees), branch dropdown in the app bar
    (read-only for employees), dashboard tiles and placeholder section pages.
- **Tests**: branch resolution (owner switch/fallback, employee pin,
  inactive branches), route guards (owner, employee, flags, locked), controller
  branch switching, and a widget test proving the employee rail hides
  owner-only/flag-gated sections.

## Round 6 (this round) — completed

- **Full Drift schema (v4)**
  - `phase1_db.dart` now declares 72 tables across the documented local scopes:
    foundation/infrastructure, catalog & parties, sales/quotations/deliveries/
    returns/payments/Sets, inventory/transfers/purchases/suppliers, cashbox/
    payouts, and Owner-only accounting/audit.
  - Table definitions are split into part files:
    `lib/data/local/tables/catalog_tables.dart`,
    `sales_tables.dart`, `inventory_purchase_tables.dart`, `finance_tables.dart`.
  - The four existing synced tables (`local_products`, `local_sales_invoices`,
    `local_sales_invoice_items`, `local_stock_movements`) gained their Phase 2
    columns.
  - Cost tables are separate (`local_*_costs`), so employee-readable tables keep
    no cost columns; `payment_allocations`/`installment_schedules` have no local
    FK to Owner-only opening balances.
  - Migration v1 -> v4 tested: all tables created, key rows insert/read, and the
    DPAPI blob column is still absent from `local_security_state`.

## Round 7 (this round) — completed

- **Version gate (426)**
  - `lib/features/settings/domain/version_gate.dart`: protocol + numeric app
    version comparison, upgrade decision that always keeps the outbox intact.
  - `RemoteException.upgradeRequired`, PostgREST 426 detection, and
    `PushResult.upgradeRequired`; the engine stops pushing, leaves rows
    `pending` and records `lastError = '426'`.
- **Conflict / Owner review mapper**
  - `lib/data/synchronization/conflict_mapper.dart`: conflict record, statuses,
    mapping only for rejections (never commit/transient/426), server-row parsing,
    Owner resolution actions (`retry`, `voidDependency`, `markResolved`,
    `ignore`), and `quotation_already_converted` in `SyncConflictTypes`.
  - `sync_conflict_repository.dart`: Drift-backed review queue.
  - `SyncEngine.conflictSink`: rejected pushes are persisted automatically.
- **Daily count audit**
  - `lib/data/synchronization/daily_count_audit.dart`: compares local vs server
    counts (reusing the Phase 2 mismatch rule), alerts the Owner, and stores the
    audit time in `sync_cursors`.

## Round 8 (this round) — completed

- **Backup crypto**
  - `lib/core/security/backup_crypto.dart`: AES-256-GCM with
    PBKDF2-HMAC-SHA256 (200k iterations), random 16-byte salt + 12-byte nonce,
    authenticated header as AAD, versioned file format, wrong passphrase and
    tampering rejected.
- **Backup policy / service**
  - `lib/features/settings/domain/backup_policy.dart`: 30 daily + 12 monthly
    retention, backup file naming/parsing.
  - `lib/features/settings/data/backup_service.dart`: encrypted backup to two
    locations with a JSON manifest that contains no local DB key/DPAPI data,
    retention cleanup of both locations, latest-backup lookup, restore with a
    `.pre_restore` rollback copy and SQLite-header validation.
- **Shell**
  - Owner-only backup/restore card (recovery passphrase + "backup" and "restore
    latest" actions), wired through `FoundationController` and `main.dart`.

## Validation

- `flutter test --no-pub` -> `+236 ~2: All tests passed!`
- `flutter analyze --no-pub` -> `No issues found!`

## Phase 3 status: COMPLETE

All Phase 3 foundation areas are implemented: project/design system,
authentication, permissions, branches, local database, synchronization engine,
conflict/version gate, daily audit, and backup/restore. Next phase per the
development prompt: Phase 4 (one complete flow: product -> stock -> sales invoice
-> cashbox -> journal entry -> print, working offline).
