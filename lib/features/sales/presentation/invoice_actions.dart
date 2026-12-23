import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../data/local/phase1_db.dart';
import '../application/invoice_balance_ledger.dart';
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
  List<Phase1ServiceLine> services = const [],
  int reprintCopy = 0,
  String documentTitle = 'فاتورة مبيعات',
  String? referenceNote,
}) {
  final cancelled =
      invoice.status == 'reversed' || invoice.saleType == 'reversal';
  return Phase1InvoiceDocumentData(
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
            discountPiasters: item.discountPiasters,
            warrantyMonths: item.warrantyMonths,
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
      services: services,
      documentTitle: cancelled
          ? (invoice.saleType == 'reversal'
              ? 'مستند إلغاء فاتورة'
              : 'فاتورة ملغاة')
          : documentTitle,
      isCancelled: cancelled,
      referenceNote: referenceNote,
    );
}

/// Builds the complete printable return document: title, original invoice
/// reference, items and the refund/debt totals.
Phase1InvoiceDocumentData returnDocument({
  required LocalSalesReturn returnRow,
  required List<LocalSalesReturnItem> items,
  required Map<String, LocalProduct> products,
  required String storeName,
  required String branchName,
  required String employeeName,
  required String customerName,
  String? originalInvoiceNumber,
  int? customerBalancePiasters,
  int? previousDebtPiasters,
  int? currentDebtPiasters,
  int reprintCopy = 0,
}) =>
    Phase1InvoiceDocumentData(
      storeName: storeName,
      branchName: branchName,
      invoiceNumber: returnRow.returnNumber ?? returnRow.id,
      formattedDate:
          returnRow.clientCreatedAt?.toString().split('.').first ?? '',
      customerName: customerName,
      employeeName: employeeName,
      lines: [
        for (final item in items)
          Phase1InvoiceLine(
            code: item.productId == null
                ? ''
                : (products[item.productId]?.code ?? item.productId!),
            name: item.productId == null
                ? ''
                : (products[item.productId]?.name ?? item.productId!),
            quantity: item.quantityThousandths / 1000,
            unitPricePiasters: item.netUnitRefundPiasters,
            lineTotalPiasters:
                (item.quantityThousandths * item.netUnitRefundPiasters + 500) ~/
                    1000,
          ),
      ],
      subtotalPiasters: returnRow.totalReturnPiasters,
      discountPiasters: 0,
      totalPiasters: returnRow.totalReturnPiasters,
      paidPiasters: returnRow.cashRefundPiasters,
      remainingPiasters: returnRow.debtReducedPiasters,
      warrantyMonths: 0,
      reprintCopy: reprintCopy,
      previousBalancePiasters: previousDebtPiasters,
      currentBalancePiasters: currentDebtPiasters ?? customerBalancePiasters,
      documentTitle: 'مرتجع مبيعات',
      referenceNote: originalInvoiceNumber == null
          ? null
          : 'الفاتورة الأصلية: $originalInvoiceNumber',
      subtotalLabel: 'قيمة المرتجع',
      totalLabel: 'صافي المرتجع',
      paidLabel: 'المسترد نقداً',
      remainingLabel: 'المخصوم من الدين',
    );

/// Opens the shared print options for a stored invoice.
///
/// When the invoice is linked to collection receipts or return documents the
/// user chooses between printing the invoice alone or the whole packet as one
/// PDF. The original invoice is never modified by those documents.
Future<void> printInvoiceDocument(
  BuildContext context, {
  required Phase1Database db,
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
}) async {
  final allocations = await (db.select(db.localPaymentAllocations)
        ..where((t) => t.invoiceId.equals(invoice.id)))
      .get();
  final paymentIds = {for (final allocation in allocations) allocation.paymentId};
  final payments = paymentIds.isEmpty
      ? <LocalSalesPayment>[]
      : await (db.select(db.localSalesPayments)
            ..where((t) => t.id.isIn(paymentIds) & t.status.equals('posted'))
            ..orderBy([(t) => OrderingTerm.asc(t.clientCreatedAt)]))
          .get();
  final returns = await (db.select(db.localSalesReturns)
        ..where((t) =>
            t.originalInvoiceId.equals(invoice.id) &
            t.status.equals('posted'))
        ..orderBy([(t) => OrderingTerm.asc(t.clientCreatedAt)]))
      .get();
  final linkedCount = payments.length + returns.length;

  // Services charged on the invoice, with the party names.
  final serviceRows = await (db.select(db.localSalesInvoiceServices)
        ..where((t) => t.invoiceId.equals(invoice.id)))
      .get();
  final plumbers = {
    for (final row in await db.select(db.localPlumbers).get()) row.id: row.name,
  };
  final drivers = {
    for (final row in await db.select(db.localDrivers).get()) row.id: row.name,
  };
  final serviceLines = <Phase1ServiceLine>[
    for (final row in serviceRows)
      Phase1ServiceLine(
        label: row.serviceType == 'plumber' ? 'تركيب سباك' : 'توصيل',
        partyName: row.serviceType == 'plumber'
            ? (plumbers[row.plumberId] ?? '')
            : (drivers[row.driverId] ?? ''),
        statusLabel: row.serviceType != 'delivery'
            ? ''
            : switch (row.transportStatus) {
                'pending' => 'قيد التوصيل',
                'done' => 'تم التوصيل',
                _ => '',
              },
        amountPiasters: row.amountPiasters,
      ),
  ];
  final reversal = await (db.select(db.localSalesInvoices)
        ..where((t) => t.reversalOf.equals(invoice.id)))
      .getSingleOrNull();
  final cancellationNote = invoice.status == 'reversed'
      ? 'أُلغيت هذه الفاتورة'
          '${reversal == null ? '' : ' بالمستند ${reversal.invoiceNumber}'}'
          ' - الأصناف المعروضة للسجل فقط.'
      : null;

  var includeLinked = true;
  if (linkedCount > 0 && context.mounted) {
    final choice = await showDialog<bool>(
      context: context,
      builder: (context) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('مستندات مربوطة بهذه الفاتورة'),
          content: SizedBox(
            width: 440,
            child: SingleChildScrollView(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  CheckboxListTile(
                    value: includeLinked,
                    contentPadding: EdgeInsets.zero,
                    controlAffinity: ListTileControlAffinity.leading,
                    title: Text(
                      'طباعة الفاتورة مع المستندات المربوطة ($linkedCount)',
                    ),
                    subtitle: const Text(
                      'أزل علامة الاختيار لطباعة الفاتورة فقط.',
                    ),
                    onChanged: (value) =>
                        setDialogState(() => includeLinked = value ?? true),
                  ),
                  const Divider(),
                  for (final payment in payments)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.price_check),
                      title: Text(
                        'وصل تحصيل ${payment.receiptNumber ?? payment.id}',
                      ),
                      trailing: Text(formatEgp(payment.amountPiasters)),
                    ),
                  for (final returnRow in returns)
                    ListTile(
                      dense: true,
                      leading: const Icon(Icons.assignment_return_outlined),
                      title: Text(
                        'مرتجع ${returnRow.returnNumber ?? returnRow.id}',
                      ),
                      trailing: Text(formatEgp(returnRow.totalReturnPiasters)),
                    ),
                ],
              ),
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(context).pop(includeLinked),
              child: const Text('طباعة'),
            ),
          ],
        ),
      ),
    );
    if (choice == null) return;
    includeLinked = choice;
  }

  final linkedReceipts = <Phase1PaymentReceiptData>[];
  final linkedInvoices = <Phase1InvoiceDocumentData>[];
  if (includeLinked) {
    for (final payment in payments) {
      final allocated = allocations
          .where((allocation) => allocation.paymentId == payment.id)
          .fold<int>(0, (sum, allocation) => sum + allocation.amountPiasters);
      linkedReceipts.add(
        Phase1PaymentReceiptData(
          storeName: storeName,
          branchName: branchName,
          receiptNumber: payment.receiptNumber ?? payment.id,
          formattedDate:
              payment.clientCreatedAt?.toString().split('.').first ?? '',
          customerName: customerName,
          employeeName: employeeName,
          amountPiasters: payment.amountPiasters,
          allocatedPiasters: allocated,
          balanceAfterPiasters: customerBalancePiasters ?? 0,
          paymentMethod: payment.paymentMethod ?? 'cash',
          footerText: '',
        ),
      );
    }
    for (final returnRow in returns) {
      final returnItems = await (db.select(db.localSalesReturnItems)
            ..where((t) => t.returnId.equals(returnRow.id)))
          .get();
      final openNow = await openAmountOf(db, invoice);
      linkedInvoices.add(
        returnDocument(
          returnRow: returnRow,
          items: returnItems,
          products: products,
          storeName: storeName,
          branchName: branchName,
          employeeName: employeeName,
          customerName: customerName,
          originalInvoiceNumber: invoice.invoiceNumber,
          customerBalancePiasters: customerBalancePiasters,
          previousDebtPiasters: openNow + returnRow.debtReducedPiasters,
          currentDebtPiasters: openNow,
        ),
      );
    }
  }

  if (!context.mounted) return;
  await showInvoicePrintOptions(
    context,
    invoiceNumber: invoice.invoiceNumber,
    preferencesStore: preferencesStore,
    linkedInvoices: linkedInvoices,
    linkedReceipts: linkedReceipts,
    buildDocument: (reprintCopy, {bool includeServicesInInvoice = true}) => invoiceDocument(
      invoice: invoice,
      items: items,
      products: products,
      storeName: storeName,
      branchName: branchName,
      employeeName: employeeName,
      customerName: customerName,
      customerBalancePiasters: customerBalancePiasters,
      services: includeServicesInInvoice ? serviceLines : const [],
      reprintCopy: reprintCopy,
      documentTitle: documentTitle,
      referenceNote: cancellationNote,
    ),
  );
}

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
