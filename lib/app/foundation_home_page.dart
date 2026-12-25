import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/theme/mkd_theme.dart';
import '../../features/authentication/domain/app_session.dart';
import '../../features/authentication/domain/permission_set.dart';
import '../../features/authentication/presentation/foundation_controller.dart';
import '../../features/authentication/presentation/lock_screen.dart';
import '../../features/employees/presentation/employees_page.dart';
import '../../features/notifications/presentation/notifications_panel.dart';
import '../../features/parties/presentation/parties_page.dart';
import '../../features/inventory/presentation/inventory_page.dart';
import '../../features/products/presentation/products_page.dart';
import '../../features/purchases/presentation/purchases_page.dart';
import '../../features/reports/presentation/reports_page.dart';
import '../../features/sales/application/pos_cart_controller.dart';
import '../../features/sales/presentation/pos_page.dart';
import '../../features/settings/presentation/settings_page.dart';
import '../../features/settings/presentation/sync_diagnostics_page.dart';
import '../../features/treasury/presentation/treasury_page.dart';
import 'routing/app_routes.dart';

/// Phase 3 foundation shell: sign-in, branch/permission context, navigation
/// guards, idle lock and sync state.
class FoundationHomePage extends StatefulWidget {
  const FoundationHomePage({super.key, this.controller});

  final FoundationController? controller;

  @override
  State<FoundationHomePage> createState() => _FoundationHomePageState();
}

class _FoundationHomePageState extends State<FoundationHomePage> {
  late final FoundationController _controller;
  late final bool _ownsController;
  final _email = TextEditingController();
  final _password = TextEditingController();
  final _backupPassphrase = TextEditingController();
  // Kept by the shell so the POS cart survives section switches.
  final _posCart = PosCartController();
  Timer? _idleTimer;
  Timer? _autoSyncTimer;
  AppSection _section = AppSection.dashboard;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? FoundationController.notConfigured();
    if (_controller.isConfigured) {
      unawaited(_controller.initialize());
      _idleTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _controller.refreshOfflineDecision(),
      );
      _autoSyncTimer = Timer.periodic(
        const Duration(minutes: 3),
        (_) => unawaited(_controller.triggerBackgroundSyncIfNeeded()),
      );
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _autoSyncTimer?.cancel();
    _email.dispose();
    _password.dispose();
    _backupPassphrase.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final session = _controller.session;
        final lock = _controller.lockDecision;
        if (session != null && _controller.locked) {
          if (lock == null) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return LockScreen(
            decision: lock,
            hasPin: session.pinCredential != null,
            onUnlock: _controller.unlockWithPin,
            onSignOut: _controller.signOut,
          );
        }
        return Listener(
          onPointerDown: (_) => _controller.recordActivity(),
          child: Scaffold(
            appBar: AppBar(
              title: const Text('مدير المتجر'),
              actions: [
                if (session != null) _BranchSelector(controller: _controller),
                Padding(
                  padding: const EdgeInsetsDirectional.only(start: 8, end: 16),
                  child: Center(
                    child: Text(
                      session == null
                          ? 'غير متصل'
                          : (session.isOnline ? 'متصل' : 'غير متصل'),
                    ),
                  ),
                ),
              ],
            ),
            body: session == null
                ? _buildSignedOutBody(context)
                : _buildWorkspace(context, session),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // Signed out
  // ---------------------------------------------------------------------------
  Widget _buildSignedOutBody(BuildContext context) {
    final theme = Theme.of(context);
    final offline = _controller.offline;
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Text('مرحلة الأساس', style: theme.textTheme.headlineSmall),
        const SizedBox(height: 8),
        Text(
          'المصادقة، الصلاحيات، الفروع، قاعدة البيانات المحلية، ومحرك المزامنة.',
          style: theme.textTheme.bodyMedium,
        ),
        const SizedBox(height: 24),
        if (offline?.clockRollbackWarning == true) ...[
          const _ClockWarning(),
          const SizedBox(height: 12),
        ],
        if (!_controller.isConfigured) ...[
          const _InfoCard(
            child: Text(
              'لم يتم ضبط اتصال الخادم بعد (SUPABASE_URL / SUPABASE_ANON_KEY).',
            ),
          ),
          const SizedBox(height: 12),
        ] else ...[
          _InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('تسجيل الدخول', style: theme.textTheme.titleMedium),
                const SizedBox(height: 12),
                TextField(
                  controller: _email,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'البريد الإلكتروني',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _password,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'كلمة المرور',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                ElevatedButton(
                  onPressed: _controller.busy
                      ? null
                      : () => _controller.signIn(
                            email: _email.text.trim(),
                            password: _password.text,
                          ),
                  child: const Text('تسجيل الدخول'),
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
        ],
        if (_controller.error != null ||
            _controller.startupError != null) ...[
          _InfoCard(
            child: Text(
              _controller.startupError ?? _controller.error!,
              style: const TextStyle(color: MkdTheme.danger),
            ),
          ),
          const SizedBox(height: 12),
        ],
        const _FoundationTile(
          icon: Icons.storefront_outlined,
          title: 'الفرع',
          value: 'غير محدد',
        ),
        const _FoundationTile(
          icon: Icons.person_outline,
          title: 'الجلسة',
          value: 'غير مسجل الدخول',
        ),
        const _FoundationTile(
          icon: Icons.timer_outlined,
          title: 'الوضع دون اتصال',
          value: 'غير متاح',
        ),
        const _FoundationTile(
          icon: Icons.sync,
          title: 'المزامنة',
          value: 'متوقفة',
        ),
        const _FoundationTile(
          icon: Icons.storage_outlined,
          title: 'قاعدة البيانات المحلية',
          value: 'جاهزة',
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Signed in
  // ---------------------------------------------------------------------------
  Widget _buildWorkspace(BuildContext context, AppSession session) {
    final allowedRoutes =
        defaultAppRoutes.where((route) => route.isAllowed(session.permissions)).toList();
    final effective = allowedRoutes.any((route) => route.section == _section)
        ? _section
        : allowedRoutes.first.section;
    final selected = allowedRoutes
        .firstWhere((route) => route.section == effective);
    final guard = evaluateRouteAccess(
      route: selected,
      session: _controller.session,
      lock: _controller.lockDecision,
    );

    return Row(
      children: [
        NavigationRail(
          selectedIndex: allowedRoutes.indexOf(selected),
          labelType: NavigationRailLabelType.all,
          onDestinationSelected: (index) => setState(
            () => _section = allowedRoutes[index].section,
          ),
          destinations: [
            for (final route in allowedRoutes)
              NavigationRailDestination(
                icon: Icon(_iconFor(route.section)),
                label: Text(route.titleAr),
              ),
          ],
        ),
        const VerticalDivider(width: 1),
        Expanded(
          child: !guard.allowed
              ? _InfoCard(
                  child: Text(guard.reasonAr ?? 'غير مسموح'),
                )
              : effective == AppSection.dashboard
                  ? _buildDashboard(context)
                  : effective == AppSection.sales &&
                          _controller.localDatabase != null
                      ? PosPage(
                          db: _controller.localDatabase!,
                          branchId:
                              _controller.branchContext?.selected?.id ??
                                  session.branchId ??
                                  'B1',
                          employeeId: session.userId,
                          isOwnerDevice: session.isOwner,
                          cart: _posCart,
                          printPreferences: _controller.printPreferences,
                          canCancelInvoice: session.permissions
                              .can(PermissionFlag.canCancelInvoice),
                        )
                      : effective == AppSection.products &&
                              _controller.localDatabase != null
                          ? ProductsPage(
                              db: _controller.localDatabase!,
                              isOwner: session.isOwner,
                              rpc: _controller.remoteRpc,
                              branchId: _controller
                                      .branchContext?.selected?.id ??
                                  session.branchId ??
                                  'B1',
                            )
                          : effective == AppSection.customers &&
                                  _controller.localDatabase != null
                              ? PartiesPage(
                                  db: _controller.localDatabase!,
                                  branchId: _controller
                                          .branchContext?.selected?.id ??
                                      session.branchId ??
                                      'B1',
                                  employeeId: session.userId,
                                  isOwnerDevice: session.isOwner,
                                  canCancelInvoice: session.permissions
                                      .can(PermissionFlag.canCancelInvoice),
                                  canPurchase: session.permissions
                                      .can(PermissionFlag.canPurchase),
                                  printPreferences:
                                      _controller.printPreferences,
                                )
                              : effective == AppSection.inventory &&
                                      _controller.localDatabase != null
                                  ? InventoryPage(
                                      db: _controller.localDatabase!,
                                      branchId: _controller
                                              .branchContext?.selected?.id ??
                                          session.branchId ??
                                          'B1',
                                      employeeId: session.userId,
                                      isOwnerDevice: session.isOwner,
                                      canInventoryOps: session.permissions
                                          .can(PermissionFlag.canInventoryOps),
                                    )
                                  : effective == AppSection.purchases &&
                                          _controller.localDatabase != null
                                      ? PurchasesPage(
                                          db: _controller.localDatabase!,
                                          branchId: _controller
                                                  .branchContext?.selected?.id ??
                                              session.branchId ??
                                              'B1',
                                          employeeId: session.userId,
                                          isOwnerDevice: session.isOwner,
                                          canPurchase: session.permissions
                                              .can(PermissionFlag.canPurchase),
                                          printPreferences:
                                              _controller.printPreferences,
                                        )
                                      : effective == AppSection.finance &&
                                              _controller.localDatabase != null
                                          ? TreasuryPage(
                                              db: _controller.localDatabase!,
                                              branchId: _controller
                                                      .branchContext
                                                      ?.selected
                                                      ?.id ??
                                                  session.branchId ??
                                                  'B1',
                                              employeeId: session.userId,
                                              isOwnerDevice: session.isOwner,
                                              canExpense: session.permissions
                                                  .can(PermissionFlag.canExpense),
                                              canTransferCashbox:
                                                  session.permissions.can(
                                                      PermissionFlag
                                                          .canTransferCashbox),
                                              canPayout: session.permissions
                                                  .can(PermissionFlag.canPayout),
                                              printPreferences: _controller
                                                  .printPreferences,
                                            )
                                      : effective == AppSection.reports &&
                                              _controller.localDatabase != null
                                          ? ReportsPage(
                                              db: _controller.localDatabase!,
                                              branchId: _controller
                                                      .branchContext
                                                      ?.selected
                                                      ?.id ??
                                                  session.branchId ??
                                                  'B1',
                                            )
                                          : effective == AppSection.employees &&
                                                  _controller.localDatabase !=
                                                      null
                                              ? EmployeesPage(
                                                  db: _controller
                                                      .localDatabase!,
                                                  currentUserId: session.userId,
                                                  isOwnerDevice:
                                                      session.isOwner,
                                                )
                                              : effective == AppSection.settings &&
                                                      _controller.localDatabase !=
                                                          null
                                                  ? SettingsPage(
                                                      db: _controller
                                                          .localDatabase!,
                                                      branchId: _controller
                                                              .branchContext
                                                              ?.selected
                                                              ?.id ??
                                                          session.branchId ??
                                                          'B1',
                                                      employeeId:
                                                          session.userId,
                                                      isOwner:
                                                          session.isOwner,
                                                      printPreferences:
                                                          _controller
                                                              .printPreferences,
                                                      onFactoryReset: _controller
                                                          .factoryReset,
                                                    )
                                                  : _PlaceholderSection(
                                                      route: selected,
                                                    ),
        ),
      ],
    );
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
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('متابعة'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _controller.fullResync(tables: _controller.syncTables);
    }
  }

  Future<void> _pickBackupDirectory() async {
    final chosen = await getDirectoryPath(
      initialDirectory: _controller.backupDirectory?.path,
      confirmButtonText: 'حفظ النسخ هنا',
      canCreateDirectories: true,
    );
    if (chosen != null && mounted) {
      await _controller.selectBackupDirectory(Directory(chosen));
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
          ElevatedButton(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            child: const Text('متابعة'),
          ),
        ],
      ),
    );
    if (confirmed == true) {
      await _controller.retryRejectedAndSync(tables: _controller.syncTables);
    }
  }

  Widget _buildDashboard(BuildContext context) {
    final session = _controller.session;
    final offline = _controller.offline;
    final branch = _controller.branchContext?.selected;
    final theme = Theme.of(context);
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        if (offline?.clockRollbackWarning == true) ...[
          const _ClockWarning(),
          const SizedBox(height: 12),
        ],
        _FoundationTile(
          icon: Icons.storefront_outlined,
          title: 'الفرع',
          value: branch == null
              ? (session?.branchId ?? 'غير محدد')
              : '${branch.code} - ${branch.name}',
        ),
        _FoundationTile(
          icon: Icons.person_outline,
          title: 'الجلسة',
          value: session == null
              ? 'غير مسجل الدخول'
              : (session.isOwner ? 'المالك' : 'موظف'),
        ),
        _FoundationTile(
          icon: Icons.timer_outlined,
          title: 'الوضع دون اتصال',
          value: offline == null
              ? 'غير متاح'
              : (offline.expired
                  ? 'انتهت الجلسة — يلزم الاتصال'
                  : 'متبقي ${_formatDuration(offline.remaining)}'),
        ),
        _FoundationTile(
          icon: Icons.sync,
          title: 'المزامنة',
          value: _controller.syncSummary ?? 'متوقفة',
        ),
        const _FoundationTile(
          icon: Icons.storage_outlined,
          title: 'قاعدة البيانات المحلية',
          value: 'جاهزة',
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 12,
          runSpacing: 8,
          children: [
            ElevatedButton.icon(
              onPressed: _controller.busy || !_controller.canSync
                  ? null
                  : () => _controller.runSync(
                        tables: _controller.effectiveSyncTables,
                      ),
              icon: const Icon(Icons.sync),
              label: const Text('مزامنة الآن'),
            ),
            OutlinedButton.icon(
              onPressed: _controller.busy || !_controller.canSync
                  ? null
                  : _confirmFullResync,
              icon: const Icon(Icons.restart_alt),
              label: const Text('إعادة مزامنة كاملة'),
            ),
            OutlinedButton.icon(
              onPressed: _controller.busy ? null : _confirmRetryRejected,
              icon: const Icon(Icons.replay),
              label: const Text('إعادة محاولة المرفوض'),
            ),
            if (session?.isOwner == true &&
                _controller.localDatabase != null)
              OutlinedButton.icon(
                onPressed: () {
                  Navigator.of(context).push(
                    MaterialPageRoute<void>(
                      builder: (_) => SyncDiagnosticsPage(
                        db: _controller.localDatabase!,
                        syncEngine: _controller.sync,
                        remoteRpc: _controller.remoteRpc,
                        onSyncNow: () => _controller.runSync(
                          tables: _controller.effectiveSyncTables,
                        ),
                      ),
                    ),
                  );
                },
                icon: const Icon(Icons.troubleshoot),
                label: const Text('تشخيص المزامنة'),
              ),
            OutlinedButton(
              onPressed: _controller.busy ? null : _controller.signOut,
              child: const Text('تسجيل الخروج'),
            ),
          ],
        ),
        if (_controller.syncProgress != null) ...[
          const SizedBox(height: 12),
          TweenAnimationBuilder<double>(
            tween: Tween<double>(
              begin: 0,
              end: _controller.syncProgress!.fraction,
            ),
            duration: const Duration(milliseconds: 250),
            builder: (context, value, _) =>
                LinearProgressIndicator(value: value),
          ),
          const SizedBox(height: 4),
          Text(
            _controller.syncProgress!.label,
            style: theme.textTheme.bodySmall,
          ),
        ],
        if (_controller.error != null) ...[
          const SizedBox(height: 8),
          Text(
            _controller.error!,
            style: TextStyle(color: theme.colorScheme.error),
          ),
        ],
        if (session != null && session.isOwner && _controller.canBackup) ...[
          const SizedBox(height: 20),
          _InfoCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text('النسخ الاحتياطي والاستعادة',
                    style: theme.textTheme.titleMedium),
                const SizedBox(height: 8),
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        'وجهة الحفظ: ${_controller.backupDirectory?.path ?? 'المجلد الافتراضي'}',
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: _controller.busy ? null : _pickBackupDirectory,
                      icon: const Icon(Icons.folder_open_outlined),
                      label: const Text('تغيير الوجهة'),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _backupPassphrase,
                  obscureText: true,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'عبارة استرداد النسخة الاحتياطية',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  children: [
                    ElevatedButton.icon(
                      onPressed: _controller.busy
                          ? null
                          : () => _controller
                              .createBackup(_backupPassphrase.text),
                      icon: const Icon(Icons.backup_outlined),
                      label: const Text('نسخة احتياطية'),
                    ),
                    OutlinedButton.icon(
                      onPressed: _controller.busy
                          ? null
                          : () => _controller
                              .restoreLatestBackup(_backupPassphrase.text),
                      icon: const Icon(Icons.restore),
                      label: const Text('استعادة أحدث نسخة'),
                    ),
                  ],
                ),
                if (_controller.backupSummary != null) ...[
                  const SizedBox(height: 8),
                  Text(_controller.backupSummary!),
                ],
              ],
            ),
          ),
        ],
        if (_controller.localDatabase != null) ...[
          const SizedBox(height: 20),
          NotificationsPanel(
            db: _controller.localDatabase!,
            branchId: branch?.id ?? session?.branchId ?? 'B1',
            ownerView: session?.isOwner ?? false,
            databaseFile: _controller.localDatabaseFile,
          ),
        ],
      ],
    );
  }

  static IconData _iconFor(AppSection section) => switch (section) {
        AppSection.dashboard => Icons.dashboard_outlined,
        AppSection.sales => Icons.point_of_sale_outlined,
        AppSection.products => Icons.inventory_2_outlined,
        AppSection.inventory => Icons.warehouse_outlined,
        AppSection.purchases => Icons.shopping_cart_outlined,
        AppSection.customers => Icons.people_outline,
        AppSection.finance => Icons.account_balance_wallet_outlined,
        AppSection.reports => Icons.bar_chart,
        AppSection.employees => Icons.badge_outlined,
        AppSection.settings => Icons.settings_outlined,
      };

  static String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    return '$hours س $minutes د';
  }
}

class _BranchSelector extends StatelessWidget {
  const _BranchSelector({required this.controller});

  final FoundationController controller;

  @override
  Widget build(BuildContext context) {
    final branchContext = controller.branchContext;
    if (branchContext == null || branchContext.branches.isEmpty) {
      return const SizedBox.shrink();
    }
    final selected = branchContext.selected;
    return DropdownButton<String>(
      value: selected?.id,
      underline: const SizedBox.shrink(),
      items: [
        for (final branch in branchContext.branches)
          DropdownMenuItem(
            value: branch.id,
            child: Text('${branch.code} - ${branch.name}'),
          ),
      ],
      onChanged: branchContext.canSwitchBranch
          ? (value) {
              if (value != null) controller.selectBranch(value);
            }
          : null,
    );
  }
}

class _PlaceholderSection extends StatelessWidget {
  const _PlaceholderSection({required this.route});

  final AppRouteDefinition route;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.construction_outlined,
              size: 48, color: MkdTheme.seed),
          const SizedBox(height: 12),
          Text(route.titleAr, style: Theme.of(context).textTheme.headlineSmall),
          const SizedBox(height: 4),
          const Text('قيد الإنشاء'),
        ],
      ),
    );
  }
}

class _ClockWarning extends StatelessWidget {
  const _ClockWarning();

  @override
  Widget build(BuildContext context) {
    return _InfoCard(
      child: Text(
        'تحذير: ساعة الجهاز متأخرة عن آخر وقت معروف. يتم استخدام الوقت المحمي، ولن يتم تعديل التواريخ المطبوعة.',
        style: const TextStyle(color: MkdTheme.warning),
      ),
    );
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _FoundationTile extends StatelessWidget {
  const _FoundationTile({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: ListTile(
          leading: Icon(icon, color: MkdTheme.seed),
          title: Text(title),
          trailing: Text(value, style: theme.textTheme.labelLarge),
        ),
      ),
    );
  }
}
