import 'dart:convert';
import 'dart:math';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_cashbox_shift_resolver.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

class SupplierPaymentRequest {
  final String paymentId;
  final String clientTxUuid;
  final String paymentNumber;
  final String supplierId;
  final String branchId;
  final String employeeId;
  final String? shiftId;
  final int amountPiasters;
  final String paymentMethod;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const SupplierPaymentRequest({
    required this.paymentId,
    required this.clientTxUuid,
    required this.paymentNumber,
    required this.supplierId,
    required this.branchId,
    required this.employeeId,
    required this.amountPiasters,
    required this.clientCreatedAt,
    this.shiftId,
    this.paymentMethod = 'cash',
    this.isOwnerDevice = false,
  });
}

class SupplierPaymentResult {
  final String paymentId;
  final int amountPiasters;
  final int allocatedPiasters;
  final int unallocatedPiasters;
  final JournalEntrySpec journal;

  const SupplierPaymentResult({
    required this.paymentId,
    required this.amountPiasters,
    required this.allocatedPiasters,
    required this.unallocatedPiasters,
    required this.journal,
  });
}

/// Supplier payment allocated oldest-first against open purchases.
class SupplierPaymentService {
  final Phase1Database db;
  final String Function() newId;

  SupplierPaymentService({
    required this.db,
    String Function()? newId,
  }) : newId = newId ?? (() => const Uuid().v4());

  Future<int> _allocatedToPurchase(LocalPurchase purchase) async {
    final rows = await (db.select(db.localSupplierPaymentAllocations)
          ..where((t) => t.purchaseId.equals(purchase.id)))
        .get();
    if (purchase.syncSeq == 0) {
      return rows.fold<int>(0, (sum, row) => sum + row.amountPiasters);
    }
    // Server already folded synced allocations into purchase.paidPiasters;
    // only count still-unsynced local allocations (syncSeq == 0).
    var sum = 0;
    for (final row in rows) {
      if (row.syncSeq > 0) continue;
      final pay = await (db.select(db.localSupplierPayments)
            ..where((t) => t.id.equals(row.paymentId)))
          .getSingleOrNull();
      if (pay == null || pay.syncSeq == 0) {
        sum += row.amountPiasters;
      }
    }
    return sum;
  }

  Future<SupplierPaymentResult> pay(SupplierPaymentRequest request) async {
    if (request.amountPiasters <= 0) {
      throw const ValidationFailure('المبلغ يجب أن يكون أكبر من صفر.');
    }

    late String shiftId;
    final entryId = newId();
    late JournalEntrySpec journal;
    var allocated = 0;
    var left = request.amountPiasters;

    await db.transaction(() async {
      final supplier = await (db.select(db.localSuppliers)
            ..where((t) => t.id.equals(request.supplierId)))
          .getSingleOrNull();
      if (supplier == null) {
        throw const ValidationFailure('المورد غير موجود.');
      }

      final purchases = await (db.select(db.localPurchases)
            ..where((t) => t.supplierId.equals(request.supplierId))
            ..orderBy([(t) => OrderingTerm.asc(t.clientCreatedAt)]))
          .get();
      final allReturns = await (db.select(db.localPurchaseReturns)
            ..where((t) => t.supplierId.equals(request.supplierId)))
          .get();
      final returnedByPurchase = <String, int>{};
      for (final r in allReturns) {
        final purchaseId = r.originalPurchaseId;
        if (purchaseId == null) continue;
        if (r.status == 'reversed' || r.status == 'voided') continue;
        // Cash-refunded returns do not reduce the supplier AP balance, so they
        // must not reduce the open balance of the purchase invoice here.
        if (r.paymentMethod != null) continue;
        returnedByPurchase.update(
          purchaseId,
          (value) => value + r.totalPiasters,
          ifAbsent: () => r.totalPiasters,
        );
      }
      left = request.amountPiasters;
      final allocations = <(String purchaseId, int amount)>[];
      for (final purchase in purchases) {
        if (left <= 0) break;
        if (purchase.status == 'reversed' || purchase.status == 'voided') {
          continue;
        }
        final open = purchase.totalPiasters -
            purchase.paidPiasters -
            await _allocatedToPurchase(purchase) -
            (returnedByPurchase[purchase.id] ?? 0);
        if (open <= 0) continue;
        final take = min(left, open);
        allocations.add((purchase.id, take));
        left -= take;
      }
      allocated = request.amountPiasters - left;

      journal = JournalEntrySpec(
        description: 'دفعة لمورد',
        lines: [
          JournalLineSpec(
            accountCode: AccountCodes.accountsPayable,
            branchId: request.branchId,
            debitPiasters: request.amountPiasters,
            partyType: 'supplier',
            partyId: request.supplierId,
          ),
          JournalLineSpec(
            accountCode: request.paymentMethod == 'cash'
                ? AccountCodes.cashPhysical
                : AccountCodes.cashElectronic,
            branchId: request.branchId,
            creditPiasters: request.amountPiasters,
          ),
        ],
      );

      shiftId = (await LocalCashboxShiftResolver(db, newId: newId).resolveOrOpen(
        branchId: request.branchId,
        employeeId: request.employeeId,
        at: request.clientCreatedAt,
        shiftId: request.shiftId,
      ))
          .id;
      await db.into(db.localSupplierPayments).insert(
            LocalSupplierPaymentsCompanion.insert(
              id: request.paymentId,
              clientTxUuid: Value(request.clientTxUuid),
              paymentNumber: Value(request.paymentNumber),
              supplierId: Value(request.supplierId),
              branchId: Value(request.branchId),
              shiftId: Value(shiftId),
              employeeId: Value(request.employeeId),
              paymentMethod: Value(request.paymentMethod),
              amountPiasters: Value(request.amountPiasters),
              clientCreatedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );
      for (final (purchaseId, amount) in allocations) {
        await db.into(db.localSupplierPaymentAllocations).insert(
              LocalSupplierPaymentAllocationsCompanion.insert(
                id: newId(),
                paymentId: request.paymentId,
                purchaseId: purchaseId,
                amountPiasters: Value(amount),
              ),
            );
      }
      await db.into(db.localCashboxMovements).insert(
            LocalCashboxMovementsCompanion.insert(
              id: newId(),
              clientTxUuid: Value(request.clientTxUuid),
              branchId: Value(request.branchId),
              shiftId: Value(shiftId),
              employeeId: Value(request.employeeId),
              paymentMethod: Value(request.paymentMethod),
              direction: const Value('out'),
              amountPiasters: Value(request.amountPiasters),
              sourceType: const Value('supplier_payment'),
              sourceId: Value(request.paymentId),
              createdAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      if (request.isOwnerDevice) {
        await db.into(db.localJournalEntries).insert(
              LocalJournalEntriesCompanion.insert(
                id: entryId,
                branchId: Value(request.branchId),
                referenceType: const Value('supplier_payment'),
                referenceId: Value(request.paymentId),
                description: Value(journal.description),
                createdBy: Value(request.employeeId),
                createdAt: Value(request.clientCreatedAt.toUtc()),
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

      await db.customUpdate(
        'update local_suppliers set balance_piasters = balance_piasters - ? where id = ?',
        variables: [
          Variable.withInt(request.amountPiasters),
          Variable.withString(request.supplierId),
        ],
        updates: {db.localSuppliers},
      );

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_supplier_payment',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_payment_id': request.paymentId,
                'p_payment_number': request.paymentNumber,
                'p_supplier_id': request.supplierId,
                'p_branch_id': request.branchId,
                'p_amount_piasters': request.amountPiasters,
                'p_payment_method': request.paymentMethod,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_allocations': [
                  for (final (purchaseId, amount) in allocations)
                    {'purchase_id': purchaseId, 'amount_piasters': amount},
                ],
              }),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return SupplierPaymentResult(
      paymentId: request.paymentId,
      amountPiasters: request.amountPiasters,
      allocatedPiasters: allocated,
      unallocatedPiasters: left,
      journal: journal,
    );
  }
}
