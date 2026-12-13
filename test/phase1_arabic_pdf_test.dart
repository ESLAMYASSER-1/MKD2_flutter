import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shop_manager/core/printing/phase1_arabic_print.dart';

void main() {
  test('Generates Arabic RTL A4 PDF and 80mm/58mm thermal receipt PDFs + ESC/POS raster bytes', () async {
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
      formattedDate: '2026-12-13 22:30',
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

    final a4Pdf = await generator.buildA4InvoicePdf(sampleInvoice);
    final thermal80Pdf = await generator.buildThermalReceiptPdf(sampleInvoice, paperWidthMm: 80);
    final thermal58Pdf = await generator.buildThermalReceiptPdf(sampleInvoice, paperWidthMm: 58);

    expect(a4Pdf.length, greaterThan(5000));
    expect(thermal80Pdf.length, greaterThan(4000));
    expect(thermal58Pdf.length, greaterThan(4000));

    final outDir = await Directory.systemTemp.createTemp('phase1_pdf_samples_');
    try {
      final a4File = File('${outDir.path}/sample_invoice_a4.pdf');
      final thermal80File = File('${outDir.path}/sample_receipt_80mm.pdf');
      final thermal58File = File('${outDir.path}/sample_receipt_58mm.pdf');
      await a4File.writeAsBytes(a4Pdf, flush: true);
      await thermal80File.writeAsBytes(thermal80Pdf, flush: true);
      await thermal58File.writeAsBytes(thermal58Pdf, flush: true);
      expect(await a4File.length(), equals(a4Pdf.length));
      expect(await thermal80File.length(), equals(thermal80Pdf.length));
      expect(await thermal58File.length(), equals(thermal58Pdf.length));
    } finally {
      if (await outDir.exists()) {
        await outDir.delete(recursive: true);
      }
    }

    // Verify ESC/POS GS v 0 monochrome raster encoder on an 8x2 black-and-white test block
    final rgba = Uint8List.fromList([
      // Row 0: 4 black pixels, 4 white pixels
      0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255, 0, 0, 0, 255,
      255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255, 255,
      // Row 1: alternating black/white
      0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 255, 255, 255, 255, 255,
      0, 0, 0, 255, 255, 255, 255, 255, 0, 0, 0, 255, 255, 255, 255, 255,
    ]);
    final escpos = encodeEscPosRasterFromRgba(rgbaBytes: rgba, width: 8, height: 2);
    // ESC @ (1B 40), GS v 0 00 (1D 76 30 00), widthBytes=1 (01 00), height=2 (02 00), data: 0xF0, 0xAA
    expect(escpos.sublist(0, 12), [
      0x1B, 0x40,
      0x1D, 0x76, 0x30, 0x00,
      0x01, 0x00,
      0x02, 0x00,
      0xF0, 0xAA,
    ]);
  });

  test('Handles 50 item rows cleanly across multi-page A4 and continuous thermal rolls', () async {
    final regularBytes = await File('assets/fonts/NotoSansArabic-Regular.ttf').readAsBytes();
    final boldBytes = await File('assets/fonts/NotoSansArabic-Bold.ttf').readAsBytes();
    final fallbackBytes = await File('assets/fonts/NotoSans-Regular.ttf').readAsBytes();

    final generator = Phase1ArabicPdfGenerator(
      regularFont: pw.Font.ttf(regularBytes.buffer.asByteData()),
      boldFont: pw.Font.ttf(boldBytes.buffer.asByteData()),
      fallbackFont: pw.Font.ttf(fallbackBytes.buffer.asByteData()),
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
      formattedDate: '2026-12-14 00:05',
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

    final a4Pdf = await generator.buildA4InvoicePdf(invoice50);
    final thermal80Pdf = await generator.buildThermalReceiptPdf(invoice50, paperWidthMm: 80);
    final thermal58Pdf = await generator.buildThermalReceiptPdf(invoice50, paperWidthMm: 58);

    expect(a4Pdf.length, greaterThan(10000));
    expect(thermal80Pdf.length, greaterThan(10000));
    expect(thermal58Pdf.length, greaterThan(10000));
  });
}
