import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/reports/application/period_report_service.dart';

void main() {
  late Phase1Database db;
  final day1 = DateTime.utc(2026, 12, 15, 10);
  final day2 = DateTime.utc(2026, 12, 16, 10);

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    await db
        .into(db.localBranches)
        .insert(
          LocalBranchesCompanion.insert(id: 'B1', code: 'B-1', name: 'الرئيسي'),
        );
    await db
        .into(db.localBranches)
        .insert(
          LocalBranchesCompanion.insert(id: 'B2', code: 'B-2', name: 'الثاني'),
        );
    for (final product in [
      (id: 'P1', code: 'P-1', name: 'صنف أ'),
      (id: 'P2', code: 'P-2', name: 'صنف ب'),
      (id: 'P3', code: 'P-3', name: 'صنف راكد'),
    ]) {
      await db
          .into(db.localProducts)
          .insert(
            LocalProductsCompanion.insert(
              id: product.id,
              code: product.code,
              name: product.name,
              sellingPricePiasters: 10000,
            ),
          );
    }
    await db
        .into(db.localBranchStock)
        .insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(5000),
          ),
        );
    await db
        .into(db.localBranchStock)
        .insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P2',
            serverQuantityThousandths: const Value(2000),
          ),
        );
    await db
        .into(db.localBranchStock)
        .insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P3',
            serverQuantityThousandths: const Value(7000),
          ),
        );
    await db
        .into(db.localBranchStockCosts)
        .insert(
          LocalBranchStockCostsCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            wacPiasters: const Value(1000),
          ),
        );
    await db
        .into(db.localBranchStockCosts)
        .insert(
          LocalBranchStockCostsCompanion.insert(
            branchId: 'B1',
            productId: 'P2',
            wacPiasters: const Value(500),
          ),
        );

    await db
        .into(db.localCustomers)
        .insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            balancePiasters: const Value(5000),
          ),
        );
    await db
        .into(db.localCustomers)
        .insert(
          LocalCustomersCompanion.insert(
            id: 'C2',
            balancePiasters: const Value(-1000),
          ),
        );
    await db
        .into(db.localSuppliers)
        .insert(
          LocalSuppliersCompanion.insert(
            id: 'S1',
            balancePiasters: const Value(12000),
          ),
        );
    await db
        .into(db.localSuppliers)
        .insert(
          LocalSuppliersCompanion.insert(
            id: 'S2',
            balancePiasters: const Value(-500),
          ),
        );

    Future<void> invoice({
      required String id,
      required String number,
      required String branchId,
      required int total,
      required int paid,
      required int remaining,
      required DateTime at,
    }) async {
      await db
          .into(db.localSalesInvoices)
          .insert(
            LocalSalesInvoicesCompanion.insert(
              id: id,
              clientTxUuid: 'tx-$id',
              invoiceNumber: number,
              branchId: branchId,
              totalPiasters: total,
              paidPiasters: paid,
              remainingPiasters: Value(remaining),
              clientCreatedAt: at,
            ),
          );
    }

    await invoice(
      id: 'INV1',
      number: 'INV-1',
      branchId: 'B1',
      total: 20000,
      paid: 15000,
      remaining: 5000,
      at: day1,
    );
    await invoice(
      id: 'INV2',
      number: 'INV-2',
      branchId: 'B1',
      total: 10000,
      paid: 10000,
      remaining: 0,
      at: day2,
    );
    await invoice(
      id: 'INV3',
      number: 'INV-3',
      branchId: 'B2',
      total: 30000,
      paid: 30000,
      remaining: 0,
      at: day1,
    );

    await db
        .into(db.localSalesInvoiceItems)
        .insert(
          LocalSalesInvoiceItemsCompanion.insert(
            id: 'II1',
            invoiceId: 'INV1',
            productId: 'P1',
            qtyThousandths: 3000,
            unitPricePiasters: 5000,
            lineTotalPiasters: 15000,
          ),
        );
    await db
        .into(db.localSalesInvoiceItems)
        .insert(
          LocalSalesInvoiceItemsCompanion.insert(
            id: 'II2',
            invoiceId: 'INV1',
            productId: 'P2',
            qtyThousandths: 1000,
            unitPricePiasters: 5000,
            lineTotalPiasters: 5000,
          ),
        );
    await db
        .into(db.localSalesInvoiceItemCosts)
        .insert(
          LocalSalesInvoiceItemCostsCompanion.insert(
            invoiceItemId: 'II1',
            costPiastersAtSale: const Value(6000),
          ),
        );
    await db
        .into(db.localSalesInvoiceItemCosts)
        .insert(
          LocalSalesInvoiceItemCostsCompanion.insert(
            invoiceItemId: 'II2',
            costPiastersAtSale: const Value(1000),
          ),
        );

    await db
        .into(db.localSalesReturns)
        .insert(
          LocalSalesReturnsCompanion.insert(
            id: 'RET1',
            receivingBranchId: const Value('B1'),
            totalReturnPiasters: const Value(2000),
            cashRefundPiasters: const Value(500),
            clientCreatedAt: Value(day1),
          ),
        );
    await db
        .into(db.localSalesPayments)
        .insert(
          LocalSalesPaymentsCompanion.insert(
            id: 'PAY1',
            branchId: const Value('B1'),
            amountPiasters: const Value(4000),
            clientCreatedAt: Value(day1),
          ),
        );
    await db
        .into(db.localPurchases)
        .insert(
          LocalPurchasesCompanion.insert(
            id: 'PUR1',
            branchId: const Value('B1'),
            totalPiasters: const Value(12000),
            paidPiasters: const Value(8000),
            clientCreatedAt: Value(day1),
          ),
        );
    await db
        .into(db.localExpenses)
        .insert(
          LocalExpensesCompanion.insert(
            id: 'EXP1',
            branchId: const Value('B1'),
            amountPiasters: const Value(3000),
            expenseDate: Value(day1),
          ),
        );
    await db
        .into(db.localExpenses)
        .insert(
          LocalExpensesCompanion.insert(
            id: 'EXP2',
            branchId: const Value('B1'),
            amountPiasters: const Value(9999),
            expenseDate: Value(day1),
            status: const Value('reversed'),
          ),
        );
    await db
        .into(db.localCashboxMovements)
        .insert(
          LocalCashboxMovementsCompanion.insert(
            id: 'M1',
            branchId: const Value('B1'),
            direction: const Value('in'),
            amountPiasters: const Value(15000),
            paymentMethod: const Value('cash'),
            createdAt: Value(day1),
          ),
        );
    await db
        .into(db.localCashboxMovements)
        .insert(
          LocalCashboxMovementsCompanion.insert(
            id: 'M2',
            branchId: const Value('B1'),
            direction: const Value('out'),
            amountPiasters: const Value(8000),
            paymentMethod: const Value('cash'),
            createdAt: Value(day1),
          ),
        );
    await db
        .into(db.localCashboxMovements)
        .insert(
          LocalCashboxMovementsCompanion.insert(
            id: 'M3',
            branchId: const Value('B1'),
            direction: const Value('in'),
            amountPiasters: const Value(2000),
            paymentMethod: const Value('instapay'),
            createdAt: Value(day1),
          ),
        );
  });

  tearDown(() => db.close());

  test('period report aggregates the range, debts and branches', () async {
    final report = await PeriodReportService(db)
        .build(branchId: 'B1', from: day1, to: day1);

    expect(report.salesCount, 1);
    expect(report.salesTotalPiasters, 20000);
    expect(report.salesPaidPiasters, 15000);
    expect(report.salesRemainingPiasters, 5000);
    expect(report.returnsCount, 1);
    expect(report.returnsTotalPiasters, 2000);
    expect(report.returnsCashRefundPiasters, 500);
    expect(report.customerPaymentsPiasters, 4000);
    expect(report.purchasesCount, 1);
    expect(report.purchasesTotalPiasters, 12000);
    expect(report.purchasesPaidPiasters, 8000);
    expect(report.expensesTotalPiasters, 3000);

    expect(report.cashInPiasters, 17000);
    expect(report.cashOutPiasters, 8000);
    expect(report.netCashPiasters, 9000);
    expect(report.cashNetByMethod['cash'], 7000);
    expect(report.cashNetByMethod['instapay'], 2000);

    expect(report.hasCostData, isTrue);
    expect(report.cogsPiasters, 7000);
    expect(report.grossProfitPiasters, 11000);
    expect(report.netProfitProxyPiasters, 8000);

    expect(report.topProducts, hasLength(2));
    expect(report.topProducts.first.productName, 'صنف أ');
    expect(report.topProducts.first.totalPiasters, 15000);
    expect(report.slowMovers.single.productName, 'صنف راكد');

    expect(report.customerDebtTotalPiasters, 5000);
    expect(report.supplierDebtTotalPiasters, 12000);
    expect(report.inventoryValuePiasters, 6000);

    expect(report.branchComparison, hasLength(2));
    expect(report.branchComparison.first.branchId, 'B2');
    expect(report.branchComparison.first.salesTotalPiasters, 30000);
    expect(report.branchComparison.last.branchId, 'B1');
  });

  test('period report spans a second day and stays branch scoped', () async {
    final report = await PeriodReportService(db)
        .build(branchId: 'B1', from: day1, to: day2);
    expect(report.salesCount, 2);
    expect(report.salesTotalPiasters, 30000);
  });
}
