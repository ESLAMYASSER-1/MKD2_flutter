import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../sales/application/invoice_balance_ledger.dart';

class CustomerDraft {
  final String? id;
  final String name;
  final String phone;
  final String address;
  final String notes;
  final int creditLimitPiasters;
  final bool isContractor;

  /// Opening debt for a brand-new customer (positive = the customer owes).
  /// Ignored when editing: the balance is protected and server-owned.
  final int openingBalancePiasters;

  const CustomerDraft({
    this.id,
    required this.name,
    this.phone = '',
    this.address = '',
    this.notes = '',
    this.creditLimitPiasters = 0,
    this.isContractor = false,
    this.openingBalancePiasters = 0,
  });

  factory CustomerDraft.fromCustomer(LocalCustomer customer) => CustomerDraft(
        id: customer.id,
        name: customer.name ?? '',
        phone: customer.phone ?? '',
        address: customer.address ?? '',
        notes: customer.notes ?? '',
        creditLimitPiasters: customer.creditLimitPiasters,
        isContractor: customer.isContractor,
      );
}

/// Local customer directory: search, create/edit (mirrored to the server by a
/// `sync_party` outbox event) and per-customer history.
class CustomerDirectoryService {
  final Phase1Database db;
  final String Function() newId;
  final DateTime Function() nowUtc;

  CustomerDirectoryService({
    required this.db,
    String Function()? newId,
    DateTime Function()? nowUtc,
  })  : newId = newId ?? (() => const Uuid().v4()),
        nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<List<LocalCustomer>> search(String query, {int limit = 500}) {
    final select = db.select(db.localCustomers)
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

  Future<LocalCustomer> byId(String id) =>
      (db.select(db.localCustomers)..where((t) => t.id.equals(id))).getSingle();

  Future<LocalCustomer> save(CustomerDraft draft) async {
    final name = draft.name.trim();
    if (name.isEmpty) {
      throw const ValidationFailure('اسم العميل مطلوب.');
    }
    if (draft.creditLimitPiasters < 0) {
      throw const ValidationFailure('حد الائتمان لا يمكن أن يكون سالباً.');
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
      await db.into(db.localCustomers).insertOnConflictUpdate(
            LocalCustomersCompanion(
              id: Value(id),
              name: Value(name),
              phone: Value(phone),
              address: Value(address),
              notes: Value(notes),
              creditLimitPiasters: Value(draft.creditLimitPiasters),
              isContractor: Value(draft.isContractor),
              // Opening debt only for a new customer; edits never touch the
              // protected balance.
              balancePiasters: isNew && draft.openingBalancePiasters != 0
                  ? Value(draft.openingBalancePiasters)
                  : const Value.absent(),
              lastActivityAt: Value(nowUtc()),
            ),
          );
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              // One outbox transaction per event (the party id is in the
              // payload); reusing the party id would break later edits.
              clientTxUuid: newId(),
              eventType: 'sync_party',
              payloadJson: jsonEncode({
                'party_type': 'customer',
                'id': id,
                'name': name,
                'phone': phone,
                'address': address,
                'notes': notes,
                'credit_limit_piasters': draft.creditLimitPiasters,
                'is_contractor': draft.isContractor,
                'opening_balance_piasters':
                    isNew ? draft.openingBalancePiasters : null,
              }),
              createdAt: nowUtc(),
            ),
          );
    });
    return byId(id);
  }

  Future<List<LocalSalesInvoice>> invoicesFor(String customerId) =>
      (db.select(db.localSalesInvoices)
            ..where((t) => t.customerId.equals(customerId))
            ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
            ..limit(50))
          .get();

  Future<List<LocalSalesPayment>> paymentsFor(String customerId) =>
      (db.select(db.localSalesPayments)
            ..where((t) => t.customerId.equals(customerId))
            ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
            ..limit(50))
          .get();

  Future<List<LocalSalesReturn>> returnsFor(String customerId) async {
    final invoiceIds = await (db.select(db.localSalesInvoices)
          ..where((t) => t.customerId.equals(customerId)))
        .get()
        .then((rows) => rows.map((row) => row.id).toList());
    if (invoiceIds.isEmpty) return const [];
    return (db.select(db.localSalesReturns)
          ..where((t) => t.originalInvoiceId.isIn(invoiceIds))
          ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
          ..limit(50))
        .get();
  }

  /// Remaining amount per customer across posted invoices (the debt the
  /// customer actually still owes), including invoices made with a partial
  /// payment that never touched `customers.balance_piasters`.
  /// Open debt per customer, derived from the immutable invoices minus
  /// allocations and return debt reductions.
  Future<Map<String, int>> outstandingByCustomer() async {
    final rows = await (db.select(db.localSalesInvoices)
          ..where((t) =>
              t.customerId.isNotNull() & t.status.equals('posted')))
        .get();
    final result = <String, int>{};
    for (final row in rows) {
      final open = await openAmountOf(db, row);
      if (open <= 0) continue;
      result.update(
        row.customerId!,
        (value) => value + open,
        ifAbsent: () => open,
      );
    }
    return result;
  }

  Future<int> outstandingFor(String customerId) async {
    final rows = await (db.select(db.localSalesInvoices)
          ..where((t) =>
              t.customerId.equals(customerId) & t.status.equals('posted')))
        .get();
    var total = 0;
    for (final row in rows) {
      total += await openAmountOf(db, row);
    }
    return total;
  }
}
