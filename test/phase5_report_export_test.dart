import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shop_manager/core/printing/phase1_arabic_print.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/reports/application/period_report_service.dart';
import 'package:shop_manager/features/reports/application/report_exporter.dart';

void main() {
  late Phase1Database db;
  final day = DateTime.utc(2026, 12, 15, 10);

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    await db.into(db.localBranches).insert(
          LocalBranchesCompanion.insert(id: 'B1', code: 'B-1', name: 'الرئيسي'),
        );
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'Widget, big',
            sellingPricePiasters: 10000,
          ),
        );
    await db.into(db.localSalesInvoices).insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV-1',
            clientTxUuid: 'TX-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            totalPiasters: 20000,
            paidPiasters: 10000,
            remainingPiasters: const Value(10000),
            clientCreatedAt: day,
          ),
        );
    await db.into(db.localSalesInvoiceItems).insert(
          LocalSalesInvoiceItemsCompanion.insert(
            id: 'II1',
            invoiceId: 'INV-1',
            productId: 'P1',
            qtyThousandths: 2000,
            unitPricePiasters: 10000,
            lineTotalPiasters: 20000,
          ),
        );
    await db.into(db.localSalesInvoiceItemCosts).insert(
          LocalSalesInvoiceItemCostsCompanion.insert(
            invoiceItemId: 'II1',
            costPiastersAtSale: const Value(8000),
          ),
        );
    await db.into(db.localSalesPayments).insert(
          LocalSalesPaymentsCompanion.insert(
            id: 'PAY1',
            branchId: const Value('B1'),
            amountPiasters: const Value(5000),
            clientCreatedAt: Value(day),
          ),
        );
    await db.into(db.localExpenses).insert(
          LocalExpensesCompanion.insert(
            id: 'EXP1',
            branchId: const Value('B1'),
            amountPiasters: const Value(1000),
            expenseDate: Value(day),
          ),
        );
  });

  tearDown(() => db.close());

  Future<PeriodReport> report() => PeriodReportService(db).build(
        branchId: 'B1',
        from: day,
        to: day,
      );

  test('CSV export contains the metrics, tables and escaped cells',
      () async {
    final csv = ReportExporter.periodReportCsv(await report());

    expect(csv, contains('تقرير الفرع,B1'));
    expect(csv, contains('المبيعات - الإجمالي,200.00'));
    expect(csv, contains('المدفوع,100.00'));
    expect(csv, contains('تحصيلات العملاء,50.00'));
    expect(csv, contains('المصروفات التشغيلية,10.00'));
    expect(csv, contains('الربح الإجمالي'));
    // The product name contains a comma, so the cell is quoted.
    expect(csv, contains('"Widget, big",2.0,200.00'));
    expect(csv, contains('مقارنة الفروع'));
  });

  test('PDF report data mirrors the metrics and renders', () async {
    final period = await report();
    final data = ReportExporter.pdfDocumentData(
      period,
      storeName: 'مدير المتجر',
      branchName: 'B-1 - الرئيسي',
      generatedAtLabel: '2026-12-22 10:00',
    );
    expect(data.metrics, isNotEmpty);
    expect(data.tables.first.title, 'أكثر الأصناف مبيعاً');
    expect(data.rangeLabel, contains('2026-12-15'));

    final generator = Phase1ArabicPdfGenerator(
      regularFont: pw.Font.ttf(
        (await File('assets/fonts/NotoSansArabic-Regular.ttf').readAsBytes())
            .buffer
            .asByteData(),
      ),
      boldFont: pw.Font.ttf(
        (await File('assets/fonts/NotoSansArabic-Bold.ttf').readAsBytes())
            .buffer
            .asByteData(),
      ),
      fallbackFont: pw.Font.ttf(
        (await File('assets/fonts/NotoSans-Regular.ttf').readAsBytes())
            .buffer
            .asByteData(),
      ),
    );
    final pdf = await generator.buildReportA4Pdf(data);
    expect(pdf.length, greaterThan(3000));

    final changed = Phase1ReportDocumentData(
      storeName: data.storeName,
      branchName: data.branchName,
      title: data.title,
      rangeLabel: data.rangeLabel,
      generatedAtLabel: data.generatedAtLabel,
      metrics: const [Phase1ReportMetric('المبيعات', '999.99')],
    );
    final otherPdf = await generator.buildReportA4Pdf(changed);
    expect(otherPdf, isNot(equals(pdf)));
  });
}
