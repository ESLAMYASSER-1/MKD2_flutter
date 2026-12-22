import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/presentation/installments_page.dart';

void main() {
  late Phase1Database db;

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
  });

  tearDown(() => db.close());

  Future<void> pumpPage(WidgetTester tester) async {
    await tester.binding.setSurfaceSize(const Size(800, 600));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: InstallmentsPage(db: db, branchId: 'B1', employeeId: 'U1'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('empty database: dialog opens and shows a validation error', (
    tester,
  ) async {
    await pumpPage(tester);
    await tester.tap(find.text('خطة أقساط'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('إنشاء'));
    await tester.pumpAndSettle();
    expect(find.text('اختر العميل والفاتورة.'), findsOneWidget);
  });

  testWidgets('switching customers after selecting an invoice', (tester) async {
    for (final customer in [('C1', 'عميل أول'), ('C2', 'عميل ثان')]) {
      await db
          .into(db.localCustomers)
          .insert(
            LocalCustomersCompanion.insert(
              id: customer.$1,
              name: Value(customer.$2),
            ),
          );
      for (var i = 0; i < 2; i++) {
        await db
            .into(db.localSalesInvoices)
            .insert(
              LocalSalesInvoicesCompanion.insert(
                id: 'INV-${customer.$1}-$i',
                clientTxUuid: 'TX-${customer.$1}-$i',
                invoiceNumber: 'INV-${customer.$1}-$i',
                branchId: 'B1',
                customerId: Value(customer.$1),
                totalPiasters: 10000,
                paidPiasters: 0,
                remainingPiasters: const Value(10000),
                clientCreatedAt: DateTime.utc(2026, 1, 1),
              ),
            );
      }
    }
    await pumpPage(tester);
    await tester.tap(find.text('خطة أقساط'));
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plan-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل أول').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plan-invoice')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('INV-C1-1 • 100.00 ج.م').last);
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('plan-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل ثان').last);
    await tester.pumpAndSettle();

    await tester.tap(find.text('إنشاء'));
    await tester.pumpAndSettle();

    final rows = await db.select(db.localInstallmentSchedules).get();
    expect(rows, hasLength(3));
    expect(rows.every((r) => r.customerId == 'C2'), isTrue);
  });
}
