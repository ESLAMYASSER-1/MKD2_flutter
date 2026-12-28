import 'dart:convert';
import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';

import '../../../core/printing/arabic_pdf_fonts.dart';
import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../application/period_report_service.dart';
import '../application/report_exporter.dart';

const Map<String, String> _cashMethodLabels = {
  'cash': 'نقدي',
  'bank_transfer': 'تحويل بنكي',
  'instapay': 'إنستاباي',
  'mobile_wallet': 'محفظة إلكترونية',
  'card': 'بطاقة',
  'electronic': 'إلكتروني',
};

/// Owner range report for one branch: sales, returns, collections, purchases,
/// expenses, cash, profit proxy, best sellers, slow movers, debts and branches.
class ReportsPage extends StatefulWidget {
  const ReportsPage({super.key, required this.db, required this.branchId});

  final Phase1Database db;
  final String branchId;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late DateTime _from = DateTime.now();
  late DateTime _to = DateTime.now();
  PeriodReport? _report;
  String _storeName = 'مدير المتجر';
  String _branchLabel = '';
  bool _loading = true;
  bool _exporting = false;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final report = await PeriodReportService(widget.db)
        .build(branchId: widget.branchId, from: _from, to: _to);
    final branch = await (widget.db.select(
      widget.db.localBranches,
    )..where((t) => t.id.equals(widget.branchId))).getSingleOrNull();
    final settings = await widget.db
        .select(widget.db.localInvoiceSettings)
        .get();
    if (!mounted) return;
    setState(() {
      _report = report;
      _branchLabel = branch == null
          ? widget.branchId
          : '${branch.code} - ${branch.name}';
      _storeName =
          settings
              .where((row) => row.branchId == widget.branchId)
              .firstOrNull
              ?.storeName ??
          settings
              .where((row) => row.branchId == null)
              .firstOrNull
              ?.storeName ??
          'مدير المتجر';
      _loading = false;
    });
  }

  void _showMessage(String message) {
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  /// Writes the report to `Documents/MKD2 Reports` and opens it with the
  /// default app (PDF viewer / Excel).
  Future<void> _export({required bool pdf}) async {
    final report = _report;
    if (report == null || _exporting) return;
    setState(() => _exporting = true);
    try {
      final now = DateTime.now();
      String two(int value) => value.toString().padLeft(2, '0');
      final stamp =
          '${now.year}${two(now.month)}${two(now.day)}_'
          '${two(now.hour)}${two(now.minute)}${two(now.second)}';
      final documents = await getApplicationDocumentsDirectory();
      final folder = Directory(p.join(documents.path, 'MKD2 Reports'));
      await folder.create(recursive: true);

      late final File file;
      if (pdf) {
        final generator = await loadArabicPdfGenerator();
        final bytes = await generator.buildReportA4Pdf(
          ReportExporter.pdfDocumentData(
            report,
            storeName: _storeName,
            branchName: _branchLabel.isEmpty ? widget.branchId : _branchLabel,
            generatedAtLabel:
                '${_dayLabel(now)} ${two(now.hour)}:${two(now.minute)}',
          ),
        );
        file = File(p.join(folder.path, 'report_$stamp.pdf'));
        await file.writeAsBytes(bytes);
      } else {
        final csv = ReportExporter.periodReportCsv(report);
        file = File(p.join(folder.path, 'report_$stamp.csv'));
        // BOM so Excel reads the Arabic as UTF-8.
        await file.writeAsString('\uFEFF$csv', encoding: utf8);
      }
      if (!mounted) return;
      _showMessage('تم التصدير: ${file.path}');
      if (Platform.isWindows) {
        await Process.start('explorer', [file.path]);
      }
    } catch (error) {
      if (mounted) _showMessage('تعذر التصدير: $error');
    } finally {
      if (mounted) setState(() => _exporting = false);
    }
  }

  Future<void> _pickDate({required bool isFrom}) async {
    final picked = await showDatePicker(
      context: context,
      initialDate: isFrom ? _from : _to,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      if (isFrom) {
        _from = picked;
        if (_to.isBefore(_from)) _to = _from;
      } else {
        _to = picked;
        if (_to.isBefore(_from)) _from = _to;
      }
      _loading = true;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final report = _report;
    final branchName = _branchLabel.isEmpty ? widget.branchId : _branchLabel;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [scheme.primary, const Color(0xFF0A5C4B)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(
                    Icons.bar_chart_rounded,
                    color: Colors.white,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'تقارير الفترة',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'فرع $branchName • ${_dayLabel(_from)} - ${_dayLabel(_to)}',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            crossAxisAlignment: WrapCrossAlignment.center,
            children: [
              OutlinedButton.icon(
                onPressed: () => _pickDate(isFrom: true),
                icon: const Icon(Icons.event_outlined),
                label: Text('من: ${_dayLabel(_from)}'),
              ),
              OutlinedButton.icon(
                onPressed: () => _pickDate(isFrom: false),
                icon: const Icon(Icons.event_available_outlined),
                label: Text('إلى: ${_dayLabel(_to)}'),
              ),
              IconButton(
                tooltip: 'تحديث',
                icon: const Icon(Icons.refresh),
                onPressed: _loading ? null : _load,
              ),
              FilledButton.tonalIcon(
                onPressed: _loading || _exporting
                    ? null
                    : () => _export(pdf: true),
                icon: const Icon(Icons.picture_as_pdf_outlined),
                label: const Text('تصدير PDF'),
              ),
              OutlinedButton.icon(
                onPressed: _loading || _exporting
                    ? null
                    : () => _export(pdf: false),
                icon: const Icon(Icons.grid_on_outlined),
                label: const Text('تصدير Excel'),
              ),
            ],
          ),
        ),
        Expanded(
          child: _loading || report == null
              ? const Center(child: CircularProgressIndicator())
              : ListView(
                  padding: const EdgeInsets.all(16),
                  children: [
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _card(
                          context,
                          'المبيعات',
                          formatEgp(report.salesTotalPiasters),
                          '${report.salesCount} فاتورة • '
                              'مدفوع ${formatEgp(report.salesPaidPiasters)} • '
                              'متبقي ${formatEgp(report.salesRemainingPiasters)}',
                        ),
                        _card(
                          context,
                          'المرتجعات',
                          formatEgp(report.returnsTotalPiasters),
                          '${report.returnsCount} مرتجع • '
                              'استرداد نقدي ${formatEgp(report.returnsCashRefundPiasters)}',
                        ),
                        _card(
                          context,
                          'تحصيلات العملاء',
                          formatEgp(report.customerPaymentsPiasters),
                          'دفعات على الحساب',
                        ),
                        _card(
                          context,
                          'المشتريات',
                          formatEgp(report.purchasesTotalPiasters),
                          '${report.purchasesCount} فاتورة • '
                              'مدفوع ${formatEgp(report.purchasesPaidPiasters)}',
                        ),
                        _card(
                          context,
                          'المصروفات',
                          formatEgp(report.expensesTotalPiasters),
                          'مصروفات تشغيلية مسجلة',
                        ),
                        _card(
                          context,
                          'عربون الحجوزات',
                          formatEgp(report.depositPaidPiasters),
                          'مبالغ محصلة لحجوزات',
                        ),
                        _card(
                          context,
                          'صافي النقدية',
                          formatEgp(report.netCashPiasters),
                          'داخل ${formatEgp(report.cashInPiasters)} • '
                              'خارج ${formatEgp(report.cashOutPiasters)}',
                          danger: report.netCashPiasters < 0,
                        ),
                        if (report.hasCostData) ...[
                          _card(
                            context,
                            'الربح الإجمالي',
                            formatEgp(report.grossProfitPiasters),
                            'مبيعات − مرتجعات − تكلفة مبيعات '
                                '${formatEgp(report.cogsPiasters)}',
                            danger: report.grossProfitPiasters < 0,
                          ),
                          _card(
                            context,
                            'صافي تقديري',
                            formatEgp(report.netProfitProxyPiasters),
                            'بعد المصروفات التشغيلية',
                            danger: report.netProfitProxyPiasters < 0,
                          ),
                        ],
                        _card(
                          context,
                          'إلغاءات الفواتير',
                          '${report.cancellationsCount}',
                          'مستندات عكسية',
                        ),
                      ],
                    ),
                    const SizedBox(height: 16),
                    Wrap(
                      spacing: 12,
                      runSpacing: 12,
                      children: [
                        _card(
                          context,
                          'مديونية العملاء',
                          formatEgp(report.customerDebtTotalPiasters),
                          'أرصدة العملاء المدينة',
                        ),
                        _card(
                          context,
                          'مستحقات الموردين',
                          formatEgp(report.supplierDebtTotalPiasters),
                          'أرصدة الموردين الدائنة',
                        ),
                        _card(
                          context,
                          'قيمة المخزون',
                          formatEgp(report.inventoryValuePiasters),
                          'كمية الفرع × متوسط التكلفة',
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text('توزيع النقدية', style: theme.textTheme.titleMedium),
                    const SizedBox(height: 8),
                    if (report.cashNetByMethod.isEmpty)
                      const Text('لا حركات نقدية في الفترة.')
                    else
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final entry in report.cashNetByMethod.entries)
                            Chip(
                              label: Text(
                                '${_cashMethodLabels[entry.key] ?? entry.key}: '
                                '${formatEgp(entry.value)}',
                              ),
                            ),
                        ],
                      ),
                    const SizedBox(height: 20),
                    Text('مقارنة الفروع', style: theme.textTheme.titleMedium),
                    if (report.branchComparison.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('لا مبيعات في الفترة.'),
                      )
                    else
                      Card(
                        margin: EdgeInsets.zero,
                        child: Column(
                          children: [
                            for (final branch in report.branchComparison)
                              ListTile(
                                dense: true,
                                leading: const Icon(Icons.storefront_outlined),
                                title: Text(branch.branchName),
                                subtitle: Text('${branch.salesCount} فاتورة'),
                                trailing: Text(
                                  formatEgp(branch.salesTotalPiasters),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.bold,
                                  ),
                                ),
                              ),
                          ],
                        ),
                      ),
                    const SizedBox(height: 20),
                    Text(
                      'أكثر الأصناف مبيعاً',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (report.topProducts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('لا مبيعات في الفترة.'),
                      )
                    else
                      for (final line in report.topProducts)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.inventory_2_outlined),
                          title: Text(line.productName),
                          subtitle: Text(
                            'الكمية: ${line.quantityThousandths / 1000}',
                          ),
                          trailing: Text(formatEgp(line.totalPiasters)),
                        ),
                    const SizedBox(height: 20),
                    Text(
                      'أصناف راكدة (لها مخزون بلا مبيعات)',
                      style: theme.textTheme.titleMedium,
                    ),
                    if (report.slowMovers.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('كل الأصناف المخزنة تحركت في الفترة.'),
                      )
                    else
                      for (final line in report.slowMovers)
                        ListTile(
                          dense: true,
                          contentPadding: EdgeInsets.zero,
                          leading: const Icon(Icons.hourglass_empty),
                          title: Text(line.productName),
                          trailing: Text(
                            '${line.quantityThousandths / 1000} بالمخزن',
                          ),
                        ),
                  ],
                ),
        ),
      ],
    );
  }

  static String _dayLabel(DateTime day) =>
      '${day.year}-${day.month.toString().padLeft(2, '0')}-'
      '${day.day.toString().padLeft(2, '0')}';

  Widget _card(
    BuildContext context,
    String label,
    String value,
    String detail, {
    bool danger = false,
  }) {
    final theme = Theme.of(context);
    return Container(
      width: 230,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.surfaceContainerHighest,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: theme.textTheme.bodySmall),
          const SizedBox(height: 4),
          Text(
            value,
            style: theme.textTheme.titleMedium?.copyWith(
              color: danger ? Colors.red : null,
            ),
          ),
          const SizedBox(height: 4),
          Text(detail, style: theme.textTheme.bodySmall),
        ],
      ),
    );
  }
}
