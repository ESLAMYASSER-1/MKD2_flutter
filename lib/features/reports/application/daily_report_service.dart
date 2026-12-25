import '../../../data/local/phase1_db.dart';

class ProductSalesLine {
  final String productId;
  final String productName;
  final int quantityThousandths;
  final int totalPiasters;

  const ProductSalesLine({
    required this.productId,
    required this.productName,
    required this.quantityThousandths,
    required this.totalPiasters,
  });
}

/// One day, one branch summary built from the local mirror.
class DailyReport {
  final DateTime day;
  final String branchId;
  final int salesCount;
  final int salesTotalPiasters;
  final int salesPaidPiasters;
  final int salesRemainingPiasters;
  final int returnsCount;
  final int returnsTotalPiasters;
  final int returnsCashRefundPiasters;
  final int customerPaymentsPiasters;
  final int purchasesCount;
  final int purchasesTotalPiasters;
  final int purchasesPaidPiasters;
  final int depositPaidPiasters;
  final int cashInPiasters;
  final int cashOutPiasters;
  final int cancellationsCount;
  final List<ProductSalesLine> topProducts;

  const DailyReport({
    required this.day,
    required this.branchId,
    required this.salesCount,
    required this.salesTotalPiasters,
    required this.salesPaidPiasters,
    required this.salesRemainingPiasters,
    required this.returnsCount,
    required this.returnsTotalPiasters,
    required this.returnsCashRefundPiasters,
    required this.customerPaymentsPiasters,
    required this.purchasesCount,
    required this.purchasesTotalPiasters,
    required this.purchasesPaidPiasters,
    required this.depositPaidPiasters,
    required this.cashInPiasters,
    required this.cashOutPiasters,
    required this.cancellationsCount,
    required this.topProducts,
  });

  /// Physical/electronic cash net for the day.
  int get netCashPiasters => cashInPiasters - cashOutPiasters;

  int get grossProfitProxyPiasters => salesTotalPiasters - returnsTotalPiasters;
}

class DailyReportService {
  final Phase1Database db;

  const DailyReportService(this.db);

  Future<DailyReport> build({
    required String branchId,
    required DateTime day,
  }) async {
    final start = DateTime.utc(day.year, day.month, day.day);
    final end = start.add(const Duration(days: 1));
    bool inDay(DateTime? value) =>
        value != null && !value.isBefore(start) && value.isBefore(end);

    final invoices = await (db.select(db.localSalesInvoices)
          ..where((t) => t.branchId.equals(branchId)))
        .get();
    final dayInvoices = invoices
        .where((invoice) =>
            inDay(invoice.clientCreatedAt) &&
            invoice.status != 'reversed' &&
            invoice.status != 'voided' &&
            invoice.saleType != 'reversal' &&
            invoice.saleType != 'deposit_reservation')
        .toList();
    final deposits = invoices
        .where((invoice) =>
            inDay(invoice.clientCreatedAt) &&
            invoice.status != 'reversed' &&
            invoice.status != 'voided' &&
            invoice.saleType == 'deposit_reservation')
        .toList();
    final reversals = invoices
        .where((invoice) =>
            inDay(invoice.clientCreatedAt) && invoice.saleType == 'reversal')
        .toList();

    final returns = (await (db.select(db.localSalesReturns)
              ..where((t) => t.receivingBranchId.equals(branchId)))
            .get())
        .where((row) => inDay(row.clientCreatedAt))
        .toList();
    final payments = (await (db.select(db.localSalesPayments)
              ..where((t) => t.branchId.equals(branchId)))
            .get())
        .where((row) => inDay(row.clientCreatedAt))
        .toList();
    final purchases = (await (db.select(db.localPurchases)
              ..where((t) => t.branchId.equals(branchId)))
            .get())
        .where((row) => inDay(row.clientCreatedAt))
        .toList();
    final cash = (await (db.select(db.localCashboxMovements)
              ..where((t) => t.branchId.equals(branchId)))
            .get())
        .where((row) => inDay(row.createdAt))
        .toList();

    final invoiceIds = {for (final invoice in dayInvoices) invoice.id};
    final items = invoiceIds.isEmpty
        ? const <LocalSalesInvoiceItem>[]
        : await (db.select(db.localSalesInvoiceItems)
              ..where((t) => t.invoiceId.isIn(invoiceIds.toList())))
            .get();
    final products = await db.select(db.localProducts).get();
    final productNames = {for (final p in products) p.id: p.name};
    final grouped = <String, (int qty, int total)>{};
    for (final item in items) {
      final current = grouped[item.productId] ?? (0, 0);
      grouped[item.productId] = (
        current.$1 + item.qtyThousandths,
        current.$2 + item.lineTotalPiasters,
      );
    }
    final top = grouped.entries.toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));

    int sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);

    return DailyReport(
      day: start,
      branchId: branchId,
      salesCount: dayInvoices.length,
      salesTotalPiasters: sum(dayInvoices.map((i) => i.totalPiasters)),
      salesPaidPiasters: sum(dayInvoices.map((i) => i.paidPiasters)),
      salesRemainingPiasters: sum(dayInvoices.map((i) => i.remainingPiasters)),
      returnsCount: returns.length,
      returnsTotalPiasters: sum(returns.map((r) => r.totalReturnPiasters)),
      returnsCashRefundPiasters:
          sum(returns.map((r) => r.cashRefundPiasters)),
      customerPaymentsPiasters: sum(payments.map((p) => p.amountPiasters)),
      purchasesCount: purchases.length,
      purchasesTotalPiasters: sum(purchases.map((p) => p.totalPiasters)),
      purchasesPaidPiasters: sum(purchases.map((p) => p.paidPiasters)),
      depositPaidPiasters: sum(deposits.map((i) => i.paidPiasters)),
      cashInPiasters: sum(cash
          .where((m) => m.direction == 'in')
          .map((m) => m.amountPiasters)),
      cashOutPiasters: sum(cash
          .where((m) => m.direction == 'out')
          .map((m) => m.amountPiasters)),
      cancellationsCount: reversals.length,
      topProducts: [
        for (final entry in top.take(5))
          ProductSalesLine(
            productId: entry.key,
            productName: productNames[entry.key] ?? entry.key,
            quantityThousandths: entry.value.$1,
            totalPiasters: entry.value.$2,
          ),
      ],
    );
  }
}
