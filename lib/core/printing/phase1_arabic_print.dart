import 'dart:typed_data';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// One headline figure of a report (label, value and optional detail).
class Phase1ReportMetric {
  final String label;
  final String value;
  final String detail;

  const Phase1ReportMetric(this.label, this.value, [this.detail = '']);
}

/// One table of a report, authored in logical (right-to-left reading) order.
class Phase1ReportTable {
  final String title;
  final List<String> headers;
  final List<List<String>> rows;

  const Phase1ReportTable({
    required this.title,
    required this.headers,
    required this.rows,
  });
}

/// A printable report: header identity, metric cards and tables.
class Phase1ReportDocumentData {
  final String storeName;
  final String branchName;
  final String title;
  final String rangeLabel;
  final String generatedAtLabel;
  final List<Phase1ReportMetric> metrics;
  final List<Phase1ReportTable> tables;

  const Phase1ReportDocumentData({
    required this.storeName,
    required this.branchName,
    required this.title,
    required this.rangeLabel,
    required this.generatedAtLabel,
    this.metrics = const [],
    this.tables = const [],
  });
}

class Phase1InvoiceLine {
  final String code;
  final String name;
  final double quantity;
  final int unitPricePiasters;
  final int lineTotalPiasters;
  final int discountPiasters;
  final int warrantyMonths;

  const Phase1InvoiceLine({
    required this.code,
    required this.name,
    required this.quantity,
    required this.unitPricePiasters,
    required this.lineTotalPiasters,
    this.discountPiasters = 0,
    this.warrantyMonths = 0,
  });
}

/// One service charged on an invoice (plumber installation, delivery).
class Phase1ServiceLine {
  final String label;
  final String partyName;
  final int amountPiasters;
  final String statusLabel;

  const Phase1ServiceLine({
    required this.label,
    required this.amountPiasters,
    this.partyName = '',
    this.statusLabel = '',
  });

  /// e.g. 'تركيب سباك - خالد - قيد التوصيل'.
  String get description => [
        label,
        if (partyName.isNotEmpty) partyName,
        if (statusLabel.isNotEmpty) statusLabel,
      ].join(' - ');
}

/// Quantity without a trailing `.0` when it has no decimals (2.0 -> "2").
String formatQuantity(double quantity) {
  if (quantity == quantity.roundToDouble()) {
    return quantity.round().toString();
  }
  return quantity.toString();
}

/// Piasters as a plain number without the currency suffix (invoice columns).
String formatAmount(int piasters) {
  final negative = piasters < 0;
  final abs = piasters.abs();
  final pounds = abs ~/ 100;
  final rem = (abs % 100).toString().padLeft(2, '0');
  return '${negative ? '-' : ''}$pounds.$rem';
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

  /// Services charged on the invoice (plumber commission, delivery), printed
  /// in detail and summed inside the total.
  final List<Phase1ServiceLine> services;

  int get servicesTotalPiasters =>
      services.fold(0, (sum, line) => sum + line.amountPiasters);

  /// Printed heading, e.g. 'فاتورة مبيعات' or 'مرتجع مبيعات'.
  final String documentTitle;

  /// Prints a red "cancelled" banner: the document is a record only and must
  /// not be used to claim money.
  final bool isCancelled;

  /// Extra line under the header, e.g. the original invoice of a return.
  final String? referenceNote;

  /// Summary row captions (a return renames them to what the customer sees).
  final String subtotalLabel;
  final String discountLabel;
  final String totalLabel;
  final String paidLabel;
  final String remainingLabel;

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
    this.services = const [],
    this.documentTitle = 'فاتورة مبيعات',
    this.isCancelled = false,
    this.referenceNote,
    this.subtotalLabel = 'المجموع الفرعي',
    this.discountLabel = 'الخصم',
    this.totalLabel = 'الإجمالي',
    this.paidLabel = 'المدفوع',
    this.remainingLabel = 'المتبقي',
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
        'الرصيد السابق: ${formatAmount(previous)}',
        'الرصيد الحالي: ${formatAmount(current)}',
      ];
    }
    return ['رصيد العميل: ${formatAmount(current ?? previous!)}'];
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
    final labelStyle = pw.TextStyle(
      font: boldFont,
      fontSize: fontSize,
      color: PdfColors.black,
    );
    final valueStyle = pw.TextStyle(
      font: boldValue ? boldFont : regularFont,
      fontSize: fontSize,
      color: PdfColors.black,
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
      child: pw.Text(
        text,
        style: style?.copyWith(color: PdfColors.black) ??
            pw.TextStyle(color: PdfColors.black),
        textAlign: align,
      ),
    );
  }

  /// When [into] is given the page is appended to that document and no bytes
  /// are returned (used to print an invoice together with its linked
  /// receipts/returns as one PDF).
  Future<Uint8List> buildA4InvoicePdf(
    Phase1InvoiceDocumentData data, {
    PdfPageFormat pageFormat = PdfPageFormat.a4,
    Set<String> hiddenColumns = const {},
    pw.Document? into,
  }) async {
    bool show(String columnId) => !hiddenColumns.contains(columnId);
    final doc = into ?? pw.Document(theme: _theme);
    // A5/A6 need proportionally smaller type, margins and spacing so the
    // printed invoice keeps the same visual scale as the A4/Letter layout.
    final compact = pageFormat.width < 500;
    final double scale = pageFormat.width >= 500
        ? 1.0
        : pageFormat.width >= 360
            ? 0.75 // A5
            : 0.58; // A6
    final margin = scale == 1.0 ? 24.0 : (scale >= 0.7 ? 12.0 : 8.0);
    final bodyFont = 10.0 * scale;
    final titleFont = 16.0 * scale;
    final storeFont = 18.0 * scale;
    final cellPadding = scale == 1.0 ? 6.0 : (scale >= 0.7 ? 3.0 : 2.0);
    final summaryWidth = scale == 1.0 ? 220.0 : (scale >= 0.7 ? 160.0 : 120.0);
    final summaryPadding = 10.0 * scale;
    final summaryFont = 10.0 * scale;
    final footerFont = 10.0 * scale;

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
                  _reprintBanner(data, fontSize: 12.0 * scale),
                  pw.SizedBox(height: 6),
                ],
                if (data.isCancelled) ...[
                  _cancelledBanner(fontSize: 12.0 * scale),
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
                          style: pw.TextStyle(
                            font: boldFont,
                            fontSize: bodyFont,
                            color: PdfColors.black,
                          ),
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
                pw.Divider(color: PdfColors.black, thickness: 0.9),
                pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    if (show('customer'))
                      pw.Text(
                        'العميل: ${data.customerName}',
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: bodyFont,
                          color: PdfColors.black,
                        ),
                      ),
                    if (show('employee'))
                      pw.Text(
                        'الموظف: ${data.employeeName}',
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: bodyFont,
                          color: PdfColors.black,
                        ),
                      ),
                  ],
                ),
                for (final label in data.balanceLabels)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      label,
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: bodyFont,
                        color: PdfColors.black,
                      ),
                    ),
                  ),
                if (data.referenceNote != null)
                  pw.Padding(
                    padding: const pw.EdgeInsets.only(top: 2),
                    child: pw.Text(
                      data.referenceNote!,
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: bodyFont,
                        color: PdfColors.black,
                      ),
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
              pw.Divider(color: PdfColors.black, thickness: 0.9),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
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
          _buildInvoiceTable(
            data: data,
            show: show,
            bodyFont: bodyFont,
            cellPadding: cellPadding,
          ),
          if (data.services.isNotEmpty) ...[
            pw.SizedBox(height: compact ? 6 : 10),
            pw.Text(
              'الخدمات',
              style: pw.TextStyle(font: boldFont, fontSize: bodyFont + 0.5),
            ),
            for (final service in data.services)
              pw.Padding(
                padding: const pw.EdgeInsets.only(top: 2),
                child: pw.Row(
                  mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                  children: [
                    pw.Expanded(
                      child: pw.Text(
                        service.description,
                        style: pw.TextStyle(fontSize: bodyFont),
                      ),
                    ),
                    pw.Text(
                      formatAmount(service.amountPiasters),
                      style: pw.TextStyle(
                        font: boldFont,
                        fontSize: bodyFont,
                        color: PdfColors.black,
                      ),
                    ),
                  ],
                ),
              ),
          ],
          pw.SizedBox(height: compact ? 10 : 16),
          pw.Align(
            alignment: pw.Alignment.centerLeft,
            child: pw.Container(
              width: summaryWidth,
              padding: pw.EdgeInsets.all(summaryPadding),
              decoration: pw.BoxDecoration(
                color: PdfColors.white,
                border: pw.Border.all(color: PdfColors.black, width: 0.9),
              ),
              child: pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.stretch,
                children: [
                  _summaryRow(
                    data.subtotalLabel,
                    formatAmount(data.subtotalPiasters),
                    fontSize: summaryFont,
                  ),
                  _summaryRow(
                    data.discountLabel,
                    formatAmount(data.discountPiasters),
                    fontSize: summaryFont,
                  ),
                  if (data.servicesTotalPiasters > 0)
                    _summaryRow(
                      'الخدمات',
                      formatAmount(data.servicesTotalPiasters),
                      fontSize: summaryFont,
                    ),
                  pw.Divider(color: PdfColors.black, thickness: 0.9),
                  _summaryRow(
                    data.totalLabel,
                    formatAmount(data.totalPiasters),
                    bold: true,
                    fontSize: summaryFont,
                  ),
                  _summaryRow(
                    data.paidLabel,
                    formatAmount(data.paidPiasters),
                    fontSize: summaryFont,
                  ),
                  _summaryRow(
                    data.remainingLabel,
                    formatAmount(data.remainingPiasters),
                    fontSize: summaryFont,
                  ),
                  if (data.customerCreditPiasters > 0)
                    _summaryRow(
                      'من رصيد العميل',
                      formatAmount(data.customerCreditPiasters),
                      fontSize: summaryFont,
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );

    return into == null ? doc.save() : Uint8List(0);
  }

  /// Invoice lines table with the optional columns filtered out.
  pw.Widget _buildInvoiceTable({
    required Phase1InvoiceDocumentData data,
    required bool Function(String) show,
    required double bodyFont,
    required double cellPadding,
  }) {
    final style = pw.TextStyle(
      fontSize: bodyFont,
      color: PdfColors.black,
    );
    final boldStyle = pw.TextStyle(
      font: boldFont,
      fontSize: bodyFont,
      color: PdfColors.black,
    );
    final columns = <(String, pw.Widget Function(int), double)>[
      if (show('line_total'))
        (
          'الإجمالي',
          (i) => pw.Text(formatAmount(data.lines[i].lineTotalPiasters),
              style: boldStyle),
          1.2,
        ),
      if (show('discount'))
        (
          'الخصم',
          (i) => pw.Text(
            data.lines[i].discountPiasters == 0
                ? '-'
                : formatAmount(data.lines[i].discountPiasters),
            style: style,
          ),
          0.9,
        ),
      if (show('unit_price'))
        (
          'سعر الوحدة',
          (i) => pw.Text(formatAmount(data.lines[i].unitPricePiasters),
              style: style),
          1.3,
        ),
      if (show('quantity'))
        (
          'الكمية',
          (i) => _ltrText(formatQuantity(data.lines[i].quantity),
              style: style),
          0.75,
        ),
      (
        'الصنف',
        (i) => pw.Text(data.lines[i].name, style: boldStyle),
        2.8,
      ),
      if (show('warranty'))
        (
          'ضمان',
          (i) => _ltrText(
            data.lines[i].warrantyMonths == 0
                ? '-'
                : '${data.lines[i].warrantyMonths}',
            style: style,
          ),
          0.6,
        ),
      if (show('code'))
        (
          'الكود',
          (i) => _ltrText(data.lines[i].code, style: style),
          1.2,
        ),
      if (show('index'))
        (
          'م',
          (i) => _ltrText('${i + 1}', style: style),
          0.55,
        ),
    ];
    return pw.Table(
      border: pw.TableBorder.all(color: PdfColors.black, width: 0.7),
      columnWidths: {
        for (var c = 0; c < columns.length; c++)
          c: pw.FlexColumnWidth(columns[c].$3),
      },
      children: [
        pw.TableRow(
          repeat: true,
          decoration: const pw.BoxDecoration(color: PdfColors.grey300),
          children: [
            for (final column in columns)
              _tableHeader(
                column.$1,
                fontSize: bodyFont,
                padding: cellPadding,
              ),
          ],
        ),
        for (var i = 0; i < data.lines.length; i++)
          pw.TableRow(
            children: [
              for (final column in columns)
                _tableCell(column.$2(i), padding: cellPadding),
            ],
          ),
      ],
    );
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
        style: pw.TextStyle(
          font: boldFont,
          fontSize: fontSize,
          color: PdfColors.black,
        ),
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
    Set<String> hiddenColumns = const {},
    pw.Document? into,
  }) async {
    bool show(String columnId) => !hiddenColumns.contains(columnId);
    final doc = into ?? pw.Document(theme: _theme);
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
                if (data.isCancelled) ...[
                  _cancelledBanner(fontSize: baseSize),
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
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: baseSize,
                      color: PdfColors.black,
                    ),
                  ),
                ),
                pw.Center(
                  child: pw.Text(
                    data.documentTitle,
                    style: pw.TextStyle(font: boldFont, fontSize: baseSize),
                  ),
                ),
                pw.Divider(color: PdfColors.black, thickness: 0.9),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: _rtlLabelLtrValue('رقم:', data.invoiceNumber, fontSize: baseSize),
                ),
                pw.Align(
                  alignment: pw.Alignment.centerRight,
                  child: _rtlLabelLtrValue('التاريخ:', data.formattedDate, fontSize: baseSize),
                ),
                if (data.referenceNote != null)
                  pw.Align(
                    alignment: pw.Alignment.centerRight,
                    child: pw.Text(
                      data.referenceNote!,
                      style: pw.TextStyle(fontSize: baseSize),
                    ),
                  ),
                if (show('customer'))
                  pw.Text(
                    'العميل: ${data.customerName}',
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: baseSize,
                      color: PdfColors.black,
                    ),
                  ),
                for (final label in data.balanceLabels)
                  pw.Text(label, style: pw.TextStyle(fontSize: baseSize)),
                pw.Divider(color: PdfColors.black, thickness: 0.9),
                for (var i = 0; i < data.lines.length; i++) ...[
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      if (show('index'))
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
                      if (show('code')) ...[
                        pw.SizedBox(width: 4),
                        _ltrText(
                          data.lines[i].code,
                          style: pw.TextStyle(font: regularFont, fontSize: baseSize - 0.5),
                        ),
                      ],
                    ],
                  ),
                  pw.Row(
                    mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                    children: [
                      if (show('quantity') || show('unit_price'))
                        _ltrText(
                          '${show('quantity') ? formatQuantity(data.lines[i].quantity) : ''}'
                          '${show('quantity') && show('unit_price') ? ' × ' : ''}'
                          '${show('unit_price') ? formatAmount(data.lines[i].unitPricePiasters) : ''}',
                          style: pw.TextStyle(fontSize: baseSize - 0.5),
                        ),
                      if (show('line_total'))
                        pw.Text(
                          formatAmount(data.lines[i].lineTotalPiasters),
                          style: pw.TextStyle(fontSize: baseSize - 0.5),
                        ),
                    ],
                  ),
                  if (show('discount') && data.lines[i].discountPiasters > 0)
                    _ltrText(
                      'خصم ${formatAmount(data.lines[i].discountPiasters)}',
                      style: pw.TextStyle(fontSize: baseSize - 0.5),
                    ),
                  if (show('warranty') && data.lines[i].warrantyMonths > 0)
                    _ltrText(
                      'ضمان ${data.lines[i].warrantyMonths} شهر',
                      style: pw.TextStyle(fontSize: baseSize - 0.5),
                    ),
                  pw.SizedBox(height: 3),
                ],
                if (data.services.isNotEmpty) ...[
                  for (final service in data.services)
                    pw.Row(
                      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                      children: [
                        pw.Expanded(
                          child: pw.Text(
                            service.description,
                            style: pw.TextStyle(fontSize: baseSize - 0.5),
                          ),
                        ),
                        pw.Text(
                          formatAmount(service.amountPiasters),
                          style: pw.TextStyle(fontSize: baseSize - 0.5),
                        ),
                      ],
                    ),
                ],
                pw.Divider(color: PdfColors.black, thickness: 0.9),
                if (data.servicesTotalPiasters > 0)
                  _summaryRow('الخدمات', formatAmount(data.servicesTotalPiasters),
                      fontSize: baseSize),
                _summaryRow(data.totalLabel, formatAmount(data.totalPiasters), bold: true, fontSize: baseSize + 1),
                _summaryRow(data.paidLabel, formatAmount(data.paidPiasters), fontSize: baseSize),
                _summaryRow(data.remainingLabel, formatAmount(data.remainingPiasters), fontSize: baseSize),
                if (data.customerCreditPiasters > 0)
                  _summaryRow(
                    'من رصيد العميل',
                    formatAmount(data.customerCreditPiasters),
                    fontSize: baseSize,
                  ),
                pw.SizedBox(height: 6),
                pw.Center(
                  child: pw.Text(
                    'شكراً لتعاملكم معنا',
                    style: pw.TextStyle(fontSize: baseSize - 0.5),
                  ),
                ),
              ],
            ),
          );
        },
      ),
    );

    return into == null ? doc.save() : Uint8List(0);
  }

  /// A4/A5 customer-payment (collection) receipt.
  Future<Uint8List> buildPaymentReceiptA4Pdf(
    Phase1PaymentReceiptData data, {
    PdfPageFormat pageFormat = PdfPageFormat.a4,
    pw.Document? into,
  }) async {
    final doc = into ?? pw.Document(theme: _theme);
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
                        style: pw.TextStyle(
                          font: boldFont,
                          fontSize: base,
                          color: PdfColors.black,
                        ),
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
              pw.Divider(color: PdfColors.black, thickness: 0.9),
              pw.SizedBox(height: 8),
              pw.Row(
                mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
                children: [
                  pw.Text(
                    '${data.partyCaption}: ${data.customerName}',
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: base,
                      color: PdfColors.black,
                    ),
                  ),
                  pw.Text(
                    'الموظف: ${data.employeeName}',
                    style: pw.TextStyle(
                      font: boldFont,
                      fontSize: base,
                      color: PdfColors.black,
                    ),
                  ),
                ],
              ),
              pw.SizedBox(height: 16),
              pw.Container(
                padding: pw.EdgeInsets.all(compact ? 8 : 12),
                decoration: pw.BoxDecoration(
                  color: PdfColors.white,
                  border: pw.Border.all(color: PdfColors.black, width: 0.9),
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

    return into == null ? doc.save() : Uint8List(0);
  }

  /// Thermal customer-payment (collection) receipt.
  Future<Uint8List> buildPaymentReceiptPdf(
    Phase1PaymentReceiptData data, {
    double paperWidthMm = 80,
    double marginMm = 3,
    pw.Document? into,
  }) async {
    final doc = into ?? pw.Document(theme: _theme);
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
                  style: pw.TextStyle(
                    font: boldFont,
                    fontSize: baseSize,
                    color: PdfColors.black,
                  ),
                ),
              ),
              pw.Center(
                child: pw.Text(
                  data.title,
                  style: pw.TextStyle(font: boldFont, fontSize: baseSize + 1),
                ),
              ),
              pw.Divider(color: PdfColors.black, thickness: 0.9),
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
                  style: pw.TextStyle(
                    font: boldFont,
                    fontSize: baseSize,
                    color: PdfColors.black,
                  )),
              pw.Text('الموظف: ${data.employeeName}',
                  style: pw.TextStyle(
                    font: boldFont,
                    fontSize: baseSize,
                    color: PdfColors.black,
                  )),
              pw.Divider(color: PdfColors.black, thickness: 0.9),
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

    return into == null ? doc.save() : Uint8List(0);
  }

  /// One PDF holding an invoice followed by its linked receipts/returns.
  ///
  /// All pages share one paper family: [pageFormat] for the A4-style layouts
  /// or [paperWidthMm]/[marginMm] for thermal ones.
  Future<Uint8List> buildCombinedInvoicePacket({
    required List<Phase1InvoiceDocumentData> invoices,
    required List<Phase1PaymentReceiptData> receipts,
    PdfPageFormat pageFormat = PdfPageFormat.a4,
    bool thermal = false,
    double paperWidthMm = 80,
    double marginMm = 3,
    Set<String> hiddenColumns = const {},
  }) async {
    final doc = pw.Document(theme: _theme);
    for (final invoice in invoices) {
      if (thermal) {
        await buildThermalReceiptPdf(
          invoice,
          paperWidthMm: paperWidthMm,
          marginMm: marginMm,
          hiddenColumns: hiddenColumns,
          into: doc,
        );
      } else {
        await buildA4InvoicePdf(
          invoice,
          pageFormat: pageFormat,
          hiddenColumns: hiddenColumns,
          into: doc,
        );
      }
    }
    for (final receipt in receipts) {
      if (thermal) {
        await buildPaymentReceiptPdf(
          receipt,
          paperWidthMm: paperWidthMm,
          marginMm: marginMm,
          into: doc,
        );
      } else {
        await buildPaymentReceiptA4Pdf(receipt, pageFormat: pageFormat, into: doc);
      }
    }
    return doc.save();
  }

  /// A4 Owner report: identity header, metric cards and paginated tables.
  Future<Uint8List> buildReportA4Pdf(Phase1ReportDocumentData data) async {
    final doc = pw.Document(theme: _theme);
    final base = 10.0;
    pw.Widget rtl(pw.Widget child) => pw.Directionality(
          textDirection: pw.TextDirection.rtl,
          child: child,
        );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        margin: const pw.EdgeInsets.all(28),
        footer: (context) => pw.Center(
          child: pw.Text(
            'صفحة ${context.pageNumber} من ${context.pagesCount}',
            style: pw.TextStyle(fontSize: 8),
          ),
        ),
        build: (context) => [
          rtl(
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
                    pw.Text(
                      'الفترة: ${data.rangeLabel}',
                      style: pw.TextStyle(fontSize: base),
                    ),
                    pw.Text(
                      'تاريخ الطباعة: ${data.generatedAtLabel}',
                      style: pw.TextStyle(fontSize: base),
                    ),
                  ],
                ),
              ],
            ),
          ),
          pw.Divider(color: PdfColors.black, thickness: 0.9),
          if (data.metrics.isNotEmpty)
            rtl(
              pw.Wrap(
                spacing: 8,
                runSpacing: 8,
                children: [
                  for (final metric in data.metrics)
                    pw.Container(
                      width: 150,
                      padding: const pw.EdgeInsets.all(6),
                      decoration: pw.BoxDecoration(
                        border: pw.Border.all(color: PdfColors.grey400),
                      ),
                      child: pw.Column(
                        crossAxisAlignment: pw.CrossAxisAlignment.start,
                        children: [
                          pw.Text(
                            metric.label,
                            style: pw.TextStyle(fontSize: base - 2),
                          ),
                          pw.Text(
                            metric.value,
                            style: pw.TextStyle(
                              font: boldFont,
                              fontSize: base + 1,
                            ),
                          ),
                          if (metric.detail.isNotEmpty)
                            pw.Text(
                              metric.detail,
                              style: pw.TextStyle(fontSize: base - 3),
                            ),
                        ],
                      ),
                    ),
                ],
              ),
            ),
          for (final table in data.tables) ...[
            pw.SizedBox(height: 12),
            rtl(
              pw.Text(
                table.title,
                style: pw.TextStyle(font: boldFont, fontSize: base + 1),
              ),
            ),
            pw.SizedBox(height: 4),
            pw.TableHelper.fromTextArray(
              // Authored RTL: the first logical column renders rightmost.
              headers: table.headers.reversed.toList(),
              data: [for (final row in table.rows) row.reversed.toList()],
              headerStyle: pw.TextStyle(font: boldFont, fontSize: base - 1),
              cellStyle: pw.TextStyle(font: regularFont, fontSize: base - 1),
              headerDecoration:
                  const pw.BoxDecoration(color: PdfColors.grey300),
              cellAlignment: pw.Alignment.centerRight,
              headerAlignment: pw.Alignment.centerRight,
            ),
          ],
        ],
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

  /// A cancelled invoice is a record only: never a claim for money.
  pw.Widget _cancelledBanner({required double fontSize}) {
    return pw.Container(
      width: double.infinity,
      padding: const pw.EdgeInsets.symmetric(vertical: 3, horizontal: 4),
      decoration: pw.BoxDecoration(
        color: PdfColors.red100,
        border: pw.Border.all(color: PdfColors.red, width: 1.5),
      ),
      child: pw.Text(
        'فاتورة ملغاة - غير صالحة للمطالبة',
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
    final labelStyle = pw.TextStyle(
      font: bold ? boldFont : regularFont,
      fontSize: fontSize,
      color: PdfColors.black,
    );
    final valueStyle = pw.TextStyle(
      font: boldFont,
      fontSize: fontSize,
      color: PdfColors.black,
    );
    return pw.Row(
      mainAxisAlignment: pw.MainAxisAlignment.spaceBetween,
      children: [
        pw.Text(label, style: labelStyle),
        pw.Text(value, style: valueStyle),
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
