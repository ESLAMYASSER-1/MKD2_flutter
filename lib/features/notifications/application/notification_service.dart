import 'package:drift/drift.dart';

import '../../../core/constants/app_limits.dart';
import '../../../data/local/phase1_db.dart';

enum AppAlertSeverity { info, warning, critical }

enum AppAlertKind {
  negativeStock,
  lowStock,
  failedSync,
  pendingSync,
  databaseSize,
  overdueInstallments,
  overdueBackup,
}

class AppAlert {
  final AppAlertKind kind;
  final AppAlertSeverity severity;
  final String titleAr;
  final String detailAr;
  final int count;

  const AppAlert({
    required this.kind,
    required this.severity,
    required this.titleAr,
    required this.detailAr,
    this.count = 0,
  });
}

/// In-app alerts from the local mirror: stock shortages, sync problems,
/// database size, overdue installments and overdue backups.
class NotificationService {
  final Phase1Database db;

  const NotificationService(this.db);

  Future<List<AppAlert>> build({
    required String branchId,
    bool ownerView = false,
    int databaseSizeBytes = 0,
    int databaseLimitBytes = AppLimits.dbLimitBytes,
    DateTime? now,
  }) async {
    final at = (now ?? DateTime.now()).toUtc();
    final alerts = <AppAlert>[];

    // --- Stock: negative quantities and below-minimum products. ------------
    final products = await db.select(db.localProducts).get();
    final stockRows = await (db.select(db.localBranchStock)
          ..where((t) => t.branchId.equals(branchId)))
        .get();
    final serverQty = {
      for (final row in stockRows) row.productId: row.serverQuantityThousandths,
    };
    final deltas = await (db.select(db.localStockDeltas)
          ..where((t) =>
              t.branchId.equals(branchId) & t.confirmed.equals(false)))
        .get();
    final deltaQty = <String, int>{};
    for (final delta in deltas) {
      deltaQty[delta.productId] =
          (deltaQty[delta.productId] ?? 0) + delta.qtyDeltaThousandths;
    }

    final negative = <String>[];
    final low = <String>[];
    for (final product in products) {
      if (!product.isActive) continue;
      final effective = (serverQty[product.id] ?? 0) +
          (deltaQty[product.id] ?? 0);
      if (effective < 0) {
        negative.add(
          '${product.name} (${effective / 1000})',
        );
      } else if (product.minStockThousandths > 0 &&
          effective < product.minStockThousandths) {
        low.add(
          '${product.name} (${effective / 1000} / '
          'الحد ${product.minStockThousandths / 1000})',
        );
      }
    }
    if (negative.isNotEmpty) {
      alerts.add(
        AppAlert(
          kind: AppAlertKind.negativeStock,
          severity: AppAlertSeverity.critical,
          titleAr: 'مخزون بالسالب',
          detailAr: '${_names(negative)} — راجع حركات المخزون.',
          count: negative.length,
        ),
      );
    }
    if (low.isNotEmpty) {
      alerts.add(
        AppAlert(
          kind: AppAlertKind.lowStock,
          severity: AppAlertSeverity.warning,
          titleAr: 'أصناف تحت الحد الأدنى',
          detailAr: _names(low),
          count: low.length,
        ),
      );
    }

    // --- Sync: failed or still-pending outbox rows. --------------------------
    final outbox = await db.select(db.syncOutbox).get();
    // Only rows that still need attention: a synced row may keep an old
    // retry count or error text from a previous attempt and must not alert.
    final failed = outbox
        .where((row) =>
            row.status == 'rejected_review' ||
            ((row.status == 'pending' || row.status == 'held_dependency') &&
                row.lastError != null &&
                row.lastError!.isNotEmpty))
        .toList();
    final pending = outbox.where((row) => row.status == 'pending').toList();
    if (failed.isNotEmpty) {
      alerts.add(
        AppAlert(
          kind: AppAlertKind.failedSync,
          severity: AppAlertSeverity.critical,
          titleAr: 'عمليات مزامنة فاشلة',
          detailAr: '${failed.length} عملية تحتاج مراجعة — آخر خطأ: '
              '${failed.last.lastError ?? 'غير معروف'}',
          count: failed.length,
        ),
      );
    } else if (pending.isNotEmpty) {
      alerts.add(
        AppAlert(
          kind: AppAlertKind.pendingSync,
          severity: AppAlertSeverity.info,
          titleAr: 'بانتظار المزامنة',
          detailAr: '${pending.length} عملية محفوظة محلياً ولم تُرفع بعد.',
          count: pending.length,
        ),
      );
    }

    // --- Database size. ------------------------------------------------------
    if (databaseSizeBytes > 0) {
      final percent = (databaseSizeBytes * 100) ~/ databaseLimitBytes;
      if (databaseSizeBytes >= databaseLimitBytes) {
        alerts.add(
          AppAlert(
            kind: AppAlertKind.databaseSize,
            severity: AppAlertSeverity.critical,
            titleAr: 'قاعدة البيانات وصلت الحد الأقصى',
            detailAr: '${_mb(databaseSizeBytes)} من ${_mb(databaseLimitBytes)}',
          ),
        );
      } else if (percent >= AppLimits.dbAlertPercent) {
        alerts.add(
          AppAlert(
            kind: AppAlertKind.databaseSize,
            severity: AppAlertSeverity.warning,
            titleAr: 'قاعدة البيانات تقترب من الحد',
            detailAr: '$percent% مستخدمة '
                '(${_mb(databaseSizeBytes)} من ${_mb(databaseLimitBytes)}).',
          ),
        );
      }
    }

    // --- Overdue installments. ----------------------------------------------
    final installments = await (db.select(db.localInstallmentSchedules)
          ..where((t) => t.status.equals('pending')))
        .get();
    final overdue = installments
        .where((row) =>
            row.dueDate != null &&
            row.dueDate!.isBefore(at) &&
            (row.branchId == null || row.branchId == branchId))
        .toList();
    if (overdue.isNotEmpty) {
      final remaining = overdue.fold<int>(
        0,
        (sum, row) => sum + (row.amountPiasters - row.paidPiasters),
      );
      alerts.add(
        AppAlert(
          kind: AppAlertKind.overdueInstallments,
          severity: AppAlertSeverity.warning,
          titleAr: 'أقساط متأخرة',
          detailAr: '${overdue.length} قسط • المتبقي ${_egp(remaining)}',
          count: overdue.length,
        ),
      );
    }

    // --- Overdue backup (Owner only; backup is an Owner task). --------------
    if (ownerView) {
      final state = await (db.select(db.localSecurityStates)
            ..where((t) => t.id.equals('singleton')))
          .getSingleOrNull();
      final lastBackup = state?.lastBackupAt;
      if (lastBackup == null) {
        alerts.add(
          const AppAlert(
            kind: AppAlertKind.overdueBackup,
            severity: AppAlertSeverity.warning,
            titleAr: 'لا توجد نسخة احتياطية مسجلة',
            detailAr: 'أنشئ نسخة احتياطية من لوحة التحكم.',
          ),
        );
      } else if (at.difference(lastBackup).inHours >= 24) {
        alerts.add(
          AppAlert(
            kind: AppAlertKind.overdueBackup,
            severity: AppAlertSeverity.warning,
            titleAr: 'النسخة الاحتياطية متأخرة',
            detailAr: 'آخر نسخة ${_date(lastBackup)}.',
          ),
        );
      }
    }

    const order = {
      AppAlertSeverity.critical: 0,
      AppAlertSeverity.warning: 1,
      AppAlertSeverity.info: 2,
    };
    alerts.sort((a, b) => order[a.severity]!.compareTo(order[b.severity]!));
    return alerts;
  }

  static String _names(List<String> names) {
    if (names.length <= 3) return names.join('، ');
    return '${names.take(3).join('، ')} وغيرها (${names.length})';
  }

  static String _egp(int piasters) =>
      '${(piasters / 100).toStringAsFixed(2)} ج.م';

  static String _mb(int bytes) =>
      '${(bytes / (1024 * 1024)).toStringAsFixed(1)} م.ب';

  static String _date(DateTime value) {
    final local = value.toLocal();
    return '${local.year}-${local.month.toString().padLeft(2, '0')}-'
        '${local.day.toString().padLeft(2, '0')}';
  }
}
