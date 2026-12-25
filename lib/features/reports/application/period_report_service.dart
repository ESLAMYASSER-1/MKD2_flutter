import 'dart:math';

import '../../../data/local/phase1_db.dart';

class ReportProductLine {
  final String productId;
  final String productName;
  final int quantityThousandths;
  final int totalPiasters;

  const ReportProductLine({
    required this.productId,
    required this.productName,
    required this.quantityThousandths,
    required this.totalPiasters,
  });
}

class BranchSalesSummary {
  final String branchId;
  final String branchName;
  final int salesCount;
  final int salesTotalPiasters;

  const BranchSalesSummary({
    required this.branchId,
    required this.branchName,
    required this.salesCount,
    required this.salesTotalPiasters,
  });
}

/// One branch over a date range [from, to) built from the local mirror.
class PeriodReport {
  final String branchId;
  final DateTime from;
  final DateTime to;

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
  final int expensesTotalPiasters;
  final int depositPaidPiasters;
  final int cancellationsCount;
  final int cashInPiasters;
  final int cashOutPiasters;
  final Map<String, int> cashNetByMethod;

  /// Owner-only cost data; zero with [hasCostData] false on employee PCs.
  final int cogsPiasters;
  final bool hasCostData;

  final List<ReportProductLine> topProducts;
  final List<ReportProductLine> slowMovers;
  final List<BranchSalesSummary> branchComparison;

  final int customerDebtTotalPiasters;
  final int supplierDebtTotalPiasters;
  final int inventoryValuePiasters;

  const PeriodReport({
    required this.branchId,
    required this.from,
    required this.to,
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
    required this.expensesTotalPiasters,
    required this.depositPaidPiasters,
    required this.cancellationsCount,
    required this.cashInPiasters,
    required this.cashOutPiasters,
    required this.cashNetByMethod,
    required this.cogsPiasters,
    required this.hasCostData,
    required this.topProducts,
    required this.slowMovers,
    required this.branchComparison,
    required this.customerDebtTotalPiasters,
    required this.supplierDebtTotalPiasters,
    required this.inventoryValuePiasters,
  });

  int get netCashPiasters => cashInPiasters - cashOutPiasters;

  int get grossProfitPiasters =>
      salesTotalPiasters - returnsTotalPiasters - cogsPiasters;

  int get netProfitProxyPiasters => grossProfitPiasters - expensesTotalPiasters;
}

/// Range report: sales, returns, collections, purchases, expenses, cash,
/// profit proxy, best sellers, slow movers, debts and branch comparison.
class PeriodReportService {
  final Phase1Database db;

  const PeriodReportService(this.db);

  Future<PeriodReport> build({
    required String branchId,
    required DateTime from,
    required DateTime to,
    int slowMoverLimit = 10,
  }) async {
    final start = DateTime.utc(from.year, from.month, from.day);
    final end = DateTime.utc(
      to.year,
      to.month,
      to.day,
    ).add(const Duration(days: 1));
    bool inRange(DateTime? value) =>
        value != null && !value.isBefore(start) && value.isBefore(end);

    final allInvoices = await db.select(db.localSalesInvoices).get();
    final invoices = allInvoices
        .where(
          (invoice) =>
              invoice.branchId == branchId &&
              inRange(invoice.clientCreatedAt) &&
              invoice.status != 'reversed' &&
              invoice.status != 'voided' &&
              invoice.saleType != 'reversal' &&
              invoice.saleType != 'deposit_reservation',
        )
        .toList();
    final deposits = allInvoices
        .where(
          (invoice) =>
              invoice.branchId == branchId &&
              inRange(invoice.clientCreatedAt) &&
              invoice.status != 'reversed' &&
              invoice.status != 'voided' &&
              invoice.saleType == 'deposit_reservation',
        )
        .toList();
    final reversals = allInvoices
        .where(
          (invoice) =>
              invoice.branchId == branchId &&
              inRange(invoice.clientCreatedAt) &&
              invoice.saleType == 'reversal',
        )
        .toList();

    final returns =
        (await (db.select(
              db.localSalesReturns,
            )..where((t) => t.receivingBranchId.equals(branchId))).get())
            .where((row) => inRange(row.clientCreatedAt))
            .toList();
    final payments =
        (await (db.select(
              db.localSalesPayments,
            )..where((t) => t.branchId.equals(branchId))).get())
            .where((row) => inRange(row.clientCreatedAt))
            .toList();
    final purchases =
        (await (db.select(
              db.localPurchases,
            )..where((t) => t.branchId.equals(branchId))).get())
            .where((row) => inRange(row.clientCreatedAt))
            .toList();
    final expenses =
        (await (db.select(
              db.localExpenses,
            )..where((t) => t.branchId.equals(branchId))).get())
            .where(
              (row) => row.status != 'reversed' && inRange(row.expenseDate),
            )
            .toList();
    final cash =
        (await (db.select(
              db.localCashboxMovements,
            )..where((t) => t.branchId.equals(branchId))).get())
            .where((row) => inRange(row.createdAt))
            .toList();

    final invoiceIds = {for (final invoice in invoices) invoice.id};
    final items = invoiceIds.isEmpty
        ? const <LocalSalesInvoiceItem>[]
        : await (db.select(
            db.localSalesInvoiceItems,
          )..where((t) => t.invoiceId.isIn(invoiceIds.toList()))).get();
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
    final sorted = grouped.entries.toList()
      ..sort((a, b) => b.value.$2.compareTo(a.value.$2));

    // Cost of the sold lines when the Owner cost mirror is present.
    var cogs = 0;
    var hasCostData = false;
    if (items.isNotEmpty) {
      final costs =
          await (db.select(db.localSalesInvoiceItemCosts)..where(
                (t) =>
                    t.invoiceItemId.isIn([for (final item in items) item.id]),
              ))
              .get();
      hasCostData = costs.isNotEmpty;
      cogs = costs.fold(0, (sum, row) => sum + row.costPiastersAtSale);
    }

    // Slow movers: stocked products with no sale in the range.
    final stockRows = await (db.select(
      db.localBranchStock,
    )..where((t) => t.branchId.equals(branchId))).get();
    final soldProductIds = grouped.keys.toSet();
    final slowMovers = [
      for (final stock in stockRows)
        if (!soldProductIds.contains(stock.productId) &&
            stock.serverQuantityThousandths > 0)
          ReportProductLine(
            productId: stock.productId,
            productName: productNames[stock.productId] ?? stock.productId,
            quantityThousandths: stock.serverQuantityThousandths,
            totalPiasters: 0,
          ),
    ]..sort((a, b) => b.quantityThousandths.compareTo(a.quantityThousandths));

    // Branch comparison over the same range.
    final branches = await db.select(db.localBranches).get();
    final branchNames = {
      for (final branch in branches)
        branch.id: '${branch.code} - ${branch.name}',
    };
    final comparison = <BranchSalesSummary>[];
    final branchIds = {
      for (final invoice in allInvoices)
        if (invoice.saleType != 'reversal' &&
            invoice.saleType != 'deposit_reservation' &&
            inRange(invoice.clientCreatedAt))
          invoice.branchId,
    };
    for (final id in branchIds) {
      final rows = allInvoices.where(
        (invoice) =>
            invoice.branchId == id &&
            invoice.saleType != 'reversal' &&
            invoice.saleType != 'deposit_reservation' &&
            inRange(invoice.clientCreatedAt),
      );
      comparison.add(
        BranchSalesSummary(
          branchId: id,
          branchName: branchNames[id] ?? id,
          salesCount: rows.length,
          salesTotalPiasters: rows.fold(
            0,
            (sum, invoice) => sum + invoice.totalPiasters,
          ),
        ),
      );
    }
    comparison.sort(
      (a, b) => b.salesTotalPiasters.compareTo(a.salesTotalPiasters),
    );

    // Balances (mirrors).
    final customers = await db.select(db.localCustomers).get();
    final suppliers = await db.select(db.localSuppliers).get();
    final branchCosts = await (db.select(
      db.localBranchStockCosts,
    )..where((t) => t.branchId.equals(branchId))).get();
    final wacByProduct = {
      for (final cost in branchCosts) cost.productId: cost.wacPiasters,
    };
    final inventoryValue = stockRows.fold<int>(
      0,
      (sum, row) =>
          sum +
          (row.serverQuantityThousandths * (wacByProduct[row.productId] ?? 0) +
                  500) ~/
              1000,
    );

    final cashNetByMethod = <String, int>{};
    var cashIn = 0;
    var cashOut = 0;
    for (final movement in cash) {
      final signed = movement.direction == 'in'
          ? movement.amountPiasters
          : -movement.amountPiasters;
      final method = movement.paymentMethod ?? 'cash';
      cashNetByMethod[method] = (cashNetByMethod[method] ?? 0) + signed;
      if (movement.direction == 'in') {
        cashIn += movement.amountPiasters;
      } else {
        cashOut += movement.amountPiasters;
      }
    }

    int sum(Iterable<int> values) => values.fold(0, (a, b) => a + b);

    return PeriodReport(
      branchId: branchId,
      from: start,
      to: end.subtract(const Duration(days: 1)),
      salesCount: invoices.length,
      salesTotalPiasters: sum(invoices.map((i) => i.totalPiasters)),
      salesPaidPiasters: sum(invoices.map((i) => i.paidPiasters)),
      salesRemainingPiasters: sum(invoices.map((i) => i.remainingPiasters)),
      returnsCount: returns.length,
      returnsTotalPiasters: sum(returns.map((r) => r.totalReturnPiasters)),
      returnsCashRefundPiasters: sum(returns.map((r) => r.cashRefundPiasters)),
      customerPaymentsPiasters: sum(payments.map((p) => p.amountPiasters)),
      purchasesCount: purchases.length,
      purchasesTotalPiasters: sum(purchases.map((p) => p.totalPiasters)),
      purchasesPaidPiasters: sum(purchases.map((p) => p.paidPiasters)),
      expensesTotalPiasters: sum(expenses.map((e) => e.amountPiasters)),
      depositPaidPiasters: sum(deposits.map((i) => i.paidPiasters)),
      cancellationsCount: reversals.length,
      cashInPiasters: cashIn,
      cashOutPiasters: cashOut,
      cashNetByMethod: cashNetByMethod,
      cogsPiasters: cogs,
      hasCostData: hasCostData,
      topProducts: [
        for (final entry in sorted.take(10))
          ReportProductLine(
            productId: entry.key,
            productName: productNames[entry.key] ?? entry.key,
            quantityThousandths: entry.value.$1,
            totalPiasters: entry.value.$2,
          ),
      ],
      slowMovers: slowMovers.take(slowMoverLimit).toList(),
      branchComparison: comparison,
      customerDebtTotalPiasters: customers.fold(
        0,
        (sum, c) => sum + max(0, c.balancePiasters),
      ),
      supplierDebtTotalPiasters: suppliers.fold(
        0,
        (sum, s) => sum + max(0, s.balancePiasters),
      ),
      inventoryValuePiasters: inventoryValue,
    );
  }
}
