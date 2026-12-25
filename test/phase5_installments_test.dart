import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/application/installment_service.dart';
import 'package:shop_manager/features/sales/application/pos_credit_payment_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late InstallmentService service;
  final createdAt = DateTime.utc(2026, 1, 1, 9);

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = InstallmentService(db: db, newId: () => 'id-${++counter}');
    await db
        .into(db.localCustomers)
        .insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل'),
            balancePiasters: const Value(10000),
          ),
        );
    await db
        .into(db.localSalesInvoices)
        .insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV-1',
            clientTxUuid: 'TX-INV-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            customerId: const Value('C1'),
            totalPiasters: 10000,
            paidPiasters: 0,
            remainingPiasters: const Value(10000),
            clientCreatedAt: createdAt,
          ),
        );
  });

  tearDown(() => db.close());

  InstallmentPlanRequest plan({
    int count = 3,
    DateTime? firstDue,
    int? total,
    String invoiceId = 'INV-1',
    String customerId = 'C1',
  }) => InstallmentPlanRequest(
    invoiceId: invoiceId,
    customerId: customerId,
    branchId: 'B1',
    count: count,
    firstDueDate: firstDue ?? DateTime.utc(2026, 2, 15),
    employeeId: 'U1',
    createdAt: createdAt,
    totalPiasters: total,
  );

  test(
    'a plan splits the remaining amount with the rest on the last row',
    () async {
      final result = await service.createPlan(plan());

      expect(result.totalPiasters, 10000);
      expect(result.rows.map((r) => r.amountPiasters), [3333, 3333, 3334]);
      expect(result.rows.map((r) => r.installmentNo), [1, 2, 3]);
      expect(result.rows[0].dueDate!.toUtc(), DateTime.utc(2026, 2, 15));
      expect(result.rows[1].dueDate!.toUtc(), DateTime.utc(2026, 3, 15));
      expect(result.rows[2].dueDate!.toUtc(), DateTime.utc(2026, 4, 15));
      expect(result.rows.every((r) => r.status == 'pending'), isTrue);

      final outbox = await db.select(db.syncOutbox).getSingle();
      expect(outbox.eventType, 'sync_installments');
    },
  );

  test('a plan is validated against the invoice and its customer', () async {
    await expectLater(
      service.createPlan(plan(count: 0)),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createPlan(plan(customerId: 'C2')),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createPlan(plan(total: 20000)),
      throwsA(isA<ValidationFailure>()),
    );
    await service.createPlan(plan());
    await expectLater(
      service.createPlan(plan()),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.createPlan(plan(invoiceId: 'MISSING')),
      throwsA(isA<ValidationFailure>()),
    );
  });

  test('allocations fill the earliest installments first', () async {
    await service.createPlan(plan());
    expect(
      await service.allocateForInvoice(
        invoiceId: 'INV-1',
        amountPiasters: 5000,
      ),
      5000,
    );

    var rows = await service.forCustomer('C1');
    expect(rows.paid.single.installmentNo, 1);
    final byNo = {for (final row in rows.pending) row.installmentNo: row};
    expect(byNo[2]!.paidPiasters, 1667);
    expect(byNo[2]!.status, 'partial');
    expect(rows.pendingRemainingPiasters, 5000);

    await service.allocateForInvoice(invoiceId: 'INV-1', amountPiasters: 5000);
    rows = await service.forCustomer('C1');
    expect(rows.pending, isEmpty);
    expect(rows.paid, hasLength(3));
    expect(rows.pendingRemainingPiasters, 0);
  });

  test('a collection through the payment service updates the plan', () async {
    await service.createPlan(plan());
    await PosCreditPaymentService(db: db, newId: () => 'pay-${++counter}').pay(
      PosCreditPaymentRequest(
        paymentId: 'PAY-1',
        clientTxUuid: 'PTX-1',
        receiptNumber: 'RCPT-1',
        customerId: 'C1',
        branchId: 'B1',
        employeeId: 'U1',
        amountPiasters: 4000,
        clientCreatedAt: DateTime.utc(2026, 2, 20, 10),
      ),
    );

    final rows = await service.forCustomer('C1');
    expect(rows.paid.single.installmentNo, 1);
    final byNo = {for (final row in rows.pending) row.installmentNo: row};
    expect(byNo[2]!.paidPiasters, 667);
  });

  test('the customer summary separates overdue installments', () async {
    await service.createPlan(plan(firstDue: DateTime.utc(2025, 1, 15)));
    final summary = await service.forCustomer(
      'C1',
      now: DateTime.utc(2026, 12, 22),
    );
    expect(summary.pending, hasLength(3));
    expect(summary.overdueRemainingPiasters, 10000);
    expect(summary.paid, isEmpty);
  });
}
