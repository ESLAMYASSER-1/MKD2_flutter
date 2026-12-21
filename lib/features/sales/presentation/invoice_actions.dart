import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../data/local/phase1_db.dart';
import '../application/pos_invoice_cancel_service.dart';
import 'invoice_printing.dart';

/// Builds the printable document of a stored invoice.
Phase1InvoiceDocumentData invoiceDocument({
  required LocalSalesInvoice invoice,
  required List<LocalSalesInvoiceItem> items,
  required Map<String, LocalProduct> products,
  required String storeName,
  required String branchName,
  required String employeeName,
  required String customerName,
  int? customerBalancePiasters,
  int reprintCopy = 0,
  String documentTitle = 'فاتورة مبيعات',
}) =>
    Phase1InvoiceDocumentData(
      storeName: storeName,
      branchName: branchName,
      invoiceNumber: invoice.invoiceNumber,
      formattedDate: invoice.clientCreatedAt.toString().split('.').first,
      customerName: customerName,
      employeeName: employeeName,
      lines: [
        for (final item in items)
          Phase1InvoiceLine(
            code: products[item.productId]?.code ?? item.productId,
            name: products[item.productId]?.name ?? item.productId,
            quantity: item.qtyThousandths / 1000,
            unitPricePiasters: item.unitPricePiasters,
            lineTotalPiasters: item.lineTotalPiasters,
          ),
      ],
      subtotalPiasters: invoice.subtotalPiasters,
      discountPiasters: invoice.discountPiasters,
      totalPiasters: invoice.totalPiasters,
      paidPiasters: invoice.paidPiasters,
      remainingPiasters: invoice.remainingPiasters,
      warrantyMonths: 0,
      reprintCopy: reprintCopy,
      currentBalancePiasters: customerBalancePiasters,
      documentTitle: documentTitle,
    );

/// Opens the shared print options for a stored invoice.
Future<void> printInvoiceDocument(
  BuildContext context, {
  required LocalSalesInvoice invoice,
  required List<LocalSalesInvoiceItem> items,
  required Map<String, LocalProduct> products,
  required String storeName,
  required String branchName,
  required String employeeName,
  required String customerName,
  int? customerBalancePiasters,
  String documentTitle = 'فاتورة مبيعات',
  PrintPreferencesStore? preferencesStore,
}) =>
    showInvoicePrintOptions(
      context,
      invoiceNumber: invoice.invoiceNumber,
      preferencesStore: preferencesStore,
      buildDocument: (reprintCopy) => invoiceDocument(
        invoice: invoice,
        items: items,
        products: products,
        storeName: storeName,
        branchName: branchName,
        employeeName: employeeName,
        customerName: customerName,
        customerBalancePiasters: customerBalancePiasters,
        reprintCopy: reprintCopy,
        documentTitle: documentTitle,
      ),
    );

/// Confirms and performs the invoice cancellation (reversal).
/// Returns true when the invoice was cancelled.
Future<bool> showCancelInvoiceDialog(
  BuildContext context, {
  required Phase1Database db,
  required LocalSalesInvoice invoice,
  required String branchId,
  required String employeeId,
  required bool isOwnerDevice,
  required bool canCancelInvoice,
}) async {
  final reason = TextEditingController();
  var refundMethod = 'cash';
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text('إلغاء الفاتورة ${invoice.invoiceNumber}'),
        content: SizedBox(
          width: 420,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'سيتم إنشاء مستند عكسي: إرجاع البضاعة للمخزون، '
                'عكس النقدية أو حساب العميل، وعكس قيد اليومية للمالك.',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: reason,
                decoration: const InputDecoration(
                  labelText: 'سبب الإلغاء',
                  border: OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 8),
              DropdownButtonFormField<String>(
                initialValue: refundMethod,
                decoration: const InputDecoration(
                  labelText: 'طريقة رد المبلغ',
                  border: OutlineInputBorder(),
                ),
                items: const [
                  DropdownMenuItem(value: 'cash', child: Text('نقدي')),
                  DropdownMenuItem(value: 'card', child: Text('بطاقة')),
                  DropdownMenuItem(value: 'instapay', child: Text('إنستاباي')),
                  DropdownMenuItem(value: 'mobile_wallet', child: Text('محفظة')),
                ],
                onChanged: (value) =>
                    setDialogState(() => refundMethod = value ?? 'cash'),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(false),
            child: const Text('رجوع'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.of(context).pop(true),
            child: const Text('تأكيد الإلغاء'),
          ),
        ],
      ),
    ),
  );
  if (confirmed != true || !context.mounted) {
    reason.dispose();
    return false;
  }
  try {
    final result = await PosInvoiceCancelService(db: db).cancel(
      PosInvoiceCancelRequest(
        invoiceId: invoice.id,
        reversalInvoiceId: const Uuid().v4(),
        clientTxUuid: const Uuid().v4(),
        branchId: branchId,
        employeeId: employeeId,
        reason: reason.text.trim().isEmpty ? null : reason.text.trim(),
        refundPaymentMethod: refundMethod,
        clientCreatedAt: DateTime.now().toUtc(),
        isOwnerDevice: isOwnerDevice,
        canCancelInvoice: canCancelInvoice,
      ),
    );
    if (!context.mounted) return true;
    await showDialog<void>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('تم إلغاء الفاتورة'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('المستند العكسي: ${result.reversalInvoiceNumber}'),
            Text('رد نقدي: ${formatEgp(result.cashRefundPiasters)}'),
            Text(
              'خصم من حساب العميل: '
              '${formatEgp(result.customerBalanceReducedPiasters)}',
            ),
            Text(
              'كمية أعيدت للمخزون: '
              '${result.restoredStockThousandths / 1000}',
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(context).pop(),
            child: const Text('إغلاق'),
          ),
        ],
      ),
    );
    return true;
  } catch (error) {
    if (context.mounted) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('تعذر الإلغاء'),
          content: Text(error.toString()),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إغلاق'),
            ),
          ],
        ),
      );
    }
    return false;
  } finally {
    reason.dispose();
  }
}
