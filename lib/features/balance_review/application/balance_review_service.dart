import 'package:drift/drift.dart';

import '../../../data/local/phase1_db.dart';

/// One party's stored balance next to what the documents imply.
class PartyBalanceRow {
  final String id;
  final String name;
  final int storedBalancePiasters;
  final int openDocumentsPiasters;
  final int unallocatedPaymentsPiasters;
  final int openDocumentCount;

  const PartyBalanceRow({
    required this.id,
    required this.name,
    required this.storedBalancePiasters,
    required this.openDocumentsPiasters,
    required this.unallocatedPaymentsPiasters,
    required this.openDocumentCount,
  });

  /// What the ledger should read: still-open documents minus money the party
  /// paid that was not allocated to any document (a credit).
  int get expectedBalancePiasters =>
      openDocumentsPiasters - unallocatedPaymentsPiasters;

  /// Positive: the stored balance is higher than the documents justify
  /// (the party appears to owe more). Negative: the balance is lower
  /// (an unexplained credit).
  int get differencePiasters =>
      storedBalancePiasters - expectedBalancePiasters;

  bool get matches => differencePiasters == 0;
}

/// Explains a customer balance: stored value vs open invoices vs unallocated
/// payments. Read-only; the Owner can settle a difference from the page by
/// posting an opening balance entry.
class BalanceReviewService {
  final Phase1Database db;

  const BalanceReviewService(this.db);

  Future<List<PartyBalanceRow>> customers() async {
    final customers = await (db.select(db.localCustomers)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .get();
    if (customers.isEmpty) return const [];

    final openByCustomer = <String, (int total, int count)>{};
    final openRows = await db.customSelect(
      """
      select i.customer_id as cid,
             sum(case when i.total_piasters - i.paid_piasters
                        - coalesce(a.alloc, 0) - coalesce(r.ret, 0) > 0
                      then i.total_piasters - i.paid_piasters
                        - coalesce(a.alloc, 0) - coalesce(r.ret, 0)
                      else 0 end) as open_total,
             sum(case when i.total_piasters - i.paid_piasters
                        - coalesce(a.alloc, 0) - coalesce(r.ret, 0) > 0
                      then 1 else 0 end) as open_count
      from local_sales_invoices i
      left join (select invoice_id, sum(amount_piasters) as alloc
                 from local_payment_allocations group by invoice_id) a
        on a.invoice_id = i.id
      left join (select original_invoice_id, sum(debt_reduced_piasters) as ret
                 from local_sales_returns where status = 'posted'
                 group by original_invoice_id) r
        on r.original_invoice_id = i.id
      where i.status = 'posted' and i.customer_id is not null
      group by i.customer_id
      """,
    ).get();
    for (final row in openRows) {
      openByCustomer[row.read<String>('cid')] = (
        row.read<int>('open_total'),
        row.read<int>('open_count'),
      );
    }

    final unallocatedByCustomer = <String, int>{};
    final paymentRows = await db.customSelect(
      """
      select p.customer_id as cid,
             sum(p.amount_piasters) - coalesce(sum(a.alloc), 0) as unallocated
      from local_sales_payments p
      left join (select payment_id, sum(amount_piasters) as alloc
                 from local_payment_allocations group by payment_id) a
        on a.payment_id = p.id
      where p.status = 'posted' and p.direction = 'inflow'
        and p.customer_id is not null
      group by p.customer_id
      """,
    ).get();
    for (final row in paymentRows) {
      unallocatedByCustomer[row.read<String>('cid')] =
          row.read<int>('unallocated');
    }

    final rows = [
      for (final customer in customers)
        PartyBalanceRow(
          id: customer.id,
          name: customer.name ?? customer.id,
          storedBalancePiasters: customer.balancePiasters,
          openDocumentsPiasters: openByCustomer[customer.id]?.$1 ?? 0,
          unallocatedPaymentsPiasters:
              unallocatedByCustomer[customer.id] ?? 0,
          openDocumentCount: openByCustomer[customer.id]?.$2 ?? 0,
        ),
    ];
    // Differences first, then by name.
    rows.sort((a, b) {
      if (a.matches != b.matches) return a.matches ? 1 : -1;
      return a.name.compareTo(b.name);
    });
    return rows;
  }
}
