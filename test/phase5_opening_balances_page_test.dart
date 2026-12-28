import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/opening_balances/presentation/opening_balances_page.dart';

void main() {
  late Phase1Database db;

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    await db
        .into(db.localProducts)
        .insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'صنف',
            sellingPricePiasters: 1000,
          ),
        );
    await db
        .into(db.localCustomers)
        .insert(
          LocalCustomersCompanion.insert(id: 'C1', name: const Value('عميل')),
        );
  });

  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, {bool isOwner = true}) async {
    await tester.binding.setSurfaceSize(const Size(1024, 700));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: OpeningBalancesPage(
          db: db,
          branchId: 'B1',
          employeeId: 'U1',
          isOwner: isOwner,
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders with an AppBar and posts a cashbox opening balance', (
    tester,
  ) async {
    await pump(tester);
    expect(find.byType(AppBar), findsOneWidget);
    expect(find.text('الأرصدة الافتتاحية'), findsOneWidget);

    // Switch the type to the cashbox form.
    await tester.tap(find.text('مخزون'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('خزينة').last);
    await tester.pumpAndSettle();

    await tester.enterText(find.byType(TextField).first, '500');
    await tester.pumpAndSettle();
    expect(find.text('معاينة القيد'), findsOneWidget);

    await tester.ensureVisible(find.text('ترحيل الرصيد الافتتاحي'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('ترحيل الرصيد الافتتاحي'));
    await tester.pumpAndSettle();

    final rows = await db.select(db.localOpeningBalances).get();
    expect(rows, hasLength(1));
    expect(rows.single.entityType, 'cashbox');
    expect(rows.single.amountPiasters, 50000);
    expect(await db.select(db.localJournalEntries).get(), hasLength(1));
  });

  testWidgets('switches through every type without an exception', (
    tester,
  ) async {
    await pump(tester);
    for (final label in ['خزينة', 'عميل', 'مورد', 'سباك', 'مخزون']) {
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text(label).last);
      await tester.pumpAndSettle();
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('a non-Owner sees the denial inside a Scaffold', (tester) async {
    await pump(tester, isOwner: false);
    expect(find.byType(AppBar), findsOneWidget);
    expect(
      find.text('شاشة الأرصدة الافتتاحية خاصة بالمالك فقط.'),
      findsOneWidget,
    );
  });
}
