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

  /// 0 for the original copy, 1+ for a reprint (copy number = value + 1).
  final int reprintCopy;

  /// Customer balance before / after this invoice (printed when provided).
  final int? previousBalancePiasters;
  final int? currentBalancePiasters;

  /// Amount of this invoice settled from an existing customer credit.
  final int customerCreditPiasters;

  /// Printed heading, e.g. 'فاتورة مبيعات' or 'مرتجع مبيعات'.
  final String documentTitle;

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
    this.reprintCopy = 0,
    this.previousBalancePiasters,
    this.currentBalancePiasters,
    this.customerCreditPiasters = 0,
    this.documentTitle = 'فاتورة مبيعات',
  });

  bool get isReprint => reprintCopy > 0;
  int get copyNumber => reprintCopy + 1;

  /// Balance captions to print: previous/current when they differ, otherwise a
  /// single current-balance line.
  List<String> get balanceLabels {
    final previous = previousBalancePiasters;
    final current = currentBalancePiasters;
    if (previous == null && current == null) return const [];
    if (previous != null && current != null && previous != current) {
      return [
        'الرصيد السابق: ${formatEgp(previous)}',
        'الرصيد الحالي: ${formatEgp(current)}',
      ];
    }
    return ['رصيد العميل: ${formatEgp(current ?? previous!)}'];
  }
}

/// Data of a customer payment (collection) receipt.
class Phase1PaymentReceiptData {
  final String storeName;
  final String branchName;
  final String receiptNumber;
  final String formattedDate;
  final String customerName;
  final String employeeName;
  final int amountPiasters;
  final int allocatedPiasters;
  final int balanceAfterPiasters;
  final String paymentMethod;
  final int reprintCopy;

  /// Heading, e.g. 'وصل تحصيل' or 'وصل دفعة مورد'.
  final String title;

  /// Caption of the party line, e.g. 'العميل' or 'المورد'.
  final String partyCaption;

  /// Label of the main amount row, e.g. 'المبلغ المحصل' or 'قيمة المصروف'.
  final String amountLabel;

  /// Collections show the allocated amount; vouchers do not.
  final bool showAllocated;
  final String allocatedLabel;

  /// Expense vouchers have no running balance to show.
  final bool showBalance;

  /// Overrides the derived 'رصيد العميل' label.
  final String? balanceLabelOverride;

  /// 'العميل' -> 'توقيع العميل'.
  final String signaturePartyLabel;

  /// Replaces the default closing line when set.
  final String? footerText;

  const Phase1PaymentReceiptData({
    required this.storeName,
    required this.branchName,
    required this.receiptNumber,
    required this.formattedDate,
    required this.customerName,
    required this.employeeName,
    required this.amountPiasters,
    required this.allocatedPiasters,
    required this.balanceAfterPiasters,
    required this.paymentMethod,
    this.reprintCopy = 0,
    this.title = 'وصل تحصيل',
    this.partyCaption = 'العميل',
    this.amountLabel = 'المبلغ المحصل',
    this.showAllocated = true,
    this.allocatedLabel = 'موزع على الفواتير',
    this.showBalance = true,
    this.balanceLabelOverride,
    this.signaturePartyLabel = 'العميل',
    this.footerText,
  });

  bool get isReprint => reprintCopy > 0;
  int get copyNumber => reprintCopy + 1;

  Phase1PaymentReceiptData withReprintCopy(int copy) => Phase1PaymentReceiptData(
        storeName: storeName,
        branchName: branchName,
        receiptNumber: receiptNumber,
        formattedDate: formattedDate,
        customerName: customerName,
        employeeName: employeeName,
        amountPiasters: amountPiasters,
        allocatedPiasters: allocatedPiasters,
        balanceAfterPiasters: balanceAfterPiasters,
        paymentMethod: paymentMethod,
        reprintCopy: copy,
        title: title,
        partyCaption: partyCaption,
        amountLabel: amountLabel,
        showAllocated: showAllocated,
        allocatedLabel: allocatedLabel,
        showBalance: showBalance,
        balanceLabelOverride: balanceLabelOverride,
        signaturePartyLabel: signaturePartyLabel,
        footerText: footerText,
      );
}

String formatEgp(int piasters) {  final negative = piasters < 0;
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

  Future<Uint8List> buildA4InvoicePdf(
    Phase1InvoiceDocumentData data, {
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final doc = pw.Document(theme: _theme);
    // A5 (and narrower) needs tighter margins and smaller type: the A4 metrics
    // look oversized and crowd the table on a half-size sheet.
    final compact = pageFormat.width < 500;
    final margin = compact ? 14.0 : 24.0;
    final bodyFont = compact ? 8.5 : 10.0;
    final titleFont = compact ? 13.0 : 16.0;
    final storeFont = compact ? 14.0 : 18.0;
    final cellPadding = compact ? 3.5 : 6.0;
    final summaryWidth = compact ? 170.0 : 220.0;
    final summaryPadding = compact ? 6.0 : 10.0;
    final summaryFont = compact ? 9.0 : 10.0;
    final footerFont = compact ? 8.0 : 10.0;

    doc.addPage(
      pw.MultiPage(
        pageFormat: pageFormat,
        margin: pw.EdgeInsets.all(margin),
        textDirection: pw.TextDirection.rtl,
        crossAxisAlignment: pw.CrossAxisAlignment.stretch,
        maxPages: 50,
        header: (context) {
          if (context.pageNumber == 1) {
            return pw.Column(
              crossAxisAlignment: pw.CrossAxisAlignment.stretch,
              children: [
                if (data.isReprint) ...[
                  _reprintBanner(data, fontSize: compact ? 10 : 12),
                  pw.SizedBox(height: 6),
                ],
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: pw.CrossAxisAlignment.start,
                  children: [
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          data.storeName,
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: storeFont,
                          ),
                        ),
                        pw.Text(
                          'الفرع: ${data.branchName}',
                          style: pw.TextStyle(fontSize: bodyFont),
                        ),
                      ],
                    ),
                    pw.Column(
                      crossAxisAlignment: pw.CrossAxisAlignment.start,
                      children: [
                        pw.Text(
                          data.documentTitle,
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: titleFont,
                          ),
                        ),
                        _rtlLabelLtrValue(
                          'رقم الفاتورة:',
                          data.invoiceNumber,
                          fontSize: bodyFont,
                        ),
                        _rtlLabelLtrValue(
                          'التاريخ:',
                          data.formattedDate,
                          fontSize: bodyFont,
                        ),
                      ],
                    ),
                  ],
                ),
                pw.SizedBox(height: compact ? 6 : 10),
                pw.Divider(),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Text(
                      'العميل: ${data.customerName}',
                      style: pw.TextStyle(fontSize: bodyFont),
                    ),
                    pw.Text(
                      'الموظف: ${data.employeeName}',
                      style: pw.TextStyle(fontSize: bodyFont),
                    ),
                  ],
                ),
                for (final label in data.balanceLabels)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      label,
                      style: pw.TextStyle(fontSize: bodyFont),
                    ),
                  ),
                pw.SizedBox(height: compact ? 6 : 10),
              ],
            );
          }
          return pw.Padding(
            padding: const pw.EdgeInsets.only(bottom: 8),
            child: pw.Row(
              mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
              children: [
                pw.Text(
                  data.storeName,
                  style: pw.TextStyle(
                    font: boldFont,
                    fontSize: bodyFont + 1,
                  ),
                ),
                _rtlLabelLtrValue(
                  'تابع فاتورة رقم:',
                  data.invoiceNumber,
                  fontSize: bodyFont,
                ),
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
                    style: pw.TextStyle(fontSize: footerFont),
                  ),
                  pw.Text(
                    'صفحة ${context.pageNumber} من ${context.pagesCount}',
                    style: pw.TextStyle(fontSize: footerFont - 1),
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
                  _tableHeader('الإجمالي',
                      fontSize: bodyFont, padding: cellPadding),
                  _tableHeader('سعر الوحدة',
                      fontSize: bodyFont, padding: cellPadding),
                  _tableHeader('الكمية',
                      fontSize: bodyFont, padding: cellPadding),
                  _tableHeader('الصنف',
                      fontSize: bodyFont, padding: cellPadding),
                  _tableHeader('الكود',
                      fontSize: bodyFont, padding: cellPadding),
                  _tableHeader('م', fontSize: bodyFont, padding: cellPadding),
                ],
              ),
              for (var i = 0; i < data.lines.length; i++)
                pw.TableRow(
                  children: [
                    _tableCell(
                      pw.Text(
                        formatEgp(data.lines[i].lineTotalPiasters),
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                      padding: cellPadding,
                    ),
                    _tableCell(
                      pw.Text(
                        formatEgp(data.lines[i].unitPricePiasters),
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                      padding: cellPadding,
                    ),
                    _tableCell(
                      _ltrText(
                        data.lines[i].quantity.toString(),
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                      padding: cellPadding,
                    ),
                    _tableCell(
                      pw.Text(
                        data.lines[i].name,
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                      padding: cellPadding,
                    ),
                    _tableCell(
                      _ltrText(
                        data.lines[i].code,
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                      padding: cellPadding,
                    ),
                    _tableCell(
                      _ltrText(
                        '${i + 1}',
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                      padding: cellPadding,
                    ),
                  ],
                ),
            ],
          ),
          pw.SizedBox(height: compact ? 10 : 16),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Container(
              width: summaryWidth,
              padding: pw.EdgeInsets.all(summaryPadding),
              decoration: pw.BoxDecoration(
                border: pw.Border.all(color: PdfColors.grey400),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _summaryRow(
                    'المجموع الفرعي',
                    formatEgp(data.subtotalPiasters),
                    fontSize: summaryFont,
                  ),
                  _summaryRow(
                    'الخصم',
                    formatEgp(data.discountPiasters),
                    fontSize: summaryFont,
                  ),
                  pw.Divider(),
                  _summaryRow(
                    'الإجمالي',
                    formatEgp(data.totalPiasters),
                    bold: true,
                    fontSize: summaryFont,
                  ),
                  _summaryRow(
                    'المدفوع',
                    formatEgp(data.paidPiasters),
                    fontSize: summaryFont,
                  ),
                  _summaryRow(
                    'المتبقي',
                    formatEgp(data.remainingPiasters),
                    fontSize: summaryFont,
                  ),
                  if (data.customerCreditPiasters > 0)
                    _summaryRow(
                      'من رصيد العميل',
                      formatEgp(data.customerCreditPiasters),
                      fontSize: summaryFont,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return doc.save();
  }

  pw.Widget _tableHeader(
    String text, {
    required double fontSize,
    required double padding,
  }) {
    return pw.Padding(
      padding: pw.EdgeInsets.all(padding),
      child: pw.Text(
        text,
        style: pw.TextStyle(font: boldFont, fontSize: fontSize),
        textAlign: pw.TextAlign.right,
      ),
    );
  }

  pw.Widget _tableCell(pw.Widget child, {required double padding}) {
    return pw.Padding(
      padding: pw.EdgeInsets.all(padding),
      child: pw.Align(
        alignment: pw.Alignment.centerRight,
        child: child,
      ),
    );
  }

  Future<Uint8List> buildA5InvoicePdf(Phase1InvoiceDocumentData data) =>
      buildA4InvoicePdf(data, pageFormat: PdfPageFormat.a5);

  Future<Uint8List> buildThermalReceiptPdf(
    Phase1InvoiceDocumentData data, {
    required double paperWidthMm,
    double marginMm = 3,
  }) async {
    final doc = pw.Document(theme: _theme);
    final format = PdfPageFormat(
      paperWidthMm * PdfPageFormat.mm,
      double.infinity,
      marginAll: marginMm * PdfPageFormat.mm,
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
                if (data.isReprint) ...[
                  _reprintBanner(data, fontSize: baseSize),
                  pw.SizedBox(height: 4),
                ],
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
                if (data.documentTitle != 'فاتورة مبيعات')
                  pw.Center(
                    child: pw.Text(
                      data.documentTitle,
                      style: pw.TextStyle(font: boldFont, fontSize: baseSize),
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
                for (final label in data.balanceLabels)
                  pw.Text(label, style: pw.TextStyle(fontSize: baseSize)),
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
                if (data.customerCreditPiasters > 0)
                  _summaryRow(
                    'من رصيد العميل',
                    formatEgp(data.customerCreditPiasters),
                    fontSize: baseSize,
                  ),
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

  /// A4/A5 customer-payment (collection) receipt.
  Future<Uint8List> buildPaymentReceiptA4Pdf(
    Phase1PaymentReceiptData data, {
    PdfPageFormat pageFormat = PdfPageFormat.a4,
  }) async {
    final doc = pw.Document(theme: _theme);
    final compact = pageFormat.width < 500;
    final margin = compact ? 16.0 : 28.0;
    final base = compact ? 10.0 : 12.0;
    final balanceLabel = data.balanceLabelOverride ??
        (data.balanceAfterPiasters < 0 ? 'رصيد دائن للعميل' : 'رصيد العميل');

    doc.addPage(
      pw.Page(
        pageFormat: pageFormat,
        margin: pw.EdgeInsets.all(margin),
        build: (context) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (data.isReprint) ...[
                pw.Container(
                  padding: const pw.EdgeInsets.all(4),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.red, width: 1),
                  ),
                  child: pw.Text(
                    'إعادة طباعة - نسخة ${data.copyNumber}',
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: base,
                      color: PdfColors.red,
                    ),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.SizedBox(height: 8),
              ],
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        data.storeName,
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: base + 6,
                        ),
                      ),
                      pw.Text(
                        'الفرع: ${data.branchName}',
                        style: pw.TextStyle(fontSize: base),
                      ),
                    ],
                  ),
                  pw.Column(
                    crossAxisAlignment: pw.CrossAxisAlignment.start,
                    children: [
                      pw.Text(
                        data.title,
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: base + 4,
                        ),
                      ),
                      _rtlLabelLtrValue(
                        'رقم الوصل:',
                        data.receiptNumber,
                        fontSize: base,
                      ),
                      _rtlLabelLtrValue(
                        'التاريخ:',
                        data.formattedDate,
                        fontSize: base,
                      ),
                    ],
                  ),
                ],
              ),
              pw.SizedBox(height: 12),
              pw.Divider(),
              pw.SizedBox(height: 8),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    '${data.partyCaption}: ${data.customerName}',
                    style: pw.TextStyle(fontSize: base),
                  ),
                  pw.Text(
                    'الموظف: ${data.employeeName}',
                    style: pw.TextStyle(fontSize: base),
                  ),
                ],
              ),
              pw.SizedBox(height: 16),
              pw.Container(
                padding: pw.EdgeInsets.all(compact ? 8 : 12),
                decoration: pw.BoxDecoration(
                  border: pw.Border.all(color: PdfColors.grey400),
                ),
                child: pw.Column(
                  crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                  children: [
                    _summaryRow(
                      data.amountLabel,
                      formatEgp(data.amountPiasters),
                      bold: true,
                      fontSize: base + 2,
                    ),
                    if (data.showAllocated)
                      _summaryRow(
                        data.allocatedLabel,
                        formatEgp(data.allocatedPiasters),
                        fontSize: base,
                      ),
                    _summaryRow(
                      'طريقة الدفع',
                      data.paymentMethod,
                      fontSize: base,
                    ),
                    if (data.showBalance)
                      _summaryRow(
                        balanceLabel,
                        formatEgp(data.balanceAfterPiasters.abs()),
                        fontSize: base,
                      ),
                  ],
                ),
              ),
              pw.SizedBox(height: 40),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    'توقيع ${data.signaturePartyLabel}: ....................',
                    style: pw.TextStyle(fontSize: base),
                  ),
                  pw.Text(
                    'توقيع الموظف: ....................',
                    style: pw.TextStyle(fontSize: base),
                  ),
                ],
              ),
              pw.SizedBox(height: 8),
              pw.Center(
                child: pw.Text(
                  data.footerText ?? 'شكراً لتعاملكم معنا',
                  style: pw.TextStyle(fontSize: base),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return doc.save();
  }

  /// Thermal customer-payment (collection) receipt.
  Future<Uint8List> buildPaymentReceiptPdf(    Phase1PaymentReceiptData data, {
    double paperWidthMm = 80,
    double marginMm = 3,
  }) async {
    final doc = pw.Document(theme: _theme);
    final format = PdfPageFormat(
      paperWidthMm * PdfPageFormat.mm,
      double.infinity,
      marginAll: marginMm * PdfPageFormat.mm,
    );
    final baseSize = paperWidthMm <= 58 ? 8.0 : 9.5;

    doc.addPage(
      pw.Page(
        pageFormat: format,
        build: (context) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: pw.Column(
            crossAxisAlignment: pw.CrossAxisAlignment.stretch,
            children: [
              if (data.isReprint) ...[
                pw.Container(
                  width: double.infinity,
                  padding:
                      const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
                  decoration: pw.BoxDecoration(
                    border: pw.Border.all(color: PdfColors.red, width: 1),
                  ),
                  child: pw.Text(
                    'إعادة طباعة - نسخة ${data.copyNumber}',
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: baseSize,
                      color: PdfColors.red,
                    ),
                    textAlign: pw.TextAlign.center,
                  ),
                ),
                pw.SizedBox(height: 4),
              ],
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
              pw.Center(
                child: pw.Text(
                  data.title,
                  style: pw.TextStyle(font: boldFont, fontSize: baseSize + 1),
                ),
              ),
              pw.Divider(thickness: 0.5),
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: _rtlLabelLtrValue('رقم الوصل:', data.receiptNumber,
                    fontSize: baseSize),
              ),
              pw.Align(
                alignment: pw.Alignment.centerRight,
                child: _rtlLabelLtrValue('التاريخ:', data.formattedDate,
                    fontSize: baseSize),
              ),
              pw.Text('${data.partyCaption}: ${data.customerName}',
                  style: pw.TextStyle(fontSize: baseSize)),
              pw.Text('الموظف: ${data.employeeName}',
                  style: pw.TextStyle(fontSize: baseSize)),
              pw.Divider(thickness: 0.5),
              _summaryRow(data.amountLabel, formatEgp(data.amountPiasters),
                  bold: true, fontSize: baseSize + 1),
              if (data.showAllocated)
                _summaryRow(data.allocatedLabel,
                    formatEgp(data.allocatedPiasters), fontSize: baseSize),
              _summaryRow('طريقة الدفع', data.paymentMethod,
                  fontSize: baseSize),
              if (data.showBalance)
                _summaryRow(
                  data.balanceLabelOverride ??
                      (data.balanceAfterPiasters < 0
                          ? 'رصيد دائن للعميل'
                          : 'رصيد العميل'),
                  formatEgp(data.balanceAfterPiasters.abs()),
                  fontSize: baseSize,
                ),
              pw.SizedBox(height: 6),
              pw.Center(
                child: pw.Text(
                  data.footerText ?? 'شكراً لتعاملكم معنا',
                  style: pw.TextStyle(fontSize: baseSize - 0.5),
                ),
              ),
            ],
          ),
        ),
      ),
    );

    return doc.save();
  }

  /// Marks a duplicate copy so staff can tell it apart from the original.
  pw.Widget _reprintBanner(
    Phase1InvoiceDocumentData data, {
    required double fontSize,
  }) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
      decoration: pw.BoxDecoration(
        border: pw.Border.all(color: PdfColors.red, width: 1),
      ),
      child: pw.Text(
        'إعادة طباعة - نسخة ${data.copyNumber}',
        style: pw.TextStyle(
          font: boldFont,
          fontSize: fontSize,
          color: PdfColors.red,
        ),
        textAlign: pw.TextAlign.center,
        textDirection: pw.TextDirection.rtl,
      ),
    );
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
