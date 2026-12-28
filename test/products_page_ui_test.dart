import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/core/theme/mkd_theme.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/remote/remote_gateway.dart';
import 'package:shop_manager/features/products/presentation/products_page.dart';

class _FakeRpc implements RemoteRpcGateway {
  final calls = <(String, Map<String, dynamic>)>[];
  Object? response;

  @override
  Future<Object?> call(String rpcName, Map<String, dynamic> params) async {
    calls.add((rpcName, params));
    return response;
  }
}

Future<Phase1Database> _seededDb() async {
  final db = Phase1Database(NativeDatabase.memory());
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P1',
          code: 'A-1',
          name: 'مفك مفك',
          sellingPricePiasters: 12500,
          contractorPricePiasters: const Value(9000),
          brand: const Value('شركة أ'),
          category: const Value('أدوات'),
          model: const Value('M1'),
          manufacturer: const Value('المصنّع التجريبي'),
          minStockThousandths: const Value(3000),
        ),
      );
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P2',
          code: 'B-2',
          name: 'طقم سباكة',
          sellingPricePiasters: 250000,
          isSet: const Value(true),
          brand: const Value('شركة ب'),
          category: const Value('سباكة'),
          minStockThousandths: const Value(1000),
        ),
      );
  await db
      .into(db.localProducts)
      .insert(
        LocalProductsCompanion.insert(
          id: 'P3',
          code: 'C-3',
          name: 'منتج قديم',
          sellingPricePiasters: 5000,
          category: const Value('أدوات'),
          isActive: const Value(false),
        ),
      );
  await db
      .into(db.localProductSetComponents)
      .insert(
        LocalProductSetComponentsCompanion.insert(
          setProductId: 'P2',
          componentProductId: 'P1',
          quantityThousandths: Value(2000),
        ),
      );
  await db
      .into(db.localProductCosts)
      .insert(
        LocalProductCostsCompanion.insert(
          productId: 'P1',
          defaultPurchasePricePiasters: Value(7000),
        ),
      );
  await db
      .into(db.localBranchStock)
      .insert(
        LocalBranchStockCompanion.insert(
          branchId: 'B1',
          productId: 'P1',
          serverQuantityThousandths: Value(2000),
        ),
      );
  await db
      .into(db.localBranchStock)
      .insert(
        LocalBranchStockCompanion.insert(
          branchId: 'B1',
          productId: 'P2',
          serverQuantityThousandths: Value(10000),
        ),
      );
  return db;
}

Widget _app({
  required Phase1Database db,
  required bool isOwner,
  RemoteRpcGateway? rpc,
}) => MaterialApp(
  theme: MkdTheme.light(),
  builder: (context, child) => Directionality(
    textDirection: TextDirection.rtl,
    child: child ?? const SizedBox.shrink(),
  ),
  home: Scaffold(
    body: ProductsPage(db: db, isOwner: isOwner, rpc: rpc, branchId: 'B1'),
  ),
);

Finder _textField(String label) => find.byWidgetPredicate(
  (widget) => widget is TextField && widget.decoration?.labelText == label,
);

void _setWide(WidgetTester tester) {
  tester.view.physicalSize = const Size(1280, 900);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.resetPhysicalSize);
  addTearDown(tester.view.resetDevicePixelRatio);
}

void main() {
  testWidgets('owner sees catalog stats, products, stock alerts and details', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);
    final rpc = _FakeRpc();

    await tester.pumpWidget(_app(db: db, isOwner: true, rpc: rpc));
    await tester.pumpAndSettle();

    expect(find.text('دليل المنتجات'), findsOneWidget);
    expect(find.text('المعروض: 3'), findsOneWidget);
    expect(find.text('أطقم: 1'), findsOneWidget);
    expect(find.text('نواقص المخزون: 2'), findsOneWidget);
    expect(find.text('غير نشط: 1'), findsOneWidget);

    expect(find.text('مفك مفك'), findsOneWidget);
    expect(find.text('طقم سباكة'), findsOneWidget);
    expect(find.text('منتج قديم'), findsOneWidget);
    expect(find.text('125.00 ج.م'), findsOneWidget);
    expect(find.text('2500.00 ج.م'), findsOneWidget);
    expect(find.text('المخزون: 2 قطعة • منخفض'), findsOneWidget);
    expect(find.text('المخزون: 10 قطعة'), findsOneWidget);
    expect(find.text('غير متوفر'), findsOneWidget);
    expect(find.text('المقاول: 90.00 ج.م'), findsOneWidget);
    expect(find.byTooltip('تعديل'), findsNWidgets(3));

    // Opening a set shows its recipe components in the details dialog.
    await tester.tap(find.text('طقم سباكة'));
    await tester.pumpAndSettle();
    expect(find.text('مكونات الطقم'), findsOneWidget);
    expect(find.text('مفك مفك'), findsWidgets);
    expect(find.text('2 قطعة'), findsOneWidget);
    expect(find.text('تعديل المنتج'), findsOneWidget);
    await tester.tap(find.text('إغلاق').last);
    await tester.pumpAndSettle();
    expect(find.text('مكونات الطقم'), findsNothing);

    // Sorting reorders the list without changing the result count.
    await tester.tap(find.byTooltip('ترتيب النتائج'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('السعر: الأعلى أولاً'));
    await tester.pumpAndSettle();
    final setTop = tester.getTopLeft(find.text('طقم سباكة')).dy;
    final screwdriverTop = tester.getTopLeft(find.text('مفك مفك')).dy;
    final oldTop = tester.getTopLeft(find.text('منتج قديم')).dy;
    expect(setTop, lessThan(screwdriverTop));
    expect(screwdriverTop, lessThan(oldTop));
  });

  testWidgets('search and category filter narrow results and can be cleared', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db, isOwner: true, rpc: _FakeRpc()));
    await tester.pumpAndSettle();

    // Searching matches brand/category/model/manufacturer as well as name/code.
    await tester.enterText(find.byType(TextField).first, 'شركة ب');
    await tester.pumpAndSettle();
    expect(find.text('طقم سباكة'), findsOneWidget);
    expect(find.text('مفك مفك'), findsNothing);
    expect(find.text('المعروض: 1'), findsOneWidget);

    await tester.enterText(find.byType(TextField).first, 'المصنّع التجريبي');
    await tester.pumpAndSettle();
    expect(find.text('مفك مفك'), findsOneWidget);
    expect(find.text('المعروض: 1'), findsOneWidget);

    await tester.tap(find.byTooltip('مسح البحث'));
    await tester.pumpAndSettle();
    expect(find.text('المعروض: 3'), findsOneWidget);

    // Category dropdown is the third filter (brand, supplier, category, model).
    await tester.tap(find.byType(DropdownButton<String>).at(2));
    await tester.pumpAndSettle();
    await tester.tap(find.text('أدوات').last);
    await tester.pumpAndSettle();
    expect(find.text('المعروض: 2'), findsOneWidget);
    expect(find.text('طقم سباكة'), findsNothing);
    expect(find.text('التصنيف: أدوات'), findsOneWidget);

    await tester.tap(find.byTooltip('إزالة الفلتر'));
    await tester.pumpAndSettle();
    expect(find.text('المعروض: 3'), findsOneWidget);
    expect(find.text('التصنيف: أدوات'), findsNothing);
  });

  testWidgets('employee gets read-only catalog without edit controls', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db, isOwner: false, rpc: _FakeRpc()));
    await tester.pumpAndSettle();

    expect(
      find.text('يمكنك البحث في المنتجات فقط. الإضافة والتعديل للمالك.'),
      findsOneWidget,
    );
    expect(find.byTooltip('تعديل'), findsNothing);
    final addButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'منتج جديد'),
    );
    expect(addButton.onPressed, isNull);

    await tester.tap(find.text('مفك مفك'));
    await tester.pumpAndSettle();
    expect(find.text('تفاصيل المنتج'), findsOneWidget);
    expect(find.text('المقاول'), findsNothing);
    expect(find.text('سعر المقاول'), findsNothing);
    expect(find.text('تعديل المنتج'), findsNothing);
  });

  testWidgets('offline owner sees the connection notice and cannot add', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db, isOwner: true));
    await tester.pumpAndSettle();

    expect(
      find.text('إضافة وتعديل المنتجات يتطلب الاتصال بالإنترنت.'),
      findsOneWidget,
    );
    final addButton = tester.widget<FilledButton>(
      find.widgetWithText(FilledButton, 'منتج جديد'),
    );
    expect(addButton.onPressed, isNull);
  });

  testWidgets('owner can create a product with validation and success', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);
    final rpc = _FakeRpc();

    await tester.pumpWidget(_app(db: db, isOwner: true, rpc: rpc));
    await tester.pumpAndSettle();

    await tester.tap(find.text('منتج جديد'));
    await tester.pumpAndSettle();
    expect(find.text('البيانات الأساسية'), findsOneWidget);
    expect(find.text('التسعير'), findsOneWidget);

    // Saving empty required fields shows the validation error inside the form.
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();
    expect(find.text('كود المنتج مطلوب.'), findsOneWidget);
    expect(rpc.calls, isEmpty);

    await tester.enterText(_textField('الكود'), 'NEW-1');
    await tester.enterText(_textField('الاسم'), 'منتج جديد للبيع');
    await tester.enterText(_textField('سعر البيع (جنيه)'), '150.50');
    await tester.tap(find.widgetWithText(FilledButton, 'حفظ'));
    await tester.pumpAndSettle();

    expect(rpc.calls, hasLength(1));
    expect(rpc.calls.single.$1, 'rpc_upsert_product');
    expect(rpc.calls.single.$2['p_code'], 'NEW-1');
    expect(find.text('منتج جديد للبيع'), findsOneWidget);
    expect(find.text('150.50 ج.م'), findsOneWidget);
    expect(find.text('المعروض: 4'), findsOneWidget);
  });

  testWidgets('edit dialog opens from details and loads purchase price', (
    tester,
  ) async {
    _setWide(tester);
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db, isOwner: true, rpc: _FakeRpc()));
    await tester.pumpAndSettle();

    await tester.tap(find.text('مفك مفك'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعديل المنتج'));
    await tester.pumpAndSettle();

    expect(find.text('تعديل منتج'), findsOneWidget);
    expect(_textField('الكود'), findsOneWidget);
    expect(
      tester.widget<TextField>(_textField('الكود')).controller!.text,
      'A-1',
    );
    expect(
      tester
          .widget<TextField>(_textField('سعر الشراء (جنيه)'))
          .controller!
          .text,
      '70',
    );
    // Existing recipe components appear when editing a Set product.
    await tester.tap(find.widgetWithText(TextButton, 'إلغاء'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('طقم سباكة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('تعديل المنتج'));
    await tester.pumpAndSettle();
    expect(find.text('مكونات الطقم'), findsWidgets);
    expect(find.text('مفك مفك'), findsWidgets);
    expect(find.byTooltip('حذف المكوّن'), findsOneWidget);
  });

  testWidgets('products page lays out without overflow on a narrow screen', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(420, 780);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    final db = await _seededDb();
    addTearDown(db.close);

    await tester.pumpWidget(_app(db: db, isOwner: false, rpc: _FakeRpc()));
    await tester.pumpAndSettle();

    expect(tester.takeException(), isNull);
    expect(find.text('دليل المنتجات'), findsOneWidget);
    expect(find.text('طقم سباكة'), findsWidgets);
    expect(find.text('المعروض: 3'), findsOneWidget);
  });
}
