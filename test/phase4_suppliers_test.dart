import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/suppliers/application/supplier_directory_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late SupplierDirectoryService service;

  setUp(() {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = SupplierDirectoryService(
      db: db,
      newId: () => 'id-${++counter}',
      nowUtc: () => DateTime.utc(2026, 12, 21, 10),
    );
  });

  tearDown(() => db.close());

  test('saving a supplier writes the row and a sync_party event', () async {
    final saved = await service.save(
      const SupplierDraft(name: 'مورد الأدوات', phone: '0100'),
    );
    expect(saved.id, 'id-1');
    expect(saved.name, 'مورد الأدوات');

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_party');
    final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
    expect(payload['party_type'], 'supplier');
    expect(payload['id'], 'id-1');
  });

  test('opening balance is recorded on create and kept on edit', () async {
    final saved = await service.save(
      const SupplierDraft(name: 'مورد', openingBalancePiasters: 2500),
    );
    expect(saved.balancePiasters, 2500);

    final edited = await service.save(
      SupplierDraft(
        id: saved.id,
        name: 'مورد معدل',
        openingBalancePiasters: 9999,
      ),
    );
    expect(edited.balancePiasters, 2500);
    expect(edited.name, 'مورد معدل');
  });

  test('validates the name', () async {
    await expectLater(
      service.save(const SupplierDraft(name: '  ')),
      throwsA(isA<ValidationFailure>()),
    );
    expect(await db.select(db.localSuppliers).get(), isEmpty);
  });

  test('search matches name or phone', () async {
    await service.save(const SupplierDraft(name: 'الأدوات', phone: '0100'));
    await service.save(const SupplierDraft(name: 'السباكة', phone: '0200'));
    expect((await service.search('الأد')).map((s) => s.name), ['الأدوات']);
    expect((await service.search('0200')).map((s) => s.name), ['السباكة']);
    expect(await service.search(''), hasLength(2));
  });

  test('payment history is returned', () async {
    final saved = await service.save(const SupplierDraft(name: 'مورد'));
    await db.into(db.localSupplierPayments).insert(
          LocalSupplierPaymentsCompanion.insert(
            id: 'PAY-1',
            supplierId: Value(saved.id),
            amountPiasters: const Value(1000),
            clientCreatedAt: Value(DateTime.utc(2026, 12, 20)),
          ),
        );
    expect((await service.paymentsFor(saved.id)).single.id, 'PAY-1');
  });
}
