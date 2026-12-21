import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/opening_balances/application/opening_balance_service.dart';

void main() {
  late Phase1Database db;
  late OpeningBalanceService service;
  var counter = 0;
  var now = DateTime.utc(2026, 12, 22, 9);

  setUp(() async {
    counter = 0;
    now = DateTime.utc(2026, 12, 22, 9);
    db = Phase1Database(NativeDatabase.memory());
    service = OpeningBalanceService(
      db: db,
      newId: () => 'id-${++counter}',
      nowUtc: () => now,
    );
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 1000,
          ),
        );
    await db.into(db.localCustomers).insert(
          LocalCustomersCompanion.insert(
            id: 'C1',
            name: const Value('عميل 1'),
          ),
        );
    await db.into(db.localSuppliers).insert(
          LocalSuppliersCompanion.insert(
            id: 'S1',
            name: const Value('مورد 1'),
          ),
        );
    await db.into(db.localPlumbers).insert(
          LocalPlumbersCompanion.insert(
            id: 'PL1',
            name: const Value('سباك 1'),
          ),
        );
  });

  tearDown(() => db.close());

  test(
    'inventory opening posts 1301/3101 with a movement and an effective delta',
    () async {
      await db.into(db.localBranchStock).insert(
            LocalBranchStockCompanion.insert(
              branchId: 'B1',
              productId: 'P1',
              serverQuantityThousandths: const Value(10000),
            ),
          );

      final result = await service.post(
        InventoryOpeningBalanceRequest(
          productId: 'P1',
          quantityThousandths: 5000,
          unitCostPiasters: 1200,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      );

      expect(result.amountPiasters, 6000);
      expect(result.journal.isBalanced, isTrue);

      final row = await db.select(db.localOpeningBalances).getSingle();
      expect(row.id, result.openingBalance.id);
      expect(row.entityType, 'inventory');
      expect(row.entityId, 'P1');
      expect(row.branchId, 'B1');
      expect(row.direction, 'debit');
      expect(row.amountPiasters, 6000);
      expect(row.quantityThousandths, 5000);
      expect(row.unitCostPiasters, 1200);
      expect(row.status, 'posted');
      expect(row.createdBy, 'U1');

      final entry = await db.select(db.localJournalEntries).getSingle();
      expect(entry.referenceType, 'opening_balance');
      expect(entry.referenceId, row.id);
      final lines = await (db.select(db.localJournalLines)
            ..where((l) => l.entryId.equals(entry.id)))
          .get();
      expect(
        lines.where((l) => l.accountCode == '1301').single.debitPiasters,
        6000,
      );
      expect(
        lines.where((l) => l.accountCode == '3101').single.creditPiasters,
        6000,
      );

      final movement = await db.select(db.localStockMovements).getSingle();
      expect(movement.movementType, 'opening');
      expect(movement.referenceId, row.id);
      expect(movement.productId, 'P1');
      expect(movement.deltaQtyThousandths, 5000);

      final effective = await LocalStockDeltaLedger(db).effectiveStock(
        serverQuantityThousandths: 10000,
        serverReservedThousandths: 0,
        branchId: 'B1',
        productId: 'P1',
      );
      expect(effective.effectiveQuantityThousandths, 15000);
    },
  );

  test('inventory value rounds half up to piasters', () async {
    final result = await service.post(
      InventoryOpeningBalanceRequest(
        productId: 'P1',
        quantityThousandths: 1500,
        unitCostPiasters: 1,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    expect(result.amountPiasters, 2);
  });

  test('cashbox opening debits 1101 for cash and 1102 for electronic', () async {
    await service.post(
      CashboxOpeningBalanceRequest(
        amountPiasters: 2500,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    await service.post(
      CashboxOpeningBalanceRequest(
        amountPiasters: 1000,
        paymentMethod: 'instapay',
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );

    final rows = await db.select(db.localOpeningBalances).get();
    expect(rows, hasLength(2));
    expect(rows.every((r) => r.direction == 'debit'), isTrue);
    expect(rows.map((r) => r.amountPiasters), containsAll([2500, 1000]));

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines.where((l) => l.accountCode == '1101').single.debitPiasters,
      2500,
    );
    expect(
      lines.where((l) => l.accountCode == '1102').single.debitPiasters,
      1000,
    );
    expect(
      lines
          .where((l) => l.accountCode == '3101')
          .fold<int>(0, (sum, l) => sum + l.creditPiasters),
      3500,
    );

    final outbox = await db.select(db.syncOutbox).get();
    expect(outbox, hasLength(2));
    expect(
      outbox.every((event) => event.eventType == 'sync_opening_balance'),
      isTrue,
    );
  });

  test('customer opening follows direction and moves the balance', () async {
    await service.post(
      CustomerOpeningBalanceRequest(
        customerId: 'C1',
        direction: 'debit',
        amountPiasters: 1500,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    expect(
      (await db.select(db.localCustomers).getSingle()).balancePiasters,
      1500,
    );

    await service.post(
      CustomerOpeningBalanceRequest(
        customerId: 'C1',
        direction: 'credit',
        amountPiasters: 700,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    expect(
      (await db.select(db.localCustomers).getSingle()).balancePiasters,
      800,
    );

    final rows = await db.select(db.localOpeningBalances).get();
    expect(rows, hasLength(2));
    expect(rows.every((r) => r.amountPiasters > 0), isTrue);
    expect(rows.map((r) => r.direction), containsAll(['debit', 'credit']));

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines
          .where((l) => l.accountCode == '1201')
          .fold<int>(0, (sum, l) => sum + l.debitPiasters),
      1500,
    );
    expect(
      lines
          .where((l) => l.accountCode == '1201')
          .fold<int>(0, (sum, l) => sum + l.creditPiasters),
      700,
    );
    expect(
      lines
          .where((l) => l.accountCode == '3101')
          .fold<int>(0, (sum, l) => sum + l.creditPiasters),
      1500,
    );
    expect(
      lines
          .where((l) => l.accountCode == '3101')
          .fold<int>(0, (sum, l) => sum + l.debitPiasters),
      700,
    );
  });

  test('supplier opening credits 2101 when owed and debits it in our favor',
      () async {
    await service.post(
      SupplierOpeningBalanceRequest(
        supplierId: 'S1',
        direction: 'credit',
        amountPiasters: 4000,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    expect(
      (await db.select(db.localSuppliers).getSingle()).balancePiasters,
      4000,
    );

    await service.post(
      SupplierOpeningBalanceRequest(
        supplierId: 'S1',
        direction: 'debit',
        amountPiasters: 1500,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    expect(
      (await db.select(db.localSuppliers).getSingle()).balancePiasters,
      2500,
    );

    final lines = await db.select(db.localJournalLines).get();
    expect(
      lines
          .where((l) => l.accountCode == '2101')
          .fold<int>(0, (sum, l) => sum + l.creditPiasters),
      4000,
    );
    expect(
      lines
          .where((l) => l.accountCode == '2101')
          .fold<int>(0, (sum, l) => sum + l.debitPiasters),
      1500,
    );
  });

  test('plumber opening posts Dr 3101 / Cr 2202 with the plumber party',
      () async {
    await service.post(
      PlumberOpeningBalanceRequest(
        plumberId: 'PL1',
        amountPiasters: 3000,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );

    final row = await db.select(db.localOpeningBalances).getSingle();
    expect(row.entityType, 'plumber');
    expect(row.entityId, 'PL1');
    expect(row.direction, 'credit');
    expect(row.amountPiasters, 3000);

    final lines = await db.select(db.localJournalLines).get();
    final payable = lines.singleWhere((l) => l.accountCode == '2202');
    expect(payable.creditPiasters, 3000);
    expect(payable.partyType, 'plumber');
    expect(payable.partyId, 'PL1');
    expect(
      lines.singleWhere((l) => l.accountCode == '3101').debitPiasters,
      3000,
    );
    expect(
      (await db.select(db.localPlumbers).getSingle()).balancePiasters,
      3000,
    );
  });

  test('non-owner entries are rejected without writing anything', () async {
    await expectLater(
      service.post(
        CashboxOpeningBalanceRequest(
          amountPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: false,
        ),
      ),
      throwsA(isA<PermissionFailure>()),
    );
    await expectLater(
      service.post(
        CustomerOpeningBalanceRequest(
          customerId: 'C1',
          direction: 'debit',
          amountPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: false,
        ),
      ),
      throwsA(isA<PermissionFailure>()),
    );

    expect(await db.select(db.localOpeningBalances).get(), isEmpty);
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
    expect(await db.select(db.localJournalLines).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
    expect(
      (await db.select(db.localCustomers).getSingle()).balancePiasters,
      0,
    );
  });

  test('validation rejects bad amounts, entities, methods and directions',
      () async {
    Future<void> post(OpeningBalanceRequest request) => service.post(request);

    await expectLater(
      post(
        CashboxOpeningBalanceRequest(
          amountPiasters: 0,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        CashboxOpeningBalanceRequest(
          amountPiasters: -5,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        CashboxOpeningBalanceRequest(
          amountPiasters: 100,
          paymentMethod: 'cheque',
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        CashboxOpeningBalanceRequest(
          amountPiasters: 100,
          branchId: ' ',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        InventoryOpeningBalanceRequest(
          productId: 'MISSING',
          quantityThousandths: 1000,
          unitCostPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        InventoryOpeningBalanceRequest(
          productId: 'P1',
          quantityThousandths: 0,
          unitCostPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        InventoryOpeningBalanceRequest(
          productId: 'P1',
          quantityThousandths: 1000,
          unitCostPiasters: 0,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        CustomerOpeningBalanceRequest(
          customerId: 'MISSING',
          direction: 'debit',
          amountPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        CustomerOpeningBalanceRequest(
          customerId: 'C1',
          direction: 'sideways',
          amountPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        SupplierOpeningBalanceRequest(
          supplierId: 'MISSING',
          direction: 'credit',
          amountPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );
    await expectLater(
      post(
        PlumberOpeningBalanceRequest(
          plumberId: 'MISSING',
          amountPiasters: 100,
          branchId: 'B1',
          createdBy: 'U1',
          isOwner: true,
        ),
      ),
      throwsA(isA<ValidationFailure>()),
    );

    expect(await db.select(db.localOpeningBalances).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
  });

  test('each entry queues one sync_opening_balance event with p_* payload',
      () async {
    await service.post(
      SupplierOpeningBalanceRequest(
        supplierId: 'S1',
        direction: 'credit',
        amountPiasters: 4000,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
        effectiveDate: DateTime.utc(2026, 12, 1),
      ),
    );

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_opening_balance');
    final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
    expect(payload['p_sync_protocol_version'], 1);
    expect(payload['p_entity_type'], 'supplier');
    expect(payload['p_entity_id'], 'S1');
    expect(payload['p_branch_id'], 'B1');
    expect(payload['p_direction'], 'credit');
    expect(payload['p_amount_piasters'], 4000);
    expect(payload['p_created_by'], 'U1');
    expect(payload['p_effective_date'], isNotNull);
    expect(payload.containsKey('p_client_tx_uuid'), isTrue);

    final row = await db.select(db.localOpeningBalances).getSingle();
    expect(outbox.clientTxUuid, row.clientTxUuid);
    expect(payload['p_opening_balance_id'], row.id);
  });

  test('list returns posted balances newest first and filters by branch',
      () async {
    await service.post(
      CashboxOpeningBalanceRequest(
        amountPiasters: 100,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    now = DateTime.utc(2026, 12, 22, 10);
    await service.post(
      CashboxOpeningBalanceRequest(
        amountPiasters: 200,
        branchId: 'B1',
        createdBy: 'U1',
        isOwner: true,
      ),
    );
    now = DateTime.utc(2026, 12, 22, 11);
    await service.post(
      CashboxOpeningBalanceRequest(
        amountPiasters: 300,
        branchId: 'B2',
        createdBy: 'U1',
        isOwner: true,
      ),
    );

    expect(
      (await service.list()).map((row) => row.amountPiasters).toList(),
      [300, 200, 100],
    );
    expect(
      (await service.list(branchId: 'B1'))
          .map((row) => row.amountPiasters)
          .toList(),
      [200, 100],
    );
  });
}
