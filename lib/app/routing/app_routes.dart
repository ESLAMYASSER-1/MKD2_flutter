import '../../features/authentication/domain/app_session.dart';
import '../../features/authentication/domain/permission_set.dart';
import '../../features/authentication/domain/session_lock.dart';

/// Top-level application sections.
enum AppSection {
  dashboard,
  sales,
  products,
  inventory,
  purchases,
  customers,
  finance,
  reports,
  employees,
  settings,
}

/// Route metadata + permission requirement.
class AppRouteDefinition {
  final AppSection section;
  final String titleAr;
  final bool ownerOnly;
  final PermissionFlag? requiredPermission;

  const AppRouteDefinition({
    required this.section,
    required this.titleAr,
    this.ownerOnly = false,
    this.requiredPermission,
  });

  bool isAllowed(PermissionSet permissions) {
    if (permissions.isOwner) return true;
    if (ownerOnly) return false;
    final required = requiredPermission;
    return required == null || permissions.can(required);
  }
}

const List<AppRouteDefinition> defaultAppRoutes = [
  AppRouteDefinition(section: AppSection.dashboard, titleAr: 'الرئيسية'),
  AppRouteDefinition(section: AppSection.sales, titleAr: 'المبيعات'),
  AppRouteDefinition(section: AppSection.products, titleAr: 'المنتجات'),
  AppRouteDefinition(
    section: AppSection.inventory,
    titleAr: 'المخزون',
    requiredPermission: PermissionFlag.canInventoryOps,
  ),
  AppRouteDefinition(
    section: AppSection.purchases,
    titleAr: 'المشتريات',
    requiredPermission: PermissionFlag.canPurchase,
  ),
  AppRouteDefinition(section: AppSection.customers, titleAr: 'العملاء والموردون'),
  AppRouteDefinition(section: AppSection.finance, titleAr: 'الخزينة'),
  AppRouteDefinition(
    section: AppSection.reports,
    titleAr: 'التقارير',
    ownerOnly: true,
  ),
  AppRouteDefinition(
    section: AppSection.employees,
    titleAr: 'الموظفون',
    ownerOnly: true,
  ),
  AppRouteDefinition(
    section: AppSection.settings,
    titleAr: 'الإعدادات',
    ownerOnly: true,
  ),
];

class RouteAccessDecision {
  final bool allowed;
  final AppSection? redirectTo;
  final String? reasonAr;

  const RouteAccessDecision({
    required this.allowed,
    this.redirectTo,
    this.reasonAr,
  });
}

/// Routing guard: authentication, lock and role/permission checks.
RouteAccessDecision evaluateRouteAccess({
  required AppRouteDefinition route,
  required AppSession? session,
  required SessionLockDecision? lock,
}) {
  if (session == null) {
    return const RouteAccessDecision(
      allowed: false,
      reasonAr: 'يلزم تسجيل الدخول.',
    );
  }
  if (lock?.locked == true) {
    return const RouteAccessDecision(
      allowed: false,
      reasonAr: 'الشاشة مقفلة.',
    );
  }
  if (!route.isAllowed(session.permissions)) {
    return const RouteAccessDecision(
      allowed: false,
      redirectTo: AppSection.dashboard,
      reasonAr: 'لا تملك صلاحية الوصول إلى هذا القسم.',
    );
  }
  return const RouteAccessDecision(allowed: true);
}
