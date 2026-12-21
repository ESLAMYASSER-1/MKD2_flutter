import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/reports/application/daily_report_service.dart';

void main() {
  late Phase1Database db;
  final day = DateTime.utc(2026, 12, 21);
  final dayTime = DateTime.utc(2026, 12, 21, 10);

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    for (final (id, branch, total, paid, remaining, saleType, createdAt) in [
      ('INV-1', 'B1', 10000, 6000, 4000, 'standard', dayTime),
      ('INV-2', 'B1', 5000, 5000, 0, 'standard', dayTime),
      ('INV-3', 'B1', 7000, 7000, 0, 'standard',
          DateTime.utc(2026, 12, 20, 10)),
      ('INV-4', 'B2', 8000, 8000, 0, 'standard', dayTime),
      ('INV-5', 'B1', 20000, 5000, 15000, 'deposit_reservation', dayTime),
      ('INV-6', 'B1', -3000, -3000, 0, 'reversal', dayTime),
    ]) {
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: id,
              clientTxUuid: 'TX-$id',
              invoiceNumber: id,
              branchId: branch,
              totalPiasters: total,
              paidPiasters: paid,
              remainingPiasters: Value(remaining),
              saleType: Value(saleType),
              clientCreatedAt: createdAt,
            ),
          );
    }
    for (final (id, invoiceId, productId, qty, total) in [
      ('I-1', 'INV-1', 'P1', 2000, 6000),
      ('I-2', 'INV-1', 'P2', 1000, 4000),
      ('I-3', 'INV-2', 'P2', 500, 5000),
    ]) {
      await db.into(db.localSalesInvoiceItems).insert(
            LocalSalesInvoiceItemsCompanion.insert(
              id: id,
              invoiceId: invoiceId,
              productId: productId,
              qtyThousandths: qty,
              unitPricePiasters: 1000,
              lineTotalPiasters: total,
            ),
          );
    }
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'مفتاح',
            sellingPricePiasters: 1000,
          ),
        );
    await db.into(db.localSalesReturns).insert(
          LocalSalesReturnsCompanion.insert(
            id: 'RET-1',
            receivingBranchId: const Value('B1'),
            totalReturnPiasters: const Value(2000),
            cashRefundPiasters: const Value(1000),
            clientCreatedAt: Value(dayTime),
          ),
        );
    await db.into(db.localSalesPayments).insert(
          LocalSalesPaymentsCompanion.insert(
            id: 'PAY-1',
            branchId: const Value('B1'),
            amountPiasters: const Value(3000),
            clientCreatedAt: Value(dayTime),
          ),
        );
    await db.into(db.localPurchases).insert(
          LocalPurchasesCompanion.insert(
            id: 'PUR-1',
            branchId: const Value('B1'),
            totalPiasters: const Value(9000),
            paidPiasters: const Value(4000),
            clientCreatedAt: Value(dayTime),
          ),
        );
    for (final (id, direction, amount) in [
      ('M-1', 'in', 1000),
      ('M-2', 'out', 400),
    ]) {
      await db.into(db.localCashboxMovements).insert(
            LocalCashboxMovementsCompanion.insert(
              id: id,
              branchId: const Value('B1'),
              direction: Value(direction),
              amountPiasters: Value(amount),
              createdAt: Value(dayTime),
            ),
          );
    }
  });

  tearDown(() => db.close());

  test('daily report aggregates one branch and one day', () async {
    final report = await DailyReportService(db).build(
      branchId: 'B1',
      day: day,
    );

    expect(report.salesCount, 2);
    expect(report.salesTotalPiasters, 15000);
    expect(report.salesPaidPiasters, 11000);
    expect(report.salesRemainingPiasters, 4000);
    expect(report.depositPaidPiasters, 5000);
    expect(report.cancellationsCount, 1);
    expect(report.returnsCount, 1);
    expect(report.returnsTotalPiasters, 2000);
    expect(report.returnsCashRefundPiasters, 1000);
    expect(report.customerPaymentsPiasters, 3000);
    expect(report.purchasesCount, 1);
    expect(report.purchasesTotalPiasters, 9000);
    expect(report.purchasesPaidPiasters, 4000);
    expect(report.cashInPiasters, 1000);
    expect(report.cashOutPiasters, 400);
    expect(report.netCashPiasters, 600);
  });

  test('top products are ordered by sales value', () async {
    final report = await DailyReportService(db).build(
      branchId: 'B1',
      day: day,
    );
    expect(report.topProducts.first.productId, 'P2');
    expect(report.topProducts.first.totalPiasters, 9000);
    expect(report.topProducts.first.quantityThousandths, 1500);
    expect(report.topProducts.last.productId, 'P1');
  });

  test('another day has no sales', () async {
    final report = await DailyReportService(db).build(
      branchId: 'B1',
      day: DateTime.utc(2026, 12, 22),
    );
    expect(report.salesCount, 0);
    expect(report.topProducts, isEmpty);
  });
}
