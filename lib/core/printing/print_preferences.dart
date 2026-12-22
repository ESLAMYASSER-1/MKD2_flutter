import 'dart:convert';
import 'dart:io';

/// Per-workstation receipt printing preferences plus the reprint counters.
///
/// The counters let a reprinted receipt carry an "إعادة طباعة - نسخة N" mark
/// even after an app restart, because they persist next to the printer choice.
class PrintPreferences {
  static const int maxTrackedInvoices = 200;

  /// Printed invoice columns that can be toggled per workstation.
  static const List<String> invoiceColumnIds = [
    'index',
    'code',
    'quantity',
    'unit_price',
    'line_total',
    'discount',
    'customer',
    'employee',
    'warranty',
  ];

  final String? printerUrl;
  final String? printerName;

  /// Inner margin of the thermal receipt in millimetres.
  final double marginMm;

  /// Last chosen receipt layout id (for example `thermal80`).
  final String layoutId;

  /// Invoice number -> number of copies already printed.
  final Map<String, int> printCounts;

  /// Invoice columns hidden on this workstation (see [invoiceColumnIds]).
  final Set<String> hiddenInvoiceColumns;

  const PrintPreferences({
    this.printerUrl,
    this.printerName,
    this.marginMm = 3,
    this.layoutId = 'thermal80',
    this.printCounts = const {},
    this.hiddenInvoiceColumns = const {},
  });

  bool showsInvoiceColumn(String columnId) =>
      !hiddenInvoiceColumns.contains(columnId);

  /// 1 for the first print, 2 for the first reprint, ...
  int nextCopyNumber(String invoiceNumber) =>
      (printCounts[invoiceNumber] ?? 0) + 1;

  /// 0 for the original copy, 1 for the first reprint, ...
  int nextReprintIndex(String invoiceNumber) => nextCopyNumber(invoiceNumber) - 1;

  /// Records one more printed copy. The oldest invoices are dropped once
  /// [maxTrackedInvoices] is exceeded.
  PrintPreferences afterPrint(String invoiceNumber) {
    final counts = {...printCounts};
    final copy = (counts.remove(invoiceNumber) ?? 0) + 1;
    counts[invoiceNumber] = copy;
    if (counts.length > maxTrackedInvoices) {
      final trimmed = Map.fromEntries(
        counts.entries.skip(counts.length - maxTrackedInvoices),
      );
      return copyWith(printCounts: trimmed);
    }
    return copyWith(printCounts: counts);
  }

  PrintPreferences copyWith({
    String? printerUrl,
    String? printerName,
    double? marginMm,
    String? layoutId,
    Map<String, int>? printCounts,
    Set<String>? hiddenInvoiceColumns,
  }) =>
      PrintPreferences(
        printerUrl: printerUrl ?? this.printerUrl,
        printerName: printerName ?? this.printerName,
        marginMm: marginMm ?? this.marginMm,
        layoutId: layoutId ?? this.layoutId,
        printCounts: printCounts ?? this.printCounts,
        hiddenInvoiceColumns:
            hiddenInvoiceColumns ?? this.hiddenInvoiceColumns,
      );

  Map<String, Object?> toJson() => {
        'printer_url': printerUrl,
        'printer_name': printerName,
        'margin_mm': marginMm,
        'layout': layoutId,
        'print_counts': printCounts,
        'hidden_invoice_columns': hiddenInvoiceColumns.toList(),
      };

  factory PrintPreferences.fromJson(Map<String, Object?> json) {
    final rawCounts = json['print_counts'];
    final counts = <String, int>{};
    if (rawCounts is Map) {
      rawCounts.forEach((key, value) {
        if (value is num) counts['$key'] = value.toInt();
      });
    }
    final margin = (json['margin_mm'] as num?)?.toDouble() ?? 3;
    final rawHidden = json['hidden_invoice_columns'];
    final hidden = <String>{
      if (rawHidden is List)
        for (final value in rawHidden)
          if (value is String && invoiceColumnIds.contains(value)) value,
    };
    return PrintPreferences(
      printerUrl: json['printer_url'] as String?,
      printerName: json['printer_name'] as String?,
      marginMm: margin.clamp(0, 20).toDouble(),
      layoutId: (json['layout'] as String?) ?? 'thermal80',
      printCounts: counts,
      hiddenInvoiceColumns: hidden,
    );
  }
}

/// JSON-file backed persistence for [PrintPreferences] (outside the synced DB:
/// printer names are workstation-local).
class PrintPreferencesStore {
  final File file;

  const PrintPreferencesStore(this.file);

  Future<PrintPreferences> load() async {
    try {
      if (!await file.exists()) return const PrintPreferences();
      final content = await file.readAsString();
      if (content.trim().isEmpty) return const PrintPreferences();
      final decoded = jsonDecode(content);
      if (decoded is Map<String, dynamic>) {
        return PrintPreferences.fromJson(decoded);
      }
      return const PrintPreferences();
    } on FormatException {
      return const PrintPreferences();
    } on FileSystemException {
      return const PrintPreferences();
    }
  }

  Future<void> save(PrintPreferences preferences) async {
    await file.parent.create(recursive: true);
    await file.writeAsString(jsonEncode(preferences.toJson()), flush: true);
  }
}
