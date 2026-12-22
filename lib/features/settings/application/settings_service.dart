import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';

/// Invoice/print settings resolved for a branch: the branch-specific row wins,
/// then the branch-less row, then [InvoiceSettingsData.defaults].
class InvoiceSettingsData {
  final String? id;
  final String? branchId;
  final String storeName;
  final String headerText;
  final String footerText;
  final String paperSize;
  final bool showPreviousBalance;
  final bool showOverdueInstallments;

  const InvoiceSettingsData({
    this.id,
    this.branchId,
    this.storeName = '',
    this.headerText = '',
    this.footerText = '',
    this.paperSize = SettingsService.defaultPaperSize,
    this.showPreviousBalance = true,
    this.showOverdueInstallments = true,
  });

  /// Used when neither a branch-specific nor a branch-less row exists yet.
  static const InvoiceSettingsData defaults = InvoiceSettingsData();

  factory InvoiceSettingsData.fromRow(LocalInvoiceSetting row) =>
      InvoiceSettingsData(
        id: row.id,
        branchId: row.branchId,
        storeName: row.storeName ?? '',
        headerText: row.headerText ?? '',
        footerText: row.footerText ?? '',
        paperSize: row.paperSize,
        showPreviousBalance: row.showPreviousBalance,
        showOverdueInstallments: row.showOverdueInstallments,
      );
}

/// Owner-visible "about" data: static app name plus the nullable local
/// schema/workstation values from the `local_security_state` singleton.
class AboutInfo {
  final String appName;
  final int? schemaVersion;
  final String? workstationCode;

  const AboutInfo({
    this.appName = SettingsService.appName,
    this.schemaVersion,
    this.workstationCode,
  });
}

/// Owner settings: invoice print preferences, branches, expense categories,
/// accounting periods and app info.
///
/// Every write mirrors the server through the sync outbox (`p_*` payload with
/// `p_sync_protocol_version: 1`), following the local-first pattern.
class SettingsService {
  final Phase1Database db;
  final String Function() newId;
  final DateTime Function() nowUtc;

  SettingsService({
    required this.db,
    String Function()? newId,
    DateTime Function()? nowUtc,
  })  : newId = newId ?? (() => const Uuid().v4()),
        nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  static const String appName = 'مدير المتجر';
  static const String defaultPaperSize = 'a4';
  static const List<String> paperSizes = [
    'a3',
    'a4',
    'a5',
    'a6',
    'letter',
    'thermal80',
    'thermal58',
  ];

  // ---------------------------------------------------------------------------
  // Invoice settings
  // ---------------------------------------------------------------------------

  /// Branch-specific row, else the branch-less row, else defaults.
  Future<InvoiceSettingsData> invoiceSettings({String? branchId}) async {
    final row = await _effectiveRow(branchId);
    return row == null
        ? InvoiceSettingsData.defaults
        : InvoiceSettingsData.fromRow(row);
  }

  /// Upserts the settings row for [branchId] (branch-specific when given,
  /// branch-less otherwise) and queues one `sync_invoice_settings` event.
  Future<InvoiceSettingsData> saveInvoiceSettings({
    String? branchId,
    String storeName = '',
    String headerText = '',
    String footerText = '',
    String paperSize = defaultPaperSize,
    bool showPreviousBalance = true,
    bool showOverdueInstallments = true,
  }) async {
    final paper = paperSize.trim();
    if (!paperSizes.contains(paper)) {
      throw const ValidationFailure('حجم الورق غير مدعوم.');
    }
    final store = storeName.trim();
    final header = headerText.trim();
    final footer = footerText.trim();
    final existing = await _rowForBranch(branchId);
    final id = existing?.id ?? newId();
    final now = nowUtc().toUtc();

    await db.transaction(() async {
      await db.into(db.localInvoiceSettings).insertOnConflictUpdate(
            LocalInvoiceSettingsCompanion(
              id: Value(id),
              branchId: Value(branchId),
              storeName: Value(store.isEmpty ? null : store),
              headerText: Value(header.isEmpty ? null : header),
              footerText: Value(footer.isEmpty ? null : footer),
              paperSize: Value(paper),
              showPreviousBalance: Value(showPreviousBalance),
              showOverdueInstallments: Value(showOverdueInstallments),
              updatedAt: Value(now),
            ),
          );
      await _queue(
        eventType: 'sync_invoice_settings',
        createdAt: now,
        payload: {
          'p_id': id,
          'p_branch_id': branchId,
          'p_store_name': store.isEmpty ? null : store,
          'p_header_text': header.isEmpty ? null : header,
          'p_footer_text': footer.isEmpty ? null : footer,
          'p_paper_size': paper,
          'p_show_previous_balance': showPreviousBalance,
          'p_show_overdue_installments': showOverdueInstallments,
          'p_updated_at': now.toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });

    final saved = await (db.select(db.localInvoiceSettings)
          ..where((t) => t.id.equals(id)))
        .getSingle();
    return InvoiceSettingsData.fromRow(saved);
  }

  Future<LocalInvoiceSetting?> _rowForBranch(String? branchId) {
    final query = db.select(db.localInvoiceSettings)
      ..orderBy([(t) => OrderingTerm.desc(t.updatedAt)])
      ..limit(1);
    if (branchId == null) {
      query.where((t) => t.branchId.isNull());
    } else {
      query.where((t) => t.branchId.equals(branchId));
    }
    return query.getSingleOrNull();
  }

  Future<LocalInvoiceSetting?> _effectiveRow(String? branchId) async {
    if (branchId != null) {
      final specific = await _rowForBranch(branchId);
      if (specific != null) return specific;
    }
    return _rowForBranch(null);
  }

  // ---------------------------------------------------------------------------
  // Branches
  // ---------------------------------------------------------------------------

  Future<List<LocalBranche>> branches() => (db.select(db.localBranches)
        ..orderBy([(t) => OrderingTerm.asc(t.code)]))
      .get();

  // ---------------------------------------------------------------------------
  // Expense categories
  // ---------------------------------------------------------------------------

  Future<List<LocalExpenseCategory>> expenseCategories() =>
      (db.select(db.localExpenseCategories)
            ..orderBy([(t) => OrderingTerm.asc(t.name)]))
          .get();

  /// Adds a category with a fresh UUID and queues `sync_expense_category`
  /// (`p_action: upsert`). Empty or duplicate names are rejected.
  Future<LocalExpenseCategory> addExpenseCategory({
    required String name,
    bool confidentialToOwner = false,
  }) async {
    final trimmed = name.trim();
    if (trimmed.isEmpty) {
      throw const ValidationFailure('اسم الفئة مطلوب.');
    }
    final duplicate = await (db.select(db.localExpenseCategories)
          ..where((t) => t.name.equals(trimmed)))
        .getSingleOrNull();
    if (duplicate != null) {
      throw const ValidationFailure('اسم الفئة مستخدم بالفعل.');
    }
    final id = newId();
    final now = nowUtc().toUtc();
    await db.transaction(() async {
      await db.into(db.localExpenseCategories).insert(
            LocalExpenseCategoriesCompanion.insert(
              id: id,
              name: Value(trimmed),
              isConfidentialToOwner: Value(confidentialToOwner),
              updatedAt: Value(now),
            ),
          );
      await _queue(
        eventType: 'sync_expense_category',
        createdAt: now,
        payload: {
          'p_action': 'upsert',
          'p_id': id,
          'p_name': trimmed,
          'p_is_confidential_to_owner': confidentialToOwner,
          'p_is_active': true,
          'p_updated_at': now.toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });
    return _categoryById(id);
  }

  /// Activates/deactivates a category and queues `sync_expense_category`
  /// (`p_action: toggle`).
  Future<LocalExpenseCategory> setExpenseCategoryActive(
    String id,
    bool active,
  ) async {
    final category = await (db.select(db.localExpenseCategories)
          ..where((t) => t.id.equals(id)))
        .getSingleOrNull();
    if (category == null) {
      throw const ValidationFailure('فئة المصروف غير موجودة.');
    }
    final now = nowUtc().toUtc();
    await db.transaction(() async {
      await (db.update(db.localExpenseCategories)
            ..where((t) => t.id.equals(id)))
          .write(
        LocalExpenseCategoriesCompanion(
          isActive: Value(active),
          updatedAt: Value(now),
        ),
      );
      await _queue(
        eventType: 'sync_expense_category',
        createdAt: now,
        payload: {
          'p_action': 'toggle',
          'p_id': id,
          'p_name': category.name,
          'p_is_confidential_to_owner': category.isConfidentialToOwner,
          'p_is_active': active,
          'p_updated_at': now.toIso8601String(),
          'p_sync_protocol_version': 1,
        },
      );
    });
    return _categoryById(id);
  }

  Future<LocalExpenseCategory> _categoryById(String id) =>
      (db.select(db.localExpenseCategories)..where((t) => t.id.equals(id)))
          .getSingle();

  // ---------------------------------------------------------------------------
  // Accounting periods
  // ---------------------------------------------------------------------------

  /// Locked/unlocked months, newest month first.
  Future<List<LocalAccountingPeriod>> accountingPeriods() =>
      (db.select(db.localAccountingPeriods)
            ..orderBy([(t) => OrderingTerm.desc(t.yearMonth)]))
          .get();

  // ---------------------------------------------------------------------------
  // About
  // ---------------------------------------------------------------------------

  Future<AboutInfo> about() async {
    final row = await (db.select(db.localSecurityStates)
          ..where((t) => t.id.equals('singleton')))
        .getSingleOrNull();
    return AboutInfo(
      schemaVersion: row?.localSchemaVersion,
      workstationCode: row?.workstationCode,
    );
  }

  // ---------------------------------------------------------------------------
  // Helpers
  // ---------------------------------------------------------------------------

  Future<void> _queue({
    required String eventType,
    required Map<String, dynamic> payload,
    required DateTime createdAt,
  }) {
    return db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: newId(),
            clientTxUuid: newId(),
            eventType: eventType,
            payloadJson: jsonEncode(payload),
            createdAt: createdAt.toUtc(),
          ),
        );
  }
}
