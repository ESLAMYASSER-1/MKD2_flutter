import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/app/routing/app_routes.dart';
import 'package:shop_manager/core/theme/mkd_theme.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/authentication/domain/app_session.dart';
import 'package:shop_manager/features/authentication/domain/permission_set.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';
import 'package:shop_manager/features/dashboard/presentation/dashboard_view.dart';
import 'package:shop_manager/features/settings/data/backup_service.dart';

Future<Phase1Database> _seededDb() async {
  final db = Phase1Database(NativeDatabase.memory());
  final now = DateTime.now();
  await db
      .into(db.localBranchStock)
      .insert(
        LocalBranchStockCompanion.insert(
          branchId: 'B1',
          productId: 'P1',
          serverQuantityThousandths: const Value(0),
        ),
      );
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P1',
          code: 'P1',
          name: 'صنف تحت الحد',
          sellingPricePiasters: 10000,
          minStockThousandths: const Value(5000),
        ),
      );
  await db
      .into(db.localSalesInvoices)
      .insert(
        LocalSalesInvoicesCompanion.insert(
          id: 'I1',
          clientTxUuid: 'tx-I1',
          invoiceNumber: 'INV-1',
          branchId: 'B1',
          totalPiasters: 125000,
          paidPiasters: 100000,
          remainingPiasters: const Value(25000),
          clientCreatedAt: now,
        ),
      );
  return db;
}

AppSession _session({bool isOwner = false, Set<PermissionFlag>? flags}) =>
    AppSession(
      userId: 'u1',
      displayName: 'أحمد',
      branchId: 'B1',
      permissions: PermissionSet(isOwner: isOwner, granted: flags ?? const {}),
    );

List<AppRouteDefinition> _routesFor(AppSession session) => defaultAppRoutes
    .where((route) => route.isAllowed(session.permissions))
    .toList();

Widget _app({
  required FoundationController controller,
  required AppSession session,
  required ValueChanged<AppSection> onNavigate,
}) => MaterialApp(
  theme: MkdTheme.light(),
  builder: (context, child) => Directionality(
    textDirection: TextDirection.rtl,
    child: child ?? const SizedBox.shrink(),
  ),
  home: Scaffold(
    body: DashboardView(
      controller: controller,
      session: session,
      allowedRoutes: _routesFor(session),
      onNavigate: onNavigate,
    ),
  ),
);

void main() {
  testWidgets(
    'dashboard shows today KPIs, notifications and permitted shortcuts',
    (tester) async {
      final db = await _seededDb();
      addTearDown(db.close);
      final controller = FoundationController(localDatabase: db);
      final session = _session(flags: {PermissionFlag.canPurchase});
      final navigated = <AppSection>[];

      await tester.pumpWidget(
        _app(
          controller: controller,
          session: session,
          onNavigate: navigated.add,
        ),
      );
      await tester.pumpAndSettle();

      // Greeting and branch context.
      expect(find.textContaining('أحمد'), findsWidgets);
      expect(find.text('اختصارات سريعة'), findsOneWidget);

      // Today's figures from the local mirror.
      expect(find.text('مبيعات اليوم'), findsOneWidget);
      expect(find.text('1250.00 ج.م'), findsOneWidget);
      expect(find.text('1 فاتورة'), findsOneWidget);
      expect(find.text('250.00 ج.م'), findsOneWidget);

      // Notification panel loaded the low-stock alert.
      expect(find.text('التنبيهات'), findsOneWidget);
      expect(find.text('أصناف تحت الحد الأدنى'), findsOneWidget);

      // Shortcuts respect permissions: purchases are visible, owner-only reports
      // are hidden, and labels do not collide with the navigation rail titles.
      expect(find.text('أوامر الشراء'), findsOneWidget);
      expect(find.text('نقطة البيع'), findsOneWidget);
      expect(find.text('كتالوج الأصناف'), findsOneWidget);
      expect(find.text('تقارير الأداء'), findsNothing);
      expect(find.text('فريق العمل'), findsNothing);
      expect(find.text('المبيعات'), findsNothing);

      await tester.tap(find.text('نقطة البيع'));
      await tester.pump();
      expect(navigated, [AppSection.sales]);

      await tester.tap(find.text('بدء عملية بيع'));
      await tester.pump();
      expect(navigated, [AppSection.sales, AppSection.sales]);
    },
  );

  testWidgets('dashboard refresh reloads summary and notifications', (
    tester,
  ) async {
    final db = await _seededDb();
    addTearDown(db.close);
    final controller = FoundationController(localDatabase: db);
    final session = _session(isOwner: true);

    await tester.pumpWidget(
      _app(controller: controller, session: session, onNavigate: (_) {}),
    );
    await tester.pumpAndSettle();

    expect(find.text('لا توجد تنبيهات.'), findsNothing);
    expect(find.text('بانتظار الرفع: 0'), findsOneWidget);

    await db
        .into(db.syncOutbox)
        .insert(
          SyncOutboxCompanion.insert(
            id: 'O1',
            clientTxUuid: 'tx-O1',
            eventType: 'sync_sale',
            payloadJson: '{}',
            createdAt: DateTime.now(),
          ),
        );

    await tester.tap(find.byTooltip('تحديث البيانات'));
    await tester.pumpAndSettle();

    expect(find.text('بانتظار الرفع: 1'), findsOneWidget);
    expect(find.text('بانتظار المزامنة'), findsOneWidget);
  });

  testWidgets('dashboard shows backup card for an Owner on a wide screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final tempDir = Directory.systemTemp.createTempSync('mkd_dashboard_');
    addTearDown(() {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
    final db = await _seededDb();
    addTearDown(db.close);
    final controller = FoundationController(
      localDatabase: db,
      localDatabaseFile: File(p.join(tempDir.path, 'app.db')),
      backupService: BackupService(
        primaryDirectory: tempDir,
        secondLocationDirectory: tempDir,
      ),
    );
    final session = _session(isOwner: true);

    await tester.pumpWidget(
      _app(controller: controller, session: session, onNavigate: (_) {}),
    );
    await tester.pump();
    // Real file I/O (database size check) does not resolve inside the fake
    // async zone used by widget tests, so give it a real event-loop turn.
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pump();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 100)),
    );
    await tester.pumpAndSettle();

    expect(find.text('النسخ الاحتياطي والاستعادة'), findsOneWidget);
    expect(find.text('تغيير الوجهة'), findsOneWidget);
    expect(find.text('نسخة احتياطية'), findsOneWidget);
    expect(find.text('استعادة أحدث نسخة'), findsOneWidget);
    expect(find.text('التنبيهات'), findsOneWidget);
    expect(find.text('تشخيص المزامنة'), findsOneWidget);
  });
}
