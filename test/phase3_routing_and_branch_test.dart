import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/app/mkd_app.dart';
import 'package:shop_manager/app/routing/app_routes.dart';
import 'package:shop_manager/data/local/local_security_state_store.dart';
import 'package:shop_manager/domain/entities/branch.dart';
import 'package:shop_manager/domain/repositories/branch_repository.dart';
import 'package:shop_manager/features/authentication/data/auth_gateway.dart';
import 'package:shop_manager/features/authentication/data/auth_repository.dart';
import 'package:shop_manager/features/authentication/domain/app_session.dart';
import 'package:shop_manager/features/authentication/domain/idle_lock.dart';
import 'package:shop_manager/features/authentication/domain/offline_session_policy.dart';
import 'package:shop_manager/features/authentication/domain/permission_set.dart';
import 'package:shop_manager/features/authentication/domain/session_lock.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';
import 'package:shop_manager/features/branches/domain/branch_context.dart';

class _FakeAuthGateway implements AuthGateway {
  final AuthUserSnapshot user;

  _FakeAuthGateway(this.user);

  @override
  Future<AuthUserSnapshot?> currentUser() async => user;

  @override
  Future<AuthUserSnapshot> signIn({
    required String email,
    required String password,
  }) async =>
      user;

  @override
  Future<void> signOut() async {}
}

class _FakeBranchRepository implements BranchRepository {
  final List<Branch> branches;

  const _FakeBranchRepository(this.branches);

  @override
  Future<List<Branch>> listActive() async => branches;
}

const _branches = [
  Branch(id: 'b1', code: 'B1', name: 'Branch 1'),
  Branch(id: 'b2', code: 'B2', name: 'Branch 2'),
  Branch(id: 'b3', code: 'B3', name: 'Closed', isActive: false),
];

AppSession _session({
  required bool isOwner,
  Set<PermissionFlag> flags = const {},
  String? branchId = 'b1',
}) =>
    AppSession(
      userId: 'u1',
      displayName: 'User',
      branchId: branchId,
      permissions: PermissionSet(isOwner: isOwner, granted: flags),
    );

void main() {
  group('Branch context', () {
    test('Owner may switch to any active branch', () {
      final context = resolveBranchContext(
        branches: _branches,
        userBranchId: 'b1',
        isOwner: true,
        requestedBranchId: 'b2',
      );
      expect(context.canSwitchBranch, isTrue);
      expect(context.selectedBranchId, 'b2');
      expect(context.selected!.code, 'B2');
      expect(context.branches.map((b) => b.id), ['b1', 'b2']); // inactive excluded
    });

    test('Owner falls back to their branch or the first active branch', () {
      final fallback = resolveBranchContext(
        branches: _branches,
        userBranchId: 'b1',
        isOwner: true,
        requestedBranchId: 'missing',
      );
      expect(fallback.selectedBranchId, 'b1');

      final noUserBranch = resolveBranchContext(
        branches: _branches,
        userBranchId: null,
        isOwner: true,
      );
      expect(noUserBranch.selectedBranchId, 'b1');
    });

    test('Employee is pinned to their branch and cannot switch', () {
      final context = resolveBranchContext(
        branches: _branches,
        userBranchId: 'b1',
        isOwner: false,
        requestedBranchId: 'b2',
      );
      expect(context.canSwitchBranch, isFalse);
      expect(context.selectedBranchId, 'b1');
      expect(context.contains('b2'), isTrue); // readable directory
    });
  });

  group('Route guards', () {
    AppRouteDefinition route(AppSection section) =>
        defaultAppRoutes.firstWhere((r) => r.section == section);

    test('no session and locked session are denied', () {
      final noSession = evaluateRouteAccess(
        route: route(AppSection.dashboard),
        session: null,
        lock: null,
      );
      expect(noSession.allowed, isFalse);

      final lockedSession = _session(isOwner: false);
      final lockedAt = DateTime.utc(2026, 12, 21, 10);
      final locked = evaluateRouteAccess(
        route: route(AppSection.dashboard),
        session: lockedSession,
        lock: SessionLockDecision(
          locked: true,
          reason: SessionLockReason.idle,
          requiresInternet: false,
          showClockTamperWarning: false,
          messageAr: '',
          offline: evaluateOfflineSession(
            session: lockedSession,
            osNowUtc: lockedAt.add(const Duration(minutes: 11)),
          ),
          idle: evaluateIdleLock(
            lastActivityUtc: lockedAt,
            nowUtc: lockedAt.add(const Duration(minutes: 11)),
          ),
        ),
      );
      expect(locked.allowed, isFalse);
    });

    test('Owner reaches owner-only sections', () {
      for (final section in [
        AppSection.dashboard,
        AppSection.reports,
        AppSection.employees,
        AppSection.settings,
      ]) {
        expect(
          evaluateRouteAccess(
            route: route(section),
            session: _session(isOwner: true),
            lock: null,
          ).allowed,
          isTrue,
          reason: section.name,
        );
      }
    });

    test('Employee is denied owner-only and flag-gated sections', () {
      final employee = _session(isOwner: false);
      final purchases = evaluateRouteAccess(
        route: route(AppSection.purchases),
        session: employee,
        lock: null,
      );
      expect(purchases.allowed, isFalse);
      expect(purchases.redirectTo, AppSection.dashboard);

      expect(
        evaluateRouteAccess(
          route: route(AppSection.employees),
          session: employee,
          lock: null,
        ).allowed,
        isFalse,
      );
      expect(
        evaluateRouteAccess(
          route: route(AppSection.dashboard),
          session: employee,
          lock: null,
        ).allowed,
        isTrue,
      );
    });

    test('Employee with the required flag reaches the section', () {
      final purchaser = _session(
        isOwner: false,
        flags: {PermissionFlag.canPurchase},
      );
      expect(
        evaluateRouteAccess(
          route: route(AppSection.purchases),
          session: purchaser,
          lock: null,
        ).allowed,
        isTrue,
      );
    });
  });

  group('Foundation controller branch context', () {
    Future<FoundationController> controllerFor({
      required bool isOwner,
    }) async {
      final gateway = _FakeAuthGateway(
        AuthUserSnapshot(
          id: 'u1',
          email: 'u@example.test',
          displayName: 'User',
          role: isOwner ? 'owner' : 'employee',
          branchId: 'b1',
          flags: const {},
        ),
      );
      final controller = FoundationController(
        auth: AuthRepository(
          gateway: gateway,
          security: InMemorySecurityStateStore(
            SecurityStateSnapshot(
              lastOnlineVerifiedAt: DateTime.now().toUtc(),
              lastKnownUtcAt: DateTime.now().toUtc(),
            ),
          ),
        ),
        branchRepository: const _FakeBranchRepository(_branches),
      );
      await controller.initialize();
      return controller;
    }

    test('employee cannot switch; owner can', () async {
      final employee = await controllerFor(isOwner: false);
      expect(employee.branchContext!.selectedBranchId, 'b1');
      employee.selectBranch('b2');
      expect(employee.branchContext!.selectedBranchId, 'b1');

      final owner = await controllerFor(isOwner: true);
      owner.selectBranch('b2');
      expect(owner.branchContext!.selectedBranchId, 'b2');
    });

    testWidgets('employee rail hides owner-only and flag-gated sections',
        (tester) async {
      final controller = await controllerFor(isOwner: false);
      await tester.pumpWidget(MkdApp(controller: controller));
      await tester.pump();

      expect(find.text('المبيعات'), findsOneWidget);
      expect(find.text('المنتجات'), findsOneWidget);
      expect(find.text('التقارير'), findsNothing);
      expect(find.text('الموظفون'), findsNothing);
      expect(find.text('الإعدادات'), findsNothing);
      // No can_purchase / can_inventory_ops flags.
      expect(find.text('المشتريات'), findsNothing);
      expect(find.text('المخزون'), findsNothing);

      // Tear the shell down so its idle timer is cancelled.
      await tester.pumpWidget(const SizedBox());
    });
  });
}
