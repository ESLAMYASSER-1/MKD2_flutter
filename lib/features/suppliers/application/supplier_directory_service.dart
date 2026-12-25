import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';

class SupplierDraft {
  final String? id;
  final String name;
  final String phone;
  final String address;
  final String notes;

  /// Opening debt/credit for a brand-new supplier; ignored when editing.
  final int openingBalancePiasters;

  const SupplierDraft({
    this.id,
    required this.name,
    this.phone = '',
    this.address = '',
    this.notes = '',
    this.openingBalancePiasters = 0,
  });

  factory SupplierDraft.fromSupplier(LocalSupplier supplier) => SupplierDraft(
        id: supplier.id,
        name: supplier.name ?? '',
        phone: supplier.phone ?? '',
        address: supplier.address ?? '',
        notes: supplier.notes ?? '',
      );
}

/// Local supplier directory: search, create/edit (mirrored by a `sync_party`
/// outbox event) and payment history.
class SupplierDirectoryService {
  final Phase1Database db;
  final String Function() newId;
  final DateTime Function() nowUtc;

  SupplierDirectoryService({
    required this.db,
    String Function()? newId,
    DateTime Function()? nowUtc,
  })  : newId = newId ?? (() => const Uuid().v4()),
        nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<List<LocalSupplier>> search(String query, {int limit = 500}) {
    final select = db.select(db.localSuppliers)
      ..orderBy([(t) => OrderingTerm.asc(t.name)])
      ..limit(limit);
    final trimmed = query.trim();
    if (trimmed.isNotEmpty) {
      select.where(
        (t) => t.name.contains(trimmed) | t.phone.contains(trimmed),
      );
    }
    return select.get();
  }

  Future<LocalSupplier> byId(String id) => (db.select(db.localSuppliers)
        ..where((t) => t.id.equals(id)))
      .getSingle();

  Future<LocalSupplier> save(SupplierDraft draft) async {
    final name = draft.name.trim();
    if (name.isEmpty) {
      throw const ValidationFailure('اسم المورد مطلوب.');
    }
    if (draft.openingBalancePiasters < 0) {
      throw const ValidationFailure('الرصيد الافتتاحي لا يمكن أن يكون سالباً.');
    }
    final isNew = draft.id == null;
    final id = draft.id ?? newId();
    final phone = draft.phone.trim();
    final address = draft.address.trim();
    final notes = draft.notes.trim();
    await db.transaction(() async {
      await db.into(db.localSuppliers).insertOnConflictUpdate(
            LocalSuppliersCompanion(
              id: Value(id),
              name: Value(name),
              phone: Value(phone),
              address: Value(address),
              notes: Value(notes),
              balancePiasters: isNew && draft.openingBalancePiasters != 0
                  ? Value(draft.openingBalancePiasters)
                  : const Value.absent(),
              lastActivityAt: Value(nowUtc()),
            ),
          );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: newId(),
              eventType: 'sync_party',
              payloadJson: jsonEncode({
                'party_type': 'supplier',
                'id': id,
                'name': name,
                'phone': phone,
                'address': address,
                'notes': notes,
                'opening_balance_piasters':
                    isNew ? draft.openingBalancePiasters : null,
              }),
              createdAt: nowUtc(),
            ),
          );
    });
    return byId(id);
  }

  Future<List<LocalSupplierPayment>> paymentsFor(String supplierId) =>
      (db.select(db.localSupplierPayments)
            ..where((t) => t.supplierId.equals(supplierId))
            ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
            ..limit(50))
          .get();

  Future<List<LocalPurchase>> purchasesFor(String supplierId) =>
      (db.select(db.localPurchases)
            ..where((t) => t.supplierId.equals(supplierId))
            ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
            ..limit(50))
          .get();

  /// Allocated supplier payments per purchase id.
  /// When [unsyncedOnly] is true, counts only allocations whose parent payment
  /// has not been synced yet (to avoid double-counting against server-updated
  /// `purchases.paid_piasters`).
  Future<Map<String, int>> allocatedByPurchase({bool unsyncedOnly = false}) async {
    final rows = await db.select(db.localSupplierPaymentAllocations).get();
    final paymentsById = unsyncedOnly
        ? {
            for (final p in await db.select(db.localSupplierPayments).get())
              p.id: p,
          }
        : const <String, LocalSupplierPayment>{};
    final result = <String, int>{};
    for (final row in rows) {
      if (unsyncedOnly) {
        if (row.syncSeq > 0) continue;
        final pay = paymentsById[row.paymentId];
        if (pay != null && pay.syncSeq > 0) continue;
      }
      result.update(
        row.purchaseId,
        (value) => value + row.amountPiasters,
        ifAbsent: () => row.amountPiasters,
      );
    }
    return result;
  }

  /// What we still owe each supplier: open purchases (total - paid -
  /// allocations - posted returns). For synced purchases (`syncSeq > 0`),
  /// `paidPiasters` already includes synced allocations.
  Future<Map<String, int>> outstandingBySupplier() async {
    final purchases = await db.select(db.localPurchases).get();
    final allAllocated = await allocatedByPurchase();
    final unsyncedAllocated = await allocatedByPurchase(unsyncedOnly: true);
    final returns = await db.select(db.localPurchaseReturns).get();
    final returnedByPurchase = <String, int>{};
    for (final r in returns) {
      final purchaseId = r.originalPurchaseId;
      if (purchaseId == null) continue;
      if (r.status == 'reversed' || r.status == 'voided') continue;
      returnedByPurchase.update(
        purchaseId,
        (value) => value + r.totalPiasters,
        ifAbsent: () => r.totalPiasters,
      );
    }
    final result = <String, int>{};
    for (final purchase in purchases) {
      final supplierId = purchase.supplierId;
      if (supplierId == null) continue;
      final alloc = purchase.syncSeq > 0
          ? (unsyncedAllocated[purchase.id] ?? 0)
          : (allAllocated[purchase.id] ?? 0);
      final open = purchase.totalPiasters -
          purchase.paidPiasters -
          alloc -
          (returnedByPurchase[purchase.id] ?? 0);
      if (open > 0) {
        result.update(
          supplierId,
          (value) => value + open,
          ifAbsent: () => open,
        );
      }
    }
    return result;
  }
}
