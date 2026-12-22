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
    await db
        .into(db.localCustomers)
        .insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل أول'),
          ),
        );
    await db
        .into(db.localSalesInvoices)
        .insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV-1',
            clientTxUuid: 'TX-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            customerId: const Value('C1'),
            totalPiasters: 10000,
            paidPiasters: 0,
            remainingPiasters: const Value(10000),
            clientCreatedAt: DateTime.utc(2026, 1, 1),
          ),
        );
  });

  tearDown(() => db.close());

  testWidgets('creates a plan from the page dialog', (tester) async {
    await tester.binding.setSurfaceSize(const Size(1280, 800));
    addTearDown(() => tester.binding.setSurfaceSize(null));

    await tester.pumpWidget(
      MaterialApp(
        home: InstallmentsPage(db: db, branchId: 'B1', employeeId: 'U1'),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('لا توجد أقساط مستحقة.'), findsOneWidget);

    await tester.tap(find.text('خطة أقساط'));
    await tester.pumpAndSettle();
    expect(find.text('خطة أقساط'), findsWidgets);

    await tester.tap(find.byKey(const ValueKey('plan-customer')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل أول').last);
    await tester.pumpAndSettle();

    expect(find.text('INV-1 • 100.00 ج.م'), findsOneWidget);

    await tester.tap(find.text('إنشاء'));
    await tester.pumpAndSettle();

    expect(find.text('خطة أقساط'), findsOneWidget);
    expect(find.textContaining('عميل أول'), findsWidgets);
    expect(await db.select(db.localInstallmentSchedules).get(), hasLength(3));
  });
}
