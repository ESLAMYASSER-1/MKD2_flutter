import 'package:drift/drift.dart';

import '../local/phase1_db.dart';
import 'sync_engine.dart';

/// Pull appliers available in the foundation (more tables arrive with the full
/// Drift schema).
int _thousandths(Object? value) {
  if (value is num) return (value * 1000).round();
  return ((double.tryParse('${value ?? 0}') ?? 0) * 1000).round();
}

int _seqOf(Map<String, Object?> row) =>
    (row['sync_seq'] as num?)?.toInt() ?? 0;

/// True when the device already holds this server revision (nothing to write).
bool _unchanged(int incoming, int local) => incoming > 0 && local >= incoming;

DateTime? _dateTime(Object? value) {
  if (value == null) return null;
  if (value is DateTime) return value;
  return DateTime.tryParse('$value');
}

Map<String, PullRowApplier> foundationPullAppliers(Phase1Database db) => {
      'products': (row) async {
        final serverId = row['id'] as String;
        final code = row['code'] as String;
        // A product created offline may share its unique code with the server
        // row under another id: reconcile on the natural key, never crash the
        // whole sync on a UNIQUE constraint.
        final existing = await (db.select(db.localProducts)
              ..where((t) => t.code.equals(code)))
            .getSingleOrNull();
        final incomingSeq = (row['sync_seq'] as num?)?.toInt() ?? 0;
        // Nothing newer on the server: keep the local row as is.
        if (existing != null &&
            incomingSeq > 0 &&
            existing.syncSeq >= incomingSeq) {
          return;
        }
        LocalProductsCompanion values(String id) => LocalProductsCompanion(
              id: Value(id),
              code: Value(code),
              name: Value(row['name'] as String),
              sellingPricePiasters:
                  Value((row['selling_price_piasters'] as num).toInt()),
              category: Value(row['category'] as String? ?? 'عام'),
              unit: Value(row['unit'] as String? ?? 'قطعة'),
              contractorPricePiasters: Value(
                (row['contractor_price_piasters'] as num?)?.toInt() ?? 0,
              ),
              isSet: Value(row['is_set'] == true),
              brand: Value(row['brand'] as String?),
              manufacturer: Value(row['manufacturer'] as String?),
              description: Value(row['description'] as String?),
              color: Value(row['color'] as String?),
              size: Value(row['size'] as String?),
              model: Value(row['model'] as String?),
              defaultWarrantyMonths: Value(
                (row['default_warranty_months'] as num?)?.toInt() ?? 0,
              ),
              minStockThousandths:
                  Value(_thousandths(row['min_stock'] ?? 0)),
              isActive: Value(row['is_active'] != false),
              syncSeq: Value((row['sync_seq'] as num?)?.toInt() ?? 0),
            );
        if (existing != null) {
          await (db.update(db.localProducts)
                ..where((t) => t.id.equals(existing.id)))
              .write(values(existing.id));
          return;
        }
        await db
            .into(db.localProducts)
            .insertOnConflictUpdate(values(serverId));
      },
      'branch_stock': (row) async {
        final branchId = row['branch_id'] as String;
        final productId = row['product_id'] as String;
        final incomingSeq = (row['sync_seq'] as num?)?.toInt() ?? 0;
        final existing = await (db.select(db.localBranchStock)
              ..where((t) =>
                  t.branchId.equals(branchId) & t.productId.equals(productId)))
            .getSingleOrNull();
        if (existing != null &&
            incomingSeq > 0 &&
            existing.syncSeq >= incomingSeq) {
          return;
        }
        await db.into(db.localBranchStock).insertOnConflictUpdate(
              LocalBranchStockCompanion.insert(
                branchId: branchId,
                productId: productId,
                serverQuantityThousandths:
                    Value(_thousandths(row['quantity'])),
                serverReservedQtyThousandths:
                    Value(_thousandths(row['reserved_qty'] ?? 0)),
                syncSeq: Value(incomingSeq),
              ),
            );
      },
      'sales_invoices': (row) async {
        final serverId = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String;
        final invoiceNumber = row['invoice_number'] as String;
        final createdAt = row['client_created_at'];
        // The server assigns its own invoice id, so a sale pushed from this PC
        // comes back under another id. Reconcile on client_tx_uuid (then the
        // invoice number) instead of violating the UNIQUE constraints.
        final matches = await (db.select(db.localSalesInvoices)
              ..where((t) =>
                  t.clientTxUuid.equals(clientTx) |
                  t.invoiceNumber.equals(invoiceNumber)))
            .get();
        final existing = matches
                .where((m) => m.clientTxUuid == clientTx)
                .firstOrNull ??
            matches.firstOrNull;
        final incomingSeq = (row['sync_seq'] as num?)?.toInt() ?? 0;
        // Already synced at this (or a newer) server revision: skip the write.
        if (existing != null &&
            incomingSeq > 0 &&
            existing.syncSeq >= incomingSeq &&
            existing.syncStatus == 'synced') {
          return;
        }
        LocalSalesInvoicesCompanion values(String id) =>
            LocalSalesInvoicesCompanion(
              id: Value(id),
              clientTxUuid: Value(clientTx),
              invoiceNumber: Value(invoiceNumber),
              branchId: Value(row['branch_id'] as String),
              totalPiasters: Value((row['total_piasters'] as num).toInt()),
              paidPiasters: Value((row['paid_piasters'] as num).toInt()),
              remainingPiasters: row['remaining_piasters'] == null
                  ? const Value.absent()
                  : Value((row['remaining_piasters'] as num).toInt()),
              syncStatus: const Value('synced'),
              syncSeq: Value(incomingSeq),
              clientCreatedAt: createdAt == null
                  ? const Value.absent()
                  : Value(
                      createdAt is DateTime
                          ? createdAt
                          : DateTime.parse(createdAt as String),
                    ),
            );
        if (existing != null) {
          await (db.update(db.localSalesInvoices)
                ..where((t) => t.id.equals(existing.id)))
              .write(values(existing.id));
          return;
        }
        await db
            .into(db.localSalesInvoices)
            .insertOnConflictUpdate(values(serverId));
      },
      // --- Master data -------------------------------------------------------
      'branches': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localBranches)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localBranches).insertOnConflictUpdate(
              LocalBranchesCompanion(
                id: Value(id),
                code: Value(row['code'] as String),
                name: Value(row['name'] as String),
                address: Value(row['address'] as String?),
                phone: Value(row['phone'] as String?),
                isActive: Value(row['is_active'] != false),
                updatedAt: Value(_dateTime(row['updated_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'user_profiles': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localUserProfiles)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        // pin_hash is workstation-local: never overwrite it from a pull.
        await db.into(db.localUserProfiles).insertOnConflictUpdate(
              LocalUserProfilesCompanion(
                id: Value(id),
                email: Value(row['email'] as String?),
                username: Value(row['username'] as String?),
                fullName: Value(row['full_name'] as String?),
                role: Value(row['role'] as String? ?? 'employee'),
                branchId: Value(row['branch_id'] as String?),
                isActive: Value(row['is_active'] != false),
                canPurchase: Value(row['can_purchase'] == true),
                canExpense: Value(row['can_expense'] == true),
                canCancelInvoice: Value(row['can_cancel_invoice'] == true),
                canInventoryOps: Value(row['can_inventory_ops'] == true),
                canOverride14dReturn:
                    Value(row['can_override_14d_return'] == true),
                canReturnSetPart: Value(row['can_return_set_part'] == true),
                canTransferCashbox:
                    Value(row['can_transfer_cashbox'] == true),
                canPayout: Value(row['can_payout'] == true),
                canMarkTransportDone:
                    Value(row['can_mark_transport_done'] == true),
                canSellAboveStock:
                    Value(row['can_sell_above_stock'] == true),
                updatedAt: Value(_dateTime(row['updated_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'invoice_settings': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localInvoiceSettings)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localInvoiceSettings).insertOnConflictUpdate(
              LocalInvoiceSettingsCompanion(
                id: Value(id),
                branchId: Value(row['branch_id'] as String?),
                paperSize: Value(row['paper_size'] as String? ?? 'a4'),
                storeName: Value(row['store_name'] as String?),
                headerText: Value(row['header_text'] as String?),
                footerText: Value(row['footer_text'] as String?),
                showPreviousBalance: Value(row['show_previous_balance'] != false),
                showOverdueInstallments:
                    Value(row['show_overdue_installments'] != false),
                updatedAt: Value(_dateTime(row['updated_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'customers': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localCustomers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localCustomers).insertOnConflictUpdate(
              LocalCustomersCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                name: Value(row['name'] as String?),
                phone: Value(row['phone'] as String?),
                address: Value(row['address'] as String?),
                notes: Value(row['notes'] as String?),
                isContractor: Value(row['is_contractor'] == true),
                creditLimitPiasters:
                    Value((row['credit_limit_piasters'] as num?)?.toInt() ?? 0),
                balancePiasters:
                    Value((row['balance_piasters'] as num?)?.toInt() ?? 0),
                isArchivedHidden: Value(row['is_archived_hidden'] == true),
                lastActivityAt: Value(_dateTime(row['last_activity_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'suppliers': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localSuppliers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSuppliers).insertOnConflictUpdate(
              LocalSuppliersCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                name: Value(row['name'] as String?),
                phone: Value(row['phone'] as String?),
                address: Value(row['address'] as String?),
                notes: Value(row['notes'] as String?),
                balancePiasters:
                    Value((row['balance_piasters'] as num?)?.toInt() ?? 0),
                isArchivedHidden: Value(row['is_archived_hidden'] == true),
                lastActivityAt: Value(_dateTime(row['last_activity_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'plumbers': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localPlumbers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localPlumbers).insertOnConflictUpdate(
              LocalPlumbersCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                name: Value(row['name'] as String?),
                phone: Value(row['phone'] as String?),
                notes: Value(row['notes'] as String?),
                balancePiasters:
                    Value((row['balance_piasters'] as num?)?.toInt() ?? 0),
                isActive: Value(row['is_active'] != false),
                syncSeq: Value(incoming),
              ),
            );
      },
      'drivers': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localDrivers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localDrivers).insertOnConflictUpdate(
              LocalDriversCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                name: Value(row['name'] as String?),
                phone: Value(row['phone'] as String?),
                balancePiasters:
                    Value((row['balance_piasters'] as num?)?.toInt() ?? 0),
                isActive: Value(row['is_active'] != false),
                syncSeq: Value(incoming),
              ),
            );
      },
      'expense_categories': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localExpenseCategories)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localExpenseCategories).insertOnConflictUpdate(
              LocalExpenseCategoriesCompanion(
                id: Value(id),
                name: Value(row['name'] as String?),
                isConfidentialToOwner:
                    Value(row['is_confidential_to_owner'] == true),
                isActive: Value(row['is_active'] != false),
                updatedAt: Value(_dateTime(row['updated_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
    };
