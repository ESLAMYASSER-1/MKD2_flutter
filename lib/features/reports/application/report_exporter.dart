import '../../../core/printing/phase1_arabic_print.dart';
import 'period_report_service.dart';

/// Turns a [PeriodReport] into an Excel-friendly CSV and a printable PDF
/// document. The caller writes the files (CSV with a UTF-8 BOM for Arabic).
class ReportExporter {
  const ReportExporter._();

  static String periodReportCsv(PeriodReport report) {
    final rows = <List<String>>[
      [
        'تقرير الفرع',
        report.branchId,
        'من',
        _date(report.from),
        'إلى',
        _date(report.to),
      ],
      const [],
      const ['البند', 'القيمة'],
      ['المبيعات - عدد الفواتير', '${report.salesCount}'],
      ['المبيعات - الإجمالي', _egp(report.salesTotalPiasters)],
      ['المبيعات - المدفوع', _egp(report.salesPaidPiasters)],
      ['المبيعات - المتبقي', _egp(report.salesRemainingPiasters)],
      ['المرتجعات - الإجمالي', _egp(report.returnsTotalPiasters)],
      ['المرتجعات - استرداد نقدي', _egp(report.returnsCashRefundPiasters)],
      ['تحصيلات العملاء', _egp(report.customerPaymentsPiasters)],
      ['المشتريات - الإجمالي', _egp(report.purchasesTotalPiasters)],
      ['المشتريات - المدفوع', _egp(report.purchasesPaidPiasters)],
      ['المصروفات التشغيلية', _egp(report.expensesTotalPiasters)],
      ['عربون الحجوزات', _egp(report.depositPaidPiasters)],
      ['إلغاءات الفواتير', '${report.cancellationsCount}'],
      ['النقدية الداخلة', _egp(report.cashInPiasters)],
      ['النقدية الخارجة', _egp(report.cashOutPiasters)],
      ['صافي النقدية', _egp(report.netCashPiasters)],
      if (report.hasCostData) ...[
        ['تكلفة المبيعات', _egp(report.cogsPiasters)],
        ['الربح الإجمالي', _egp(report.grossProfitPiasters)],
        ['صافي تقديري بعد المصروفات', _egp(report.netProfitProxyPiasters)],
      ],
      ['مديونية العملاء', _egp(report.customerDebtTotalPiasters)],
      ['مستحقات الموردين', _egp(report.supplierDebtTotalPiasters)],
      ['قيمة المخزون', _egp(report.inventoryValuePiasters)],
      const [],
      const ['توزيع النقدية', 'الوسيلة', 'الصافي'],
      for (final entry in report.cashNetByMethod.entries)
        ['النقدية', entry.key, _egp(entry.value)],
      const [],
      const ['أكثر الأصناف مبيعاً', 'الكمية', 'القيمة'],
      for (final line in report.topProducts)
        [line.productName, '${line.quantityThousandths / 1000}',
          _egp(line.totalPiasters)],
      const [],
      const ['أصناف راكدة', 'الكمية بالمخزن'],
      for (final line in report.slowMovers)
        [line.productName, '${line.quantityThousandths / 1000}'],
      const [],
      const ['مقارنة الفروع', 'الفواتير', 'المبيعات'],
      for (final branch in report.branchComparison)
        [branch.branchName, '${branch.salesCount}',
          _egp(branch.salesTotalPiasters)],
    ];
    return rows
        .map((row) => row.map(_cell).join(','))
        .join('\r\n');
  }

  static Phase1ReportDocumentData pdfDocumentData(
    PeriodReport report, {
    required String storeName,
    required String branchName,
    required String generatedAtLabel,
  }) {
    return Phase1ReportDocumentData(
      storeName: storeName,
      branchName: branchName,
      title: 'تقرير المبيعات والخزينة',
      rangeLabel: '${_date(report.from)} - ${_date(report.to)}',
      generatedAtLabel: generatedAtLabel,
      metrics: [
        Phase1ReportMetric('المبيعات', _egp(report.salesTotalPiasters),
            '${report.salesCount} فاتورة • مدفوع ${_egp(report.salesPaidPiasters)}'),
        Phase1ReportMetric('المرتجعات', _egp(report.returnsTotalPiasters),
            'استرداد ${_egp(report.returnsCashRefundPiasters)}'),
        Phase1ReportMetric(
            'تحصيلات العملاء', _egp(report.customerPaymentsPiasters)),
        Phase1ReportMetric('المشتريات', _egp(report.purchasesTotalPiasters),
            'مدفوع ${_egp(report.purchasesPaidPiasters)}'),
        Phase1ReportMetric(
            'المصروفات', _egp(report.expensesTotalPiasters)),
        Phase1ReportMetric('عربون الحجوزات', _egp(report.depositPaidPiasters)),
        Phase1ReportMetric('صافي النقدية', _egp(report.netCashPiasters),
            'داخل ${_egp(report.cashInPiasters)} • خارج ${_egp(report.cashOutPiasters)}'),
        if (report.hasCostData) ...[
          Phase1ReportMetric('الربح الإجمالي', _egp(report.grossProfitPiasters),
              'تكلفة المبيعات ${_egp(report.cogsPiasters)}'),
          Phase1ReportMetric(
              'صافي تقديري', _egp(report.netProfitProxyPiasters)),
        ],
        Phase1ReportMetric(
            'مديونية العملاء', _egp(report.customerDebtTotalPiasters)),
        Phase1ReportMetric(
            'مستحقات الموردين', _egp(report.supplierDebtTotalPiasters)),
        Phase1ReportMetric('قيمة المخزون', _egp(report.inventoryValuePiasters)),
      ],
      tables: [
        if (report.topProducts.isNotEmpty)
          Phase1ReportTable(
            title: 'أكثر الأصناف مبيعاً',
            headers: const ['الصنف', 'الكمية', 'القيمة'],
            rows: [
              for (final line in report.topProducts)
                [
                  line.productName,
                  '${line.quantityThousandths / 1000}',
                  _egp(line.totalPiasters),
                ],
            ],
          ),
        if (report.slowMovers.isNotEmpty)
          Phase1ReportTable(
            title: 'أصناف راكدة (لها مخزون بلا مبيعات)',
            headers: const ['الصنف', 'الكمية بالمخزن'],
            rows: [
              for (final line in report.slowMovers)
                [line.productName, '${line.quantityThousandths / 1000}'],
            ],
          ),
        if (report.branchComparison.isNotEmpty)
          Phase1ReportTable(
            title: 'مقارنة الفروع',
            headers: const ['الفرع', 'الفواتير', 'المبيعات'],
            rows: [
              for (final branch in report.branchComparison)
                [
                  branch.branchName,
                  '${branch.salesCount}',
                  _egp(branch.salesTotalPiasters),
                ],
            ],
          ),
      ],
    );
  }

  static String _cell(String value) {
    if (value.contains(',') ||
        value.contains('"') ||
        value.contains('\n')) {
      return '"${value.replaceAll('"', '""')}"';
    }
    return value;
  }

  static String _egp(int piasters) =>
      (piasters / 100).toStringAsFixed(2);

  static String _date(DateTime value) =>
      '${value.year}-${value.month.toString().padLeft(2, '0')}-'
      '${value.day.toString().padLeft(2, '0')}';
}
