import 'package:material_ui/material_ui.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../data/local/phase1_db.dart';
import '../application/invoice_search.dart';

/// What the user chose for an invoice in the lookup.
enum InvoiceLookupAction { reprint, cancel }

class InvoiceLookupResult {
  final LocalSalesInvoice invoice;
  final InvoiceLookupAction action;

  const InvoiceLookupResult(this.invoice, this.action);
}

/// Searches past invoices (number, customer name or phone) and returns the
/// picked invoice with the requested action.
Future<InvoiceLookupResult?> showInvoiceLookupDialog(
  BuildContext context, {
  required Phase1Database db,
  bool canCancel = false,
}) =>
    showDialog<InvoiceLookupResult>(
      context: context,
      builder: (_) => _InvoiceLookupDialog(db: db, canCancel: canCancel),
    );

class _InvoiceLookupDialog extends StatefulWidget {
  const _InvoiceLookupDialog({required this.db, required this.canCancel});

  final Phase1Database db;
  final bool canCancel;

  @override
  State<_InvoiceLookupDialog> createState() => _InvoiceLookupDialogState();
}

class _InvoiceLookupDialogState extends State<_InvoiceLookupDialog> {
  final _invoiceSearch = TextEditingController();
  final _customerSearch = TextEditingController();
  final _productSearch = TextEditingController();
  List<LocalSalesInvoice> _invoices = const [];
  Map<String, String> _customerNames = const {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _invoiceSearch.dispose();
    _customerSearch.dispose();
    _productSearch.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await searchLocalInvoices(
      widget.db,
      InvoiceSearchCriteria(
        invoiceNumber: _invoiceSearch.text,
        customer: _customerSearch.text,
        product: _productSearch.text,
      ),
    );
    final ids = {
      for (final row in rows)
        if (row.customerId != null) row.customerId!,
    }.toList();
    final names = <String, String>{};
    if (ids.isNotEmpty) {
      final customers = await (widget.db.select(widget.db.localCustomers)
            ..where((c) => c.id.isIn(ids)))
          .get();
      for (final customer in customers) {
        names[customer.id] = customer.name ?? customer.id;
      }
    }
    if (!mounted) return;
    setState(() {
      _invoices = rows;
      _customerNames = names;
    });
  }

  @override
  Widget build(BuildContext context) {
    return AlertDialog(
      title: const Text('الفواتير - بحث وإعادة طباعة'),
      content: SizedBox(
        width: 560,
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _invoiceSearch,
              autofocus: true,
              onChanged: (_) => _load(),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                labelText: 'رقم الفاتورة',
                isDense: true,
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _customerSearch,
                    onChanged: (_) => _load(),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.person_outline),
                      labelText: 'العميل / الهاتف',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: TextField(
                    controller: _productSearch,
                    onChanged: (_) => _load(),
                    decoration: const InputDecoration(
                      prefixIcon: Icon(Icons.inventory_2_outlined),
                      labelText: 'الصنف',
                      isDense: true,
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Expanded(
              child: _invoices.isEmpty
                  ? const Center(child: Text('لا توجد فواتير مطابقة.'))
                  : ListView.separated(
                      itemCount: _invoices.length,
                      separatorBuilder: (_, _) => const Divider(height: 1),
                      itemBuilder: (context, index) {
                        final invoice = _invoices[index];
                        final customerName = invoice.customerId == null
                            ? 'عميل نقدي'
                            : (_customerNames[invoice.customerId] ??
                                invoice.customerId!);
                        return ListTile(
                          leading: const Icon(Icons.receipt_long_outlined),
                          title: Text(invoice.invoiceNumber),
                          subtitle: Text(
                            '$customerName • '
                            '${invoice.clientCreatedAt.toString().split('.').first} • '
                            '${formatEgp(invoice.totalPiasters)}',
                          ),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              Text(
                                invoice.remainingPiasters > 0
                                    ? 'متبقي ${formatEgp(invoice.remainingPiasters)}'
                                    : 'مدفوعة',
                              ),
                              if (widget.canCancel && invoice.status == 'posted')
                                IconButton(
                                  tooltip: 'إلغاء الفاتورة',
                                  icon: const Icon(Icons.cancel_outlined),
                                  onPressed: () => Navigator.of(context).pop(
                                    InvoiceLookupResult(
                                      invoice,
                                      InvoiceLookupAction.cancel,
                                    ),
                                  ),
                                ),
                            ],
                          ),
                          onTap: () => Navigator.of(context).pop(
                            InvoiceLookupResult(
                              invoice,
                              InvoiceLookupAction.reprint,
                            ),
                          ),
                        );
                      },
                    ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إغلاق'),
        ),
      ],
    );
  }
}
