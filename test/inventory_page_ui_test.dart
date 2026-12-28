import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/core/theme/mkd_theme.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/inventory/presentation/inventory_page.dart';

Future<Phase1Database> _seededDb() async {
  final db = Phase1Database(NativeDatabase.memory());
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P1',
          code: 'A-1',
          name: 'منتج 1',
          sellingPricePiasters: 10000,
          minStockThousandths: const Value(9000),
        ),
      );
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P2',
          code: 'B-2',
          name: 'منتج 2',
          sellingPricePiasters: 5000,
        ),
      );
  await db
      .into(db.localBranchStock)
      .insert(
        LocalBranchStockCompanion.insert(
          branchId: 'B1',
          productId: 'P1',
          serverQuantityThousandths: const Value(8000),
          serverReservedQtyThousandths: const Value(0),
        ),
      );
  return db;
}

Widget _app({required Phase1Database db, bool canInventoryOps = false}) {
  return MaterialApp(
    theme: MkdTheme.light(),
    builder: (context, child) => Directionality(
      textDirection: TextDirection.rtl,
      child: child ?? const SizedBox.shrink(),
    ),
    home: Scaffold(
      body: InventoryPage(
        db: db,
        branchId: 'B1',
        employeeId: 'E1',
        isOwnerDevice: true,
        canInventoryOps: canInventoryOps,
      ),
    ),
  );
}

Finder _searchField() => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      widget.decoration?.hintText == 'بحث بالاسم أو الكود',
);

void _setWide(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('inventory page shows header stats and product rows', (
    tester,
  ) async {
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db));
    await tester.pumpAndSettle();

    expect(find.text('نظرة عامة على المخزون'), findsOneWidget);
    expect(find.text('المنتجات: 2'), findsOneWidget);
    expect(find.text('تحت الحد الأدنى: 1'), findsOneWidget);
    expect(find.text('غير متوفر: 1'), findsOneWidget);
    expect(find.text('منتج 1'), findsOneWidget);
    expect(find.text('منتج 2'), findsOneWidget);
    expect(
      find.text('عرض فقط: تسوية المخزون تتطلب صلاحية إدارة المخزون.'),
      findsOneWidget,
    );
  });

  testWidgets('search narrows results and the clear action restores them', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db));
    await tester.pumpAndSettle();

    expect(find.text('النتائج: 2'), findsOneWidget);

    await tester.enterText(_searchField(), 'منتج 2');
    await tester.pumpAndSettle();
    expect(find.text('منتج 2'), findsWidgets);
    expect(find.text('منتج 1'), findsNothing);
    expect(find.text('النتائج: 1'), findsOneWidget);

    await tester.tap(find.byTooltip('مسح البحث'));
    await tester.pumpAndSettle();
    expect(find.text('منتج 1'), findsOneWidget);
    expect(find.text('منتج 2'), findsOneWidget);
    expect(find.text('النتائج: 2'), findsOneWidget);
  });
}
