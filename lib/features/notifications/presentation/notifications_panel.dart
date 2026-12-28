import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mkd_theme.dart';
import '../../../core/widgets/app_surface_card.dart';
import '../../../data/local/phase1_db.dart';
import '../application/notification_service.dart';

/// Dashboard list of local alerts (stock, sync, database size, installments,
/// backup) with a refresh action.
class NotificationsPanel extends StatefulWidget {
  const NotificationsPanel({
    super.key,
    required this.db,
    required this.branchId,
    this.ownerView = false,
    this.databaseFile,
    this.refreshToken = 0,
  });

  final Phase1Database db;
  final String branchId;
  final bool ownerView;
  final File? databaseFile;

  /// Increment to trigger a reload from the parent (e.g. after a sync or backup).
  final int refreshToken;

  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
  List<AppAlert> _alerts = const [];
  bool _loading = true;
  String? _error;
  int _requestId = 0;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void didUpdateWidget(covariant NotificationsPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.db != widget.db ||
        oldWidget.branchId != widget.branchId ||
        oldWidget.ownerView != widget.ownerView ||
        oldWidget.databaseFile != widget.databaseFile ||
        oldWidget.refreshToken != widget.refreshToken) {
      _load();
    }
  }

  Future<void> _load() async {
    final requestId = ++_requestId;
    if (mounted) {
      setState(() {
        _loading = true;
        _error = null;
      });
    }
    var size = 0;
    try {
      final file = widget.databaseFile;
      if (file != null && await file.exists()) {
        size = await file.length();
      }
    } catch (_) {
      size = 0;
    }
    try {
      final alerts = await NotificationService(widget.db).build(
        branchId: widget.branchId,
        ownerView: widget.ownerView,
        databaseSizeBytes: size,
      );
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _alerts = alerts;
        _loading = false;
      });
    } catch (error) {
      if (!mounted || requestId != _requestId) return;
      setState(() {
        _error = error.toString();
        _loading = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final hasCritical = _alerts.any(
      (alert) => alert.severity == AppAlertSeverity.critical,
    );
    final hasWarning = _alerts.any(
      (alert) => alert.severity == AppAlertSeverity.warning,
    );
    final accent = hasCritical
        ? scheme.error
        : hasWarning
        ? MkdTheme.warning
        : scheme.primary;

    return AppSurfaceCard(
      padding: EdgeInsets.zero,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Padding(
            padding: const EdgeInsetsDirectional.fromSTEB(18, 16, 10, 12),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: accent.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(
                    _alerts.isEmpty
                        ? Icons.notifications_none_rounded
                        : Icons.notifications_active_outlined,
                    color: accent,
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Flexible(
                            child: Text(
                              'التنبيهات',
                              style: theme.textTheme.titleMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                          ),
                          if (_alerts.isNotEmpty) ...[
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(
                                horizontal: 8,
                                vertical: 2,
                              ),
                              decoration: BoxDecoration(
                                color: accent.withValues(alpha: 0.14),
                                borderRadius: BorderRadius.circular(999),
                              ),
                              child: Text(
                                '${_alerts.length}',
                                style: theme.textTheme.labelSmall?.copyWith(
                                  color: accent,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            ),
                          ],
                        ],
                      ),
                      const SizedBox(height: 2),
                      Text(
                        _loading
                            ? 'جارٍ فحص التنبيهات...'
                            : _alerts.isEmpty
                            ? 'كل شيء على ما يرام'
                            : hasCritical
                            ? 'توجد تنبيهات تحتاج انتباهك العاجل'
                            : '${_alerts.length} تنبيه يحتاج انتباهك',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'تحديث التنبيهات',
                  icon: const Icon(Icons.refresh),
                  onPressed: _loading ? null : _load,
                ),
              ],
            ),
          ),
          if (_loading)
            const LinearProgressIndicator(minHeight: 2)
          else
            const Divider(height: 1),
          if (_loading && _alerts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(24),
              child: Row(
                children: [
                  SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                  const SizedBox(width: 12),
                  Text(
                    'جارٍ فحص التنبيهات...',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            )
          else if (_error != null && _alerts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Icon(Icons.error_outline, color: scheme.error),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'تعذر تحميل التنبيهات: $_error',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                      ),
                    ),
                  ),
                  TextButton(
                    onPressed: _load,
                    child: const Text('إعادة المحاولة'),
                  ),
                ],
              ),
            )
          else if (_alerts.isEmpty)
            Padding(
              padding: const EdgeInsets.all(20),
              child: Row(
                children: [
                  Container(
                    width: 40,
                    height: 40,
                    decoration: BoxDecoration(
                      color: Colors.green.withValues(alpha: 0.12),
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      Icons.check_circle_outline,
                      color: Colors.green.shade700,
                    ),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'لا توجد تنبيهات.',
                          style: theme.textTheme.bodyMedium?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        const SizedBox(height: 2),
                        Text(
                          'المخزون والمزامنة والنسخ الاحتياطي بحالة جيدة.',
                          style: theme.textTheme.bodySmall?.copyWith(
                            color: scheme.onSurfaceVariant,
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            )
          else
            Column(
              children: [
                for (var i = 0; i < _alerts.length; i++) ...[
                  if (i > 0) const Divider(height: 1),
                  _alertTile(context, _alerts[i]),
                ],
              ],
            ),
        ],
      ),
    );
  }

  Widget _alertTile(BuildContext context, AppAlert alert) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final color = switch (alert.severity) {
      AppAlertSeverity.critical => scheme.error,
      AppAlertSeverity.warning => MkdTheme.warning,
      AppAlertSeverity.info => scheme.primary,
    };
    final icon = switch (alert.kind) {
      AppAlertKind.negativeStock => Icons.error_outline,
      AppAlertKind.lowStock => Icons.inventory_2_outlined,
      AppAlertKind.failedSync => Icons.sync_problem,
      AppAlertKind.pendingSync => Icons.sync,
      AppAlertKind.databaseSize => Icons.storage_outlined,
      AppAlertKind.overdueInstallments => Icons.event_busy_outlined,
      AppAlertKind.overdueBackup => Icons.backup_outlined,
    };
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 14),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: 38,
            height: 38,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 20),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  alert.titleAr,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  alert.detailAr,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          if (alert.count > 1) ...[
            const SizedBox(width: 8),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.12),
                borderRadius: BorderRadius.circular(999),
              ),
              child: Text(
                '${alert.count}',
                style: theme.textTheme.labelSmall?.copyWith(
                  color: color,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}
