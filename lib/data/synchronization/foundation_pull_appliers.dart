import 'dart:convert';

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

DateTime? _dateTimeOrExisting(
  Map<String, Object?> row,
  String key,
  DateTime? existing,
) {
  if (!row.containsKey(key) || row[key] == null) return existing;
  return _dateTime(row[key]) ?? existing;
}

/// Keeps [fallback] (normally the existing local value) when the server
/// column is absent/null. An explicit server zero is honored.
int _thousandthsOr(
  Map<String, Object?> row,
  String key,
  int fallback,
) {
  if (!row.containsKey(key) || row[key] == null) return fallback;
  return _thousandths(row[key]);
}

const String _invoiceEntity = 'sales_invoices';
const String _invoiceItemEntity = 'sales_invoice_items';
const String _returnEntity = 'sales_returns';
const String _returnItemEntity = 'sales_return_items';

const String _purchaseEntity = 'purchases';
const String _purchaseItemEntity = 'purchase_items';
const String _purchaseReturnEntity = 'purchase_returns';
const String _purchaseReturnItemEntity = 'purchase_return_items';
const String _supplierPaymentEntity = 'supplier_payments';
const String _supplierPaymentAllocationEntity = 'supplier_payment_allocations';
const String _journalEntryEntity = 'journal_entries';
const String _journalLineEntity = 'journal_lines';
const List<String> _idEntityTypes = [
  _invoiceEntity,
  _invoiceItemEntity,
  _returnEntity,
  _returnItemEntity,
  _purchaseEntity,
  _purchaseItemEntity,
  _purchaseReturnEntity,
  _purchaseReturnItemEntity,
  _supplierPaymentEntity,
  _supplierPaymentAllocationEntity,
  _journalEntryEntity,
  _journalLineEntity,
  'cashbox_shifts',
  'cashbox_movements',
  'expenses',
  'cashbox_transfers',
  'plumber_payouts',
  'driver_payouts',
  'owner_withdrawals',
  'owner_reimbursements',
  'branch_transfers',
  'inventory_adjustments',
  'opening_balances',
];

/// Resolves a server-generated document id to the local id it represents
/// (offline ids are preserved via [LocalSyncIdMap]).
Future<String?> _resolveServerIdToLocal(
  Phase1Database db,
  String serverId,
) async {
  for (final entity in _idEntityTypes) {
    final localId = await _mappedLocalId(db, entity, serverId);
    if (localId != null && localId.isNotEmpty) return localId;
  }
  return null;
}

/// Records/persists the link between a server-generated row id and the local
/// row id that represents it (offline ids are kept so local references stay
/// valid after sync).
Future<void> _recordIdMap(
  Phase1Database db, {
  required String entityType,
  required String serverId,
  required String localId,
}) async {
  await db.into(db.localSyncIdMap).insertOnConflictUpdate(
        LocalSyncIdMapCompanion.insert(
          entityType: entityType,
          serverId: serverId,
          localId: localId,
          updatedAt: Value(DateTime.now().toUtc()),
        ),
      );
}

Future<String?> _mappedLocalId(
  Phase1Database db,
  String entityType,
  String? serverId,
) async {
  if (serverId == null || serverId.isEmpty) return null;
  final row = await (db.select(db.localSyncIdMap)
        ..where(
          (t) => t.entityType.equals(entityType) & t.serverId.equals(serverId),
        ))
      .getSingleOrNull();
  return row?.localId;
}

/// Keeps the local value when the server column is absent/null or empty (the
/// extended/local-only metadata is not maintained by older server RPCs).
String? _textOrExisting(
  Map<String, Object?> row,
  String key,
  String? existing,
) {
  if (!row.containsKey(key) || row[key] == null) return existing;
  final raw = row[key];
  final text = raw is String ? raw : jsonEncode(raw);
  if (text.isEmpty && existing != null && existing.isNotEmpty) return existing;
  return text;
}

String _jsonTextOrExisting(
  Map<String, Object?> row,
  String key,
  String? existing, {
  String fallback = '{}',
}) {
  if (!row.containsKey(key) || row[key] == null) return existing ?? fallback;
  final raw = row[key];
  if (raw is String) {
    return raw.isEmpty ? (existing ?? fallback) : raw;
  }
  return jsonEncode(raw);
}

/// Keeps the local non-zero value when the server column is absent/null/zero
/// (local-only amounts that older server rows never populated).
int _intOrExisting(
  Map<String, Object?> row,
  String key,
  int? existing, [
  int fallback = 0,
]) {
  if (!row.containsKey(key) || row[key] == null) return existing ?? fallback;
  final parsed = _intOrNull(row[key]);
  if (parsed == null) return existing ?? fallback;
  if (parsed == 0 && existing != null && existing != 0) return existing;
  return parsed;
}

int? _nullableIntOrExisting(
  Map<String, Object?> row,
  String key,
  int? existing,
) {
  if (!row.containsKey(key) || row[key] == null) return existing;
  final parsed = _intOrNull(row[key]);
  if (parsed == null) return existing;
  if (parsed == 0 && existing != null && existing != 0) return existing;
  return parsed;
}

/// Keeps a local-owned flag when the server column is absent/null/zero-like
/// (older server rows expose the column default `false` instead of the local
/// presentation value).
bool _boolOrExisting(
  Map<String, Object?> row,
  String key,
  bool? existing,
) {
  if (!row.containsKey(key) || row[key] == null) return existing ?? false;
  final incoming = row[key] == true;
  if (!incoming && existing == true) return true;
  return incoming;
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
                  t.invoiceNumber.equals(invoiceNumber) |
                  t.id.equals(serverId)))
            .get();
        final existing = matches
                .where((m) => m.clientTxUuid == clientTx)
                .firstOrNull ??
            matches.where((m) => m.id == serverId).firstOrNull ??
            matches.firstOrNull;
        final targetId = existing?.id ?? serverId;
        // Record the server id -> preserved local id link before any skip so
        // pulled invoice items/returns can relink to the local invoice even
        // when the server row did not change in this pull.
        await _recordIdMap(
          db,
          entityType: _invoiceEntity,
          serverId: serverId,
          localId: targetId,
        );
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
                existing?.clientCreatedAt ??
                _dateTime(row['server_created_at']) ??
                DateTime.utc(1970);
        LocalSalesInvoicesCompanion values(String id) =>
            LocalSalesInvoicesCompanion(
              id: Value(id),
              clientTxUuid: Value(clientTx),
              invoiceNumber: Value(invoiceNumber),
              branchId: Value(row['branch_id'] as String),
              customerId: Value(
                _textOrExisting(row, 'customer_id', existing?.customerId),
              ),
              employeeId: Value(
                _textOrExisting(row, 'employee_id', existing?.employeeId),
              ),
              saleType: Value(
                _textOrExisting(row, 'sale_type', existing?.saleType) ??
                    'standard',
              ),
              status: Value(
                _textOrExisting(row, 'status', existing?.status) ?? 'posted',
              ),
              subtotalPiasters: Value(
                _int(row['subtotal_piasters'], existing?.subtotalPiasters ?? 0),
              ),
              discountPiasters: Value(
                _int(row['discount_piasters'], existing?.discountPiasters ?? 0),
              ),
              taxPiasters: Value(
                _int(row['tax_piasters'], existing?.taxPiasters ?? 0),
              ),
              totalPiasters: Value(
                _int(row['total_piasters'], existing?.totalPiasters ?? 0),
              ),
              paidPiasters: Value(
                _int(row['paid_piasters'], existing?.paidPiasters ?? 0),
              ),
              remainingPiasters: Value(
                _int(row['remaining_piasters'], existing?.remainingPiasters ?? 0),
              ),
              convertedFromQuotationId: Value(
                _textOrExisting(
                  row,
                  'converted_from_quotation_id',
                  existing?.convertedFromQuotationId,
                ),
              ),
              reversalOf: Value(
                _textOrExisting(row, 'reversal_of', existing?.reversalOf),
              ),
              syncStatus: const Value('synced'),
              syncSeq: Value(incomingSeq),
              clientCreatedAt: Value(createdAt),
              serverCreatedAt: Value(
                _dateTime(row['server_created_at']) ??
                    existing?.serverCreatedAt,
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
      // Invoice lines are what returns, cancellations and reprints work from;
      // without them a pulled invoice is an empty header.
      'sales_invoice_items': (row) async {
        final serverId = row['id'] as String;
        final incoming = _seqOf(row);
        final rawInvoiceId = row['invoice_id'] as String;
        // The invoice row may live under its preserved local id; relink the
        // item to that invoice instead of the server-generated id.
        final invoiceId =
            await _mappedLocalId(db, _invoiceEntity, rawInvoiceId) ??
                rawInvoiceId;
        LocalSalesInvoiceItem? existing = await (db
                .select(db.localSalesInvoiceItems)
              ..where((t) => t.id.equals(serverId)))
            .getSingleOrNull();
        if (existing == null) {
          final mappedItemId =
              await _mappedLocalId(db, _invoiceItemEntity, serverId);
          if (mappedItemId != null && mappedItemId != serverId) {
            existing = await (db.select(db.localSalesInvoiceItems)
                  ..where((t) => t.id.equals(mappedItemId)))
                .getSingleOrNull();
          }
        }
        // Server may generate item IDs different from local offline IDs.
        // Reconcile to the local row so returns (which reference local IDs)
        // remain valid after sync.
        var targetId = existing?.id;
        if (targetId == null) {
          final productId = row['product_id'] as String;
          final qty = _thousandths(row['quantity']);
          final unit = _int(row['unit_price_piasters']);
          final lineTotal = _int(row['line_total_piasters']);
          final candidates = await (db.select(db.localSalesInvoiceItems)
                ..where((t) =>
                    t.invoiceId.equals(invoiceId) &
                    t.productId.equals(productId) &
                    t.qtyThousandths.equals(qty) &
                    t.unitPricePiasters.equals(unit) &
                    t.lineTotalPiasters.equals(lineTotal)))
              .get();
          // Prefer a local-origin row (syncSeq 0) that isn't this server row.
          final localMatch = candidates
              .where((c) => c.id != serverId && c.syncSeq == 0)
              .toList();
          if (localMatch.length == 1) {
            targetId = localMatch.single.id;
          }
        }
        targetId ??= serverId;
        await _recordIdMap(
          db,
          entityType: _invoiceItemEntity,
          serverId: serverId,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final productId =
            _textOrExisting(row, 'product_id', existing?.productId) ??
                row['product_id'] as String;
        await db.into(db.localSalesInvoiceItems).insertOnConflictUpdate(
              LocalSalesInvoiceItemsCompanion(
                id: Value(targetId),
                invoiceId: Value(invoiceId),
                productId: Value(productId),
                parentSetProductId: Value(
                  _textOrExisting(
                    row,
                    'parent_set_product_id',
                    existing?.parentSetProductId,
                  ),
                ),
                sourceBranchId: Value(
                  _textOrExisting(
                    row,
                    'source_branch_id',
                    existing?.sourceBranchId,
                  ),
                ),
                qtyThousandths: Value(
                  _thousandthsOr(
                    row,
                    'quantity',
                    existing?.qtyThousandths ?? 0,
                  ),
                ),
                deliveredQtyThousandths: Value(
                  _thousandthsOr(
                    row,
                    'delivered_qty',
                    existing?.deliveredQtyThousandths ?? 0,
                  ),
                ),
                cancelledQtyThousandths: Value(
                  _thousandthsOr(
                    row,
                    'cancelled_qty',
                    existing?.cancelledQtyThousandths ?? 0,
                  ),
                ),
                returnedQtyThousandths: Value(
                  _thousandthsOr(
                    row,
                    'returned_qty',
                    existing?.returnedQtyThousandths ?? 0,
                  ),
                ),
                unitPricePiasters: Value(
                  _int(
                    row['unit_price_piasters'],
                    existing?.unitPricePiasters ?? 0,
                  ),
                ),
                discountPiasters: Value(
                  _int(row['discount_piasters'], existing?.discountPiasters ?? 0),
                ),
                lineTotalPiasters: Value(
                  _int(
                    row['line_total_piasters'],
                    existing?.lineTotalPiasters ?? 0,
                  ),
                ),
                warrantyMonths: Value(
                  _int(row['warranty_months'], existing?.warrantyMonths ?? 0),
                ),
                warrantyStartDate: Value(
                  _dateTime(row['warranty_start_date']) ??
                      existing?.warrantyStartDate,
                ),
                warrantyEndDate: Value(
                  _dateTime(row['warranty_end_date']) ??
                      existing?.warrantyEndDate,
                ),
                updatedAt: Value(
                  _dateTime(row['updated_at']) ?? existing?.updatedAt,
                ),
                syncSeq: Value(incoming),
              ),
            );
        final cost = _intOrNull(row['cost_piasters_at_sale']);
        if (cost != null) {
          await db.into(db.localSalesInvoiceItemCosts).insertOnConflictUpdate(
                LocalSalesInvoiceItemCostsCompanion(
                  invoiceItemId: Value(targetId),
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
        final rawInvoiceId = _textOrExisting(
          row,
          'invoice_id',
          existing?.invoiceId,
        );
        final invoiceId = rawInvoiceId == null
            ? null
            : (await _mappedLocalId(db, _invoiceEntity, rawInvoiceId) ??
                rawInvoiceId);
        await db.into(db.localSalesPayments).insertOnConflictUpdate(
              LocalSalesPaymentsCompanion(
                id: Value(id),
                clientTxUuid: Value(
                  _textOrExisting(
                    row,
                    'client_tx_uuid',
                    existing?.clientTxUuid,
                  ),
                ),
                receiptNumber: Value(
                  _textOrExisting(
                    row,
                    'receipt_number',
                    existing?.receiptNumber,
                  ),
                ),
                invoiceId: Value(invoiceId),
                customerId: Value(
                  _textOrExisting(row, 'customer_id', existing?.customerId),
                ),
                branchId: Value(
                  _textOrExisting(row, 'branch_id', existing?.branchId),
                ),
                shiftId: Value(
                  _textOrExisting(row, 'shift_id', existing?.shiftId),
                ),
                employeeId: Value(
                  _textOrExisting(row, 'employee_id', existing?.employeeId),
                ),
                paymentMethod: Value(
                  _textOrExisting(
                    row,
                    'payment_method',
                    existing?.paymentMethod,
                  ),
                ),
                amountPiasters: Value(
                  _int(row['amount_piasters'], existing?.amountPiasters ?? 0),
                ),
                direction: Value(
                  _textOrExisting(row, 'direction', existing?.direction) ??
                      'inflow',
                ),
                isDeposit: Value(
                  _boolOrExisting(row, 'is_deposit', existing?.isDeposit),
                ),
                status: Value(
                  _textOrExisting(row, 'status', existing?.status) ?? 'posted',
                ),
                reversalOf: Value(
                  _textOrExisting(row, 'reversal_of', existing?.reversalOf),
                ),
                clientCreatedAt: Value(
                  _dateTime(row['client_created_at']) ??
                      existing?.clientCreatedAt ??
                      at,
                ),
                serverCreatedAt: Value(
                  _dateTime(row['server_created_at']) ??
                      at ??
                      existing?.serverCreatedAt,
                ),
                syncSeq: Value(incoming),
              ),
            );
      },
      'payment_allocations': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawPaymentId = row['payment_id'] as String;
        final paymentId =
            await _mappedLocalId(db, 'sales_payments', rawPaymentId) ??
                rawPaymentId;
        final rawInvoiceId = row['invoice_id'] as String?;
        final invoiceId = rawInvoiceId == null
            ? null
            : (await _mappedLocalId(db, _invoiceEntity, rawInvoiceId) ??
                rawInvoiceId);
        var existing = await (db.select(db.localPaymentAllocations)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && invoiceId != null) {
          existing = await (db.select(db.localPaymentAllocations)
                ..where(
                  (t) =>
                      t.paymentId.equals(paymentId) &
                      t.invoiceId.equals(invoiceId),
                ))
              .getSingleOrNull();
        }
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final targetId = existing?.id ?? id;
        await db.into(db.localPaymentAllocations).insertOnConflictUpdate(
              LocalPaymentAllocationsCompanion(
                id: Value(targetId),
                paymentId: Value(paymentId),
                invoiceId: Value(invoiceId ?? existing?.invoiceId),
                installmentId: Value(
                  _textOrExisting(
                    row,
                    'installment_id',
                    existing?.installmentId,
                  ),
                ),
                openingBalanceId: Value(
                  _textOrExisting(
                    row,
                    'opening_balance_id',
                    existing?.openingBalanceId,
                  ),
                ),
                amountPiasters: Value(
                  _int(row['amount_piasters'], existing?.amountPiasters ?? 0),
                ),
                createdAt: Value(
                  _dateTime(row['created_at']) ?? existing?.createdAt,
                ),
                syncSeq: Value(incoming),
              ),
            );
      },
      'sales_returns': (row) async {
        final serverId = row['id'] as String;
        final incoming = _seqOf(row);
        final clientTx = row['client_tx_uuid'] as String?;
        final returnNumber = row['return_number'] as String?;
        // The server allocates its own return id, so an offline return pushed
        // from this PC comes back under another id. Reconcile on the natural
        // keys (client_tx_uuid, return_number) then id/map, and remember the
        // server -> local link for return items.
        LocalSalesReturn? existing;
        if (clientTx != null && clientTx.isNotEmpty) {
          existing = await (db.select(db.localSalesReturns)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null &&
            returnNumber != null &&
            returnNumber.isNotEmpty) {
          existing = await (db.select(db.localSalesReturns)
                ..where((t) => t.returnNumber.equals(returnNumber)))
              .getSingleOrNull();
        }
        existing ??= await (db.select(db.localSalesReturns)
              ..where((t) => t.id.equals(serverId)))
            .getSingleOrNull();
        if (existing == null) {
          final mappedReturnId =
              await _mappedLocalId(db, _returnEntity, serverId);
          if (mappedReturnId != null && mappedReturnId != serverId) {
            existing = await (db.select(db.localSalesReturns)
                  ..where((t) => t.id.equals(mappedReturnId)))
                .getSingleOrNull();
          }
        }
        final targetId = existing?.id ?? serverId;
        await _recordIdMap(
          db,
          entityType: _returnEntity,
          serverId: serverId,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final rawOriginalInvoiceId = _textOrExisting(
          row,
          'original_invoice_id',
          existing?.originalInvoiceId,
        );
        final originalInvoiceId = rawOriginalInvoiceId == null
            ? null
            : (await _mappedLocalId(
                      db,
                      _invoiceEntity,
                      rawOriginalInvoiceId,
                    ) ??
                    existing?.originalInvoiceId ??
                    rawOriginalInvoiceId);
        await db.into(db.localSalesReturns).insertOnConflictUpdate(
              LocalSalesReturnsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                  _textOrExisting(
                    row,
                    'client_tx_uuid',
                    existing?.clientTxUuid,
                  ),
                ),
                returnNumber: Value(
                  _textOrExisting(
                    row,
                    'return_number',
                    existing?.returnNumber,
                  ),
                ),
                originalInvoiceId: Value(originalInvoiceId),
                receivingBranchId: Value(
                  _textOrExisting(
                    row,
                    'receiving_branch_id',
                    existing?.receivingBranchId,
                  ),
                ),
                shiftId: Value(
                  _textOrExisting(row, 'shift_id', existing?.shiftId),
                ),
                employeeId: Value(
                  _textOrExisting(row, 'employee_id', existing?.employeeId),
                ),
                reason: Value(
                  _textOrExisting(row, 'reason', existing?.reason),
                ),
                status: Value(
                  _textOrExisting(row, 'status', existing?.status) ?? 'posted',
                ),
                returnedSetMode: Value(
                  _textOrExisting(
                    row,
                    'returned_set_mode',
                    existing?.returnedSetMode,
                  ),
                ),
                keptCommissionBearer: Value(
                  _textOrExisting(
                    row,
                    'kept_commission_bearer',
                    existing?.keptCommissionBearer,
                  ),
                ),
                keptCommissionReason: Value(
                  _textOrExisting(
                    row,
                    'kept_commission_reason',
                    existing?.keptCommissionReason,
                  ),
                ),
                refundPaymentMethod: Value(
                  _textOrExisting(
                        row,
                        'refund_payment_method',
                        existing?.refundPaymentMethod,
                      ) ??
                      'cash',
                ),
                totalReturnPiasters: Value(
                  _int(
                    row['total_return_piasters'],
                    existing?.totalReturnPiasters ?? 0,
                  ),
                ),
                deliveryRefundedPiasters: Value(
                  _intOrExisting(
                    row,
                    'delivery_refunded_piasters',
                    existing?.deliveryRefundedPiasters,
                  ),
                ),
                commissionKeptPiasters: Value(
                  _intOrExisting(
                    row,
                    'commission_kept_piasters',
                    existing?.commissionKeptPiasters,
                  ),
                ),
                commissionReversedPiasters: Value(
                  _intOrExisting(
                    row,
                    'commission_reversed_piasters',
                    existing?.commissionReversedPiasters,
                  ),
                ),
                debtReducedPiasters: Value(
                  _intOrExisting(
                    row,
                    'debt_reduced_piasters',
                    existing?.debtReducedPiasters,
                  ),
                ),
                cashRefundPiasters: Value(
                  _intOrExisting(
                    row,
                    'cash_refund_piasters',
                    existing?.cashRefundPiasters,
                  ),
                ),
                clientCreatedAt: Value(
                  _dateTime(row['client_created_at']) ??
                      existing?.clientCreatedAt ??
                      _dateTime(row['created_at']),
                ),
                serverCreatedAt: Value(
                  _dateTime(row['server_created_at']) ??
                      existing?.serverCreatedAt,
                ),
                syncSeq: Value(incoming),
              ),
            );
      },
      'sales_return_items': (row) async {
        final serverId = row['id'] as String;
        final incoming = _seqOf(row);
        final rawReturnId = row['return_id'] as String;
        final returnId =
            await _mappedLocalId(db, _returnEntity, rawReturnId) ??
                rawReturnId;
        LocalSalesReturnItem? existing = await (db
                .select(db.localSalesReturnItems)
              ..where((t) => t.id.equals(serverId)))
            .getSingleOrNull();
        if (existing == null) {
          final mappedItemId =
              await _mappedLocalId(db, _returnItemEntity, serverId);
          if (mappedItemId != null && mappedItemId != serverId) {
            existing = await (db.select(db.localSalesReturnItems)
                  ..where((t) => t.id.equals(mappedItemId)))
                .getSingleOrNull();
          }
        }
        final rawOriginalItemId = _textOrExisting(
          row,
          'original_item_id',
          existing?.originalItemId,
        );
        final originalItemId = rawOriginalItemId == null
            ? existing?.originalItemId
            : (await _mappedLocalId(
                      db,
                      _invoiceItemEntity,
                      rawOriginalItemId,
                    ) ??
                    existing?.originalItemId ??
                    rawOriginalItemId);
        final productId = _textOrExisting(
          row,
          'product_id',
          existing?.productId,
        );
        final quantityThousandths = _thousandthsOr(
          row,
          'quantity',
          existing?.quantityThousandths ?? 0,
        );
        // Reconcile a server-generated return-item row to the offline row it
        // represents, like invoice items, so return quantities/prices do not
        // duplicate after the return is pushed and pulled back.
        var targetId = existing?.id;
        if (targetId == null) {
          final candidates =
              await (db.select(db.localSalesReturnItems)
                    ..where((t) {
                      var condition =
                          t.returnId.equals(returnId) &
                              t.quantityThousandths.equals(
                                quantityThousandths,
                              );
                      if (productId != null) {
                        condition = condition & t.productId.equals(productId);
                      }
                      return condition;
                    }))
                  .get();
          final localRows = candidates
              .where((c) => c.id != serverId && c.syncSeq == 0)
              .toList();
          final withOriginal = originalItemId == null
              ? localRows
              : localRows
                  .where((c) => c.originalItemId == originalItemId)
                  .toList();
          if (withOriginal.length == 1) {
            targetId = withOriginal.single.id;
          } else if (originalItemId != null &&
              withOriginal.isEmpty &&
              localRows.length == 1) {
            targetId = localRows.single.id;
          }
        }
        targetId ??= serverId;
        await _recordIdMap(
          db,
          entityType: _returnItemEntity,
          serverId: serverId,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final unitRefund = _int(
          row['unit_refund_piasters'],
          existing?.unitRefundPiasters ?? 0,
        );
        final existingNet = existing?.netUnitRefundPiasters;
        final netFallback =
            (existingNet != null && existingNet != 0) ? existingNet : unitRefund;
        final netUnitRefund = _intOrExisting(
          row,
          'net_unit_refund_piasters',
          netFallback,
        );
        await db.into(db.localSalesReturnItems).insertOnConflictUpdate(
              LocalSalesReturnItemsCompanion(
                id: Value(targetId),
                returnId: Value(returnId),
                originalItemId: Value(originalItemId),
                productId: Value(productId),
                deliveryItemId: Value(
                  _textOrExisting(
                    row,
                    'delivery_item_id',
                    existing?.deliveryItemId,
                  ),
                ),
                quantityThousandths: Value(quantityThousandths),
                unitRefundPiasters: Value(unitRefund),
                netUnitRefundPiasters: Value(netUnitRefund),
                componentProductId: Value(
                  _textOrExisting(
                    row,
                    'component_product_id',
                    existing?.componentProductId,
                  ),
                ),
                allocatedSharePiasters: Value(
                  _nullableIntOrExisting(
                    row,
                    'allocated_share_piasters',
                    existing?.allocatedSharePiasters,
                  ),
                ),
                updatedAt: Value(
                  _dateTime(row['updated_at']) ?? existing?.updatedAt,
                ),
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
      'cashbox_shifts': (row) async {
        final id = _textOrExisting(row, 'id', row['id'] as String?) ?? '';
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localCashboxShifts)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localCashboxShifts).insertOnConflictUpdate(
              LocalCashboxShiftsCompanion(
                id: Value(id),
                clientTxUuid: Value(_textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                branchId: Value(_textOrExisting(row, 'branch_id', existing?.branchId)),
                openedBy: Value(_textOrExisting(row, 'opened_by', existing?.openedBy)),
                closedBy: Value(_textOrExisting(row, 'closed_by', existing?.closedBy)),
                status: Value(_textOrExisting(row, 'status', existing?.status) ?? 'open'),
                mergedIntoShiftId: Value(_textOrExisting(row, 'merged_into_shift_id', existing?.mergedIntoShiftId)),
                openingCashPiasters: Value(_intOrExisting(row, 'opening_cash_piasters', existing?.openingCashPiasters ?? 0)),
                ownerCashoutTotalPiasters:
                    Value(_intOrExisting(row, 'owner_cashout_total_piasters', existing?.ownerCashoutTotalPiasters ?? 0)),
                expectedCashPiasters: Value(_intOrNull(row['expected_cash_piasters'])),
                countedCashPiasters: Value(_intOrNull(row['counted_cash_piasters'])),
                differencePiasters: Value(_intOrNull(row['difference_piasters'])),
                electronicTotalsJson: Value(_jsonTextOrExisting(
                  row,
                  'electronic_totals_json',
                  existing?.electronicTotalsJson,
                )),
                unsyncedPcsAcknowledged: Value(row['unsynced_pcs_acknowledged'] == true),
                goodsSalesCollectedPiasters:
                    Value(_intOrExisting(row, 'goods_sales_collected_piasters', existing?.goodsSalesCollectedPiasters ?? 0)),
                servicesCollectedPiasters:
                    Value(_intOrExisting(row, 'services_collected_piasters', existing?.servicesCollectedPiasters ?? 0)),
                openedAt: Value(_dateTimeOrExisting(row, 'opened_at', existing?.openedAt)),
                closedAt: Value(_dateTimeOrExisting(row, 'closed_at', existing?.closedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'cashbox_movements': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final clientTx = row['client_tx_uuid'] as String?;
        final direction = row['direction'] as String? ?? 'in';
        final paymentMethod = row['payment_method'] as String?;
        final amount = _int(row['amount_piasters']);
        var existing = await (db.select(db.localCashboxMovements)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          final candidates = await (db.select(db.localCashboxMovements)
                ..where(
                  (t) =>
                      t.clientTxUuid.equals(clientTx) &
                      t.direction.equals(direction) &
                      t.amountPiasters.equals(amount),
                ))
              .get();
          if (candidates.length == 1) {
            existing = candidates.single;
          } else if (candidates.length > 1 && paymentMethod != null) {
            existing = candidates
                .where((c) => c.paymentMethod == paymentMethod)
                .firstOrNull;
          }
        }
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final targetId = existing?.id ?? id;
        final rawShiftId = row['shift_id'] as String?;
        final shiftId = rawShiftId == null
            ? existing?.shiftId
            : (await _mappedLocalId(db, 'cashbox_shifts', rawShiftId) ??
                rawShiftId);
        final rawSourceId = row['source_id'] as String?;
        final sourceId = rawSourceId == null
            ? existing?.sourceId
            : (await _resolveServerIdToLocal(db, rawSourceId) ?? rawSourceId);
        await db.into(db.localCashboxMovements).insertOnConflictUpdate(
              LocalCashboxMovementsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(clientTx ?? existing?.clientTxUuid),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(shiftId),
                originalLocalShiftId: Value(
                  _textOrExisting(
                    row,
                    'original_local_shift_id',
                    existing?.originalLocalShiftId,
                  ),
                ),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                paymentMethod: Value(paymentMethod ?? existing?.paymentMethod),
                direction: Value(direction),
                amountPiasters: Value(amount),
                sourceType: Value(
                    _textOrExisting(row, 'source_type', existing?.sourceType)),
                sourceId: Value(sourceId),
                createdAt: Value(
                    _dateTime(row['created_at']) ?? existing?.createdAt),
                syncSeq: Value(incoming),
              ),
            );
      },
      'purchases': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final purchaseNumber = row['purchase_number'] as String?;
        var existing = await (db.select(db.localPurchases)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localPurchases)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && purchaseNumber != null) {
          existing = await (db.select(db.localPurchases)
                ..where((t) => t.purchaseNumber.equals(purchaseNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        // Record the server id -> preserved local id link before any skip so
        // children (purchase items, returns, allocations) can relink.
        await _recordIdMap(
          db,
          entityType: _purchaseEntity,
          serverId: id,
          localId: targetId,
        );
        final incoming = _seqOf(row);
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localPurchases).insertOnConflictUpdate(
              LocalPurchasesCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                purchaseNumber: Value(
                    _textOrExisting(row, 'purchase_number', existing?.purchaseNumber)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                supplierId: Value(
                    _textOrExisting(row, 'supplier_id', existing?.supplierId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                status: Value(_textOrExisting(row, 'status', existing?.status) ?? 'received'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(
                    _textOrExisting(row, 'reversal_reason', existing?.reversalReason)),
                paymentSource: Value(
                    _textOrExisting(row, 'payment_source', existing?.paymentSource) ??
                        'cashbox'),
                paymentMethod: Value(
                    _textOrExisting(row, 'payment_method', existing?.paymentMethod)),
                subtotalPiasters: Value(
                    _int(row['subtotal_piasters'], existing?.subtotalPiasters ?? 0)),
                discountPiasters: Value(
                    _int(row['discount_piasters'], existing?.discountPiasters ?? 0)),
                taxPiasters: Value(
                    _int(row['tax_piasters'], existing?.taxPiasters ?? 0)),
                totalPiasters: Value(
                    _int(row['total_piasters'], existing?.totalPiasters ?? 0)),
                paidPiasters: Value(
                    _int(row['paid_piasters'], existing?.paidPiasters ?? 0)),
                receivedAt: Value(
                    _dateTimeOrExisting(row, 'received_at', existing?.receivedAt)),
                clientCreatedAt: Value(
                    _dateTimeOrExisting(row, 'client_created_at', existing?.clientCreatedAt)),
                serverCreatedAt: Value(
                    _dateTimeOrExisting(row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'purchase_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawPurchaseId = row['purchase_id'] as String;
        final purchaseId =
            await _mappedLocalId(db, _purchaseEntity, rawPurchaseId) ??
                rawPurchaseId;
        final productId = row['product_id'] as String?;
        final qty = _thousandths(row['quantity']);
        final unit = _int(row['unit_cost_piasters']);
        final lineTotal = _int(row['line_total_piasters']);
        LocalPurchaseItem? existing = await (db.select(db.localPurchaseItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null) {
          final mappedItemId = await _mappedLocalId(db, _purchaseItemEntity, id);
          if (mappedItemId != null && mappedItemId != id) {
            existing = await (db.select(db.localPurchaseItems)
                  ..where((t) => t.id.equals(mappedItemId)))
                .getSingleOrNull();
          }
        }
        var targetId = existing?.id;
        if (targetId == null) {
          final candidates = await (db.select(db.localPurchaseItems)
                ..where((t) => t.purchaseId.equals(purchaseId)))
              .get();
          final localMatch = candidates
              .where((c) =>
                  c.id != id &&
                  c.quantityThousandths == qty &&
                  c.unitCostPiasters == unit &&
                  c.lineTotalPiasters == lineTotal &&
                  (productId == null || c.productId == productId))
              .toList();
          if (localMatch.length == 1) targetId = localMatch.single.id;
        }
        targetId ??= id;
        await _recordIdMap(
          db,
          entityType: _purchaseItemEntity,
          serverId: id,
          localId: targetId,
        );
        if (targetId != id) {
          existing = await (db.select(db.localPurchaseItems)
                ..where((t) => t.id.equals(targetId!)))
              .getSingleOrNull();
        }
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final productIdValue =
            _textOrExisting(row, 'product_id', existing?.productId) ??
                (row['product_id'] as String?);
        await db.into(db.localPurchaseItems).insertOnConflictUpdate(
              LocalPurchaseItemsCompanion(
                id: Value(targetId),
                purchaseId: Value(purchaseId),
                productId: Value(productIdValue),
                quantityThousandths: Value(
                    _thousandthsOr(row, 'quantity', existing?.quantityThousandths ?? 0)),
                returnedQtyThousandths: Value(
                    _thousandthsOr(row, 'returned_qty', existing?.returnedQtyThousandths ?? 0)),
                unitCostPiasters: Value(
                    _int(row['unit_cost_piasters'], existing?.unitCostPiasters ?? 0)),
                netUnitCostPiasters: Value(
                    _int(row['net_unit_cost_piasters'], existing?.netUnitCostPiasters ?? 0)),
                lineTotalPiasters: Value(
                    _int(row['line_total_piasters'], existing?.lineTotalPiasters ?? 0)),
                updatedAt: Value(
                    _dateTimeOrExisting(row, 'updated_at', existing?.updatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'purchase_returns': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final returnNumber = row['return_number'] as String?;
        var existing = await (db.select(db.localPurchaseReturns)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localPurchaseReturns)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && returnNumber != null) {
          existing = await (db.select(db.localPurchaseReturns)
                ..where((t) => t.returnNumber.equals(returnNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        // Record the server id -> preserved local id link before any skip so
        // children (return items, allocations) can relink.
        await _recordIdMap(
          db,
          entityType: _purchaseReturnEntity,
          serverId: id,
          localId: targetId,
        );
        final incoming = _seqOf(row);
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localPurchaseReturns).insertOnConflictUpdate(
              LocalPurchaseReturnsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                returnNumber: Value(
                    _textOrExisting(row, 'return_number', existing?.returnNumber)),
                originalPurchaseId: Value(
                    _textOrExisting(row, 'original_purchase_id', existing?.originalPurchaseId)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                supplierId: Value(
                    _textOrExisting(row, 'supplier_id', existing?.supplierId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                paymentMethod: Value(
                    _textOrExisting(row, 'payment_method', existing?.paymentMethod)),
                reason: Value(_textOrExisting(row, 'reason', existing?.reason)),
                status: Value(_textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(
                    _textOrExisting(row, 'reversal_reason', existing?.reversalReason)),
                totalPiasters: Value(
                    _int(row['total_piasters'], existing?.totalPiasters ?? 0)),
                createdBy: Value(
                    _textOrExisting(row, 'created_by', existing?.createdBy)),
                serverCreatedAt: Value(
                    _dateTimeOrExisting(row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'purchase_return_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawReturnId = row['return_id'] as String;
        final rawOriginalItemId = row['original_purchase_item_id'] as String?;
        final returnId =
            (await _mappedLocalId(db, _purchaseReturnEntity, rawReturnId)) ??
                rawReturnId;
        String? originalItemId = rawOriginalItemId;
        if (rawOriginalItemId != null && rawOriginalItemId.isNotEmpty) {
          originalItemId = (await _mappedLocalId(db, _purchaseItemEntity, rawOriginalItemId)) ??
              rawOriginalItemId;
        }
        final productId = _textOrExisting(row, 'product_id', null);
        final qty = _thousandths(row['quantity']);
        final unit = _int(row['unit_cost_piasters']);
        final lineTotal = _int(row['line_total_piasters']);
        LocalPurchaseReturnItem? existing = await (db.select(db.localPurchaseReturnItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null) {
          final mappedItemId =
              await _mappedLocalId(db, _purchaseReturnItemEntity, id);
          if (mappedItemId != null && mappedItemId != id) {
            existing = await (db.select(db.localPurchaseReturnItems)
                  ..where((t) => t.id.equals(mappedItemId)))
                .getSingleOrNull();
          }
        }
        var targetId = existing?.id;
        if (targetId == null) {
          final candidates = await (db.select(db.localPurchaseReturnItems)
                ..where((t) => t.returnId.equals(returnId)))
              .get();
          final localMatch = candidates
              .where((c) =>
                  c.id != id &&
                  c.quantityThousandths == qty &&
                  c.unitCostPiasters == unit &&
                  c.lineTotalPiasters == lineTotal &&
                  (productId == null || c.productId == productId))
              .toList();
          if (localMatch.length == 1) targetId = localMatch.single.id;
        }
        targetId ??= id;
        await _recordIdMap(
          db,
          entityType: _purchaseReturnItemEntity,
          serverId: id,
          localId: targetId,
        );
        if (targetId != id) {
          existing = await (db.select(db.localPurchaseReturnItems)
                ..where((t) => t.id.equals(targetId!)))
              .getSingleOrNull();
        }
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localPurchaseReturnItems).insertOnConflictUpdate(
              LocalPurchaseReturnItemsCompanion(
                id: Value(targetId),
                returnId: Value(returnId),
                originalPurchaseItemId: Value(originalItemId),
                productId: Value(productId),
                quantityThousandths: Value(
                    _thousandthsOr(row, 'quantity', existing?.quantityThousandths ?? 0)),
                unitCostPiasters: Value(
                    _int(row['unit_cost_piasters'], existing?.unitCostPiasters ?? 0)),
                lineTotalPiasters: Value(
                    _int(row['line_total_piasters'], existing?.lineTotalPiasters ?? 0)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'supplier_payments': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final paymentNumber = row['payment_number'] as String?;
        var existing = await (db.select(db.localSupplierPayments)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localSupplierPayments)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && paymentNumber != null) {
          existing = await (db.select(db.localSupplierPayments)
                ..where((t) => t.paymentNumber.equals(paymentNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        // Record the server id -> preserved local id link before any skip so
        // children can relink.
        await _recordIdMap(
          db,
          entityType: _supplierPaymentEntity,
          serverId: id,
          localId: targetId,
        );
        final incoming = _seqOf(row);
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSupplierPayments).insertOnConflictUpdate(
              LocalSupplierPaymentsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                paymentNumber: Value(
                    _textOrExisting(row, 'payment_number', existing?.paymentNumber)),
                supplierId: Value(
                    _textOrExisting(row, 'supplier_id', existing?.supplierId)),
                purchaseId: Value(
                    _textOrExisting(row, 'purchase_id', existing?.purchaseId)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                paymentSource: Value(_textOrExisting(row, 'payment_source', existing?.paymentSource) ?? 'cashbox'),
                paymentMethod: Value(
                    _textOrExisting(row, 'payment_method', existing?.paymentMethod)),
                amountPiasters: Value(
                    _int(row['amount_piasters'], existing?.amountPiasters ?? 0)),
                status: Value(_textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(
                    _textOrExisting(row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                clientCreatedAt: Value(
                    _dateTimeOrExisting(row, 'client_created_at', existing?.clientCreatedAt)),
                serverCreatedAt: Value(
                    _dateTimeOrExisting(row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'supplier_payment_allocations': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawPaymentId = row['payment_id'] as String;
        final paymentId =
            await _mappedLocalId(db, _supplierPaymentEntity, rawPaymentId) ??
                rawPaymentId;
        final rawPurchaseId = row['purchase_id'] as String;
        final purchaseId =
            await _mappedLocalId(db, _purchaseEntity, rawPurchaseId) ??
                rawPurchaseId;
        var existing = await (db.select(db.localSupplierPaymentAllocations)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        existing ??= await (db.select(db.localSupplierPaymentAllocations)
              ..where(
                (t) =>
                    t.paymentId.equals(paymentId) &
                    t.purchaseId.equals(purchaseId),
              ))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: _supplierPaymentAllocationEntity,
          serverId: id,
          localId: targetId,
        );
        await db.into(db.localSupplierPaymentAllocations).insertOnConflictUpdate(
              LocalSupplierPaymentAllocationsCompanion(
                id: Value(targetId),
                paymentId: Value(paymentId),
                purchaseId: Value(purchaseId),
                amountPiasters: Value(_int(row['amount_piasters'])),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'journal_entries': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final referenceType = row['reference_type'] as String?;
        final rawReferenceId = row['reference_id'] as String?;
        String? resolvedReferenceId;
        if (rawReferenceId != null && rawReferenceId.isNotEmpty) {
          resolvedReferenceId = await _resolveServerIdToLocal(db, rawReferenceId) ??
              rawReferenceId;
        }
        final existing = await (db.select(db.localJournalEntries)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null &&
            referenceType != null &&
            referenceType.isNotEmpty &&
            resolvedReferenceId != null) {
          final byRef = await (db.select(db.localJournalEntries)
                ..where((t) =>
                    t.referenceType.equals(referenceType) &
                    t.referenceId.equals(resolvedReferenceId!)))
              .getSingleOrNull();
          if (byRef != null) {
            await _recordIdMap(
              db,
              entityType: _journalEntryEntity,
              serverId: id,
              localId: byRef.id,
            );
            if (_unchanged(incoming, byRef.syncSeq)) return;
            await (db.update(db.localJournalEntries)
                  ..where((t) => t.id.equals(byRef.id)))
                .write(LocalJournalEntriesCompanion(
                  id: Value(byRef.id),
                  entryNumber: Value(
                      _textOrExisting(row, 'entry_number', byRef.entryNumber)),
                  branchId: Value(
                      _textOrExisting(row, 'branch_id', byRef.branchId)),
                  businessDate: Value(_dateTimeOrExisting(row, 'business_date', byRef.businessDate)),
                  postingDate:
                      Value(_dateTimeOrExisting(row, 'posting_date', byRef.postingDate)),
                  periodMonth: Value(
                      _textOrExisting(row, 'period_month', byRef.periodMonth)),
                  referenceType: Value(_textOrExisting(row, 'reference_type', byRef.referenceType) ??
                      referenceType),
                  referenceId: Value(resolvedReferenceId),
                  description: Value(
                      _textOrExisting(row, 'description', byRef.description)),
                  isLatePeriodAdjustment: Value(_boolOrExisting(
                      row, 'is_late_period_adjustment', byRef.isLatePeriodAdjustment)),
                  excludeFromPeriodReports: Value(_boolOrExisting(
                      row, 'exclude_from_period_reports', byRef.excludeFromPeriodReports)),
                  reversalOf: Value(
                      _textOrExisting(row, 'reversal_of', byRef.reversalOf)),
                  createdBy: Value(
                      _textOrExisting(row, 'created_by', byRef.createdBy)),
                  createdAt: Value(_dateTimeOrExisting(row, 'created_at', byRef.createdAt)),
                  syncSeq: Value(incoming),
                ));
            return;
          }
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: _journalEntryEntity,
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localJournalEntries).insertOnConflictUpdate(
              LocalJournalEntriesCompanion(
                id: Value(targetId),
                entryNumber: Value(
                    _textOrExisting(row, 'entry_number', existing?.entryNumber)),
                branchId: Value(_textOrExisting(row, 'branch_id', existing?.branchId)),
                businessDate: Value(
                    _dateTimeOrExisting(row, 'business_date', existing?.businessDate)),
                postingDate: Value(
                    _dateTimeOrExisting(row, 'posting_date', existing?.postingDate)),
                periodMonth: Value(
                    _textOrExisting(row, 'period_month', existing?.periodMonth)),
                referenceType: Value(_textOrExisting(row, 'reference_type', existing?.referenceType) ??
                    referenceType),
                referenceId: Value(resolvedReferenceId ?? (row['reference_id'] as String?)),
                description: Value(
                    _textOrExisting(row, 'description', existing?.description)),
                isLatePeriodAdjustment: Value(_boolOrExisting(
                    row, 'is_late_period_adjustment', existing?.isLatePeriodAdjustment)),
                excludeFromPeriodReports: Value(_boolOrExisting(
                    row, 'exclude_from_period_reports', existing?.excludeFromPeriodReports)),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                createdBy: Value(_textOrExisting(row, 'created_by', existing?.createdBy)),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'journal_lines': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawEntryId = row['entry_id'] as String;
        final entryId =
            (await _resolveServerIdToLocal(db, rawEntryId)) ?? rawEntryId;
        LocalJournalLine? existing = await (db.select(db.localJournalLines)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        var targetId = existing?.id;
        if (targetId == null) {
          final accountCode = row['account_code'] as String;
          final debit = _int(row['debit_piasters']);
          final credit = _int(row['credit_piasters']);
          final candidates = await (db.select(db.localJournalLines)
                ..where((t) => t.entryId.equals(entryId)))
              .get();
          final match = candidates
              .where((c) =>
                  c.id != id &&
                  c.accountCode == accountCode &&
                  c.debitPiasters == debit &&
                  c.creditPiasters == credit)
              .toList();
          if (match.length == 1) targetId = match.single.id;
        }
        targetId ??= id;
        await _recordIdMap(
          db,
          entityType: _journalLineEntity,
          serverId: id,
          localId: targetId,
        );
        if (targetId != id) {
          existing = await (db.select(db.localJournalLines)
                ..where((t) => t.id.equals(targetId!)))
              .getSingleOrNull();
        }
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localJournalLines).insertOnConflictUpdate(
              LocalJournalLinesCompanion(
                id: Value(targetId),
                entryId: Value(entryId),
                accountCode: Value(row['account_code'] as String),
                debitPiasters: Value(_int(row['debit_piasters'])),
                creditPiasters: Value(_int(row['credit_piasters'])),
                partyType: Value(
                    _textOrExisting(row, 'party_type', existing?.partyType)),
                partyId: Value(_textOrExisting(row, 'party_id', existing?.partyId)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'expenses': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localExpenses)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localExpenses)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: 'expense',
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localExpenses).insertOnConflictUpdate(
              LocalExpensesCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                categoryId: Value(
                    _textOrExisting(row, 'category_id', existing?.categoryId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                paymentMethod: Value(
                    _textOrExisting(
                        row, 'payment_method', existing?.paymentMethod) ??
                        'cash'),
                amountPiasters: Value(
                    _int(row['amount_piasters'], existing?.amountPiasters ?? 0)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                expenseDate: Value(_dateTimeOrExisting(
                    row, 'expense_date', existing?.expenseDate)),
                serverCreatedAt: Value(_dateTimeOrExisting(
                    row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'quotations': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final quoteNumber = row['quote_number'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localQuotations)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localQuotations)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && quoteNumber != null) {
          existing = await (db.select(db.localQuotations)
                ..where((t) => t.quoteNumber.equals(quoteNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: 'quotation',
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localQuotations).insertOnConflictUpdate(
              LocalQuotationsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                quoteNumber: Value(quoteNumber ?? existing?.quoteNumber),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                customerId: Value(
                    _textOrExisting(row, 'customer_id', existing?.customerId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'open'),
                validUntil: Value(
                    _dateTimeOrExisting(row, 'valid_until', existing?.validUntil)),
                validityDays: Value(
                    _int(row['validity_days'], existing?.validityDays ?? 14)),
                walkInName: Value(
                    _textOrExisting(row, 'walk_in_name', existing?.walkInName)),
                walkInPhone: Value(
                    _textOrExisting(row, 'walk_in_phone', existing?.walkInPhone)),
                isContractorPrice: Value(_boolOrExisting(
                    row, 'is_contractor_price', existing?.isContractorPrice)),
                discountPiasters: Value(_int(
                    row['discount_piasters'], existing?.discountPiasters ?? 0)),
                discountPercentBasisPoints: Value(_int(
                    row['discount_percent_basis_points'],
                    existing?.discountPercentBasisPoints ?? 0)),
                totalPiasters: Value(
                    _int(row['total_piasters'], existing?.totalPiasters ?? 0)),
                convertedInvoiceId: Value(_textOrExisting(
                    row, 'converted_invoice_id', existing?.convertedInvoiceId)),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'quotation_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawQuotationId = row['quotation_id'] as String;
        final quotationId =
            await _mappedLocalId(db, 'quotation', rawQuotationId) ??
                rawQuotationId;
        final existing = await (db.select(db.localQuotationItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localQuotationItems).insertOnConflictUpdate(
              LocalQuotationItemsCompanion(
                id: Value(id),
                quotationId: Value(quotationId),
                productId: Value(
                    _textOrExisting(row, 'product_id', existing?.productId)),
                quantityThousandths: Value(_thousandthsOr(
                    row, 'quantity', existing?.quantityThousandths ?? 0)),
                unitPricePiasters: Value(_int(row['unit_price_piasters'],
                    existing?.unitPricePiasters ?? 0)),
                discountPiasters: Value(_int(
                    row['discount_piasters'], existing?.discountPiasters ?? 0)),
                discountPercentBasisPoints: Value(_int(
                    row['discount_percent_basis_points'],
                    existing?.discountPercentBasisPoints ?? 0)),
                lineTotalPiasters: Value(_int(row['line_total_piasters'],
                    existing?.lineTotalPiasters ?? 0)),
                updatedAt: Value(
                    _dateTimeOrExisting(row, 'updated_at', existing?.updatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'branch_transfers': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final transferNumber = row['transfer_number'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localBranchTransfers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localBranchTransfers)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && transferNumber != null) {
          existing = await (db.select(db.localBranchTransfers)
                ..where((t) => t.transferNumber.equals(transferNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: 'branch_transfer',
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localBranchTransfers).insertOnConflictUpdate(
              LocalBranchTransfersCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                transferNumber:
                    Value(transferNumber ?? existing?.transferNumber),
                fromBranchId: Value(_textOrExisting(
                    row, 'from_branch_id', existing?.fromBranchId)),
                toBranchId: Value(
                    _textOrExisting(row, 'to_branch_id', existing?.toBranchId)),
                createdBy: Value(
                    _textOrExisting(row, 'created_by', existing?.createdBy)),
                receivedBy: Value(
                    _textOrExisting(row, 'received_by', existing?.receivedBy)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ??
                        'in_transit'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                isAutoCrossBranchSale: Value(_boolOrExisting(row,
                    'is_auto_cross_branch_sale',
                    existing?.isAutoCrossBranchSale)),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                receivedAt: Value(
                    _dateTimeOrExisting(row, 'received_at', existing?.receivedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'branch_transfer_items': (row) async {
        final id = row['id'] as String;
        final rawTransferId = row['transfer_id'] as String;
        final transferId =
            await _mappedLocalId(db, 'branch_transfer', rawTransferId) ??
                rawTransferId;
        await db.into(db.localBranchTransferItems).insertOnConflictUpdate(
              LocalBranchTransferItemsCompanion(
                id: Value(id),
                transferId: Value(transferId),
                productId: Value(row['product_id'] as String?),
                quantityThousandths: Value(_thousandths(row['quantity'])),
              ),
            );
      },
      'deliveries': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localDeliveries)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localDeliveries)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: 'delivery',
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final rawInvoiceId = row['invoice_id'] as String?;
        final invoiceId = rawInvoiceId == null
            ? existing?.invoiceId
            : (await _mappedLocalId(db, _invoiceEntity, rawInvoiceId) ??
                rawInvoiceId);
        await db.into(db.localDeliveries).insertOnConflictUpdate(
              LocalDeliveriesCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                invoiceId: Value(invoiceId),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                deliveryDate: Value(_dateTimeOrExisting(
                    row, 'delivery_date', existing?.deliveryDate)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                isTimeUnverified: Value(_boolOrExisting(
                    row, 'is_time_unverified', existing?.isTimeUnverified)),
                clientCreatedAt: Value(_dateTimeOrExisting(
                    row, 'client_created_at', existing?.clientCreatedAt)),
                serverCreatedAt: Value(_dateTimeOrExisting(
                    row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'delivery_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawDeliveryId = row['delivery_id'] as String;
        final deliveryId =
            await _mappedLocalId(db, 'delivery', rawDeliveryId) ??
                rawDeliveryId;
        final existing = await (db.select(db.localDeliveryItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localDeliveryItems).insertOnConflictUpdate(
              LocalDeliveryItemsCompanion(
                id: Value(id),
                deliveryId: Value(deliveryId),
                invoiceItemId: Value(_textOrExisting(
                    row, 'invoice_item_id', existing?.invoiceItemId)),
                productId: Value(
                    _textOrExisting(row, 'product_id', existing?.productId)),
                quantityThousandths: Value(_thousandthsOr(
                    row, 'quantity', existing?.quantityThousandths ?? 0)),
                unitPricePiasters: Value(_int(row['unit_price_piasters'],
                    existing?.unitPricePiasters ?? 0)),
                discountPercentBasisPoints: Value(_int(
                    row['discount_percent_basis_points'],
                    existing?.discountPercentBasisPoints ?? 0)),
                lineDiscountPiasters: Value(_int(row['line_discount_piasters'],
                    existing?.lineDiscountPiasters ?? 0)),
                allocatedInvoiceDiscountPiasters: Value(_int(
                    row['allocated_invoice_discount_piasters'],
                    existing?.allocatedInvoiceDiscountPiasters ?? 0)),
                netLineTotalPiasters: Value(_int(
                    row['net_line_total_piasters'],
                    existing?.netLineTotalPiasters ?? 0)),
                updatedAt: Value(
                    _dateTimeOrExisting(row, 'updated_at', existing?.updatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'inventory_adjustments': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final docNumber = row['doc_number'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localInventoryAdjustments)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localInventoryAdjustments)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && docNumber != null) {
          existing = await (db.select(db.localInventoryAdjustments)
                ..where((t) => t.docNumber.equals(docNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: 'inventory_adjustment',
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localInventoryAdjustments).insertOnConflictUpdate(
              LocalInventoryAdjustmentsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                docNumber: Value(docNumber ?? existing?.docNumber),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                docType: Value(
                    _textOrExisting(row, 'doc_type', existing?.docType) ??
                        'adjustment'),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                createdBy: Value(
                    _textOrExisting(row, 'created_by', existing?.createdBy)),
                isTimeUnverified: Value(_boolOrExisting(
                    row, 'is_time_unverified', existing?.isTimeUnverified)),
                clientCreatedAt: Value(_dateTimeOrExisting(
                    row, 'client_created_at', existing?.clientCreatedAt)),
                serverCreatedAt: Value(_dateTimeOrExisting(
                    row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'inventory_adjustment_items': (row) async {
        final id = row['id'] as String;
        final rawAdjustmentId = row['adjustment_id'] as String;
        final adjustmentId =
            await _mappedLocalId(db, 'inventory_adjustment', rawAdjustmentId) ??
                rawAdjustmentId;
        await db.into(db.localInventoryAdjustmentItems).insertOnConflictUpdate(
              LocalInventoryAdjustmentItemsCompanion(
                id: Value(id),
                adjustmentId: Value(adjustmentId),
                productId: Value(row['product_id'] as String?),
                expectedQtyThousandths:
                    Value(_thousandths(row['expected_qty'] ?? 0)),
                countedQtyThousandths:
                    Value(_thousandths(row['counted_qty'] ?? 0)),
                deltaQtyThousandths: Value(_thousandths(row['delta_qty'] ?? 0)),
                reason: Value(row['reason'] as String?),
              ),
            );
      },
      'set_conversions': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final conversionNumber = row['conversion_number'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localSetConversions)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localSetConversions)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        if (existing == null && conversionNumber != null) {
          existing = await (db.select(db.localSetConversions)
                ..where((t) => t.conversionNumber.equals(conversionNumber)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        await _recordIdMap(
          db,
          entityType: 'set_conversion',
          serverId: id,
          localId: targetId,
        );
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSetConversions).insertOnConflictUpdate(
              LocalSetConversionsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                conversionNumber:
                    Value(conversionNumber ?? existing?.conversionNumber),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                direction: Value(
                    _textOrExisting(row, 'direction', existing?.direction) ??
                        'assemble'),
                setProductId: Value(_textOrExisting(
                    row, 'set_product_id', existing?.setProductId)),
                quantityThousandths: Value(_thousandthsOr(
                    row, 'quantity', existing?.quantityThousandths ?? 0)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                isTimeUnverified: Value(_boolOrExisting(
                    row, 'is_time_unverified', existing?.isTimeUnverified)),
                clientCreatedAt: Value(_dateTimeOrExisting(
                    row, 'client_created_at', existing?.clientCreatedAt)),
                serverCreatedAt: Value(_dateTimeOrExisting(
                    row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'set_conversion_items': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final rawConversionId = row['conversion_id'] as String;
        final conversionId =
            await _mappedLocalId(db, 'set_conversion', rawConversionId) ??
                rawConversionId;
        final existing = await (db.select(db.localSetConversionItems)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localSetConversionItems).insertOnConflictUpdate(
              LocalSetConversionItemsCompanion(
                id: Value(id),
                conversionId: Value(conversionId),
                productId: Value(
                    _textOrExisting(row, 'product_id', existing?.productId)),
                role: Value(_textOrExisting(row, 'role', existing?.role) ??
                    'component'),
                quantityThousandths: Value(_thousandthsOr(
                    row, 'quantity', existing?.quantityThousandths ?? 0)),
                updatedAt: Value(
                    _dateTimeOrExisting(row, 'updated_at', existing?.updatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'cashbox_transfers': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localCashboxTransfers)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localCashboxTransfers)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localCashboxTransfers).insertOnConflictUpdate(
              LocalCashboxTransfersCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                transferNumber: Value(_textOrExisting(
                    row, 'transfer_number', existing?.transferNumber)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                direction: Value(_textOrExisting(
                        row, 'direction', existing?.direction) ??
                    'to_bank'),
                paymentMethod: Value(
                    _textOrExisting(
                        row, 'payment_method', existing?.paymentMethod) ??
                        'cash'),
                amountPiasters: Value(
                    _int(row['amount_piasters'], existing?.amountPiasters ?? 0)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                createdBy: Value(
                    _textOrExisting(row, 'created_by', existing?.createdBy)),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'plumber_payouts': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localPlumberPayouts)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localPlumberPayouts)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localPlumberPayouts).insertOnConflictUpdate(
              LocalPlumberPayoutsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                payoutNumber: Value(_textOrExisting(
                    row, 'payout_number', existing?.payoutNumber)),
                plumberId: Value(
                    _textOrExisting(row, 'plumber_id', existing?.plumberId)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                paymentMethod: Value(
                    _textOrExisting(
                        row, 'payment_method', existing?.paymentMethod) ??
                        'cash'),
                amountPiasters: Value(
                    _int(row['amount_piasters'], existing?.amountPiasters ?? 0)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'driver_payouts': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localDriverPayouts)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localDriverPayouts)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localDriverPayouts).insertOnConflictUpdate(
              LocalDriverPayoutsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                payoutNumber: Value(_textOrExisting(
                    row, 'payout_number', existing?.payoutNumber)),
                driverId: Value(
                    _textOrExisting(row, 'driver_id', existing?.driverId)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                employeeId: Value(
                    _textOrExisting(row, 'employee_id', existing?.employeeId)),
                invoiceId: Value(
                    _textOrExisting(row, 'invoice_id', existing?.invoiceId)),
                paymentMethod: Value(
                    _textOrExisting(
                        row, 'payment_method', existing?.paymentMethod) ??
                        'cash'),
                amountPiasters: Value(
                    _int(row['amount_piasters'], existing?.amountPiasters ?? 0)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                createdAt: Value(
                    _dateTimeOrExisting(row, 'created_at', existing?.createdAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'owner_reimbursements': (row) async {
        final id = row['id'] as String;
        final clientTx = row['client_tx_uuid'] as String?;
        final incoming = _seqOf(row);
        var existing = await (db.select(db.localOwnerReimbursements)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing == null && clientTx != null) {
          existing = await (db.select(db.localOwnerReimbursements)
                ..where((t) => t.clientTxUuid.equals(clientTx)))
              .getSingleOrNull();
        }
        final targetId = existing?.id ?? id;
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        await db.into(db.localOwnerReimbursements).insertOnConflictUpdate(
              LocalOwnerReimbursementsCompanion(
                id: Value(targetId),
                clientTxUuid: Value(
                    _textOrExisting(row, 'client_tx_uuid', existing?.clientTxUuid)),
                reimbursementNumber: Value(_textOrExisting(row,
                    'reimbursement_number', existing?.reimbursementNumber)),
                branchId: Value(
                    _textOrExisting(row, 'branch_id', existing?.branchId)),
                shiftId: Value(
                    _textOrExisting(row, 'shift_id', existing?.shiftId)),
                ownerId: Value(
                    _textOrExisting(row, 'owner_id', existing?.ownerId)),
                paymentMethod: Value(
                    _textOrExisting(
                        row, 'payment_method', existing?.paymentMethod) ??
                        'cash'),
                amountPiasters: Value(
                    _int(row['amount_piasters'], existing?.amountPiasters ?? 0)),
                status: Value(
                    _textOrExisting(row, 'status', existing?.status) ?? 'posted'),
                reversalOf: Value(
                    _textOrExisting(row, 'reversal_of', existing?.reversalOf)),
                reversedBy: Value(
                    _textOrExisting(row, 'reversed_by', existing?.reversedBy)),
                reversedAt: Value(
                    _dateTimeOrExisting(row, 'reversed_at', existing?.reversedAt)),
                reversalReason: Value(_textOrExisting(
                    row, 'reversal_reason', existing?.reversalReason)),
                notes: Value(_textOrExisting(row, 'notes', existing?.notes)),
                clientCreatedAt: Value(_dateTimeOrExisting(
                    row, 'client_created_at', existing?.clientCreatedAt)),
                serverCreatedAt: Value(_dateTimeOrExisting(
                    row, 'server_created_at', existing?.serverCreatedAt)),
                syncSeq: Value(incoming),
              ),
            );
      },
      'stock_movements': (row) async {
        final id = row['id'] as String;
        final incoming = _seqOf(row);
        final existing = await (db.select(db.localStockMovements)
              ..where((t) => t.id.equals(id)))
            .getSingleOrNull();
        if (existing != null && _unchanged(incoming, existing.syncSeq)) return;
        final rawRef = row['reference_id'] as String;
        final refId = await _resolveServerIdToLocal(db, rawRef) ?? rawRef;
        await db.into(db.localStockMovements).insertOnConflictUpdate(
              LocalStockMovementsCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String),
                documentLineId: Value(_textOrExisting(
                    row, 'document_line_id', existing?.documentLineId)),
                branchId: Value(row['branch_id'] as String),
                productId: Value(row['product_id'] as String),
                deltaQtyThousandths: Value(_thousandths(row['delta_qty'])),
                movementType: Value(_textOrExisting(
                        row, 'movement_type', existing?.movementType) ??
                    'adjustment'),
                referenceType: Value(_textOrExisting(
                    row, 'reference_type', existing?.referenceType)),
                referenceId: Value(refId),
                createdBy: Value(
                    _textOrExisting(row, 'created_by', existing?.createdBy)),
                createdAt: Value(_dateTime(row['created_at']) ??
                    existing?.createdAt ??
                    DateTime.now().toUtc()),
                syncSeq: Value(incoming),
              ),
            );
      },
      'sync_conflicts': (row) async {
        final id = row['id'] as String;
        final rawPayload = row['payload'];
        final payloadJson = rawPayload is String
            ? rawPayload
            : jsonEncode(rawPayload ?? const <String, Object?>{});
        await db.into(db.localSyncConflicts).insertOnConflictUpdate(
              LocalSyncConflictsCompanion(
                id: Value(id),
                clientTxUuid: Value(row['client_tx_uuid'] as String?),
                conflictType:
                    Value(row['conflict_type'] as String? ?? 'unknown'),
                branchId: Value(row['branch_id'] as String?),
                actorId: Value(row['actor_id'] as String?),
                payload: Value(payloadJson),
                status: Value(row['status'] as String? ?? 'pending'),
                resolutionNotes: Value(row['resolution_notes'] as String?),
                resolvedBy: Value(row['resolved_by'] as String?),
                createdAt: Value(_dateTime(row['created_at'])),
                resolvedAt: Value(_dateTime(row['resolved_at'])),
              ),
            );
      },
    };
