import 'dart:typed_data';

import 'package:flutter/services.dart' show rootBundle;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:printing/printing.dart';

import '../../../core/printing/phase1_arabic_print.dart';
import '../../../core/printing/print_preferences.dart';

enum ReceiptLayout {
  a3('فاتورة A3'),
  a4('فاتورة A4'),
  a5('فاتورة A5'),
  a6('فاتورة A6'),
  letter('Letter'),
  thermal80('حراري 80 مم'),
  thermal58('حراري 58 مم');

  final String labelAr;

  const ReceiptLayout(this.labelAr);
}

/// Builds the PDF for the chosen layout, margin and reprint index.
typedef PdfBuilder = Future<Uint8List> Function(
  ReceiptLayout layout,
  double marginMm,
  int reprintCopy,
  Set<String> hiddenColumns,
);

/// Builds the invoice document for a print run.
///
/// [includeServicesInInvoice] is false when the user chose a separate
/// services receipt, so the invoice does not repeat the services detail.
typedef InvoiceDocumentBuilder = Phase1InvoiceDocumentData Function(
  int reprintCopy, {
  bool includeServicesInInvoice,
});

/// Mutable choice shared between the print dialog and the PDF builder.
class _ServicesPlacement {
  bool separate = false;
}

PdfPageFormat _pageFormat(ReceiptLayout layout) => switch (layout) {
      ReceiptLayout.a3 => PdfPageFormat.a3,
      ReceiptLayout.a4 => PdfPageFormat.a4,
      ReceiptLayout.a5 => PdfPageFormat.a5,
      ReceiptLayout.a6 => PdfPageFormat.a6,
      ReceiptLayout.letter => PdfPageFormat.letter,
      ReceiptLayout.thermal80 =>
        PdfPageFormat(80 * PdfPageFormat.mm, 297 * PdfPageFormat.mm),
      ReceiptLayout.thermal58 =>
        PdfPageFormat(58 * PdfPageFormat.mm, 297 * PdfPageFormat.mm),
    };

/// Shared print options: layout, printer, thermal margin and reprint marking.
///
/// [buildPdf] is called with the chosen layout, margin and reprint index
/// (0 = original) when the user confirms. Preferences and per-document copy
/// counters are persisted through [preferencesStore] when provided.
Future<void> _showPrintOptions(
  BuildContext context, {
  required String documentNumber,
  required PrintPreferences preferences,
  required PrintPreferencesStore? preferencesStore,
  _ServicesPlacement? servicesPlacement,
  required PdfBuilder buildPdf,
}) async {
  List<Printer> printers;
  try {
    printers = await Printing.listPrinters();
  } catch (_) {
    printers = const [];
  }
  if (!context.mounted) return;

  var layout = ReceiptLayout.values.firstWhere(
    (option) => option.name == preferences.layoutId,
    orElse: () => ReceiptLayout.thermal80,
  );
  String? printerUrl = preferences.printerUrl;
  if (printerUrl == null) {
    for (final printer in printers) {
      if (printer.isDefault) {
        printerUrl = printer.url;
        break;
      }
    }
  }
  final margin = TextEditingController(text: preferences.marginMm.toString());
  final copyNumber = preferences.nextCopyNumber(documentNumber);

  await showDialog<void>(
    context: context,
    builder: (context) => StatefulBuilder(
      builder: (context, setDialogState) => AlertDialog(
        title: Text('خيارات الطباعة - $documentNumber'),
        content: SizedBox(
          width: 380,
          child: SingleChildScrollView(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                for (final option in ReceiptLayout.values)
                  ListTile(
                    leading: Icon(
                      layout == option
                          ? Icons.check_circle
                          : Icons.radio_button_unchecked,
                    ),
                    title: Text(option.labelAr),
                    onTap: () => setDialogState(() => layout = option),
                  ),
                if (printers.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  DropdownButtonFormField<String>(
                    initialValue: printerUrl,
                    decoration: const InputDecoration(
                      labelText: 'الطابعة',
                      border: OutlineInputBorder(),
                    ),
                    items: [
                      for (final printer in printers)
                        DropdownMenuItem(
                          value: printer.url,
                          child: Text(
                            printer.isDefault
                                ? '${printer.name} (افتراضية)'
                                : printer.name,
                          ),
                        ),
                    ],
                    onChanged: (value) =>
                        setDialogState(() => printerUrl = value),
                  ),
                ],
                if (servicesPlacement != null) ...[
                  const SizedBox(height: 8),
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    title: const Text('طباعة الخدمات في نفس الفاتورة'),
                    subtitle: const Text(
                      'عند الإيقاف تُطبع الخدمات في وصل منفصل مفصل مرتبط بالفاتورة.',
                    ),
                    value: !servicesPlacement.separate,
                    onChanged: (value) => setDialogState(
                      () => servicesPlacement.separate = !value,
                    ),
                  ),
                ],
                if (layout == ReceiptLayout.thermal80 ||
                    layout == ReceiptLayout.thermal58) ...[
                  const SizedBox(height: 8),
                  TextField(
                    controller: margin,
                    keyboardType:
                        const TextInputType.numberWithOptions(decimal: true),
                    decoration: const InputDecoration(
                      labelText: 'هامش الإيصال (مم)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ],
                const SizedBox(height: 8),
                Text(
                  copyNumber > 1
                      ? 'إعادة طباعة - نسخة $copyNumber'
                      : 'نسخة أصلية',
                  style: TextStyle(
                    color: copyNumber > 1 ? Colors.red : null,
                    fontWeight: FontWeight.bold,
                  ),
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
          ElevatedButton.icon(
            onPressed: () async {
              final navigator = Navigator.of(context);
              final messenger = ScaffoldMessenger.maybeOf(context);
              navigator.pop();
              try {
                final printed = await _printSelection(
                  documentNumber: documentNumber,
                  buildPdf: buildPdf,
                  layout: layout,
                  printerUrl: printerUrl,
                  printers: printers,
                  marginMm: double.tryParse(margin.text.trim()) ??
                      preferences.marginMm,
                  preferences: preferences,
                  preferencesStore: preferencesStore,
                );
                if (!printed && messenger != null) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('لم تكتمل الطباعة.')),
                  );
                }
              } catch (e) {
                if (messenger != null) {
                  messenger.showSnackBar(
                    SnackBar(content: Text('فشلت الطباعة: $e')),
                  );
                }
              }
            },
            icon: const Icon(Icons.print),
            label: const Text('طباعة'),
          ),
        ],
      ),
    ),
  );
  margin.dispose();
}

Future<bool> _printSelection({
  required String documentNumber,
  required PdfBuilder buildPdf,
  required ReceiptLayout layout,
  required String? printerUrl,
  required List<Printer> printers,
  required double marginMm,
  required PrintPreferences preferences,
  required PrintPreferencesStore? preferencesStore,
}) async {
  Printer? printer;
  for (final candidate in printers) {
    if (candidate.url == printerUrl) {
      printer = candidate;
      break;
    }
  }
  final clampedMargin = marginMm.clamp(0, 20).toDouble();
  var next = preferences.copyWith(
    printerUrl: printerUrl,
    printerName: printer?.name,
    marginMm: clampedMargin,
    layoutId: layout.name,
  );
  await preferencesStore?.save(next);
  final reprintIndex = next.nextReprintIndex(documentNumber);
  final pdf = await buildPdf(
    layout,
    clampedMargin,
    reprintIndex,
    next.hiddenInvoiceColumns,
  );
  final printed = await _dispatchPdf(
    pdf,
    name: documentNumber,
    layout: layout,
    printer: printer,
  );
  if (printed) {
    next = next.afterPrint(documentNumber);
    await preferencesStore?.save(next);
  }
  return printed;
}

Future<bool> _dispatchPdf(
  Uint8List pdf, {
  required String name,
  required ReceiptLayout layout,
  Printer? printer,
}) async {
  final format = _pageFormat(layout);
  if (printer != null) {
    try {
      final printed = await Printing.directPrintPdf(
        printer: printer,
        name: name,
        format: format,
        onLayout: (_) async => pdf,
      );
      if (printed) return true;
    } catch (_) {
      // The printer may be unavailable; fall back to the system dialog.
    }
  }
  return Printing.layoutPdf(
    name: name,
    format: format,
    onLayout: (_) async => pdf,
  );
}

Future<Phase1ArabicPdfGenerator> _loadGenerator() async {
  final regular =
      await rootBundle.load('assets/fonts/NotoSansArabic-Regular.ttf');
  final bold = await rootBundle.load('assets/fonts/NotoSansArabic-Bold.ttf');
  final fallback = await rootBundle.load('assets/fonts/NotoSans-Regular.ttf');
  return Phase1ArabicPdfGenerator(
    regularFont: pw.Font.ttf(regular),
    boldFont: pw.Font.ttf(bold),
    fallbackFont: pw.Font.ttf(fallback),
  );
}

Future<PrintPreferences> _loadPreferences(
  PrintPreferencesStore? preferencesStore,
) async =>
    preferencesStore == null
        ? const PrintPreferences()
        : await preferencesStore.load();

/// Print options for a sales invoice (or any invoice-shaped document).
///
/// When [buildServicesReceipt] is given, the dialog lets the user print the
/// services inside the invoice or as a separate detailed receipt.
Future<void> showInvoicePrintOptions(
  BuildContext context, {
  required String invoiceNumber,
  required InvoiceDocumentBuilder buildDocument,
  Phase1InvoiceDocumentData Function(int reprintCopy)? buildServicesReceipt,
  PrintPreferencesStore? preferencesStore,
  List<Phase1InvoiceDocumentData> linkedInvoices = const [],
  List<Phase1PaymentReceiptData> linkedReceipts = const [],
}) async {
  final preferences = await _loadPreferences(preferencesStore);
  if (!context.mounted) return;
  final placement =
      buildServicesReceipt == null ? null : _ServicesPlacement();
  await _showPrintOptions(
    context,
    documentNumber: invoiceNumber,
    preferences: preferences,
    preferencesStore: preferencesStore,
    servicesPlacement: placement,
    buildPdf: (layout, marginMm, reprintCopy, hiddenColumns) async {
      final generator = await _loadGenerator();
      final separate = placement?.separate ?? false;
      final data = buildDocument(
        reprintCopy,
        includeServicesInInvoice: !separate,
      );
      final invoices = [
        data,
        ...linkedInvoices,
        if (separate) buildServicesReceipt!(reprintCopy),
      ];
      if (invoices.length > 1 || linkedReceipts.isNotEmpty) {
        final thermal = layout == ReceiptLayout.thermal80 ||
            layout == ReceiptLayout.thermal58;
        return generator.buildCombinedInvoicePacket(
          invoices: invoices,
          receipts: linkedReceipts,
          pageFormat: _pageFormat(layout),
          thermal: thermal,
          paperWidthMm: layout == ReceiptLayout.thermal58 ? 58 : 80,
          marginMm: marginMm,
          hiddenColumns: hiddenColumns,
        );
      }
      return switch (layout) {
        ReceiptLayout.a3 => generator.buildA4InvoicePdf(
            data,
            pageFormat: PdfPageFormat.a3,
            hiddenColumns: hiddenColumns,
          ),
        ReceiptLayout.a4 => generator.buildA4InvoicePdf(
            data,
            hiddenColumns: hiddenColumns,
          ),
        ReceiptLayout.a5 => generator.buildA4InvoicePdf(
            data,
            pageFormat: PdfPageFormat.a5,
            hiddenColumns: hiddenColumns,
          ),
        ReceiptLayout.a6 => generator.buildA4InvoicePdf(
            data,
            pageFormat: PdfPageFormat.a6,
            hiddenColumns: hiddenColumns,
          ),
        ReceiptLayout.letter => generator.buildA4InvoicePdf(
            data,
            pageFormat: PdfPageFormat.letter,
            hiddenColumns: hiddenColumns,
          ),
        ReceiptLayout.thermal80 => generator.buildThermalReceiptPdf(
            data,
            paperWidthMm: 80,
            marginMm: marginMm,
            hiddenColumns: hiddenColumns,
          ),
        ReceiptLayout.thermal58 => generator.buildThermalReceiptPdf(
            data,
            paperWidthMm: 58,
            marginMm: marginMm,
            hiddenColumns: hiddenColumns,
          ),
      };
    },
  );
}

/// Print options for a customer payment (collection) receipt, in every size
/// (A4, A5, thermal 80/58) with reprint marking.
Future<void> printPaymentReceipt(
  BuildContext context, {
  required Phase1PaymentReceiptData data,
  PrintPreferencesStore? preferencesStore,
}) async {
  final preferences = await _loadPreferences(preferencesStore);
  if (!context.mounted) return;
  await _showPrintOptions(
    context,
    documentNumber: data.receiptNumber,
    preferences: preferences,
    preferencesStore: preferencesStore,
    buildPdf: (layout, marginMm, reprintCopy, _) async {
      final generator = await _loadGenerator();
      final marked = data.withReprintCopy(reprintCopy);
      return switch (layout) {
        ReceiptLayout.a3 => generator.buildPaymentReceiptA4Pdf(
            marked,
            pageFormat: PdfPageFormat.a3,
          ),
        ReceiptLayout.a4 => generator.buildPaymentReceiptA4Pdf(marked),
        ReceiptLayout.a5 => generator.buildPaymentReceiptA4Pdf(
            marked,
            pageFormat: PdfPageFormat.a5,
          ),
        ReceiptLayout.a6 => generator.buildPaymentReceiptA4Pdf(
            marked,
            pageFormat: PdfPageFormat.a6,
          ),
        ReceiptLayout.letter => generator.buildPaymentReceiptA4Pdf(
            marked,
            pageFormat: PdfPageFormat.letter,
          ),
        ReceiptLayout.thermal80 => generator.buildPaymentReceiptPdf(
            marked,
            paperWidthMm: 80,
            marginMm: marginMm,
          ),
        ReceiptLayout.thermal58 => generator.buildPaymentReceiptPdf(
            marked,
            paperWidthMm: 58,
            marginMm: marginMm,
          ),
      };
    },
  );
}
