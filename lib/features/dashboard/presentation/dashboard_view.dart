import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../../app/routing/app_routes.dart';
import '../../../core/printing/phase1_arabic_print.dart' show formatEgp;
import '../../../core/theme/mkd_theme.dart';
import '../../../core/widgets/app_surface_card.dart';
import '../../../core/widgets/clock_warning_banner.dart';
import '../../authentication/domain/app_session.dart';
import '../../authentication/domain/offline_session_policy.dart';
import '../../authentication/presentation/foundation_controller.dart';
import '../../notifications/presentation/notifications_panel.dart';
import '../../settings/presentation/sync_diagnostics_page.dart';
import '../application/dashboard_summary_service.dart';

/// Main signed-in home page: greeting, quick actions, today's KPIs, system &
/// sync controls, notifications and (for Owners) backup tools.
class DashboardView extends StatefulWidget {
  const DashboardView({
    super.key,
    required this.controller,
    required this.session,
    required this.allowedRoutes,
    required this.onNavigate,
  });

  final FoundationController controller;
  final AppSession session;
  final List<AppRouteDefinition> allowedRoutes;
  final ValueChanged<AppSection> onNavigate;

  @override
  State<DashboardView> createState() => _DashboardViewState();
}

class _DashboardViewState extends State<DashboardView> {
  final _backupPassphrase = TextEditingController();
  DashboardSummary? _summary;
  bool _loading = false;
  String? _loadError;
  int _databaseSizeBytes = 0;
  int _refreshToken = 0;
  bool _obscureBackupPassphrase = true;

  @override
  void initState() {
    super.initState();
    _loading = widget.controller.localDatabase != null;
    unawaited(_loadSummary(silent: true));
  }

  @override
  void didUpdateWidget(covariant DashboardView oldWidget) {
    super.didUpdateWidget(oldWidget);
    final dbChanged =
        oldWidget.controller.localDatabase != widget.controller.localDatabase;
    final branchChanged = _branchIdFor(oldWidget) != _branchIdFor(widget);
    if (dbChanged || branchChanged) {
      _summary = null;
      _loadError = null;
      _databaseSizeBytes = 0;
      _loading = widget.controller.localDatabase != null;
      _refreshToken++;
      unawaited(_loadSummary(silent: true));
    }
  }

  @override
  void dispose() {
    _backupPassphrase.dispose();
    super.dispose();
  }

  String get _branchId => _branchIdFor(widget);

  static String _branchIdFor(DashboardView view) =>
      view.controller.branchContext?.selected?.id ??
      view.session.branchId ??
      'B1';

  Future<int> _databaseSize(File? file) async {
    try {
      if (file != null && await file.exists()) return await file.length();
    } catch (_) {
      // A missing/unreadable file should not block the dashboard.
    }
    return 0;
  }

  Future<void> _loadSummary({bool silent = false}) async {
    final db = widget.controller.localDatabase;
    if (db == null) {
      _summary = null;
      _loadError = null;
      _databaseSizeBytes = 0;
      _loading = false;
      if (!silent && mounted) setState(() {});
      return;
    }
    if (!silent && mounted) {
      setState(() {
        _loading = true;
        _loadError = null;
      });
    }
    final branchId = _branchId;
    try {
      final results = await Future.wait<Object?>([
        DashboardSummaryService(db).load(branchId: branchId),
        _databaseSize(widget.controller.localDatabaseFile),
      ]);
      if (!mounted) return;
      setState(() {
        _summary = results[0] as DashboardSummary;
        _databaseSizeBytes = results[1] as int;
        _loading = false;
        _loadError = null;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _loadError = error.toString();
      });
    }
  }

  Future<void> _refreshAll() async {
    setState(() => _refreshToken++);
    widget.controller.refreshOfflineDecision();
    await _loadSummary();
  }

  Future<void> _runSyncAction(Future<void> Function() action) async {
    await action();
    if (!mounted) return;
    await _refreshAll();
  }

  Future<void> _confirmFullResync() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إعادة مزامنة كاملة'),
        content: const Text(
          'سيُعاد قراءة كل البيانات من الخادم من جديد. العملية آمنة ولا تحذف '
          'أي بيانات محلية، لكنها قد تستغرق وقتًا إذا كانت قاعدة البيانات كبيرة. '
          'استخدمها إذا ظهرت كميات قديمة لا تتغير بعد المزامنة.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('متابعة'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runSyncAction(
        () =>
            widget.controller.fullResync(tables: widget.controller.syncTables),
      );
    }
  }

  Future<void> _confirmRetryRejected() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('إعادة محاولة العمليات المرفوضة'),
        content: const Text(
          'ستُعاد محاولة رفع كل العمليات التي رفضها الخادم سابقًا. '
          'العملية آمنة ولا تكرر أي مستند لأن الخادم يرفض التكرار بمعرّف العملية، '
          'وستبقى العملية مرفوضة إن كان سبب الرفض قائمًا (وسيظهر السبب).',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('متابعة'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _runSyncAction(
        () => widget.controller.retryRejectedAndSync(
          tables: widget.controller.syncTables,
        ),
      );
    }
  }

  Future<void> _confirmSignOut() async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: const Text('تأكيد تسجيل الخروج'),
        content: const Text('هل تريد تسجيل الخروج من الحساب الحالي؟'),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إلغاء'),
          ),
          FilledButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('خروج'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await widget.controller.signOut();
    }
  }

  Future<void> _pickBackupDirectory() async {
    final chosen = await getDirectoryPath(
      initialDirectory: widget.controller.backupDirectory?.path,
      confirmButtonText: 'حفظ النسخ هنا',
      canCreateDirectories: true,
    );
    if (chosen != null && mounted) {
      await widget.controller.selectBackupDirectory(Directory(chosen));
    }
  }

  Future<void> _createBackup() async {
    await widget.controller.createBackup(_backupPassphrase.text);
    if (!mounted) return;
    await _refreshAll();
  }

  Future<void> _restoreBackup() async {
    await widget.controller.restoreLatestBackup(_backupPassphrase.text);
    if (!mounted) return;
    await _refreshAll();
  }

  Future<void> _openSyncDiagnostics() async {
    final db = widget.controller.localDatabase;
    if (db == null) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => SyncDiagnosticsPage(
          db: db,
          syncEngine: widget.controller.sync,
          remoteRpc: widget.controller.remoteRpc,
          onSyncNow: () => widget.controller.runSync(
            tables: widget.controller.effectiveSyncTables,
          ),
        ),
      ),
    );
    if (mounted) await _refreshAll();
  }

  @override
  Widget build(BuildContext context) {
    final controller = widget.controller;
    final session = widget.session;
    final offline = controller.offline;
    final branch = controller.branchContext?.selected;
    final quickRoutes = widget.allowedRoutes
        .where((route) => route.section != AppSection.dashboard)
        .toList();
    final canSell = widget.allowedRoutes.any(
      (route) => route.section == AppSection.sales,
    );
    final showBackup = session.isOwner && controller.canBackup;
    final database = controller.localDatabase;

    return LayoutBuilder(
      builder: (context, constraints) {
        final compact = constraints.maxWidth < 640;
        final padding = compact ? 14.0 : 24.0;
        final contentWidth = constraints.maxWidth - padding * 2;
        final wideLower = contentWidth >= 1040;

        final notifications = database == null
            ? null
            : NotificationsPanel(
                db: database,
                branchId: _branchId,
                ownerView: session.isOwner,
                databaseFile: controller.localDatabaseFile,
                refreshToken: _refreshToken,
              );
        final backupCard = showBackup
            ? _BackupCard(
                controller: controller,
                passphrase: _backupPassphrase,
                obscurePassphrase: _obscureBackupPassphrase,
                lastBackupAt: _summary?.lastBackupAt,
                onToggleObscure: () => setState(
                  () => _obscureBackupPassphrase = !_obscureBackupPassphrase,
                ),
                onPickDirectory: _pickBackupDirectory,
                onCreateBackup: _createBackup,
                onRestoreBackup: _restoreBackup,
              )
            : null;

        return SingleChildScrollView(
          padding: EdgeInsets.all(padding),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1360),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (offline?.clockRollbackWarning == true) ...[
                    const ClockWarningBanner(),
                    const SizedBox(height: 14),
                  ],
                  _WelcomeHeader(
                    session: session,
                    branchLabel: branch == null
                        ? (session.branchId ?? 'غير محدد')
                        : '${branch.code} - ${branch.name}',
                    offline: offline,
                    canSell: canSell,
                    onStartSale: () => widget.onNavigate(AppSection.sales),
                    onRefresh: _loading ? null : _refreshAll,
                  ),
                  if (quickRoutes.isNotEmpty) ...[
                    const SizedBox(height: 22),
                    const _SectionHeader(
                      icon: Icons.apps_rounded,
                      title: 'اختصارات سريعة',
                      subtitle: 'انتقل مباشرة إلى الأقسام المتاحة لك',
                    ),
                    const SizedBox(height: 10),
                    _QuickActionsGrid(
                      routes: quickRoutes,
                      onNavigate: widget.onNavigate,
                    ),
                  ],
                  const SizedBox(height: 22),
                  _TodaySection(
                    summary: _summary,
                    loading: _loading,
                    error: _loadError,
                    hasDatabase: controller.localDatabase != null,
                    onRetry: _loadSummary,
                  ),
                  const SizedBox(height: 22),
                  _SystemSyncSection(
                    controller: controller,
                    session: session,
                    branchLabel: branch == null
                        ? (session.branchId ?? 'غير محدد')
                        : '${branch.code} - ${branch.name}',
                    summary: _summary,
                    databaseReady: controller.localDatabase != null,
                    databaseSizeBytes: _databaseSizeBytes,
                    onSyncNow: () => _runSyncAction(
                      () => controller.runSync(
                        tables: controller.effectiveSyncTables,
                      ),
                    ),
                    onFullResync: _confirmFullResync,
                    onRetryRejected: _confirmRetryRejected,
                    onOpenDiagnostics: _openSyncDiagnostics,
                    onSignOut: _confirmSignOut,
                  ),
                  if (notifications != null) ...[
                    const SizedBox(height: 22),
                    if (showBackup && wideLower && backupCard != null)
                      Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(flex: 5, child: notifications),
                          const SizedBox(width: 20),
                          Expanded(flex: 4, child: backupCard),
                        ],
                      )
                    else ...[
                      notifications,
                      if (backupCard != null) ...[
                        const SizedBox(height: 20),
                        backupCard,
                      ],
                    ],
                  ] else if (backupCard != null) ...[
                    const SizedBox(height: 22),
                    backupCard,
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}

// ---------------------------------------------------------------------------
// Header
// ---------------------------------------------------------------------------

class _WelcomeHeader extends StatelessWidget {
  const _WelcomeHeader({
    required this.session,
    required this.branchLabel,
    required this.offline,
    required this.canSell,
    required this.onStartSale,
    required this.onRefresh,
  });

  final AppSession session;
  final String branchLabel;
  final OfflineSessionDecision? offline;
  final bool canSell;
  final VoidCallback onStartSale;
  final Future<void> Function()? onRefresh;

  String _greeting(int hour) {
    if (hour < 12) return 'صباح الخير';
    if (hour < 17) return 'نهارك سعيد';
    return 'مساء الخير';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final now = DateTime.now();
    final greeting = _greeting(now.hour);
    final name = session.displayName.trim().isEmpty
        ? ''
        : ', ${session.displayName.trim()}';
    final offlineRemaining = offline?.remaining;
    final offlineExpired = offline?.expired ?? false;
    final dateLabel = _formatArabicDate(now);

    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(20),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [scheme.primary, const Color(0xFF0A5C4B)],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.25),
            blurRadius: 20,
            offset: const Offset(0, 8),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(20),
        child: Stack(
          children: [
            PositionedDirectional(
              top: -60,
              start: -40,
              child: _decorCircle(180),
            ),
            PositionedDirectional(
              bottom: -80,
              end: -50,
              child: _decorCircle(210),
            ),
            Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Container(
                        width: 50,
                        height: 50,
                        decoration: BoxDecoration(
                          color: Colors.white.withValues(alpha: 0.16),
                          shape: BoxShape.circle,
                          border: Border.all(
                            color: Colors.white.withValues(alpha: 0.22),
                          ),
                        ),
                        child: const Icon(
                          Icons.storefront_rounded,
                          color: Colors.white,
                          size: 26,
                        ),
                      ),
                      const SizedBox(width: 14),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              '$greeting$name',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.titleLarge?.copyWith(
                                color: Colors.white,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                            const SizedBox(height: 4),
                            Text(
                              '$branchLabel  •  $dateLabel',
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.textTheme.bodySmall?.copyWith(
                                color: Colors.white.withValues(alpha: 0.82),
                              ),
                            ),
                          ],
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton(
                        tooltip: 'تحديث البيانات',
                        onPressed: onRefresh == null
                            ? null
                            : () => unawaited(onRefresh!()),
                        style: IconButton.styleFrom(
                          foregroundColor: Colors.white,
                          backgroundColor: Colors.white.withValues(alpha: 0.14),
                          disabledForegroundColor: Colors.white.withValues(
                            alpha: 0.5,
                          ),
                        ),
                        icon: const Icon(Icons.refresh_rounded),
                      ),
                    ],
                  ),
                  const SizedBox(height: 14),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      _HeroPill(
                        dotColor: session.isOnline
                            ? const Color(0xFF4ADE80)
                            : const Color(0xFFFBBF24),
                        icon: session.isOnline
                            ? Icons.wifi_rounded
                            : Icons.wifi_off_rounded,
                        label: session.isOnline
                            ? 'متصل بالإنترنت'
                            : 'يعمل دون اتصال',
                      ),
                      _HeroPill(
                        icon: session.isOwner
                            ? Icons.admin_panel_settings_outlined
                            : Icons.badge_outlined,
                        label: session.isOwner ? 'المالك' : 'موظف',
                      ),
                      if (!session.isOnline && offlineRemaining != null)
                        _HeroPill(
                          icon: Icons.timer_outlined,
                          label: offlineExpired
                              ? 'انتهت مدة الاتصال'
                              : 'متبقي ${_formatDuration(offlineRemaining)}',
                        ),
                    ],
                  ),
                  if (canSell) ...[
                    const SizedBox(height: 16),
                    Align(
                      alignment: AlignmentDirectional.centerStart,
                      child: FilledButton.icon(
                        onPressed: onStartSale,
                        style: FilledButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: scheme.primary,
                          padding: const EdgeInsets.symmetric(
                            horizontal: 18,
                            vertical: 14,
                          ),
                          shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(12),
                          ),
                          textStyle: const TextStyle(
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        icon: const Icon(Icons.point_of_sale_rounded),
                        label: const Text('بدء عملية بيع'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _decorCircle(double size) => IgnorePointer(
    child: Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.055),
        shape: BoxShape.circle,
      ),
    ),
  );
}

class _HeroPill extends StatelessWidget {
  const _HeroPill({required this.icon, required this.label, this.dotColor});

  final IconData icon;
  final String label;
  final Color? dotColor;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.16)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (dotColor != null) ...[
            Container(
              width: 8,
              height: 8,
              decoration: BoxDecoration(
                color: dotColor,
                shape: BoxShape.circle,
              ),
            ),
            const SizedBox(width: 6),
          ] else ...[
            Icon(icon, size: 14, color: Colors.white.withValues(alpha: 0.9)),
            const SizedBox(width: 5),
          ],
          Text(
            label,
            style: theme.textTheme.labelSmall?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Quick actions
// ---------------------------------------------------------------------------

class _QuickActionSpec {
  const _QuickActionSpec({
    required this.label,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  final String label;
  final String subtitle;
  final IconData icon;
  final Color color;
}

_QuickActionSpec _specFor(AppSection section) => switch (section) {
  AppSection.sales => const _QuickActionSpec(
    label: 'نقطة البيع',
    subtitle: 'بيع سريع وفواتير',
    icon: Icons.point_of_sale_rounded,
    color: MkdTheme.seed,
  ),
  AppSection.products => const _QuickActionSpec(
    label: 'كتالوج الأصناف',
    subtitle: 'الأسعار والأصناف',
    icon: Icons.inventory_2_outlined,
    color: Color(0xFF1D4ED8),
  ),
  AppSection.inventory => const _QuickActionSpec(
    label: 'حركة المخزون',
    subtitle: 'أرصدة وتسويات',
    icon: Icons.warehouse_outlined,
    color: MkdTheme.warning,
  ),
  AppSection.purchases => const _QuickActionSpec(
    label: 'أوامر الشراء',
    subtitle: 'توريد وفواتير شراء',
    icon: Icons.shopping_cart_outlined,
    color: Color(0xFF7C3AED),
  ),
  AppSection.customers => const _QuickActionSpec(
    label: 'دليل العملاء',
    subtitle: 'بيانات وحسابات العملاء',
    icon: Icons.people_outline_rounded,
    color: Color(0xFF0E7490),
  ),
  AppSection.finance => const _QuickActionSpec(
    label: 'إدارة الخزينة',
    subtitle: 'نقدية ومصروفات',
    icon: Icons.account_balance_wallet_outlined,
    color: Color(0xFF15803D),
  ),
  AppSection.reports => const _QuickActionSpec(
    label: 'تقارير الأداء',
    subtitle: 'تحليلات وأرباح',
    icon: Icons.bar_chart_rounded,
    color: Color(0xFFC2410C),
  ),
  AppSection.employees => const _QuickActionSpec(
    label: 'فريق العمل',
    subtitle: 'حسابات وصلاحيات',
    icon: Icons.badge_outlined,
    color: Color(0xFF475569),
  ),
  AppSection.settings => const _QuickActionSpec(
    label: 'إعدادات النظام',
    subtitle: 'خيارات وتخصيص',
    icon: Icons.settings_outlined,
    color: Color(0xFF64748B),
  ),
  AppSection.dashboard => const _QuickActionSpec(
    label: 'الرئيسية',
    subtitle: '',
    icon: Icons.dashboard_outlined,
    color: MkdTheme.seed,
  ),
};

class _QuickActionsGrid extends StatelessWidget {
  const _QuickActionsGrid({required this.routes, required this.onNavigate});

  final List<AppRouteDefinition> routes;
  final ValueChanged<AppSection> onNavigate;

  @override
  Widget build(BuildContext context) {
    return _ResponsiveWrap(
      spacing: 12,
      columnsBuilder: (width) {
        if (width >= 1080) return 6;
        if (width >= 840) return 5;
        if (width >= 620) return 4;
        if (width >= 460) return 3;
        return 2;
      },
      children: [
        for (final route in routes)
          _QuickActionTile(
            spec: _specFor(route.section),
            onTap: () => onNavigate(route.section),
          ),
      ],
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  const _QuickActionTile({required this.spec, required this.onTap});

  final _QuickActionSpec spec;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Material(
      color: scheme.surface,
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: scheme.outlineVariant.withValues(alpha: 0.75)),
      ),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: spec.color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(spec.icon, color: spec.color, size: 24),
              ),
              const SizedBox(height: 10),
              Text(
                spec.label,
                textAlign: TextAlign.center,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelLarge?.copyWith(
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                spec.subtitle,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: theme.textTheme.labelSmall?.copyWith(
                  color: scheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Today's KPIs
// ---------------------------------------------------------------------------

class _TodaySection extends StatelessWidget {
  const _TodaySection({
    required this.summary,
    required this.loading,
    required this.error,
    required this.hasDatabase,
    required this.onRetry,
  });

  final DashboardSummary? summary;
  final bool loading;
  final String? error;
  final bool hasDatabase;
  final Future<void> Function() onRetry;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final today = summary?.today;

    final cards = today == null
        ? [
            _KpiCard(
              title: 'مبيعات اليوم',
              value: '—',
              subtitle: !hasDatabase
                  ? 'قاعدة البيانات المحلية غير متاحة'
                  : loading
                  ? 'جارٍ تحميل البيانات...'
                  : 'غير متاح حاليًا',
              icon: Icons.point_of_sale_rounded,
              color: scheme.primary,
            ),
            _KpiCard(
              title: 'صافي الخزينة',
              value: '—',
              subtitle: loading ? 'جارٍ تحميل البيانات...' : 'غير متاح حاليًا',
              icon: Icons.account_balance_wallet_outlined,
              color: const Color(0xFF1D4ED8),
            ),
            _KpiCard(
              title: 'المرتجعات',
              value: '—',
              subtitle: loading ? 'جارٍ تحميل البيانات...' : 'غير متاح حاليًا',
              icon: Icons.assignment_return_outlined,
              color: MkdTheme.warning,
            ),
            _KpiCard(
              title: 'متبقي على العملاء',
              value: '—',
              subtitle: loading ? 'جارٍ تحميل البيانات...' : 'غير متاح حاليًا',
              icon: Icons.receipt_long_outlined,
              color: scheme.tertiary,
            ),
          ]
        : [
            _KpiCard(
              title: 'مبيعات اليوم',
              value: formatEgp(today.salesTotalPiasters),
              subtitle: '${today.salesCount} فاتورة',
              icon: Icons.point_of_sale_rounded,
              color: scheme.primary,
            ),
            _KpiCard(
              title: 'صافي الخزينة',
              value: formatEgp(today.netCashPiasters),
              subtitle:
                  'داخل ${formatEgp(today.cashInPiasters)} • خارج ${formatEgp(today.cashOutPiasters)}',
              icon: Icons.account_balance_wallet_outlined,
              color: const Color(0xFF1D4ED8),
            ),
            _KpiCard(
              title: 'المرتجعات',
              value: formatEgp(today.returnsTotalPiasters),
              subtitle: '${today.returnsCount} مرتجع',
              icon: Icons.assignment_return_outlined,
              color: MkdTheme.warning,
            ),
            _KpiCard(
              title: 'متبقي على العملاء',
              value: formatEgp(today.salesRemainingPiasters),
              subtitle: 'من فواتير اليوم',
              icon: Icons.receipt_long_outlined,
              color: scheme.tertiary,
            ),
          ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _SectionHeader(
          icon: Icons.insights_rounded,
          title: 'ملخص اليوم',
          subtitle: summary == null && error != null
              ? 'تعذر تحميل الملخص'
              : 'مبيعات وحركة الخزينة لفرعك اليوم',
          trailing: loading && summary != null
              ? SizedBox(
                  width: 16,
                  height: 16,
                  child: CircularProgressIndicator(
                    strokeWidth: 2,
                    color: scheme.primary,
                  ),
                )
              : null,
        ),
        const SizedBox(height: 10),
        if (error != null && summary == null)
          AppSurfaceCard(
            child: Row(
              children: [
                Icon(Icons.error_outline, color: scheme.error),
                const SizedBox(width: 10),
                Expanded(
                  child: Text(
                    'تعذر تحميل ملخص اليوم: $error',
                    style: theme.textTheme.bodySmall?.copyWith(
                      color: scheme.error,
                    ),
                  ),
                ),
                TextButton.icon(
                  onPressed: () => unawaited(onRetry()),
                  icon: const Icon(Icons.refresh_rounded, size: 18),
                  label: const Text('إعادة المحاولة'),
                ),
              ],
            ),
          )
        else
          _ResponsiveWrap(
            spacing: 12,
            columnsBuilder: (width) {
              if (width >= 980) return 4;
              if (width >= 520) return 2;
              return 1;
            },
            children: cards,
          ),
      ],
    );
  }
}

class _KpiCard extends StatelessWidget {
  const _KpiCard({
    required this.title,
    required this.value,
    required this.subtitle,
    required this.icon,
    required this.color,
  });

  final String title;
  final String value;
  final String subtitle;
  final IconData icon;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(
                  color: color.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(10),
                ),
                child: Icon(icon, color: color, size: 20),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: AlignmentDirectional.centerStart,
            child: Text(
              value,
              maxLines: 1,
              style: theme.textTheme.headlineSmall?.copyWith(
                fontWeight: FontWeight.w800,
                color: scheme.onSurface,
              ),
            ),
          ),
          const SizedBox(height: 4),
          Tooltip(
            message: subtitle,
            child: Text(
              subtitle,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.labelSmall?.copyWith(
                color: scheme.onSurfaceVariant,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// System & sync
// ---------------------------------------------------------------------------

class _SystemSyncSection extends StatelessWidget {
  const _SystemSyncSection({
    required this.controller,
    required this.session,
    required this.branchLabel,
    required this.summary,
    required this.databaseReady,
    required this.databaseSizeBytes,
    required this.onSyncNow,
    required this.onFullResync,
    required this.onRetryRejected,
    required this.onOpenDiagnostics,
    required this.onSignOut,
  });

  final FoundationController controller;
  final AppSession session;
  final String branchLabel;
  final DashboardSummary? summary;
  final bool databaseReady;
  final int databaseSizeBytes;
  final Future<void> Function() onSyncNow;
  final Future<void> Function() onFullResync;
  final Future<void> Function() onRetryRejected;
  final Future<void> Function() onOpenDiagnostics;
  final Future<void> Function() onSignOut;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final offline = controller.offline;
    final busy = controller.busy;
    final progress = controller.syncProgress;
    final lastSync = summary?.lastSyncAt;

    final tiles = <Widget>[
      _StatusInfoTile(
        icon: Icons.storefront_outlined,
        label: 'الفرع',
        value: branchLabel,
        color: scheme.primary,
      ),
      _StatusInfoTile(
        icon: Icons.person_outline_rounded,
        label: 'الجلسة',
        value: session.isOwner ? 'المالك' : 'موظف',
        helper: session.displayName,
        color: const Color(0xFF0E7490),
      ),
      _StatusInfoTile(
        icon: Icons.timer_outlined,
        label: 'الوضع دون اتصال',
        value: offline == null
            ? 'غير متاح'
            : offline.expired
            ? 'انتهت الجلسة — يلزم الاتصال'
            : 'متبقي ${_formatDuration(offline.remaining)}',
        helper: 'صلاحية العمل دون اتصال',
        color: offline?.expired == true ? MkdTheme.warning : MkdTheme.seed,
      ),
      _StatusInfoTile(
        icon: Icons.sync_rounded,
        label: 'المزامنة',
        value: busy ? 'جارٍ التنفيذ...' : (controller.syncSummary ?? 'متوقفة'),
        helper: lastSync == null
            ? 'لم تتم مزامنة بعد'
            : 'آخر مزامنة: ${_formatDateTime(lastSync)}',
        color: summary?.hasSyncFailures == true
            ? scheme.error
            : const Color(0xFF1D4ED8),
      ),
      _StatusInfoTile(
        icon: Icons.storage_outlined,
        label: 'قاعدة البيانات المحلية',
        value: databaseReady ? 'جاهزة' : 'غير مهيأة',
        helper: databaseSizeBytes > 0
            ? 'الحجم: ${_formatBytes(databaseSizeBytes)}'
            : null,
        color: const Color(0xFF15803D),
      ),
    ];

    return AppSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const _SectionHeader(
            icon: Icons.monitor_heart_outlined,
            title: 'حالة النظام والمزامنة',
            subtitle: 'بيانات الفرع والجلسة وحالة رفع العمليات المحلية',
          ),
          const SizedBox(height: 14),
          _ResponsiveWrap(
            spacing: 10,
            columnsBuilder: (width) {
              if (width >= 1120) return 5;
              if (width >= 760) return 3;
              if (width >= 460) return 2;
              return 1;
            },
            children: tiles,
          ),
          const SizedBox(height: 14),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              _SyncStatPill(
                icon: Icons.cloud_upload_outlined,
                label: 'بانتظار الرفع',
                value: '${summary?.awaitingSyncCount ?? 0}',
                color: (summary?.awaitingSyncCount ?? 0) > 0
                    ? const Color(0xFF1D4ED8)
                    : scheme.onSurfaceVariant,
              ),
              _SyncStatPill(
                icon: Icons.sync_problem,
                label: 'تحتاج مراجعة',
                value: '${summary?.failedSyncCount ?? 0}',
                color: (summary?.failedSyncCount ?? 0) > 0
                    ? scheme.error
                    : scheme.onSurfaceVariant,
              ),
            ],
          ),
          if (progress != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.primary.withValues(alpha: 0.06),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: scheme.primary.withValues(alpha: 0.18),
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Row(
                    children: [
                      Icon(Icons.sync_rounded, size: 18, color: scheme.primary),
                      const SizedBox(width: 8),
                      Expanded(
                        child: Text(
                          progress.label,
                          style: theme.textTheme.bodySmall?.copyWith(
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      Text(
                        '${(progress.fraction.clamp(0.0, 1.0) * 100).round()}%',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.primary,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  ClipRRect(
                    borderRadius: BorderRadius.circular(8),
                    child: LinearProgressIndicator(
                      value: progress.fraction.clamp(0.0, 1.0),
                      minHeight: 8,
                      backgroundColor: scheme.primary.withValues(alpha: 0.14),
                    ),
                  ),
                ],
              ),
            ),
          ],
          if (controller.error != null) ...[
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: scheme.error.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: scheme.error.withValues(alpha: 0.30)),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline, color: scheme.error, size: 20),
                  const SizedBox(width: 10),
                  Expanded(
                    child: SelectableText(
                      controller.error!,
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.error,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
          const SizedBox(height: 16),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: busy || !controller.canSync
                    ? null
                    : () => unawaited(onSyncNow()),
                icon: const Icon(Icons.sync),
                label: const Text('مزامنة الآن'),
              ),
              OutlinedButton.icon(
                onPressed: busy || !controller.canSync
                    ? null
                    : () => unawaited(onFullResync()),
                icon: const Icon(Icons.restart_alt),
                label: const Text('إعادة مزامنة كاملة'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => unawaited(onRetryRejected()),
                icon: const Icon(Icons.replay),
                label: const Text('إعادة محاولة المرفوض'),
              ),
              if (session.isOwner && databaseReady)
                OutlinedButton.icon(
                  onPressed: () => unawaited(onOpenDiagnostics()),
                  icon: const Icon(Icons.troubleshoot),
                  label: const Text('تشخيص المزامنة'),
                ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => unawaited(onSignOut()),
                style: OutlinedButton.styleFrom(
                  foregroundColor: scheme.error,
                  side: BorderSide(color: scheme.error.withValues(alpha: 0.45)),
                ),
                icon: const Icon(Icons.logout_rounded),
                label: const Text('تسجيل الخروج'),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

class _StatusInfoTile extends StatelessWidget {
  const _StatusInfoTile({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    this.helper,
  });

  final IconData icon;
  final String label;
  final String value;
  final String? helper;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return Container(
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: scheme.surfaceContainerLow,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(
          color: scheme.outlineVariant.withValues(alpha: 0.55),
        ),
      ),
      child: Row(
        children: [
          Container(
            width: 36,
            height: 36,
            decoration: BoxDecoration(
              color: color.withValues(alpha: 0.11),
              borderRadius: BorderRadius.circular(10),
            ),
            child: Icon(icon, color: color, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.labelSmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
                const SizedBox(height: 1),
                Text(
                  value,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: theme.textTheme.bodyMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                if (helper != null) ...[
                  const SizedBox(height: 1),
                  Text(
                    helper!,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }
}

class _SyncStatPill extends StatelessWidget {
  const _SyncStatPill({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
  });

  final IconData icon;
  final String label;
  final String value;
  final Color color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.20)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(icon, size: 15, color: color),
          const SizedBox(width: 6),
          Text(
            '$label: $value',
            style: theme.textTheme.labelSmall?.copyWith(
              color: color,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Backup
// ---------------------------------------------------------------------------

class _BackupCard extends StatelessWidget {
  const _BackupCard({
    required this.controller,
    required this.passphrase,
    required this.obscurePassphrase,
    required this.lastBackupAt,
    required this.onToggleObscure,
    required this.onPickDirectory,
    required this.onCreateBackup,
    required this.onRestoreBackup,
  });

  final FoundationController controller;
  final TextEditingController passphrase;
  final bool obscurePassphrase;
  final DateTime? lastBackupAt;
  final VoidCallback onToggleObscure;
  final Future<void> Function() onPickDirectory;
  final Future<void> Function() onCreateBackup;
  final Future<void> Function() onRestoreBackup;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busy = controller.busy;
    final directory = controller.backupDirectory?.path ?? 'المجلد الافتراضي';

    return AppSurfaceCard(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _SectionHeader(
            icon: Icons.backup_outlined,
            title: 'النسخ الاحتياطي والاستعادة',
            subtitle: lastBackupAt == null
                ? 'لا توجد نسخة احتياطية مسجلة'
                : 'آخر نسخة: ${_formatDateTime(lastBackupAt!)}',
            color: const Color(0xFF15803D),
          ),
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: scheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: scheme.outlineVariant.withValues(alpha: 0.55),
              ),
            ),
            child: Row(
              children: [
                Icon(
                  Icons.folder_outlined,
                  color: const Color(0xFFB45309),
                  size: 22,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'وجهة الحفظ',
                        style: theme.textTheme.labelSmall?.copyWith(
                          color: scheme.onSurfaceVariant,
                        ),
                      ),
                      const SizedBox(height: 1),
                      Text(
                        directory,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: theme.textTheme.bodySmall?.copyWith(
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                TextButton.icon(
                  onPressed: busy ? null : () => unawaited(onPickDirectory()),
                  icon: const Icon(Icons.folder_open_outlined, size: 18),
                  label: const Text('تغيير الوجهة'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          TextField(
            controller: passphrase,
            obscureText: obscurePassphrase,
            textDirection: TextDirection.ltr,
            decoration: InputDecoration(
              labelText: 'عبارة استرداد النسخة الاحتياطية',
              helperText:
                  'احفظ العبارة في مكان آمن؛ لا يمكن استعادة النسخة بدونها.',
              helperMaxLines: 2,
              prefixIcon: const Icon(Icons.lock_outline),
              suffixIcon: IconButton(
                tooltip: obscurePassphrase ? 'إظهار العبارة' : 'إخفاء العبارة',
                onPressed: onToggleObscure,
                icon: Icon(
                  obscurePassphrase
                      ? Icons.visibility_outlined
                      : Icons.visibility_off_outlined,
                ),
              ),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            spacing: 10,
            runSpacing: 10,
            children: [
              FilledButton.icon(
                onPressed: busy ? null : () => unawaited(onCreateBackup()),
                icon: const Icon(Icons.backup_outlined),
                label: const Text('نسخة احتياطية'),
              ),
              OutlinedButton.icon(
                onPressed: busy ? null : () => unawaited(onRestoreBackup()),
                icon: const Icon(Icons.restore),
                label: const Text('استعادة أحدث نسخة'),
              ),
            ],
          ),
          if (controller.backupSummary != null) ...[
            const SizedBox(height: 12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: const Color(0xFF15803D).withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: const Color(0xFF15803D).withValues(alpha: 0.25),
                ),
              ),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    size: 18,
                    color: Color(0xFF15803D),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      controller.backupSummary!,
                      style: theme.textTheme.bodySmall?.copyWith(height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces & formatters
// ---------------------------------------------------------------------------

class _SectionHeader extends StatelessWidget {
  const _SectionHeader({
    required this.icon,
    required this.title,
    this.subtitle,
    this.trailing,
    this.color,
  });

  final IconData icon;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final Color? color;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final accent = color ?? scheme.primary;
    return Row(
      children: [
        Container(
          width: 38,
          height: 38,
          decoration: BoxDecoration(
            color: accent.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(10),
          ),
          child: Icon(icon, color: accent, size: 20),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: theme.textTheme.titleMedium?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 1),
                Text(
                  subtitle!,
                  style: theme.textTheme.bodySmall?.copyWith(
                    color: scheme.onSurfaceVariant,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (trailing != null) ...[const SizedBox(width: 8), trailing!],
      ],
    );
  }
}

class _ResponsiveWrap extends StatelessWidget {
  const _ResponsiveWrap({
    required this.spacing,
    required this.columnsBuilder,
    required this.children,
  });

  final double spacing;
  final int Function(double width) columnsBuilder;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final width = constraints.maxWidth;
        final maxColumns = children.isEmpty ? 1 : children.length;
        final columns = columnsBuilder(width).clamp(1, maxColumns);
        final itemWidth = (width - spacing * (columns - 1)) / columns;
        return Wrap(
          spacing: spacing,
          runSpacing: spacing,
          children: [
            for (final child in children)
              SizedBox(width: itemWidth, child: child),
          ],
        );
      },
    );
  }
}

String _formatDuration(Duration duration) {
  final safe = duration.isNegative ? Duration.zero : duration;
  final hours = safe.inHours;
  final minutes = safe.inMinutes.remainder(60);
  return '$hours س $minutes د';
}

const _arabicWeekdays = [
  'الاثنين',
  'الثلاثاء',
  'الأربعاء',
  'الخميس',
  'الجمعة',
  'السبت',
  'الأحد',
];

const _arabicMonths = [
  'يناير',
  'فبراير',
  'مارس',
  'أبريل',
  'مايو',
  'يونيو',
  'يوليو',
  'أغسطس',
  'سبتمبر',
  'أكتوبر',
  'نوفمبر',
  'ديسمبر',
];

String _formatArabicDate(DateTime date) {
  final weekday = _arabicWeekdays[date.weekday - 1];
  final month = _arabicMonths[date.month - 1];
  return '$weekday، ${date.day} $month ${date.year}';
}

String _formatTime(DateTime value) {
  final local = value.toLocal();
  final hour = local.hour.toString().padLeft(2, '0');
  final minute = local.minute.toString().padLeft(2, '0');
  return '$hour:$minute';
}

String _formatDateTime(DateTime value) {
  final local = value.toLocal();
  final now = DateTime.now();
  final sameDay =
      local.year == now.year &&
      local.month == now.month &&
      local.day == now.day;
  if (sameDay) return 'اليوم ${_formatTime(local)}';
  return '${local.year}/${local.month.toString().padLeft(2, '0')}/'
      '${local.day.toString().padLeft(2, '0')} ${_formatTime(local)}';
}

String _formatBytes(int bytes) {
  if (bytes < 1024 * 1024) {
    return '${(bytes / 1024).toStringAsFixed(bytes < 10 * 1024 ? 1 : 0)} ك.ب';
  }
  return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} م.ب';
}
