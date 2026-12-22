import 'package:flutter/services.dart' show rootBundle;
import 'package:pdf/widgets.dart' as pw;

import 'phase1_arabic_print.dart';

/// Loads the bundled Arabic + fallback fonts into a PDF generator.
Future<Phase1ArabicPdfGenerator> loadArabicPdfGenerator() async {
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
