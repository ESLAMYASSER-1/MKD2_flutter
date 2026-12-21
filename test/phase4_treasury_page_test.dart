import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/treasury/presentation/treasury_page.dart';

void main() {
  late Phase1Database db;

  setUp(() => db = Phase1Database(NativeDatabase.memory()));
  tearDown(() => db.close());

  testWidgets('treasury page renders and opens a shift', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: TreasuryPage(
            db: db,
            branchId: 'B1',
            employeeId: 'U1',
            isOwnerDevice: true,
            canExpense: true,
            canTransferCashbox: true,
            canPayout: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('الخزينة'), findsOneWidget);
    expect(find.text('لا توجد وردية مفتوحة'), findsOneWidget);

    await tester.tap(find.text('فتح وردية'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '150');
    await tester.tap(find.text('فتح الوردية'));
    await tester.pumpAndSettle();

    expect(find.text('وردية مفتوحة'), findsOneWidget);
    final shift = await db.select(db.localCashboxShifts).getSingle();
    expect(shift.openingCashPiasters, 15000);

    await tester.tap(find.text('المصروفات'));
    await tester.pumpAndSettle();
    expect(find.text('المصروفات التشغيلية'), findsOneWidget);

    await tester.tap(find.text('التحويلات'));
    await tester.pumpAndSettle();
    expect(find.text('تحويلات الخزينة'), findsOneWidget);

    await tester.tap(find.text('المستحقات'));
    await tester.pumpAndSettle();
    expect(find.text('مستحقات السباكين والسائقين'), findsOneWidget);

    await tester.tap(find.text('المالك'));
    await tester.pumpAndSettle();
    expect(find.text('مسحوبات المالك'), findsOneWidget);
  });
}
