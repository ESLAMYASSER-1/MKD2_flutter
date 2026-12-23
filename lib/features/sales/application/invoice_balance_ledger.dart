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

/// Amount still owed on an invoice, derived from the immutable document:
/// `total - paid at sale - collections - return debt reductions`.
///
/// The original invoice row is never rewritten by a collection or a return;
/// the receipts and return documents are the source of the settlement.
Future<int> openAmountOf(Phase1Database db, LocalSalesInvoice invoice) async {
  // A cancelled invoice and its reversal counter-document have nothing left
  // to settle and must never be counted as open (or as credit) again.
  if (invoice.status == 'reversed' || invoice.saleType == 'reversal') return 0;
  final allocated = await allocatedToInvoice(db, invoice.id);
  final returned = await returnedAgainstInvoice(db, invoice.id);
  final open =
      invoice.totalPiasters - invoice.paidPiasters - allocated - returned;
  return open < 0 ? 0 : open;
}

/// What the customer actually paid on the invoice so far (sale payment +
/// collections), used by returns to refund the settled amount.
Future<int> settledAmountOf(Phase1Database db, LocalSalesInvoice invoice) async {
  final allocated = await allocatedToInvoice(db, invoice.id);
  return invoice.paidPiasters + allocated;
}
