import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/core/utils/discount_calc.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/application/pos_cart_controller.dart';
import 'package:shop_manager/features/sales/presentation/pos_page.dart';

Future<Phase1Database> _seededDb() async {
  final db = Phase1Database(NativeDatabase.memory());
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P1',
          code: 'P1',
          name: 'منتج متاح',
          sellingPricePiasters: 10000,
        ),
      );
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P2',
          code: 'P2',
          name: 'منتج نافد',
          sellingPricePiasters: 5000,
        ),
      );
  await db
      .into(db.localBranchStock)
      .insert(
        LocalBranchStockCompanion.insert(
          branchId: 'B1',
          productId: 'P1',
          serverQuantityThousandths: const Value(5000),
        ),
      );
  return db;
}

Widget _app(Phase1Database db, PosCartController cart) => MaterialApp(
  builder: (context, child) => Directionality(
    textDirection: TextDirection.rtl,
    child: child ?? const SizedBox.shrink(),
  ),
  home: Scaffold(
    body: PosPage(
      db: db,
      branchId: 'B1',
      employeeId: 'E1',
      isOwnerDevice: false,
      cart: cart,
    ),
  ),
);

Finder _discountField(String labelPrefix) => find.byWidgetPredicate(
  (widget) =>
      widget is TextField &&
      (widget.decoration?.labelText?.startsWith(labelPrefix) ?? false),
);

void main() {
  testWidgets('POS catalog shows stock and caps quantity at available stock', (
    tester,
  ) async {
    final db = await _seededDb();
    addTearDown(db.close);
    final cart = PosCartController();

    await tester.pumpWidget(_app(db, cart));
    await tester.pumpAndSettle();

    expect(find.text('منتج متاح'), findsOneWidget);
    expect(find.text('متاح: 5 قطعة'), findsOneWidget);
    expect(find.text('غير متوفر'), findsOneWidget);

    for (var i = 0; i < 5; i++) {
      await tester.tap(find.text('منتج متاح'));
      await tester.pump();
    }
    expect(find.text('السلة (1)'), findsOneWidget);

    // A sixth unit must be rejected with a clear stock message.
    await tester.tap(find.text('منتج متاح'));
    await tester.pump();
    expect(
      find.textContaining('الكمية المتاحة بالمخزون 5 قطعة فقط'),
      findsOneWidget,
    );
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();

    // The out-of-stock product cannot be added.
    expect(find.text('السلة (1)'), findsOneWidget);

    await tester.tap(find.text('السلة (1)'));
    await tester.pumpAndSettle();
    expect(find.text('سعر الصنف: 100.00 ج.م'), findsOneWidget);
    expect(find.text('الإجمالي: 500.00 ج.م'), findsOneWidget);
    expect(find.text('5'), findsOneWidget);
    expect(find.text('500.00 ج.م'), findsWidgets);
  });

  testWidgets(
    'POS allows editing quantity and switching invoice discount to percent',
    (tester) async {
      final db = await _seededDb();
      addTearDown(db.close);
      final cart = PosCartController();

      await tester.pumpWidget(_app(db, cart));
      await tester.pumpAndSettle();

      await tester.tap(find.text('منتج متاح'));
      await tester.pump();
      await tester.tap(find.text('السلة (1)'));
      await tester.pumpAndSettle();

      // Tap the quantity to open the edit dialog and set it to 2.
      await tester.tap(find.text('1'));
      await tester.pumpAndSettle();
      expect(find.text('تعديل الكمية'), findsOneWidget);
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        '2',
      );
      await tester.tap(find.text('تأكيد'));
      await tester.pumpAndSettle();
      expect(find.text('200.00 ج.م'), findsWidgets);

      // Cash discount of 10 EGP: 200 -> 190.
      await tester.enterText(_discountField('خصم الفاتورة'), '10');
      await tester.pump();
      expect(find.text('190.00 ج.م'), findsWidgets);

      // Switch the invoice discount mode to percent: 10% of 200 -> 180.
      final modeDropdowns = find.byWidgetPredicate(
        (widget) => widget is DropdownButtonFormField<DiscountMode>,
      );
      await tester.tap(modeDropdowns.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('نسبة %').last);
      await tester.pumpAndSettle();
      expect(find.text('180.00 ج.م'), findsWidgets);
      expect(find.text('-20.00 ج.م'), findsWidgets);
    },
  );

  testWidgets('POS uses side-by-side layout on wide screens', (tester) async {
    tester.view.physicalSize = const Size(1400, 900);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await _seededDb();
    addTearDown(db.close);
    final cart = PosCartController();

    await tester.pumpWidget(_app(db, cart));
    await tester.pumpAndSettle();

    expect(find.text('منتج متاح'), findsOneWidget);
    expect(find.text('السلة'), findsOneWidget);
    expect(find.text('السلة فارغة'), findsOneWidget);
    expect(find.text('المنتجات'), findsNothing);
  });
}
