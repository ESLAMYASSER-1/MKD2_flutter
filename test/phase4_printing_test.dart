import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:shop_manager/core/printing/phase1_arabic_print.dart';
import 'package:shop_manager/core/printing/print_preferences.dart';

void main() {
  group('PrintPreferences', () {
    test('JSON round-trip keeps printer, margins, layout and counts', () {
      const preferences = PrintPreferences(
        printerUrl: 'printer://XP-80',
        printerName: 'XP-80',
        marginMm: 5,
        layoutId: 'thermal58',
        printCounts: {'A-1': 2},
      );
      final restored = PrintPreferences.fromJson(preferences.toJson());
      expect(restored.printerUrl, 'printer://XP-80');
      expect(restored.printerName, 'XP-80');
      expect(restored.marginMm, 5);
      expect(restored.layoutId, 'thermal58');
      expect(restored.printCounts['A-1'], 2);
    });

    test('hidden invoice columns survive a JSON round-trip', () {
      const preferences = PrintPreferences(
        hiddenInvoiceColumns: {'code', 'warranty'},
      );
      final restored = PrintPreferences.fromJson(preferences.toJson());
      expect(restored.hiddenInvoiceColumns, {'code', 'warranty'});
      expect(restored.showsInvoiceColumn('code'), isFalse);
      expect(restored.showsInvoiceColumn('quantity'), isTrue);
      expect(
        restored.copyWith(layoutId: 'a4').hiddenInvoiceColumns,
        {'code', 'warranty'},
      );

      final sanitized = PrintPreferences.fromJson({
        'hidden_invoice_columns': ['code', 'not_a_column'],
      });
      expect(sanitized.hiddenInvoiceColumns, {'code'});
    });

    test('margins are clamped when reading', () {
      expect(
        PrintPreferences.fromJson({'margin_mm': 50}).marginMm,
        20,
      );
      expect(
        PrintPreferences.fromJson({'margin_mm': -4}).marginMm,
        0,
      );
    });

    test('first print is the original, later prints are reprints', () {
      const empty = PrintPreferences();
      expect(empty.nextCopyNumber('INV-1'), 1);
      expect(empty.nextReprintIndex('INV-1'), 0);

      final once = empty.afterPrint('INV-1');
      expect(once.nextCopyNumber('INV-1'), 2);
      expect(once.nextReprintIndex('INV-1'), 1);

      final twice = once.afterPrint('INV-1');
      expect(twice.nextCopyNumber('INV-1'), 3);
      expect(twice.printCounts['INV-1'], 2);
    });

    test('counters keep only the most recent invoices', () {
      var preferences = const PrintPreferences();
      for (var i = 0; i < PrintPreferences.maxTrackedInvoices + 5; i++) {
        preferences = preferences.afterPrint('INV-$i');
      }
      expect(
        preferences.printCounts.length,
        PrintPreferences.maxTrackedInvoices,
      );
      expect(preferences.printCounts.containsKey('INV-0'), isFalse);
      expect(
        preferences.printCounts.containsKey(
          'INV-${PrintPreferences.maxTrackedInvoices + 4}',
        ),
        isTrue,
      );
    });
  });

  group('PrintPreferencesStore', () {
    late Directory dir;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('phase4_print_prefs_');
    });

    tearDown(() => dir.delete(recursive: true));

    test('missing file loads defaults and save persists', () async {
      final store = PrintPreferencesStore(File('${dir.path}/print.json'));
      expect((await store.load()).marginMm, 3);

      await store.save(
        const PrintPreferences(printerUrl: 'printer://a', marginMm: 7),
      );
      final loaded = await store.load();
      expect(loaded.printerUrl, 'printer://a');
      expect(loaded.marginMm, 7);
    });

    test('corrupt file loads defaults instead of throwing', () async {
      final file = File('${dir.path}/print.json');
      await file.writeAsString('{not json');
      expect(
        (await PrintPreferencesStore(file).load()).layoutId,
        'thermal80',
      );
    });
  });

  group('Receipt PDF', () {
    late Phase1ArabicPdfGenerator generator;
    late Phase1InvoiceDocumentData invoice;

    setUpAll(() async {
      generator = Phase1ArabicPdfGenerator(
        regularFont: pw.Font.ttf(
          (await File('assets/fonts/NotoSansArabic-Regular.ttf')
                  .readAsBytes())
              .buffer
              .asByteData(),
        ),
        boldFont: pw.Font.ttf(
          (await File('assets/fonts/NotoSansArabic-Bold.ttf').readAsBytes())
              .buffer
              .asByteData(),
        ),
        fallbackFont: pw.Font.ttf(
          (await File('assets/fonts/NotoSans-Regular.ttf').readAsBytes())
              .buffer
              .asByteData(),
        ),
      );
      invoice = const Phase1InvoiceDocumentData(
        storeName: 'مدير المتجر',
        branchName: 'الفرع الرئيسي',
        invoiceNumber: 'B1-W1-000001',
        formattedDate: '2026-12-21 10:00',
        customerName: 'عميل نقدي',
        employeeName: 'موظف',
        lines: [
          Phase1InvoiceLine(
            code: 'SW-001',
            name: 'خلاط حوض',
            quantity: 1,
            unitPricePiasters: 10000,
            lineTotalPiasters: 10000,
          ),
        ],
        subtotalPiasters: 10000,
        discountPiasters: 0,
        totalPiasters: 10000,
        paidPiasters: 10000,
        remainingPiasters: 0,
        warrantyMonths: 12,
      );
    });

    test('reprint copies are marked', () {
      expect(invoice.isReprint, isFalse);
      const reprint = Phase1InvoiceDocumentData(
        storeName: 'مدير المتجر',
        branchName: 'B1',
        invoiceNumber: 'B1-W1-000001',
        formattedDate: '2026-12-21 10:00',
        customerName: 'عميل نقدي',
        employeeName: 'موظف',
        lines: [],
        subtotalPiasters: 0,
        discountPiasters: 0,
        totalPiasters: 0,
        paidPiasters: 0,
        remainingPiasters: 0,
        warrantyMonths: 0,
        reprintCopy: 1,
      );
      expect(reprint.isReprint, isTrue);
      expect(reprint.copyNumber, 2);
    });

    test('quantities drop a trailing .0 and amounts carry no currency', () {
      expect(formatQuantity(2), '2');
      expect(formatQuantity(2.5), '2.5');
      expect(formatQuantity(0.125), '0.125');
      expect(formatAmount(12345), '123.45');
      expect(formatAmount(-500), '-5.00');
      expect(formatEgp(12345), contains('ج.م'));
    });

    test('services print in the invoice body and summary', () async {
      Phase1InvoiceDocumentData build(List<Phase1ServiceLine> services) =>
          Phase1InvoiceDocumentData(
            storeName: 'مدير المتجر',
            branchName: 'B1',
            invoiceNumber: 'B1-W1-000002',
            formattedDate: '2026-12-24 10:00',
            customerName: 'عميل',
            employeeName: 'موظف',
            lines: const [
              Phase1InvoiceLine(
                code: 'P-1',
                name: 'صنف',
                quantity: 1,
                unitPricePiasters: 10000,
                lineTotalPiasters: 10000,
              ),
            ],
            subtotalPiasters: 10000,
            discountPiasters: 0,
            totalPiasters: 18000,
            paidPiasters: 18000,
            remainingPiasters: 0,
            warrantyMonths: 0,
            services: services,
          );

      const services = [
        Phase1ServiceLine(
          label: 'تركيب سباك',
          partyName: 'خالد',
          amountPiasters: 3000,
        ),
        Phase1ServiceLine(
          label: 'توصيل',
          partyName: 'أحمد',
          statusLabel: 'قيد التوصيل',
          amountPiasters: 5000,
        ),
      ];
      final withServices = build(services);
      expect(withServices.servicesTotalPiasters, 8000);
      expect(withServices.services.first.description, 'تركيب سباك - خالد');
      expect(
        withServices.services.last.description,
        'توصيل - أحمد - قيد التوصيل',
      );

      final a4 = await generator.buildA4InvoicePdf(withServices);
      final without = await generator.buildA4InvoicePdf(build(const []));
      expect(a4, isNot(equals(without)));
      final thermal = await generator.buildThermalReceiptPdf(
        withServices,
        paperWidthMm: 80,
      );
      expect(thermal, isNotEmpty);
    });

    test('A5 invoice uses the A5 page size and a compact layout', () async {
      final a5 = await generator.buildA5InvoicePdf(invoice);
      final a4 = await generator.buildA4InvoicePdf(invoice);
      final text = latin1.decode(a5, allowInvalid: true);
      // A5 is 419.53 x 595.28 points.
      expect(text, matches(RegExp(r'MediaBox\s*\[\s*0\s+0\s+419')));
      expect(a5, isNot(equals(a4)));
    });

    test('A3 is available and hidden columns change the invoice', () async {
      final a4 = await generator.buildA4InvoicePdf(invoice);
      final a3 = await generator.buildA4InvoicePdf(
        invoice,
        pageFormat: PdfPageFormat.a3,
      );
      // A3 is 841.89 x 1190.55 points.
      expect(
        latin1.decode(a3, allowInvalid: true),
        matches(RegExp(r'MediaBox\s*\[\s*0\s+0\s+841')),
      );

      final hidden = await generator.buildA4InvoicePdf(
        invoice,
        hiddenColumns: {'code', 'index', 'quantity'},
      );
      expect(hidden, isNot(equals(a4)));
      final thermal = await generator.buildThermalReceiptPdf(
        invoice,
        paperWidthMm: 80,
      );
      final thermalHidden = await generator.buildThermalReceiptPdf(
        invoice,
        paperWidthMm: 80,
        hiddenColumns: {'code', 'warranty'},
      );
      expect(thermalHidden, isNot(equals(thermal)));
    });

    test('a combined packet holds the invoice plus the receipt page',
        () async {
      const receipt = Phase1PaymentReceiptData(
        storeName: 'مدير المتجر',
        branchName: 'الفرع الرئيسي',
        receiptNumber: 'PAY-1',
        formattedDate: '2026-12-22 10:00',
        customerName: 'عميل',
        employeeName: 'موظف',
        amountPiasters: 5000,
        allocatedPiasters: 5000,
        balanceAfterPiasters: 0,
        paymentMethod: 'cash',
      );
      final invoiceOnly = await generator.buildA4InvoicePdf(invoice);
      final packet = await generator.buildCombinedInvoicePacket(
        invoices: [invoice, invoice],
        receipts: [receipt],
      );
      expect(packet.length, greaterThan(invoiceOnly.length));
      final text = latin1.decode(packet, allowInvalid: true);
      expect(RegExp(r'MediaBox').allMatches(text).length, 3);
    });

    test('payment receipt renders and a reprint is marked', () async {
      const data = Phase1PaymentReceiptData(
        storeName: 'مدير المتجر',
        branchName: 'الفرع الرئيسي',
        receiptNumber: 'PAY-1',
        formattedDate: '2026-12-21 10:00',
        customerName: 'عميل',
        employeeName: 'موظف',
        amountPiasters: 5000,
        allocatedPiasters: 3000,
        balanceAfterPiasters: -2000,
        paymentMethod: 'cash',
      );
      final original = await generator.buildPaymentReceiptPdf(data);
      final reprint =
          await generator.buildPaymentReceiptPdf(data.withReprintCopy(1));
      expect(original.length, greaterThan(3000));
      expect(original, isNot(equals(reprint)));

      final a4 = await generator.buildPaymentReceiptA4Pdf(data);
      final a5 = await generator.buildPaymentReceiptA4Pdf(
        data,
        pageFormat: PdfPageFormat.a5,
      );
      expect(a4.length, greaterThan(3000));
      expect(a5.length, greaterThan(3000));
      expect(a4, isNot(equals(a5)));
    });

    test('treasury vouchers reuse the receipt with voucher labels', () async {
      const collection = Phase1PaymentReceiptData(
        storeName: 'مدير المتجر',
        branchName: 'الفرع الرئيسي',
        receiptNumber: 'PAY-1',
        formattedDate: '2026-12-22 10:00',
        customerName: 'عميل',
        employeeName: 'موظف',
        amountPiasters: 3000,
        allocatedPiasters: 3000,
        balanceAfterPiasters: 0,
        paymentMethod: 'cash',
      );
      const voucher = Phase1PaymentReceiptData(
        storeName: 'مدير المتجر',
        branchName: 'الفرع الرئيسي',
        receiptNumber: 'EXP-1',
        formattedDate: '2026-12-22 10:00',
        customerName: 'إيجار',
        employeeName: 'موظف',
        amountPiasters: 3000,
        allocatedPiasters: 3000,
        balanceAfterPiasters: 0,
        paymentMethod: 'cash',
        title: 'وصل مصروف',
        partyCaption: 'الفئة',
        amountLabel: 'قيمة المصروف',
        showAllocated: false,
        showBalance: false,
        signaturePartyLabel: 'المستلم',
        footerText: '',
      );

      expect(voucher.withReprintCopy(1).amountLabel, 'قيمة المصروف');
      expect(voucher.withReprintCopy(1).showBalance, isFalse);

      final voucherA4 = await generator.buildPaymentReceiptA4Pdf(voucher);
      final collectionA4 =
          await generator.buildPaymentReceiptA4Pdf(collection);
      final voucherThermal =
          await generator.buildPaymentReceiptPdf(voucher);
      expect(voucherA4.length, greaterThan(3000));
      expect(voucherThermal.length, greaterThan(1000));
      expect(voucherA4, isNot(equals(collectionA4)));
    });

    test('thermal margins change the rendered receipt', () async {
      final narrow = await generator.buildThermalReceiptPdf(
        invoice,
        paperWidthMm: 80,
        marginMm: 1,
      );
      final wide = await generator.buildThermalReceiptPdf(
        invoice,
        paperWidthMm: 80,
        marginMm: 10,
      );
      expect(narrow, isNot(equals(wide)));
    });

    test('reprint receipt differs from the original', () async {      final original = await generator.buildThermalReceiptPdf(
        invoice,
        paperWidthMm: 80,
      );
      final reprint = await generator.buildThermalReceiptPdf(
        Phase1InvoiceDocumentData(
          storeName: invoice.storeName,
          branchName: invoice.branchName,
          invoiceNumber: invoice.invoiceNumber,
          formattedDate: invoice.formattedDate,
          customerName: invoice.customerName,
          employeeName: invoice.employeeName,
          lines: invoice.lines,
          subtotalPiasters: invoice.subtotalPiasters,
          discountPiasters: invoice.discountPiasters,
          totalPiasters: invoice.totalPiasters,
          paidPiasters: invoice.paidPiasters,
          remainingPiasters: invoice.remainingPiasters,
          warrantyMonths: invoice.warrantyMonths,
          reprintCopy: 1,
        ),
        paperWidthMm: 80,
      );
      expect(original, isNot(equals(reprint)));
    });
  });
}
