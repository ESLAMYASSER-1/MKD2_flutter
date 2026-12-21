import 'package:material_ui/material_ui.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../application/daily_report_service.dart';

/// Owner daily report for one branch: sales, returns, collections, purchases,
/// cash and the best-selling products.
class ReportsPage extends StatefulWidget {
  const ReportsPage({
    super.key,
    required this.db,
    required this.branchId,
  });

  final Phase1Database db;
  final String branchId;

  @override
  State<ReportsPage> createState() => _ReportsPageState();
}

class _ReportsPageState extends State<ReportsPage> {
  late DateTime _day = DateTime.now();
  DailyReport? _report;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    final report = await DailyReportService(widget.db).build(
      branchId: widget.branchId,
      day: _day,
    );
    if (!mounted) return;
    setState(() {
      _report = report;
      _loading = false;
    });
  }

  Future<void> _pickDay() async {
    final picked = await showDatePicker(
      context: context,
      initialDate: _day,
      firstDate: DateTime(2024),
      lastDate: DateTime.now().add(const Duration(days: 1)),
    );
    if (picked == null) return;
    setState(() {
      _day = picked;
      _loading = true;
    });
    await _load();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final report = _report;
    final dayLabel =
        '${_day.year}-${_day.month.toString().padLeft(2, '0')}-${_day.day.toString().padLeft(2, '0')}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
          child: Row(
            children: [
              OutlinedButton.icon(
                onPressed: _pickDay,
                icon: const Icon(Icons.calendar_today_outlined),
                label: Text('التقرير اليومي: $dayLabel'),
              ),
              const SizedBox(width: 12),
              IconButton(
                tooltip: 'تحديث',
                icon: const Icon(Icons.refresh),
                onPressed: _load,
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
                          'عربون الحجوزات',
                          formatEgp(report.depositPaidPiasters),
                          'مبالغ محصلة لحجوزات',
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
                          'صافي النقدية',
                          formatEgp(report.netCashPiasters),
                          'داخل ${formatEgp(report.cashInPiasters)} • '
                              'خارج ${formatEgp(report.cashOutPiasters)}',
                          danger: report.netCashPiasters < 0,
                        ),
                        _card(
                          context,
                          'إلغاءات الفواتير',
                          '${report.cancellationsCount}',
                          'مستندات عكسية',
                        ),
                      ],
                    ),
                    const SizedBox(height: 20),
                    Text('أكثر الأصناف مبيعاً', style: theme.textTheme.titleMedium),
                    if (report.topProducts.isEmpty)
                      const Padding(
                        padding: EdgeInsets.all(8),
                        child: Text('لا مبيعات في هذا اليوم.'),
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
                  ],
                ),
        ),
      ],
    );
  }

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
