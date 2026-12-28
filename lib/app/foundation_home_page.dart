import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../core/theme/mkd_theme.dart';
import '../core/widgets/app_surface_card.dart';
import '../core/widgets/clock_warning_banner.dart';
import '../features/authentication/domain/app_session.dart';
import '../features/authentication/domain/offline_session_policy.dart';
import '../features/authentication/domain/permission_set.dart';
import '../features/authentication/presentation/foundation_controller.dart';
import '../features/authentication/presentation/lock_screen.dart';
import '../features/dashboard/presentation/dashboard_view.dart';
import '../features/employees/presentation/employees_page.dart';
import '../features/inventory/presentation/inventory_page.dart';
import '../features/parties/presentation/parties_page.dart';
import '../features/products/presentation/products_page.dart';
import '../features/purchases/presentation/purchases_page.dart';
import '../features/reports/presentation/reports_page.dart';
import '../features/sales/application/pos_cart_controller.dart';
import '../features/sales/presentation/pos_page.dart';
import '../features/settings/presentation/settings_page.dart';
import '../features/treasury/presentation/treasury_page.dart';
import 'routing/app_routes.dart';

/// Application shell: sign-in, branch/permission context, navigation guards,
/// idle lock and screen routing.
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
  final _passwordFocus = FocusNode();
  // Kept by the shell so the POS cart survives section switches.
  final _posCart = PosCartController();
  Timer? _idleTimer;
  Timer? _autoSyncTimer;
  AppSection _section = AppSection.dashboard;
  bool _obscurePassword = true;
  String? _localAuthError;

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
    _passwordFocus.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  Future<void> _submitSignIn() async {
    if (_controller.busy) return;
    final email = _email.text.trim();
    final password = _password.text;
    if (email.isEmpty || password.isEmpty) {
      setState(
        () => _localAuthError = 'يرجى إدخال البريد الإلكتروني وكلمة المرور.',
      );
      return;
    }
    if (_localAuthError != null) {
      setState(() => _localAuthError = null);
    }
    await _controller.signIn(email: email, password: password);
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
            appBar: _buildAppBar(context, session),
            body: session == null
                ? _buildSignedOutBody(context)
                : _buildWorkspace(context, session),
          ),
        );
      },
    );
  }

  // ---------------------------------------------------------------------------
  // App bar
  // ---------------------------------------------------------------------------
  PreferredSizeWidget _buildAppBar(BuildContext context, AppSession? session) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return AppBar(
      titleSpacing: 16,
      title: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 34,
            height: 34,
            decoration: BoxDecoration(
              color: Colors.white.withValues(alpha: 0.15),
              borderRadius: BorderRadius.circular(10),
            ),
            child: const Icon(
              Icons.storefront_rounded,
              size: 20,
              color: Colors.white,
            ),
          ),
          const SizedBox(width: 10),
          Flexible(
            child: Text(
              'مدير المتجر',
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: theme.textTheme.titleMedium?.copyWith(
                color: scheme.onPrimary,
                fontWeight: FontWeight.w800,
              ),
            ),
          ),
        ],
      ),
      actions: [
        if (session != null) ...[
          _BranchSelector(controller: _controller),
          const SizedBox(width: 8),
        ],
        Padding(
          padding: const EdgeInsetsDirectional.only(start: 4, end: 16),
          child: Center(
            child: _ConnectionPill(isOnline: session?.isOnline ?? false),
          ),
        ),
      ],
    );
  }

  // ---------------------------------------------------------------------------
  // Signed out
  // ---------------------------------------------------------------------------
  Widget _buildSignedOutBody(BuildContext context) {
    final offline = _controller.offline;
    return LayoutBuilder(
      builder: (context, constraints) {
        final wide = constraints.maxWidth >= 920;
        final compact = constraints.maxWidth < 620;
        final padding = compact ? 16.0 : 28.0;
        final brand = _AuthBrandPanel(compact: compact);
        final formColumn = Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _buildLoginCard(context, offline),
            const SizedBox(height: 18),
            const _SignedOutStatusCard(),
          ],
        );
        return SingleChildScrollView(
          padding: EdgeInsets.symmetric(horizontal: padding, vertical: padding),
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1120),
              child: wide
                  ? Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Expanded(flex: 5, child: brand),
                        const SizedBox(width: 24),
                        Expanded(flex: 4, child: formColumn),
                      ],
                    )
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [brand, const SizedBox(height: 18), formColumn],
                    ),
            ),
          ),
        );
      },
    );
  }

  Widget _buildLoginCard(
    BuildContext context,
    OfflineSessionDecision? offline,
  ) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final busy = _controller.busy;
    final error =
        _localAuthError ?? _controller.startupError ?? _controller.error;

    return AppSurfaceCard(
      padding: const EdgeInsets.all(22),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(
                  color: scheme.primary.withValues(alpha: 0.11),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Icon(Icons.login_rounded, color: scheme.primary),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'تسجيل الدخول',
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'أدخل بيانات حسابك للوصول إلى مساحة العمل',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: scheme.onSurfaceVariant,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
          if (offline?.clockRollbackWarning == true) ...[
            const SizedBox(height: 16),
            const ClockWarningBanner(),
          ],
          const SizedBox(height: 18),
          if (!_controller.isConfigured)
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: MkdTheme.warning.withValues(alpha: 0.08),
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color: MkdTheme.warning.withValues(alpha: 0.30),
                ),
              ),
              child: const Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.link_off_rounded, color: MkdTheme.warning),
                  SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      'لم يتم ضبط اتصال الخادم بعد (SUPABASE_URL / SUPABASE_ANON_KEY).',
                      style: TextStyle(color: MkdTheme.warning, height: 1.4),
                    ),
                  ),
                ],
              ),
            )
          else ...[
            TextField(
              controller: _email,
              enabled: !busy,
              textDirection: TextDirection.ltr,
              keyboardType: TextInputType.emailAddress,
              textInputAction: TextInputAction.next,
              autofillHints: const [AutofillHints.email],
              onChanged: (_) {
                if (_localAuthError != null) {
                  setState(() => _localAuthError = null);
                }
              },
              onSubmitted: (_) => _passwordFocus.requestFocus(),
              decoration: InputDecoration(
                labelText: 'البريد الإلكتروني',
                prefixIcon: const Icon(Icons.mail_outline_rounded),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _password,
              focusNode: _passwordFocus,
              enabled: !busy,
              obscureText: _obscurePassword,
              textDirection: TextDirection.ltr,
              textInputAction: TextInputAction.done,
              autofillHints: const [AutofillHints.password],
              onChanged: (_) {
                if (_localAuthError != null) {
                  setState(() => _localAuthError = null);
                }
              },
              onSubmitted: (_) => unawaited(_submitSignIn()),
              decoration: InputDecoration(
                labelText: 'كلمة المرور',
                prefixIcon: const Icon(Icons.lock_outline_rounded),
                suffixIcon: IconButton(
                  tooltip: _obscurePassword
                      ? 'إظهار كلمة المرور'
                      : 'إخفاء كلمة المرور',
                  onPressed: () =>
                      setState(() => _obscurePassword = !_obscurePassword),
                  icon: Icon(
                    _obscurePassword
                        ? Icons.visibility_outlined
                        : Icons.visibility_off_outlined,
                  ),
                ),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(12),
                ),
              ),
            ),
            if (error != null) ...[
              const SizedBox(height: 12),
              Container(
                padding: const EdgeInsets.all(12),
                decoration: BoxDecoration(
                  color: MkdTheme.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: MkdTheme.danger.withValues(alpha: 0.30),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: MkdTheme.danger,
                      size: 20,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        error,
                        style: const TextStyle(
                          color: MkdTheme.danger,
                          height: 1.4,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],
            const SizedBox(height: 16),
            SizedBox(
              height: 48,
              child: FilledButton.icon(
                onPressed: busy ? null : () => unawaited(_submitSignIn()),
                style: FilledButton.styleFrom(
                  shape: RoundedRectangleBorder(
                    borderRadius: BorderRadius.circular(12),
                  ),
                ),
                icon: busy
                    ? SizedBox(
                        width: 18,
                        height: 18,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: scheme.primary,
                        ),
                      )
                    : const Icon(Icons.login_rounded),
                label: Text(
                  busy ? 'جارٍ تسجيل الدخول...' : 'تسجيل الدخول',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
              ),
            ),
            const SizedBox(height: 14),
            Row(
              children: [
                Icon(
                  Icons.verified_user_outlined,
                  size: 16,
                  color: scheme.onSurfaceVariant,
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: Text(
                    'بياناتك محفوظة محليًا ومشفرة على هذا الجهاز.',
                    style: theme.textTheme.labelSmall?.copyWith(
                      color: scheme.onSurfaceVariant,
                    ),
                  ),
                ),
              ],
            ),
          ],
        ],
      ),
    );
  }

  // ---------------------------------------------------------------------------
  // Signed in
  // ---------------------------------------------------------------------------
  Widget _buildWorkspace(BuildContext context, AppSession session) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final allowedRoutes = defaultAppRoutes
        .where((route) => route.isAllowed(session.permissions))
        .toList();
    final effective = allowedRoutes.any((route) => route.section == _section)
        ? _section
        : allowedRoutes.first.section;
    final selected = allowedRoutes.firstWhere(
      (route) => route.section == effective,
    );
    final guard = evaluateRouteAccess(
      route: selected,
      session: _controller.session,
      lock: _controller.lockDecision,
    );

    return Row(
      children: [
        Container(
          decoration: BoxDecoration(
            color: scheme.surface,
            border: BorderDirectional(
              end: BorderSide(
                color: scheme.outlineVariant.withValues(alpha: 0.75),
              ),
            ),
          ),
          child: NavigationRail(
            selectedIndex: allowedRoutes.indexOf(selected),
            labelType: NavigationRailLabelType.all,
            backgroundColor: Colors.transparent,
            indicatorColor: scheme.primaryContainer,
            selectedIconTheme: IconThemeData(color: scheme.primary, size: 24),
            unselectedIconTheme: IconThemeData(
              color: scheme.onSurfaceVariant,
              size: 22,
            ),
            selectedLabelTextStyle: theme.textTheme.labelSmall?.copyWith(
              color: scheme.primary,
              fontWeight: FontWeight.w700,
            ),
            unselectedLabelTextStyle: theme.textTheme.labelSmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
            onDestinationSelected: (index) =>
                setState(() => _section = allowedRoutes[index].section),
            destinations: [
              for (final route in allowedRoutes)
                NavigationRailDestination(
                  icon: Icon(_iconFor(route.section)),
                  label: Text(route.titleAr),
                ),
            ],
          ),
        ),
        Expanded(
          child: !guard.allowed
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 420),
                      child: AppSurfaceCard(
                        child: Row(
                          children: [
                            Icon(
                              Icons.lock_outline_rounded,
                              color: scheme.error,
                            ),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Text(
                                guard.reasonAr ?? 'غير مسموح',
                                style: theme.textTheme.bodyMedium,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                )
              : effective == AppSection.dashboard
              ? DashboardView(
                  controller: _controller,
                  session: session,
                  allowedRoutes: allowedRoutes,
                  onNavigate: (section) => setState(() => _section = section),
                )
              : _buildSectionPage(context, effective, session, selected),
        ),
      ],
    );
  }

  Widget _buildSectionPage(
    BuildContext context,
    AppSection effective,
    AppSession session,
    AppRouteDefinition selected,
  ) {
    final db = _controller.localDatabase;
    final branchId =
        _controller.branchContext?.selected?.id ?? session.branchId ?? 'B1';
    if (db == null) return _PlaceholderSection(route: selected);

    return switch (effective) {
      AppSection.sales => PosPage(
        db: db,
        branchId: branchId,
        employeeId: session.userId,
        isOwnerDevice: session.isOwner,
        cart: _posCart,
        printPreferences: _controller.printPreferences,
        canCancelInvoice: session.permissions.can(
          PermissionFlag.canCancelInvoice,
        ),
      ),
      AppSection.products => ProductsPage(
        db: db,
        isOwner: session.isOwner,
        rpc: _controller.remoteRpc,
        branchId: branchId,
      ),
      AppSection.customers => PartiesPage(
        db: db,
        branchId: branchId,
        employeeId: session.userId,
        isOwnerDevice: session.isOwner,
        canCancelInvoice: session.permissions.can(
          PermissionFlag.canCancelInvoice,
        ),
        canPurchase: session.permissions.can(PermissionFlag.canPurchase),
        printPreferences: _controller.printPreferences,
      ),
      AppSection.inventory => InventoryPage(
        db: db,
        branchId: branchId,
        employeeId: session.userId,
        isOwnerDevice: session.isOwner,
        canInventoryOps: session.permissions.can(
          PermissionFlag.canInventoryOps,
        ),
      ),
      AppSection.purchases => PurchasesPage(
        db: db,
        branchId: branchId,
        employeeId: session.userId,
        isOwnerDevice: session.isOwner,
        canPurchase: session.permissions.can(PermissionFlag.canPurchase),
        printPreferences: _controller.printPreferences,
      ),
      AppSection.finance => TreasuryPage(
        db: db,
        branchId: branchId,
        employeeId: session.userId,
        isOwnerDevice: session.isOwner,
        canExpense: session.permissions.can(PermissionFlag.canExpense),
        canTransferCashbox: session.permissions.can(
          PermissionFlag.canTransferCashbox,
        ),
        canPayout: session.permissions.can(PermissionFlag.canPayout),
        printPreferences: _controller.printPreferences,
      ),
      AppSection.reports => ReportsPage(db: db, branchId: branchId),
      AppSection.employees => EmployeesPage(
        db: db,
        currentUserId: session.userId,
        isOwnerDevice: session.isOwner,
      ),
      AppSection.settings => SettingsPage(
        db: db,
        branchId: branchId,
        employeeId: session.userId,
        isOwner: session.isOwner,
        printPreferences: _controller.printPreferences,
        onFactoryReset: _controller.factoryReset,
      ),
      AppSection.dashboard => const SizedBox.shrink(),
    };
  }

  static IconData _iconFor(AppSection section) => switch (section) {
    AppSection.dashboard => Icons.space_dashboard_outlined,
    AppSection.sales => Icons.point_of_sale_outlined,
    AppSection.products => Icons.inventory_2_outlined,
    AppSection.inventory => Icons.warehouse_outlined,
    AppSection.purchases => Icons.shopping_cart_outlined,
    AppSection.customers => Icons.people_outline,
    AppSection.finance => Icons.account_balance_wallet_outlined,
    AppSection.reports => Icons.bar_chart_rounded,
    AppSection.employees => Icons.badge_outlined,
    AppSection.settings => Icons.settings_outlined,
  };
}

class _ConnectionPill extends StatelessWidget {
  const _ConnectionPill({required this.isOnline});

  final bool isOnline;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 8,
            height: 8,
            decoration: BoxDecoration(
              color: isOnline
                  ? const Color(0xFF86EFAC)
                  : const Color(0xFFFDE68A),
              shape: BoxShape.circle,
            ),
          ),
          const SizedBox(width: 6),
          Text(
            isOnline ? 'متصل' : 'غير متصل',
            style: theme.textTheme.labelMedium?.copyWith(
              color: Colors.white,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

class _AuthBrandPanel extends StatelessWidget {
  const _AuthBrandPanel({required this.compact});

  final bool compact;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const features = [
      (Icons.point_of_sale_rounded, 'بيع سريع وإصدار فواتير حتى دون اتصال'),
      (Icons.inventory_2_outlined, 'مخزون ومشتريات وخزينة بدقة عالية'),
      (Icons.sync_rounded, 'مزامنة آمنة بين الفروع مع نسخ احتياطي مشفّر'),
    ];
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(24),
        gradient: LinearGradient(
          begin: AlignmentDirectional.topStart,
          end: AlignmentDirectional.bottomEnd,
          colors: [scheme.primary, const Color(0xFF0A5C4B)],
        ),
        boxShadow: [
          BoxShadow(
            color: scheme.primary.withValues(alpha: 0.22),
            blurRadius: 24,
            offset: const Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(24),
        child: Stack(
          children: [
            PositionedDirectional(top: -70, start: -50, child: _circle(190)),
            PositionedDirectional(bottom: -90, end: -60, child: _circle(230)),
            Padding(
              padding: EdgeInsets.all(compact ? 20 : 28),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 58,
                    height: 58,
                    decoration: BoxDecoration(
                      color: Colors.white.withValues(alpha: 0.16),
                      borderRadius: BorderRadius.circular(18),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.22),
                      ),
                    ),
                    child: const Icon(
                      Icons.storefront_rounded,
                      color: Colors.white,
                      size: 30,
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'نظام متكامل لإدارة متجرك',
                    style:
                        (compact
                                ? theme.textTheme.headlineSmall
                                : theme.textTheme.headlineMedium)
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w800,
                              height: 1.25,
                            ),
                  ),
                  const SizedBox(height: 10),
                  Text(
                    'المصادقة، الصلاحيات، الفروع، قاعدة البيانات المحلية، ومحرك المزامنة.',
                    style: theme.textTheme.bodyMedium?.copyWith(
                      color: Colors.white.withValues(alpha: 0.85),
                      height: 1.5,
                    ),
                  ),
                  SizedBox(height: compact ? 18 : 24),
                  for (final feature in features) ...[
                    Row(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Container(
                          width: 30,
                          height: 30,
                          decoration: BoxDecoration(
                            color: Colors.white.withValues(alpha: 0.14),
                            shape: BoxShape.circle,
                          ),
                          child: Icon(
                            feature.$1,
                            color: Colors.white,
                            size: 17,
                          ),
                        ),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(top: 4),
                            child: Text(
                              feature.$2,
                              style: theme.textTheme.bodyMedium?.copyWith(
                                color: Colors.white.withValues(alpha: 0.95),
                                fontWeight: FontWeight.w600,
                                height: 1.4,
                              ),
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  static Widget _circle(double size) => IgnorePointer(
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

class _SignedOutStatusCard extends StatelessWidget {
  const _SignedOutStatusCard();

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    const tiles = [
      (Icons.storefront_outlined, 'الفرع', 'غير محدد'),
      (Icons.person_outline_rounded, 'الجلسة', 'غير مسجل الدخول'),
      (Icons.timer_outlined, 'الوضع دون اتصال', 'غير متاح'),
      (Icons.sync_rounded, 'المزامنة', 'متوقفة'),
      (Icons.storage_outlined, 'قاعدة البيانات المحلية', 'جاهزة'),
    ];
    return AppSurfaceCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Row(
            children: [
              Icon(
                Icons.monitor_heart_outlined,
                size: 18,
                color: scheme.primary,
              ),
              const SizedBox(width: 8),
              Text(
                'حالة النظام',
                style: theme.textTheme.titleSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          LayoutBuilder(
            builder: (context, constraints) {
              final columns = constraints.maxWidth >= 300 ? 2 : 1;
              const spacing = 10.0;
              final itemWidth =
                  (constraints.maxWidth - spacing * (columns - 1)) / columns;
              return Wrap(
                spacing: spacing,
                runSpacing: spacing,
                children: [
                  for (final tile in tiles)
                    SizedBox(
                      width: itemWidth,
                      child: Container(
                        padding: const EdgeInsets.all(10),
                        decoration: BoxDecoration(
                          color: scheme.surfaceContainerLow,
                          borderRadius: BorderRadius.circular(12),
                          border: Border.all(
                            color: scheme.outlineVariant.withValues(
                              alpha: 0.55,
                            ),
                          ),
                        ),
                        child: Row(
                          children: [
                            Container(
                              width: 32,
                              height: 32,
                              decoration: BoxDecoration(
                                color: scheme.primary.withValues(alpha: 0.10),
                                borderRadius: BorderRadius.circular(9),
                              ),
                              child: Icon(
                                tile.$1,
                                size: 17,
                                color: scheme.primary,
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    tile.$2,
                                    maxLines: 2,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.labelSmall?.copyWith(
                                      color: scheme.onSurfaceVariant,
                                      height: 1.2,
                                    ),
                                  ),
                                  const SizedBox(height: 2),
                                  Text(
                                    tile.$3,
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: theme.textTheme.bodySmall?.copyWith(
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                ],
              );
            },
          ),
        ],
      ),
    );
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
    if (selected == null) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final compact = MediaQuery.sizeOf(context).width < 760;
    final canSwitch =
        branchContext.canSwitchBranch && branchContext.branches.length > 1;
    final label = '${selected.code} - ${selected.name}';

    return Container(
      padding: EdgeInsetsDirectional.only(start: 10, end: canSwitch ? 4 : 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.13),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: Colors.white.withValues(alpha: 0.18)),
      ),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          const Icon(Icons.storefront_outlined, size: 16, color: Colors.white),
          const SizedBox(width: 6),
          if (canSwitch)
            SizedBox(
              width: compact ? 118 : 190,
              child: DropdownButtonHideUnderline(
                child: DropdownButton<String>(
                  value: selected.id,
                  isDense: true,
                  isExpanded: true,
                  icon: const Icon(
                    Icons.expand_more_rounded,
                    color: Colors.white,
                    size: 18,
                  ),
                  dropdownColor: theme.colorScheme.surface,
                  borderRadius: BorderRadius.circular(12),
                  selectedItemBuilder: (context) => [
                    for (final branch in branchContext.branches)
                      Align(
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          '${branch.code} - ${branch.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.labelMedium?.copyWith(
                            color: Colors.white,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                  items: [
                    for (final branch in branchContext.branches)
                      DropdownMenuItem(
                        value: branch.id,
                        child: Text(
                          '${branch.code} - ${branch.name}',
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: theme.textTheme.bodyMedium?.copyWith(
                            color: theme.colorScheme.onSurface,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                  onChanged: (value) {
                    if (value != null) controller.selectBranch(value);
                  },
                ),
              ),
            )
          else
            Tooltip(
              message: 'فرع العمل الحالي',
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: compact ? 130 : 210),
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: theme.textTheme.labelMedium?.copyWith(
                      color: Colors.white,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class _PlaceholderSection extends StatelessWidget {
  const _PlaceholderSection({required this.route});

  final AppRouteDefinition route;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: AppSurfaceCard(
          padding: const EdgeInsets.symmetric(horizontal: 32, vertical: 28),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Container(
                width: 64,
                height: 64,
                decoration: BoxDecoration(
                  color: MkdTheme.seed.withValues(alpha: 0.10),
                  shape: BoxShape.circle,
                ),
                child: const Icon(
                  Icons.construction_outlined,
                  size: 32,
                  color: MkdTheme.seed,
                ),
              ),
              const SizedBox(height: 14),
              Text(
                route.titleAr,
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'قيد الإنشاء',
                style: theme.textTheme.bodyMedium?.copyWith(
                  color: theme.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
