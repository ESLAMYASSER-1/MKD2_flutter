import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/core/theme/mkd_theme.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/customers/application/customer_directory_service.dart';
import 'package:shop_manager/features/customers/presentation/customers_page.dart';
import 'package:shop_manager/features/suppliers/application/supplier_directory_service.dart';
import 'package:shop_manager/features/suppliers/presentation/suppliers_page.dart';

Future<Phase1Database> _seedDb() async {
  final db = Phase1Database(NativeDatabase.memory());
  final customerService = CustomerDirectoryService(db: db);
  await customerService.save(const CustomerDraft(name: 'مريم'));
  await customerService.save(const CustomerDraft(name: 'أحمد', phone: '0100'));
  final supplierService = SupplierDirectoryService(db: db);
  await supplierService.save(const SupplierDraft(name: 'مورد أ'));
  await supplierService.save(const SupplierDraft(name: 'مورد ب'));
  return db;
}

Widget _app(Widget page) {
  return MaterialApp(
    theme: MkdTheme.light(),
    builder: (context, child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: Scaffold(body: page),
  );
}

Finder _searchField(String hint) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.hintText == hint,
);

void main() {
  testWidgets('customers page shows header stats and rows', (tester) async {
    final db = await _seedDb();
    addTearDown(db.close);

    await tester.pumpWidget(
      _app(
        CustomersPage(
          db: db,
          branchId: 'B1',
          employeeId: 'E1',
          isOwnerDevice: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('دليل العملاء'), findsOneWidget);
    expect(find.text('العملاء: 2'), findsOneWidget);
    expect(find.text('مريم'), findsOneWidget);
    expect(find.text('أحمد'), findsOneWidget);
  });

  testWidgets('suppliers page shows header stats and rows', (tester) async {
    final db = await _seedDb();
    addTearDown(db.close);

    await tester.pumpWidget(
      _app(
        SuppliersPage(
          db: db,
          branchId: 'B1',
          employeeId: 'E1',
          isOwnerDevice: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('دليل الموردين'), findsOneWidget);
    expect(find.text('الموردون: 2'), findsOneWidget);
    expect(find.text('مورد أ'), findsOneWidget);
    expect(find.text('مورد ب'), findsOneWidget);
  });

  testWidgets('search narrows results and the clear action restores them', (
    tester,
  ) async {
    final db = await _seedDb();
    addTearDown(db.close);

    await tester.pumpWidget(
      _app(
        CustomersPage(
          db: db,
          branchId: 'B1',
          employeeId: 'E1',
          isOwnerDevice: true,
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.enterText(_searchField('بحث بالاسم أو الهاتف'), 'مريم');
    await tester.pumpAndSettle();
    expect(find.text('مريم'), findsWidgets);
    expect(find.text('أحمد'), findsNothing);

    await tester.tap(find.byTooltip('مسح البحث'));
    await tester.pumpAndSettle();
    expect(find.text('أحمد'), findsOneWidget);
  });
}
