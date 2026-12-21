import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/customers/application/customer_directory_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late CustomerDirectoryService service;

  setUp(() {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = CustomerDirectoryService(
      db: db,
      newId: () => 'id-${++counter}',
      nowUtc: () => DateTime.utc(2026, 12, 21, 10),
    );
  });

  tearDown(() => db.close());

  test('saving a customer writes the row and a sync_party event', () async {
    final saved = await service.save(
      const CustomerDraft(
        name: 'أحمد علي',
        phone: '0100',
        creditLimitPiasters: 50000,
      ),
    );

    expect(saved.id, 'id-1');
    expect(saved.name, 'أحمد علي');
    expect(saved.balancePiasters, 0);

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_party');
    final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
    expect(payload['party_type'], 'customer');
    expect(payload['id'], 'id-1');
    expect(payload['phone'], '0100');
    expect(payload['credit_limit_piasters'], 50000);
  });

  test('editing keeps the balance and does not reset it', () async {
    final saved = await service.save(const CustomerDraft(name: 'اسم'));
    await (db.update(db.localCustomers)
          ..where((t) => t.id.equals(saved.id)))
        .write(const LocalCustomersCompanion(balancePiasters: Value(7000)));

    final updated = await service.save(
      CustomerDraft(id: saved.id, name: 'اسم جديد', phone: '0111'),
    );

    expect(updated.id, saved.id);
    expect(updated.name, 'اسم جديد');
    expect(updated.balancePiasters, 7000);
    expect(await db.select(db.localCustomers).get(), hasLength(1));
    expect(await db.select(db.syncOutbox).get(), hasLength(2));
  });

  test('validates the name and the credit limit', () async {
    await expectLater(
      service.save(const CustomerDraft(name: '   ')),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      service.save(
        const CustomerDraft(name: 'عميل', creditLimitPiasters: -1),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localCustomers).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('a new customer can start with an opening debt', () async {
    final saved = await service.save(
      const CustomerDraft(name: 'مدين', openingBalancePiasters: 15000),
    );
    expect(saved.balancePiasters, 15000);
    final payload = jsonDecode(
      (await db.select(db.syncOutbox).getSingle()).payloadJson,
    ) as Map<String, dynamic>;
    expect(payload['opening_balance_piasters'], 15000);
  });

  test('editing never changes the recorded balance', () async {
    final saved = await service.save(
      const CustomerDraft(name: 'أ', openingBalancePiasters: 1000),
    );
    final edited = await service.save(
      CustomerDraft(
        id: saved.id,
        name: 'ب',
        openingBalancePiasters: 9999,
      ),
    );
    expect(edited.balancePiasters, 1000);
  });

  test('search matches name or phone', () async {
    await service.save(const CustomerDraft(name: 'أحمد', phone: '0100'));
    await service.save(const CustomerDraft(name: 'محمد', phone: '0200'));

    expect((await service.search('أحم')).map((c) => c.name), ['أحمد']);
    expect((await service.search('0200')).map((c) => c.name), ['محمد']);
    expect(await service.search(''), hasLength(2));
  });

  test('outstanding is derived from the open invoices', () async {
    final saved = await service.save(const CustomerDraft(name: 'عميل'));
    for (final (id, remaining, status) in [
      ('INV-1', 3000, 'posted'),
      ('INV-2', 2000, 'posted'),
      ('INV-3', 900, 'reversed'),
    ]) {
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: id,
              clientTxUuid: 'TX-$id',
              invoiceNumber: id,
              branchId: 'B1',
              customerId: Value(saved.id),
              totalPiasters: remaining,
              paidPiasters: 0,
              remainingPiasters: Value(remaining),
              status: Value(status),
              clientCreatedAt: DateTime.utc(2026, 12, 20),
            ),
          );
    }

    expect(await service.outstandingFor(saved.id), 5000);
    expect((await service.outstandingByCustomer())[saved.id], 5000);
  });

  test('history returns the customer invoices and payments', () async {
    final saved = await service.save(const CustomerDraft(name: 'عميل'));
    await db.into(db.localSalesInvoices).insert(
          LocalSalesInvoicesCompanion.insert(
            id: 'INV-1',
            clientTxUuid: 'TX-1',
            invoiceNumber: 'INV-1',
            branchId: 'B1',
            customerId: Value(saved.id),
            totalPiasters: 1000,
            paidPiasters: 0,
            clientCreatedAt: DateTime.utc(2026, 12, 20),
          ),
        );
    await db.into(db.localSalesPayments).insert(
          LocalSalesPaymentsCompanion.insert(
            id: 'PAY-1',
            customerId: Value(saved.id),
            amountPiasters: const Value(500),
            clientCreatedAt: Value(DateTime.utc(2026, 12, 21)),
          ),
        );

    expect((await service.invoicesFor(saved.id)).single.id, 'INV-1');
    expect((await service.paymentsFor(saved.id)).single.id, 'PAY-1');

    await db.into(db.localSalesReturns).insert(
          LocalSalesReturnsCompanion.insert(
            id: 'RET-1',
            originalInvoiceId: const Value('INV-1'),
            returnNumber: const Value('RET-1-1'),
            totalReturnPiasters: const Value(500),
            clientCreatedAt: Value(DateTime.utc(2026, 12, 21)),
          ),
        );
    expect((await service.returnsFor(saved.id)).single.id, 'RET-1');
    expect(await service.returnsFor('other'), isEmpty);
  });
}
