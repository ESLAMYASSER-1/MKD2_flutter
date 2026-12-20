// Generates printable sample invoice documents for manual print testing.
//
// Usage:
//   dart run tool/generate_invoice_samples.dart
//
// Output: build/print_samples/*.pdf
//   - invoice_a4.pdf          (A4 sales invoice, 2 lines)
//   - invoice_a4_50_lines.pdf (A4 multi-page invoice, 50 lines)
//   - receipt_80mm.pdf        (thermal 80mm receipt)
//   - receipt_58mm.pdf        (thermal 58mm receipt)
import 'dart:io';

import 'package:pdf/widgets.dart' as pw;
import 'package:shop_manager/core/printing/phase1_arabic_print.dart';

Future<void> main() async {
  final regularBytes = await File('assets/fonts/NotoSansArabic-Regular.ttf').readAsBytes();
  final boldBytes = await File('assets/fonts/NotoSansArabic-Bold.ttf').readAsBytes();
  final fallbackBytes = await File('assets/fonts/NotoSans-Regular.ttf').readAsBytes();

  final generator = Phase1ArabicPdfGenerator(
    regularFont: pw.Font.ttf(regularBytes.buffer.asByteData()),
    boldFont: pw.Font.ttf(boldBytes.buffer.asByteData()),
    fallbackFont: pw.Font.ttf(fallbackBytes.buffer.asByteData()),
  );

  const sampleInvoice = Phase1InvoiceDocumentData(
    storeName: 'معرض النور للأدوات الصحية',
    branchName: 'الفرع الرئيسي',
    invoiceNumber: 'B1-W1-000001',
    formattedDate: '2026-12-19 22:30',
    customerName: 'عميل نقدي - أحمد محمود',
    employeeName: 'محمد علي',
    lines: [
      Phase1InvoiceLine(
        code: 'SW-00101',
        name: 'خلاط حوض ديورافيت كروم',
        quantity: 2,
        unitPricePiasters: 185000,
        lineTotalPiasters: 370000,
      ),
      Phase1InvoiceLine(
        code: 'SW-00205',
        name: 'قاعدة تواليت إيديال ستاندرد أبيض',
        quantity: 1,
        unitPricePiasters: 420000,
        lineTotalPiasters: 420000,
      ),
    ],
    subtotalPiasters: 790000,
    discountPiasters: 40000,
    totalPiasters: 750000,
    paidPiasters: 500000,
    remainingPiasters: 250000,
    warrantyMonths: 24,
  );

  final lines50 = List.generate(50, (i) {
    final idx = i + 1;
    return Phase1InvoiceLine(
      code: 'SW-${idx.toString().padLeft(5, '0')}',
      name: 'خلاط حوض ديورافيت كروم موديل رقم $idx',
      quantity: 2,
      unitPricePiasters: 10000 + idx * 500,
      lineTotalPiasters: 2 * (10000 + idx * 500),
    );
  });
  final total50 = lines50.fold<int>(0, (sum, l) => sum + l.lineTotalPiasters);

  final invoice50 = Phase1InvoiceDocumentData(
    storeName: 'معرض النور للأدوات الصحية',
    branchName: 'الفرع الرئيسي',
    invoiceNumber: 'B1-W1-000050',
    formattedDate: '2026-12-19 22:35',
    customerName: 'مقاول - شركة البناء الحديثة',
    employeeName: 'محمد علي',
    lines: lines50,
    subtotalPiasters: total50,
    discountPiasters: 0,
    totalPiasters: total50,
    paidPiasters: total50,
    remainingPiasters: 0,
    warrantyMonths: 24,
  );

  final outDir = Directory('build/print_samples')..createSync(recursive: true);

  Future<void> write(String name, Future<List<int>> bytesFuture) async {
    final file = File('${outDir.path}/$name');
    final bytes = await bytesFuture;
    await file.writeAsBytes(bytes, flush: true);
    stdout.writeln('${file.path}  (${bytes.length} bytes)');
  }

  await write('invoice_a4.pdf', generator.buildA4InvoicePdf(sampleInvoice));
  await write('invoice_a4_50_lines.pdf', generator.buildA4InvoicePdf(invoice50));
  await write(
    'receipt_80mm.pdf',
    generator.buildThermalReceiptPdf(sampleInvoice, paperWidthMm: 80),
  );
  await write(
    'receipt_58mm.pdf',
    generator.buildThermalReceiptPdf(sampleInvoice, paperWidthMm: 58),
  );

  stdout.writeln('Done. Open the PDFs and print them to verify layout.');
}
