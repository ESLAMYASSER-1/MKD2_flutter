import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_stock_cost_ledger.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

/// Cashbox payment methods accepted for an opening balance. Cash posts to
/// `1101`, every electronic method posts to `1102`.
const Set<String> openingBalancePaymentMethods = {
  'cash',
  'bank_transfer',
  'instapay',
  'mobile_wallet',
  'card',
};

/// Explicit direction stored on `local_opening_balances`. The amount is always
/// positive: `debit` means the entity owes the store, `credit` means the store
/// owes the entity.
const Set<String> openingBalanceDirections = {'debit', 'credit'};

/// One Owner-entered opening balance.
///
/// Sealed per entity type so the journal template, the party balance update
/// and the sync payload can never drift apart.
sealed class OpeningBalanceRequest {
  final String branchId;
  final String createdBy;
  final bool isOwner;
  final DateTime? effectiveDate;

  /// Optional pre-reserved ids (the UI normally lets the service generate them).
  final String? id;
  final String? clientTxUuid;

  const OpeningBalanceRequest({
    required this.branchId,
    required this.createdBy,
    required this.isOwner,
    this.effectiveDate,
    this.id,
    this.clientTxUuid,
  });

  String get entityType;
  String? get entityId;
  String get direction;
  int get amountPiasters;
  int? get quantityThousandths => null;
  int? get unitCostPiasters => null;
  String? get paymentMethod => null;
}

/// Inventory opening: `Dr 1301 / Cr 3101` for `quantity × unit cost`.
final class InventoryOpeningBalanceRequest extends OpeningBalanceRequest {
  final String productId;
  @override
  final int quantityThousandths;
  @override
  final int unitCostPiasters;

  const InventoryOpeningBalanceRequest({
    required this.productId,
    required this.quantityThousandths,
    required this.unitCostPiasters,
    required super.branchId,
    required super.createdBy,
    required super.isOwner,
    super.effectiveDate,
    super.id,
    super.clientTxUuid,
  });

  @override
  String get entityType => 'inventory';

  @override
  String? get entityId => productId;

  @override
  String get direction => 'debit';

  @override
  int get amountPiasters =>
      roundHalfUpThousandths(quantityThousandths, unitCostPiasters);
}

/// Cashbox opening: `Dr 1101 (cash) or 1102 / Cr 3101`.
final class CashboxOpeningBalanceRequest extends OpeningBalanceRequest {
  @override
  final int amountPiasters;
  @override
  final String paymentMethod;

  const CashboxOpeningBalanceRequest({
    required this.amountPiasters,
    this.paymentMethod = 'cash',
    required super.branchId,
    required super.createdBy,
    required super.isOwner,
    super.effectiveDate,
    super.id,
    super.clientTxUuid,
  });

  @override
  String get entityType => 'cashbox';

  @override
  String? get entityId => null;

  @override
  String get direction => 'debit';
}

/// Customer opening. `debit` = the customer owes the store
/// (`Dr 1201 / Cr 3101`), `credit` = the customer has a credit balance
/// (`Dr 3101 / Cr 1201`).
final class CustomerOpeningBalanceRequest extends OpeningBalanceRequest {
  final String customerId;
  @override
  final String direction;
  @override
  final int amountPiasters;

  const CustomerOpeningBalanceRequest({
    required this.customerId,
    required this.direction,
    required this.amountPiasters,
    required super.branchId,
    required super.createdBy,
    required super.isOwner,
    super.effectiveDate,
    super.id,
    super.clientTxUuid,
  });

  @override
  String get entityType => 'customer';

  @override
  String? get entityId => customerId;
}

/// Supplier opening. `credit` = the store owes the supplier
/// (`Dr 3101 / Cr 2101`), `debit` = the supplier owes the store / we hold
/// credit with them (`Dr 2101 / Cr 3101`).
final class SupplierOpeningBalanceRequest extends OpeningBalanceRequest {
  final String supplierId;
  @override
  final String direction;
  @override
  final int amountPiasters;

  const SupplierOpeningBalanceRequest({
    required this.supplierId,
    required this.direction,
    required this.amountPiasters,
    required super.branchId,
    required super.createdBy,
    required super.isOwner,
    super.effectiveDate,
    super.id,
    super.clientTxUuid,
  });

  @override
  String get entityType => 'supplier';

  @override
  String? get entityId => supplierId;
}

/// Plumber opening payable: `Dr 3101 / Cr 2202` (`party_type = 'plumber'`).
final class PlumberOpeningBalanceRequest extends OpeningBalanceRequest {
  final String plumberId;
  @override
  final int amountPiasters;

  const PlumberOpeningBalanceRequest({
    required this.plumberId,
    required this.amountPiasters,
    required super.branchId,
    required super.createdBy,
    required super.isOwner,
    super.effectiveDate,
    super.id,
    super.clientTxUuid,
  });

  @override
  String get entityType => 'plumber';

  @override
  String? get entityId => plumberId;

  /// The store owes the plumber, so the explicit direction is `credit`.
  @override
  String get direction => 'credit';
}

class OpeningBalanceResult {
  final LocalOpeningBalance openingBalance;
  final JournalEntrySpec journal;
  final int amountPiasters;
  final String clientTxUuid;

  const OpeningBalanceResult({
    required this.openingBalance,
    required this.journal,
    required this.amountPiasters,
    required this.clientTxUuid,
  });
}

/// Owner-only opening balances (3101 Opening Equity).
///
/// Every entry writes exactly one `local_opening_balances` row (explicit
/// direction, positive amount), the Owner journal mirror, any party/stock
/// side effect and one `sync_opening_balance` outbox event in one transaction.
class OpeningBalanceService {
  final Phase1Database db;
  final String Function() newId;
  final DateTime Function() nowUtc;

  OpeningBalanceService({
    required this.db,
    String Function()? newId,
    DateTime Function()? nowUtc,
  })  : newId = newId ?? (() => const Uuid().v4()),
        nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  /// Builds the double-entry template for [request] without touching the DB.
  ///
  /// Used by the page for the live journal preview and by [post] for the
  /// Owner journal mirror.
  JournalEntrySpec previewJournal(OpeningBalanceRequest request) {
    final branchId = request.branchId.trim();
    if (branchId.isEmpty) {
      throw const ValidationFailure('الفرع مطلوب.');
    }
    if (!openingBalanceDirections.contains(request.direction)) {
      throw const ValidationFailure(
        'اتجاه الرصيد الافتتاحي يجب أن يكون مدين أو دائن.',
      );
    }
    final amount = request.amountPiasters;
    if (amount <= 0) {
      throw const ValidationFailure(
        'قيمة الرصيد الافتتاحي يجب أن تكون أكبر من صفر.',
      );
    }

    const engine = AccountingJournalEngine();
    switch (request) {
      case InventoryOpeningBalanceRequest():
        if (request.quantityThousandths <= 0) {
          throw const ValidationFailure(
            'كمية المخزون الافتتاحي يجب أن تكون أكبر من صفر.',
          );
        }
        if (request.unitCostPiasters <= 0) {
          throw const ValidationFailure(
            'تكلفة الوحدة يجب أن تكون أكبر من صفر.',
          );
        }
        return JournalEntrySpec(
          description: 'رصيد افتتاحي مخزون',
          lines: [
            JournalLineSpec(
              accountCode: AccountCodes.inventory,
              branchId: branchId,
              debitPiasters: amount,
            ),
            JournalLineSpec(
              accountCode: AccountCodes.openingEquity,
              branchId: branchId,
              creditPiasters: amount,
            ),
          ],
        );
      case CashboxOpeningBalanceRequest():
        if (!openingBalancePaymentMethods.contains(request.paymentMethod)) {
          throw const ValidationFailure('طريقة الدفع غير مدعومة.');
        }
        final isCash = request.paymentMethod == 'cash';
        return JournalEntrySpec(
          description: isCash
              ? 'رصيد افتتاحي خزينة نقدية'
              : 'رصيد افتتاحي خزينة إلكترونية',
          lines: [
            JournalLineSpec(
              accountCode: isCash
                  ? AccountCodes.cashPhysical
                  : AccountCodes.cashElectronic,
              branchId: branchId,
              debitPiasters: amount,
            ),
            JournalLineSpec(
              accountCode: AccountCodes.openingEquity,
              branchId: branchId,
              creditPiasters: amount,
            ),
          ],
        );
      case CustomerOpeningBalanceRequest():
        return engine.buildOpeningCustomerBalanceEntry(
          branchId: branchId,
          signedBalancePiasters:
              request.direction == 'debit' ? amount : -amount,
        );
      case SupplierOpeningBalanceRequest():
        if (request.direction == 'credit') {
          return JournalEntrySpec(
            description: 'رصيد افتتاحي مستحق لمورد',
            lines: [
              JournalLineSpec(
                accountCode: AccountCodes.openingEquity,
                branchId: branchId,
                debitPiasters: amount,
              ),
              JournalLineSpec(
                accountCode: AccountCodes.accountsPayable,
                branchId: branchId,
                creditPiasters: amount,
              ),
            ],
          );
        }
        return JournalEntrySpec(
          description: 'رصيد افتتاحي مدين لمورد',
          lines: [
            JournalLineSpec(
              accountCode: AccountCodes.accountsPayable,
              branchId: branchId,
              debitPiasters: amount,
            ),
            JournalLineSpec(
              accountCode: AccountCodes.openingEquity,
              branchId: branchId,
              creditPiasters: amount,
            ),
          ],
        );
      case PlumberOpeningBalanceRequest():
        if (request.plumberId.trim().isEmpty) {
          throw const ValidationFailure('السباك مطلوب.');
        }
        return JournalEntrySpec(
          description: 'رصيد افتتاحي مستحق لسباك',
          lines: [
            JournalLineSpec(
              accountCode: AccountCodes.openingEquity,
              branchId: branchId,
              debitPiasters: amount,
            ),
            JournalLineSpec(
              accountCode: AccountCodes.plumberPayable,
              branchId: branchId,
              creditPiasters: amount,
              partyType: 'plumber',
              partyId: request.plumberId,
            ),
          ],
        );
    }
  }

  /// Posts one opening balance. Owner only.
  Future<OpeningBalanceResult> post(OpeningBalanceRequest request) async {
    if (!request.isOwner) {
      throw const PermissionFailure('الأرصدة الافتتاحية خاصة بالمالك فقط.');
    }
    final journal = previewJournal(request);
    await _requireLocalEntity(request);

    final id = request.id ?? newId();
    final clientTxUuid = request.clientTxUuid ?? newId();
    final now = nowUtc();
    final effectiveDate = (request.effectiveDate ?? now).toUtc();
    final amount = request.amountPiasters;
    final direction = request.direction;

    await db.transaction(() async {
      await db.into(db.localOpeningBalances).insert(
            LocalOpeningBalancesCompanion.insert(
              id: id,
              clientTxUuid: Value(clientTxUuid),
              entityType: request.entityType,
              entityId: Value(request.entityId),
              branchId: Value(request.branchId),
              direction: Value(direction),
              amountPiasters: Value(amount),
              quantityThousandths: Value(request.quantityThousandths),
              unitCostPiasters: Value(request.unitCostPiasters),
              effectiveDate: Value(effectiveDate),
              status: const Value('posted'),
              createdBy: Value(request.createdBy),
              createdAt: Value(now),
            ),
          );

      switch (request) {
        case InventoryOpeningBalanceRequest():
          await db.into(db.localStockMovements).insert(
                LocalStockMovementsCompanion.insert(
                  id: newId(),
                  clientTxUuid: clientTxUuid,
                  branchId: request.branchId,
                  productId: request.productId,
                  deltaQtyThousandths: request.quantityThousandths,
                  movementType: const Value('opening'),
                  referenceType: const Value('opening_balance'),
                  referenceId: id,
                  createdBy: Value(request.createdBy),
                  createdAt: now,
                ),
              );
          await LocalStockCostLedger(db).receive(
            branchId: request.branchId,
            productId: request.productId,
            qtyInThousandths: request.quantityThousandths,
            unitCostPiasters: request.unitCostPiasters,
          );
          await LocalStockDeltaLedger(db).applyDelta(
            txUuid: clientTxUuid,
            branchId: request.branchId,
            productId: request.productId,
            qtyDeltaThousandths: request.quantityThousandths,
          );
        case CashboxOpeningBalanceRequest():
          // The journal is the only cashbox side effect: opening balances are
          // not a shift movement.
          break;
        case CustomerOpeningBalanceRequest():
          final customer = await (db.select(db.localCustomers)
                ..where((t) => t.id.equals(request.customerId)))
              .getSingle();
          final delta = direction == 'debit' ? amount : -amount;
          await (db.update(db.localCustomers)
                ..where((t) => t.id.equals(request.customerId)))
              .write(
            LocalCustomersCompanion(
              balancePiasters: Value(customer.balancePiasters + delta),
            ),
          );
        case SupplierOpeningBalanceRequest():
          final supplier = await (db.select(db.localSuppliers)
                ..where((t) => t.id.equals(request.supplierId)))
              .getSingle();
          final delta = direction == 'credit' ? amount : -amount;
          await (db.update(db.localSuppliers)
                ..where((t) => t.id.equals(request.supplierId)))
              .write(
            LocalSuppliersCompanion(
              balancePiasters: Value(supplier.balancePiasters + delta),
            ),
          );
        case PlumberOpeningBalanceRequest():
          final plumber = await (db.select(db.localPlumbers)
                ..where((t) => t.id.equals(request.plumberId)))
              .getSingle();
          await (db.update(db.localPlumbers)
                ..where((t) => t.id.equals(request.plumberId)))
              .write(
            LocalPlumbersCompanion(
              balancePiasters: Value(plumber.balancePiasters + amount),
            ),
          );
      }

      await _postJournal(
        branchId: request.branchId,
        referenceId: id,
        journal: journal,
        employeeId: request.createdBy,
        at: now,
      );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: clientTxUuid,
              eventType: 'sync_opening_balance',
              payloadJson: _payload(
                request: request,
                id: id,
                clientTxUuid: clientTxUuid,
                amountPiasters: amount,
                effectiveDate: effectiveDate,
                createdAt: now,
              ),
              goodsPhysicallyMoved:
                  Value(request is InventoryOpeningBalanceRequest),
              createdAt: now,
            ),
          );
    });

    final openingBalance = await (db.select(db.localOpeningBalances)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    return OpeningBalanceResult(
      openingBalance: openingBalance,
      journal: journal,
      amountPiasters: amount,
      clientTxUuid: clientTxUuid,
    );
  }

  /// Posted opening balances, newest first.
  Future<List<LocalOpeningBalance>> list({
    String? branchId,
    int limit = 200,
  }) {
    final select = db.select(db.localOpeningBalances)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)])
      ..limit(limit);
    if (branchId != null) {
      select.where((t) => t.branchId.equals(branchId));
    }
    return select.get();
  }

  Future<void> _requireLocalEntity(OpeningBalanceRequest request) async {
    switch (request) {
      case InventoryOpeningBalanceRequest():
        final product = await (db.select(db.localProducts)
              ..where((t) => t.id.equals(request.productId)))
            .getSingleOrNull();
        if (product == null) {
          throw const ValidationFailure('المنتج غير موجود.');
        }
      case CashboxOpeningBalanceRequest():
        // The cashbox is the branch itself; nothing else to look up.
        break;
      case CustomerOpeningBalanceRequest():
        final customer = await (db.select(db.localCustomers)
              ..where((t) => t.id.equals(request.customerId)))
            .getSingleOrNull();
        if (customer == null) {
          throw const ValidationFailure('العميل غير موجود.');
        }
      case SupplierOpeningBalanceRequest():
        final supplier = await (db.select(db.localSuppliers)
              ..where((t) => t.id.equals(request.supplierId)))
            .getSingleOrNull();
        if (supplier == null) {
          throw const ValidationFailure('المورد غير موجود.');
        }
      case PlumberOpeningBalanceRequest():
        final plumber = await (db.select(db.localPlumbers)
              ..where((t) => t.id.equals(request.plumberId)))
            .getSingleOrNull();
        if (plumber == null) {
          throw const ValidationFailure('السباك غير موجود.');
        }
    }
  }

  Future<void> _postJournal({
    required String branchId,
    required String referenceId,
    required JournalEntrySpec journal,
    required String employeeId,
    required DateTime at,
  }) async {
    final entryId = newId();
    await db.into(db.localJournalEntries).insert(
          LocalJournalEntriesCompanion.insert(
            id: entryId,
            branchId: Value(branchId),
            referenceType: const Value('opening_balance'),
            referenceId: Value(referenceId),
            description: Value(journal.description),
            createdBy: Value(employeeId),
            createdAt: Value(at.toUtc()),
          ),
        );
    for (final line in journal.lines) {
      await db.into(db.localJournalLines).insert(
            LocalJournalLinesCompanion.insert(
              id: newId(),
              entryId: entryId,
              accountCode: line.accountCode,
              debitPiasters: Value(line.debitPiasters),
              creditPiasters: Value(line.creditPiasters),
              partyType: Value(line.partyType),
              partyId: Value(line.partyId),
            ),
          );
    }
  }

  String _payload({
    required OpeningBalanceRequest request,
    required String id,
    required String clientTxUuid,
    required int amountPiasters,
    required DateTime effectiveDate,
    required DateTime createdAt,
  }) {
    final payload = <String, dynamic>{
      'p_client_tx_uuid': clientTxUuid,
      'p_opening_balance_id': id,
      'p_entity_type': request.entityType,
      'p_entity_id': request.entityId,
      'p_branch_id': request.branchId,
      'p_direction': request.direction,
      'p_amount_piasters': amountPiasters,
      'p_effective_date': effectiveDate.toIso8601String(),
      'p_created_by': request.createdBy,
      'p_client_created_at': createdAt.toUtc().toIso8601String(),
      'p_sync_protocol_version': 1,
    };
    final quantity = request.quantityThousandths;
    if (quantity != null) {
      payload['p_quantity'] = quantity / 1000;
      payload['p_quantity_thousandths'] = quantity;
    }
    final unitCost = request.unitCostPiasters;
    if (unitCost != null) payload['p_unit_cost_piasters'] = unitCost;
    final paymentMethod = request.paymentMethod;
    if (paymentMethod != null) payload['p_payment_method'] = paymentMethod;
    return jsonEncode(payload);
  }
}
