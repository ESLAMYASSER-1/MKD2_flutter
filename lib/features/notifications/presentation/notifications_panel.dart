import 'dart:io';

import 'package:material_ui/material_ui.dart';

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
  });

  final Phase1Database db;
  final String branchId;
  final bool ownerView;
  final File? databaseFile;

  @override
  State<NotificationsPanel> createState() => _NotificationsPanelState();
}

class _NotificationsPanelState extends State<NotificationsPanel> {
  List<AppAlert> _alerts = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    if (mounted) setState(() => _loading = true);
    var size = 0;
    try {
      final file = widget.databaseFile;
      if (file != null && await file.exists()) {
        size = await file.length();
      }
    } catch (_) {
      size = 0;
    }
    final alerts = await NotificationService(widget.db).build(
      branchId: widget.branchId,
      ownerView: widget.ownerView,
      databaseSizeBytes: size,
    );
    if (!mounted) return;
    setState(() {
      _alerts = alerts;
      _loading = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('التنبيهات', style: theme.textTheme.titleMedium),
            const SizedBox(width: 8),
            if (_alerts.isNotEmpty)
              Chip(
                label: Text('${_alerts.length}'),
                visualDensity: VisualDensity.compact,
              ),
            const Spacer(),
            IconButton(
              tooltip: 'تحديث التنبيهات',
              icon: const Icon(Icons.refresh),
              onPressed: _loading ? null : _load,
            ),
          ],
        ),
        if (_loading)
          const LinearProgressIndicator()
        else if (_alerts.isEmpty)
          Card(
            margin: EdgeInsets.zero,
            child: ListTile(
              leading: Icon(Icons.check_circle_outline,
                  color: Colors.green.shade700),
              title: const Text('لا توجد تنبيهات.'),
            ),
          )
        else
          Card(
            margin: EdgeInsets.zero,
            child: Column(
              children: [
                for (final alert in _alerts) _alertTile(context, alert),
              ],
            ),
          ),
      ],
    );
  }

  Widget _alertTile(BuildContext context, AppAlert alert) {
    final theme = Theme.of(context);
    final color = switch (alert.severity) {
      AppAlertSeverity.critical => theme.colorScheme.error,
      AppAlertSeverity.warning => Colors.orange.shade800,
      AppAlertSeverity.info => theme.colorScheme.primary,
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
    return ListTile(
      leading: Icon(icon, color: color),
      title: Text(alert.titleAr),
      subtitle: Text(alert.detailAr),
      trailing: alert.count > 1
          ? Text('${alert.count}', style: TextStyle(color: color))
          : null,
    );
  }
}
