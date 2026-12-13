import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

class Phase1InvoiceLine {
  final String code;
  final String name;
  final double quantity;
  final int unitPricePiasters;
  final int lineTotalPiasters;

  const Phase1InvoiceLine({
    required this.code,
    required this.name,
    required this.quantity,
    required this.unitPricePiasters,
    required this.lineTotalPiasters,
  });
}

class Phase1InvoiceDocumentData {
  final String storeName;
  final String branchName;
  final String invoiceNumber;
  final String formattedDate;
  final String customerName;
  final String employeeName;
  final List<Phase1InvoiceLine> lines;
  final int subtotalPiasters;
  final int discountPiasters;
  final int totalPiasters;
  final int paidPiasters;
  final int remainingPiasters;
  final int warrantyMonths;

  const Phase1InvoiceDocumentData({
    required this.storeName,
    required this.branchName,
    required this.invoiceNumber,
    required this.formattedDate,
    required this.customerName,
    required this.employeeName,
    required this.lines,
    required this.subtotalPiasters,
    required this.discountPiasters,
    required this.totalPiasters,
    required this.paidPiasters,
    required this.remainingPiasters,
    required this.warrantyMonths,
  });
}

String formatEgp(int piasters) {
  final negative = piasters < 0;
  final abs = piasters.abs();
  final pounds = abs ~/ 100;
  final rem = (abs % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$pounds.$rem ج.م';
}

class Phase1ArabicPdfGenerator {
  final pw.Font regularFont;
  final pw.Font boldFont;
  final pw.Font? fallbackFont;

  const Phase1ArabicPdfGenerator({
    required this.regularFont,
    required this.boldFont,
    this.fallbackFont,
  });

  pw.ThemeData get _theme => pw.ThemeData.withFont(
        base: regularFont,
        bold: boldFont,
        fontFallback: fallbackFont != null ? [fallbackFont!] : const [],
      );

  /// Renders an Arabic label alongside an explicitly LTR value (e.g., codes, invoice numbers, ISO dates)
  /// so package:pdf's bidi algorithm never reverses hyphenated Latin tokens.
  pw.Widget _rtlLabelLtrValue(
    String arabicLabel,
    String ltrValue, {
    double fontSize = 10,
    bool boldValue = false,
  }) {
    final labelStyle = pw.TextStyle(font: regularFont, fontSize: fontSize);
    final valueStyle = pw.TextStyle(
      font: boldValue ? boldFont : regularFont,
      fontSize: fontSize,
    );
    return pw.Row(
      mainAxisSize: pw.MainAxisSize.min,
      children: [
        pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Text(arabicLabel, style: labelStyle),
        ),
        pw.SizedBox(width: 4),
        pw.Directionality(
          textDirection: pw.TextDirection.ltr,
          child: pw.Text(ltrValue, style: valueStyle),
        ),
      ],
    );
  }

  pw.Widget _ltrText(String text, {pw.TextStyle? style, pw.TextAlign? align}) {
    return pw.Directionality(
      textDirection: pw.TextDirection.ltr,
      child: pw.Text(text, style: style, textAlign: align),
    );
  }

  Future<Uint8List> buildA4InvoicePdf(Phase1InvoiceDocumentData data) async {
    final doc = pw.Document(theme: _theme);

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(24),
        textDirection: pw.TextDirection.rtl,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        maxPages: 50,
        header: (context) {
          if (context.pageNumber == 1) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          data.storeName,
                          style: pw.TextStyle(font: boldFont, fontSize: 18),
                        ),
                        pw.Text('الفرع: ${data.branchName}'),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          'فاتورة مبيعات',
                          style: pw.TextStyle(font: boldFont, fontSize: 16),
                        ),
                        _rtlLabelLtrValue('رقم الفاتورة:', data.invoiceNumber),
                        _rtlLabelLtrValue('التاريخ:', data.formattedDate),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: 10),
                pw.Divider(),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text('العميل: ${data.customerName}'),
                    pw.Text('الموظف: ${data.employeeName}'),
                  ],
                ),
                pw.SizedBox(height: 10),
              ],
            );
          }
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(data.storeName, style: pw.TextStyle(font: boldFont, fontSize: 11)),
                _rtlLabelLtrValue('تابع فاتورة رقم:', data.invoiceNumber, fontSize: 10),
              ],
            ),
          );
        },
        footer: (context) {
          return pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              pw.Divider(),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'الضمان: ${data.warrantyMonths} شهراً من تاريخ الفاتورة.',
                    style: const pw.TextStyle(fontSize: 10),
                  ),
                  pw.Text(
                    'صفحة ${context.pageNumber} من ${context.pagesCount}',
                    style: const pw.TextStyle(fontSize: 9),
                  ),
                ],
              ),
            ],
          );
        },
        build: (context) => [
          pw.Table(
            border: pw.TableBorder.all(color: PdfColors.grey400),
            columnWidths: const {
              0: pw.FlexColumnWidth(1.2),
              1: pw.FlexColumnWidth(1.2),
              2: pw.FlexColumnWidth(0.75),
              3: pw.FlexColumnWidth(2.8),
              4: pw.FlexColumnWidth(1.3),
              5: pw.FlexColumnWidth(0.55),
            },
            children: [
              pw.TableRow(
                repeat: true,
                decoration: const pw.BoxDecoration(color: PdfColors.grey200),
                children: [
                  _tableHeader('الإجمالي'),
                  _tableHeader('سعر الوحدة'),
                  _tableHeader('الكمية'),
                  _tableHeader('الصنف'),
                  _tableHeader('الكود'),
                  _tableHeader('م'),
                ],
              ),
              for (var i = 0; i < data.lines.length; i++)
                pw.TableRow(
                  children: [
                    _tableCell(pw.Text(formatEgp(data.lines[i].lineTotalPiasters), style: const pw.TextStyle(fontSize: 10))),
                    _tableCell(pw.Text(formatEgp(data.lines[i].unitPricePiasters), style: const pw.TextStyle(fontSize: 10))),
                    _tableCell(_ltrText(data.lines[i].quantity.toString(), style: const pw.TextStyle(fontSize: 10))),
                    _tableCell(pw.Text(data.lines[i].name, style: const pw.TextStyle(fontSize: 10))),
                    _tableCell(_ltrText(data.lines[i].code, style: const pw.TextStyle(fontSize: 10))),
                    _tableCell(_ltrText('${i + 1}', style: const pw.TextStyle(fontSize: 10))),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Container(
              width: 220,
              padding: const pw.EdgeInsets.all(10),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _summaryRow('المجموع الفرعي', formatEgp(data.subtotalPiasters)),
                  _summaryRow('الخصم', formatEgp(data.discountPiasters)),
                  pw.Divider(),
                  _summaryRow('الإجمالي', formatEgp(data.totalPiasters), bold: true),
                  _summaryRow('المدفوع', formatEgp(data.paidPiasters)),
                  _summaryRow('المتبقي', formatEgp(data.remainingPiasters)),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _tableHeader(String text) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Text(
        text,
        style: pw.TextStyle(font: boldFont, fontSize: 10),
        textAlign: pw.TextAlign.right,
      ),
    );
  }

  pw.Widget _tableCell(pw.Widget child) {
    return pw.Padding(
      padding: const pw.EdgeInsets.all(6),
      child: pw.Align(
        alignment: pw.Alignment.centerRight,
        child: child,
      ),
    );
  }

  Future<Uint8List> buildThermalReceiptPdf(
    Phase1InvoiceDocumentData data, {
    required double paperWidthMm,
  }) async {
    final doc = pw.Document(theme: _theme);
    final format = PdfPageFormat(
      paperWidthMm * PdfPageFormat.mm,
      double.infinity,
      marginAll: 3 * PdfPageFormat.mm,
    );
    final baseSize = paperWidthMm <= 58 ? 8.0 : 9.5;

    doc.addPage(
      pw.Page(
        pageFormat: format,
        build: (context) {
          return pw.Directionality(
            textDirection: pw.TextDirection.rtl,
            child: pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                pw.Center(
                  child: pw.Text(
                    data.storeName,
                    style: pw.TextStyle(font: boldFont, fontSize: baseSize + 3),
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    'فرع: ${data.branchName}',
                    style: pw.TextStyle(fontSize: baseSize),
                  ),
                ),
                pw.Divider(thickness: 0.5),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: _rtlLabelLtrValue('رقم:', data.invoiceNumber, fontSize: baseSize),
                ),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: _rtlLabelLtrValue('التاريخ:', data.formattedDate, fontSize: baseSize),
                ),
                pw.Text('العميل: ${data.customerName}', style: pw.TextStyle(fontSize: baseSize)),
                pw.Divider(thickness: 0.5),
                for (var i = 0; i < data.lines.length; i++) ...[
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      _ltrText(
                        '${i + 1}.',
                        style: pw.TextStyle(font: boldFont, fontSize: baseSize),
                      ),
                      pw.SizedBox(width: 4),
                      pw.Expanded(
                        child: pw.Text(
                          data.lines[i].name,
                          style: pw.TextStyle(font: boldFont, fontSize: baseSize),
                          textAlign: pw.TextAlign.right,
                        ),
                      ),
                      pw.SizedBox(width: 4),
                      _ltrText(
                        data.lines[i].code,
                        style: pw.TextStyle(font: regularFont, fontSize: baseSize - 0.5),
                      ),
                    ],
                  ),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      _ltrText(
                        '${data.lines[i].quantity} × ${(data.lines[i].unitPricePiasters / 100).toStringAsFixed(2)}',
                        style: pw.TextStyle(fontSize: baseSize - 0.5),
                      ),
                      pw.Text(
                        formatEgp(data.lines[i].lineTotalPiasters),
                        style: pw.TextStyle(fontSize: baseSize - 0.5),
                      ),
                    ],
                  ),
                  pw.SizedBox(height: 3),
                ],
                pw.Divider(thickness: 0.5),
                _summaryRow('الإجمالي', formatEgp(data.totalPiasters), bold: true, fontSize: baseSize + 1),
                _summaryRow('المدفوع', formatEgp(data.paidPiasters), fontSize: baseSize),
                _summaryRow('المتبقي', formatEgp(data.remainingPiasters), fontSize: baseSize),
                pw.SizedBox(height: 6),
                pw.Center(
                  child: pw.Text(
                    'ضمان ${data.warrantyMonths} شهر - شكراً لتعاملكم معنا',
                    style: pw.TextStyle(fontSize: baseSize - 0.5),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return doc.save();
  }

  pw.Widget _summaryRow(
    String label,
    String value, {
    bool bold = false,
    double fontSize = 10,
  }) {
    final style = pw.TextStyle(
      font: bold ? boldFont : regularFont,
      fontSize: fontSize,
    );
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: style),
        pw.Text(value, style: style),
      ],
    );
  }
}

/// Encodes monochrome thresholded RGBA pixels into ESC/POS raster bit image (`GS v 0`).
/// Width is padded to a multiple of 8 pixels as required by ESC/POS.
Uint8List encodeEscPosRasterFromRgba({
  required Uint8List rgbaBytes,
  required int width,
  required int height,
  int luminanceThreshold = 180,
}) {
  final widthBytes = (width + 7) ~/ 8;
  final header = <int>[
    0x1B, 0x40, // ESC @ (Initialize printer)
    0x1D, 0x76, 0x30, 0x00, // GS v 0 m=0 (Normal mode)
    widthBytes & 0xFF,
    (widthBytes >> 8) & 0xFF,
    height & 0xFF,
    (height >> 8) & 0xFF,
  ];
  final bitmap = Uint8List(widthBytes * height);

  for (var y = 0; y < height; y++) {
    for (var x = 0; x < width; x++) {
      final idx = (y * width + x) * 4;
      final r = rgbaBytes[idx];
      final g = rgbaBytes[idx + 1];
      final b = rgbaBytes[idx + 2];
      final a = rgbaBytes[idx + 3];
      // Transparent pixels treated as white; dark pixels printed as 1 bit.
      final luma = a < 128 ? 255 : ((0.299 * r) + (0.587 * g) + (0.114 * b)).round();
      if (luma < luminanceThreshold) {
        final byteIndex = y * widthBytes + (x >> 3);
        bitmap[byteIndex] |= 1 << (7 - (x & 7));
      }
    }
  }

  final out = BytesBuilder(copy: false)
    ..add(header)
    ..add(bitmap)
    ..add(const [0x1B, 0x64, 0x04, 0x1D, 0x56, 0x00]); // Feed 4 lines + Full cut
  return out.toBytes();
}
