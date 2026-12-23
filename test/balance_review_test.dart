import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/balance_review/application/balance_review_service.dart';
import 'package:shop_manager/features/balance_review/presentation/balance_review_page.dart';

void main() {
  late Phase1Database db;

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل متسق'),
            balancePiasters: const Value(20000),
          ),
        );
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C2',
            name: const Value('عميل له رصيد دائن'),
            balancePiasters: const Value(-38000),
          ),
        );
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C3',
            name: const Value('عميل برصيد غير مفسر'),
            balancePiasters: const Value(1000),
          ),
        );

    // C1: one invoice with 30000 open, one payment 30000 of which 20000 is
    // allocated -> 10000 unallocated credit. Stored 20000 = 30000 - 10000.
    await db.into(db.localSalesInvoices).insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV-1',
            clientTxUuid: 'TX-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            customerId: const Value('C1'),
            totalPiasters: 100000,
            paidPiasters: 50000,
            clientCreatedAt: DateTime.utc(2026, 12, 1),
          ),
        );
    await db.into(db.localSalesPayments).insert(
          LocalSalesPaymentsCompanion.insert(
            id: 'PAY-1',
            customerId: const Value('C1'),
            amountPiasters: const Value(30000),
          ),
        );
    await db.into(db.localPaymentAllocations).insert(
          LocalPaymentAllocationsCompanion.insert(
            id: 'ALLOC-1',
            paymentId: 'PAY-1',
            invoiceId: const Value('INV-1'),
            amountPiasters: const Value(20000),
          ),
        );

    // C2: paid 38000 with no allocation -> the stored -38000 is the credit.
    await db.into(db.localSalesPayments).insert(
          LocalSalesPaymentsCompanion.insert(
            id: 'PAY-2',
            customerId: const Value('C2'),
            amountPiasters: const Value(38000),
          ),
        );

    // C3: no documents at all -> the stored 1000 is unexplained.
  });

  tearDown(() => db.close());

  test('explains each stored balance from documents and payments', () async {
    final rows = await BalanceReviewService(db).customers();
    final byId = {for (final row in rows) row.id: row};

    final c1 = byId['C1']!;
    expect(c1.openDocumentsPiasters, 30000);
    expect(c1.unallocatedPaymentsPiasters, 10000);
    expect(c1.expectedBalancePiasters, 20000);
    expect(c1.differencePiasters, 0);
    expect(c1.matches, isTrue);

    final c2 = byId['C2']!;
    expect(c2.openDocumentsPiasters, 0);
    expect(c2.unallocatedPaymentsPiasters, 38000);
    expect(c2.expectedBalancePiasters, -38000);
    expect(c2.matches, isTrue);

    final c3 = byId['C3']!;
    expect(c3.expectedBalancePiasters, 0);
    expect(c3.differencePiasters, 1000);
    expect(c3.matches, isFalse);

    // Differences are listed first.
    expect(rows.first.id, 'C3');
  });

  test('returns ignore invoices settled by returns', () async {
    await db.into(db.localSalesInvoices).insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV-2',
            clientTxUuid: 'TX-2',
            invoiceNumber: 'INV-2',
            branchId: 'B1',
            customerId: const Value('C3'),
            totalPiasters: 5000,
            paidPiasters: 5000,
            clientCreatedAt: DateTime.utc(2026, 12, 2),
          ),
        );
    await db.into(db.localSalesReturns).insert(
          LocalSalesReturnsCompanion.insert(
            id: 'RET-1',
            originalInvoiceId: const Value('INV-2'),
            status: const Value('posted'),
            debtReducedPiasters: const Value(2000),
          ),
        );

    final rows = await BalanceReviewService(db).customers();
    final c3 = rows.firstWhere((row) => row.id == 'C3');
    // total - paid - returned is negative -> clamped to zero open.
    expect(c3.openDocumentsPiasters, 0);
    expect(c3.openDocumentCount, 0);
  });

  testWidgets('settling a difference posts an opening balance and clears it',
      (tester) async {
    await db.delete(db.localCustomers).go();
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C9',
            name: const Value('عميل بفرق'),
            balancePiasters: const Value(1000),
          ),
        );

    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: BalanceReviewPage(
            db: db,
            branchId: 'B1',
            employeeId: 'U1',
            isOwner: true,
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('فرق 10.00 ج.م'), findsOneWidget);
    await tester.tap(find.text('تسوية').first);
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ElevatedButton, 'تسوية'));
    await tester.pumpAndSettle();

    final customer = await (db.select(db.localCustomers)
          ..where((t) => t.id.equals('C9')))
        .getSingle();
    expect(customer.balancePiasters, 0);
    expect(await db.select(db.localOpeningBalances).get(), hasLength(1));
    expect(find.text('فرق 10.00 ج.م'), findsNothing);
  });
}
