import 'package:drift/drift.dart';

import '../../../data/local/phase1_db.dart';

/// Collections allocated to an invoice (its receipts).
Future<int> allocatedToInvoice(Phase1Database db, String invoiceId) async {
  final rows = await (db.select(db.localPaymentAllocations)
        ..where((t) => t.invoiceId.equals(invoiceId)))
      .get();
  return rows.fold<int>(0, (sum, row) => sum + row.amountPiasters);
}

/// Debt reduced by posted returns of an invoice.
Future<int> returnedAgainstInvoice(Phase1Database db, String invoiceId) async {
  final rows = await (db.select(db.localSalesReturns)
        ..where(
          (t) =>
              t.originalInvoiceId.equals(invoiceId) &
              t.status.equals('posted'),
        ))
      .get();
  return rows.fold<int>(0, (sum, row) => sum + row.debtReducedPiasters);
}

/// Amount still owed on an invoice.
///
/// When synced from the server (`syncSeq > 0`), `invoice.remainingPiasters`
/// already reflects all server-committed allocations and return debt
/// reductions; only still-unsynced local allocations/returns (`syncSeq == 0`)
/// are subtracted so we never double-count server-recomputed settlements.
Future<int> openAmountOf(Phase1Database db, LocalSalesInvoice invoice) async {
  // A cancelled invoice and its reversal counter-document have nothing left
  // to settle and must never be counted as open (or as credit) again.
  if (invoice.status == 'reversed' ||
      invoice.status == 'cancelled' ||
      invoice.saleType == 'reversal') {
    return 0;
  }
  if (invoice.syncSeq > 0) {
    final unsyncedAlloc = await _unsyncedAllocatedToInvoice(db, invoice.id);
    final unsyncedRet = await _unsyncedReturnedAgainstInvoice(db, invoice.id);
    final open = invoice.remainingPiasters - unsyncedAlloc - unsyncedRet;
    return open < 0 ? 0 : open;
  }
  final allocated = await allocatedToInvoice(db, invoice.id);
  final returned = await returnedAgainstInvoice(db, invoice.id);
  final open =
      invoice.totalPiasters - invoice.paidPiasters - allocated - returned;
  return open < 0 ? 0 : open;
}

Future<int> _unsyncedAllocatedToInvoice(
  Phase1Database db,
  String invoiceId,
) async {
  final allocs = await (db.select(db.localPaymentAllocations)
        ..where((t) => t.invoiceId.equals(invoiceId) & t.syncSeq.equals(0)))
      .get();
  if (allocs.isEmpty) return 0;
  var sum = 0;
  for (final a in allocs) {
    final pay = await (db.select(db.localSalesPayments)
          ..where((t) => t.id.equals(a.paymentId)))
        .getSingleOrNull();
    if (pay == null || pay.syncSeq == 0) {
      sum += a.amountPiasters;
    }
  }
  return sum;
}

Future<int> _unsyncedReturnedAgainstInvoice(
  Phase1Database db,
  String invoiceId,
) async {
  final rows = await (db.select(db.localSalesReturns)
        ..where(
          (t) =>
              t.originalInvoiceId.equals(invoiceId) &
              t.status.equals('posted') &
              t.syncSeq.equals(0),
        ))
      .get();
  return rows.fold<int>(0, (sum, row) => sum + row.debtReducedPiasters);
}

/// What the customer actually paid on the invoice so far (sale payment +
/// collections), used by returns to refund the settled amount.
Future<int> settledAmountOf(Phase1Database db, LocalSalesInvoice invoice) async {
  if (invoice.syncSeq > 0) {
    final unsyncedAlloc = await _unsyncedAllocatedToInvoice(db, invoice.id);
    return invoice.paidPiasters + unsyncedAlloc;
  }
  final allocated = await allocatedToInvoice(db, invoice.id);
  return invoice.paidPiasters + allocated;
}
