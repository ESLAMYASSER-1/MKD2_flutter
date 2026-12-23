import 'package:drift/drift.dart';

import '../local/phase1_db.dart';
import 'sync_engine.dart';

/// Pull appliers available in the foundation (more tables arrive with the full
/// Drift schema).
int _thousandths(Object? value) {
  if (value is num) return (value * 1000).round();
  return ((double.tryParse('${value ?? 0}') ?? 0) * 1000).round();
}

int _int(Object? value, [int fallback = 0]) {
  if (value is num) return value.toInt();
  return int.tryParse('${value ?? ''}') ?? fallback;
}

int? _intOrNull(Object? value) {
  if (value == null) return null;
  if (value is num) return value.toInt();
  return int.tryParse('$value');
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
        final incomingSeq = _seqOf(row);
        // Already synced at this (or a newer) server revision: skip the write.
        if (existing != null &&
            incomingSeq > 0 &&
            existing.syncSeq >= incomingSeq &&
            existing.syncStatus == 'synced') {
          return;
        }
        final createdAt =
            _dateTime(row['client_created_at']) ??
                _dateTime(row['server_created_at']) ??
                DateTime.utc(1970);
        LocalSalesInvoicesCompanion values(String id) =>
            LocalSalesInvoicesCompanion(
              id: Value(id),
              clientTxUuid: Value(clientTx),
              invoiceNumber: Value(invoiceNumber),
              branchId: Value(row['branch_id'] as String),
              customerId: Value(row['customer_id'] as String?),
              employeeId: Value(row['employee_id'] as String?),
              saleType: Value(row['sale_type'] as String? ?? 'standard'),
              status: Value(row['status'] as String? ?? 'posted'),
              subtotalPiasters: Value(_int(row['subtotal_piasters'])),
              discountPiasters: Value(_int(row['discount_piasters'])),
              taxPiasters: Value(_int(row['tax_piasters'])),
              totalPiasters: Value(_int(row['total_piasters'])),
              paidPiasters: Value(_int(row['paid_piasters'])),
              remainingPiasters: Value(_int(row['remaining_piasters'])),
              convertedFromQuotationId:
                  Value(row['converted_from_quotation_id'] as String?),
              reversalOf: Value(row['reversal_of'] as String?),
              syncStatus: const Value('synced'),
              syncSeq: Value(incomingSeq),
              clientCreatedAt: Value(createdAt),
              serverCreatedAt: Value(_dateTime(row['server_created_at'])),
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
      // Invoice lines are what returns, cancellations and reprints work from;
      // without them a pulled invoice is an empty header.
      'sales_invoice_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSalesInvoiceItems).insertOnConflictUpdate(
              LocalSalesInvoiceItemsCompanion(
                id: Value(id),
                invoiceId: Value(row['invoice_id'] as String),
                productId: Value(row['product_id'] as String),
                parentSetProductId: Value(row['parent_set_product_id'] as String?),
                sourceBranchId: Value(row['source_branch_id'] as String?),
                qtyThousandths: Value(_thousandths(row['quantity'])),
                deliveredQtyThousandths: Value(_thousandths(row['delivered_qty'])),
                cancelledQtyThousandths: Value(_thousandths(row['cancelled_qty'])),
                returnedQtyThousandths: Value(_thousandths(row['returned_qty'])),
                unitPricePiasters: Value(_int(row['unit_price_piasters'])),
                discountPiasters: Value(_int(row['discount_piasters'])),
                lineTotalPiasters: Value(_int(row['line_total_piasters'])),
                warrantyMonths: Value(_int(row['warranty_months'])),
                warrantyStartDate: Value(_dateTime(row['warranty_start_date'])),
                warrantyEndDate: Value(_dateTime(row['warranty_end_date'])),
                updatedAt: Value(_dateTime(row['updated_at'])),
                syncSeq: Value(incoming),
              ),
            );
        final cost = _intOrNull(row['cost_piasters_at_sale']);
        if (cost != null) {
          await db.into(db.localSalesInvoiceItemCosts).insertOnConflictUpdate(
                LocalSalesInvoiceItemCostsCompanion(
                  invoiceItemId: Value(id),
                  costPiastersAtSale: Value(cost),
                  syncSeq: Value(incoming),
                ),
              );
        }
      },
      // Collections / receipts, so customer statements and reprints exist on
      // every PC.
      'sales_payments': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localSalesPayments)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final at = _dateTime(row['created_at']);
        await db.into(db.localSalesPayments).insertOnConflictUpdate(
              LocalSalesPaymentsCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                receiptNumber: Value(row['receipt_number'] as String?),
                invoiceId: Value(row['invoice_id'] as String?),
                customerId: Value(row['customer_id'] as String?),
                branchId: Value(row['branch_id'] as String?),
                shiftId: Value(row['shift_id'] as String?),
                employeeId: Value(row['employee_id'] as String?),
                paymentMethod: Value(row['payment_method'] as String?),
                amountPiasters: Value(_int(row['amount_piasters'])),
                direction: Value(row['direction'] as String? ?? 'inflow'),
                isDeposit: Value(row['is_deposit'] == true),
                status: Value(row['status'] as String? ?? 'posted'),
                reversalOf: Value(row['reversal_of'] as String?),
                clientCreatedAt: Value(at),
                serverCreatedAt: Value(at),
                syncSeq: Value(incoming),
              ),
            );
      },
      'payment_allocations': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localPaymentAllocations)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localPaymentAllocations).insertOnConflictUpdate(
              LocalPaymentAllocationsCompanion(
                id: Value(id),
                paymentId: Value(row['payment_id'] as String),
                invoiceId: Value(row['invoice_id'] as String?),
                installmentId: Value(row['installment_id'] as String?),
                openingBalanceId: Value(row['opening_balance_id'] as String?),
                amountPiasters: Value(_int(row['amount_piasters'])),
                createdAt: Value(_dateTime(row['created_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'sales_returns': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localSalesReturns)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSalesReturns).insertOnConflictUpdate(
              LocalSalesReturnsCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                returnNumber: Value(row['return_number'] as String?),
                originalInvoiceId: Value(row['original_invoice_id'] as String?),
                receivingBranchId: Value(row['receiving_branch_id'] as String?),
                shiftId: Value(row['shift_id'] as String?),
                employeeId: Value(row['employee_id'] as String?),
                reason: Value(row['reason'] as String?),
                status: Value(row['status'] as String? ?? 'posted'),
                refundPaymentMethod:
                    Value(row['refund_payment_method'] as String? ?? 'cash'),
                totalReturnPiasters: Value(_int(row['total_return_piasters'])),
                clientCreatedAt: Value(
                  _dateTime(row['client_created_at']) ??
                      _dateTime(row['created_at']),
                ),
                syncSeq: Value(incoming),
              ),
            );
      },
      'sales_return_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localSalesReturnItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSalesReturnItems).insertOnConflictUpdate(
              LocalSalesReturnItemsCompanion(
                id: Value(id),
                returnId: Value(row['return_id'] as String),
                originalItemId: Value(row['original_item_id'] as String?),
                productId: Value(row['product_id'] as String?),
                quantityThousandths: Value(_thousandths(row['quantity'])),
                unitRefundPiasters: Value(_int(row['unit_refund_piasters'])),
                netUnitRefundPiasters:
                    Value(_int(row['net_unit_refund_piasters'],
                        _int(row['unit_refund_piasters']))),
                updatedAt: Value(_dateTime(row['updated_at'])),
                syncSeq: Value(incoming),
              ),
            );
      },
      'installment_schedules': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localInstallmentSchedules)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localInstallmentSchedules).insertOnConflictUpdate(
              LocalInstallmentSchedulesCompanion(
                id: Value(id),
                invoiceId: Value(row['invoice_id'] as String?),
                openingBalanceId: Value(row['opening_balance_id'] as String?),
                branchId: Value(row['branch_id'] as String?),
                customerId: Value(row['customer_id'] as String?),
                isOpening: Value(row['is_opening'] == true),
                installmentNo: Value(_int(row['installment_no'], 1)),
                dueDate: Value(_dateTime(row['due_date'])),
                amountPiasters: Value(_int(row['amount_piasters'])),
                paidPiasters: Value(_int(row['paid_piasters'])),
                status: Value(row['status'] as String? ?? 'pending'),
                syncSeq: Value(incoming),
              ),
            );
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
