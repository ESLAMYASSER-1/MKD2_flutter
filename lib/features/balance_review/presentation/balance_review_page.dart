import 'package:material_ui/material_ui.dart';

import '../../../data/local/phase1_db.dart';
import '../../opening_balances/application/opening_balance_service.dart';
import '../application/balance_review_service.dart';

/// Owner-only reconciliation view: for every customer it shows the stored
/// balance next to the open invoices and the unallocated payments, explains the
/// difference, and lets the Owner settle it with a documented opening balance
/// entry (equity 3101) when it is not explained by data still to be synced.
class BalanceReviewPage extends StatefulWidget {
  const BalanceReviewPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwner,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwner;

  @override
  State<BalanceReviewPage> createState() => _BalanceReviewPageState();
}

class _BalanceReviewPageState extends State<BalanceReviewPage> {
  late final BalanceReviewService _service = BalanceReviewService(widget.db);

  List<PartyBalanceRow> _rows = const [];
  String _branchLabel = '';
  bool _loading = true;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final branch = await (widget.db.select(widget.db.localBranches)
            ..where((t) => t.id.equals(widget.branchId)))
          .getSingleOrNull();
      final rows = await _service.customers();
      if (!mounted) return;
      setState(() {
        _branchLabel = branch == null
            ? widget.branchId
            : '${branch.code} - ${branch.name}';
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _error = '$error';
        _loading = false;
      });
    }
  }

  static String _egp(int piasters) =>
      '${(piasters / 100).toStringAsFixed(2)} ج.م';

  Future<void> _settle(PartyBalanceRow row) async {
    final difference = row.differencePiasters;
    if (difference == 0) return;
    final direction = difference > 0 ? 'credit' : 'debit';
    final amount = difference.abs();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('تسوية رصيد ${row.name}'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('الرصيد المسجل: ${_egp(row.storedBalancePiasters)}'),
            Text('المتوقع من المستندات: ${_egp(row.expectedBalancePiasters)}'),
            Text('الفرق: ${_egp(difference)}'),
            const SizedBox(height: 12),
            Text(
              direction == 'credit'
                  ? 'سيُسجَّل رصيد دائن للعميل بمقدار ${_egp(amount)} لتخفيض رصيده المسجل.'
                  : 'سيُسجَّل رصيد مدين على العميل بمقدار ${_egp(amount)} لزيادة رصيده المسجل.',
            ),
            const SizedBox(height: 8),
            const Text(
              'يُسجَّل هذا كقيد افتتاحي على حساب رأس المال (3101). '
              'تأكد أولًا أن الفرق ليس بسبب بيانات لم تُزامن بعد.',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('تسوية'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() => _busy = true);
    try {
      await OpeningBalanceService(db: widget.db).post(
        CustomerOpeningBalanceRequest(
          customerId: row.id,
          direction: direction,
          amountPiasters: amount,
          branchId: widget.branchId,
          createdBy: widget.employeeId,
          isOwner: widget.isOwner,
        ),
      );
      await _load();
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = '$error');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    if (!widget.isOwner) {
      return Scaffold(
        appBar: AppBar(title: const Text('مراجعة الأرصدة')),
        body: Center(
          child: Text(
            'هذه الصفحة للمالك فقط.',
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ),
      );
    }
    final mismatched = _rows.where((row) => !row.matches).length;
    return Scaffold(
      appBar: AppBar(
        title: Text(
          'مراجعة الأرصدة — فرع ${_branchLabel.isEmpty ? widget.branchId : _branchLabel}',
        ),
        actions: [
          IconButton(
            tooltip: 'تحديث',
            onPressed: _loading || _busy ? null : _load,
            icon: const Icon(Icons.refresh),
          ),
        ],
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : ListView(
              padding: const EdgeInsets.all(16),
              children: [
                if (_error != null)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(
                      _error!,
                      style: TextStyle(color: theme.colorScheme.error),
                    ),
                  ),
                Text(
                  'الرصيد المسجل = حساب صافٍ (متبقي الفواتير − مدفوعات غير مخصصة). '
                  'يظهر هنا كل عميل مع تفسير الفرق بين المسجل والمستندات.',
                  style: theme.textTheme.bodySmall,
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    Chip(label: Text('العملاء: ${_rows.length}')),
                    Chip(
                      label: Text('مطابق: ${_rows.length - mismatched}'),
                      backgroundColor: mismatched == 0
                          ? theme.colorScheme.secondaryContainer
                          : null,
                    ),
                    Chip(
                      label: Text('به فرق: $mismatched'),
                      backgroundColor: mismatched == 0
                          ? null
                          : theme.colorScheme.errorContainer,
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                for (final row in _rows)
                  Card(
                    margin: const EdgeInsets.only(bottom: 8),
                    child: ListTile(
                      leading: Icon(
                        row.matches
                            ? Icons.check_circle_outline
                            : Icons.error_outline,
                        color: row.matches
                            ? theme.colorScheme.primary
                            : theme.colorScheme.error,
                      ),
                      title: Text(row.name),
                      subtitle: Text(
                        'المسجل ${_egp(row.storedBalancePiasters)} • '
                        'متبقي ${row.openDocumentCount} فاتورة: '
                        '${_egp(row.openDocumentsPiasters)} • '
                        'مدفوعات غير مخصصة: '
                        '${_egp(row.unallocatedPaymentsPiasters)} • '
                        'المتوقع: ${_egp(row.expectedBalancePiasters)}',
                      ),
                      trailing: row.matches
                          ? Chip(
                              label: const Text('مطابق'),
                              backgroundColor:
                                  theme.colorScheme.secondaryContainer,
                            )
                          : Wrap(
                              spacing: 8,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                Chip(
                                  label: Text(
                                    'فرق ${_egp(row.differencePiasters)}',
                                  ),
                                  backgroundColor:
                                      theme.colorScheme.errorContainer,
                                ),
                                TextButton(
                                  onPressed: _busy ? null : () => _settle(row),
                                  child: const Text('تسوية'),
                                ),
                              ],
                            ),
                    ),
                  ),
              ],
            ),
    );
  }
}
