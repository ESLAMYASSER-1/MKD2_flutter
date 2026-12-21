import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/inventory/application/branch_transfer_service.dart';

void main() {
  late Phase1Database db;
  var counter = 0;
  late BranchTransferService service;

  setUp(() async {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = BranchTransferService(
      db: db,
      newId: () => 'id-${++counter}',
    );
    await db.into(db.localBranches).insert(
          LocalBranchesCompanion.insert(id: 'B1', code: 'BR-1', name: 'الفرع الرئيسي'),
        );
    await db.into(db.localBranches).insert(
          LocalBranchesCompanion.insert(id: 'B2', code: 'BR-2', name: 'فرع المعادي'),
        );
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'منتج 1',
            sellingPricePiasters: 10000,
          ),
        );
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P2',
            code: 'P-2',
            name: 'منتج 2',
            sellingPricePiasters: 5000,
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            serverQuantityThousandths: const Value(10000),
            serverReservedQtyThousandths: const Value(500),
          ),
        );
    await db.into(db.localBranchStock).insert(
          LocalBranchStockCompanion.insert(
            branchId: 'B1',
            productId: 'P2',
            serverQuantityThousandths: const Value(5000),
          ),
        );
    await db.into(db.localBranchStockCosts).insert(
          LocalBranchStockCostsCompanion.insert(
            branchId: 'B1',
            productId: 'P1',
            wacPiasters: const Value(6000),
          ),
        );
    await db.into(db.localBranchStockCosts).insert(
          LocalBranchStockCostsCompanion.insert(
            branchId: 'B1',
            productId: 'P2',
            wacPiasters: const Value(2500),
          ),
        );
  });

  tearDown(() => db.close());

  Future<int> effective(String branchId, String productId) async {
    final stock = await (db.select(db.localBranchStock)
          ..where((t) =>
              t.branchId.equals(branchId) & t.productId.equals(productId)))
        .getSingleOrNull();
    return (await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
      serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
      branchId: branchId,
      productId: productId,
    ))
        .effectiveQuantityThousandths;
  }

  BranchTransferDispatchRequest dispatchRequest({
    String transferId = 'T1',
    String clientTxUuid = 'TX-1',
    String fromBranchId = 'B1',
    String toBranchId = 'B2',
    List<BranchTransferLineInput>? lines,
    bool isOwnerDevice = true,
  }) =>
      BranchTransferDispatchRequest(
        transferId: transferId,
        clientTxUuid: clientTxUuid,
        transferNumber: 'TRF-$transferId',
        fromBranchId: fromBranchId,
        toBranchId: toBranchId,
        employeeId: 'U1',
        lines: lines ??
            const [
              BranchTransferLineInput(
                productId: 'P1',
                quantityThousandths: 3000,
              ),
              BranchTransferLineInput(
                productId: 'P2',
                quantityThousandths: 2000,
              ),
            ],
        clientCreatedAt: DateTime.utc(2026, 12, 22, 10),
        isOwnerDevice: isOwnerDevice,
      );

  test('dispatch writes the transfer, movements, deltas, costs, journal and '
      'outbox and reduces source stock', () async {
    final result = await service.dispatch(dispatchRequest());

    expect(result.transferId, 'T1');
    expect(result.transferNumber, 'TRF-T1');
    expect(result.lines, hasLength(2));
    // 3000 * 6000 + 2000 * 2500 (all / 1000).
    expect(result.totalCostPiasters, 23000);
    expect(result.journal?.isBalanced, isTrue);

    final transfer = await db.select(db.localBranchTransfers).getSingle();
    expect(transfer.status, 'in_transit');
    expect(transfer.transferNumber, 'TRF-T1');
    expect(transfer.fromBranchId, 'B1');
    expect(transfer.toBranchId, 'B2');
    expect(transfer.createdBy, 'U1');
    expect(transfer.createdAt?.toUtc(), DateTime.utc(2026, 12, 22, 10));
    expect(transfer.receivedAt, isNull);

    final items = await db.select(db.localBranchTransferItems).get();
    expect(items, hasLength(2));
    expect(items.map((i) => i.productId), ['P1', 'P2']);
    expect(items.map((i) => i.quantityThousandths), [3000, 2000]);

    final costs = await db.select(db.localBranchTransferItemCosts).get();
    expect(costs, hasLength(2));
    expect(costs.map((c) => c.unitCostPiasters).toList()..sort(), [2500, 6000]);

    final movements = await db.select(db.localStockMovements).get();
    expect(movements, hasLength(2));
    for (final movement in movements) {
      expect(movement.movementType, 'branch_transfer_out');
      expect(movement.branchId, 'B1');
      expect(movement.referenceId, 'T1');
      expect(movement.deltaQtyThousandths, lessThan(0));
    }

    final deltas = await db.select(db.localStockDeltas).get();
    expect(deltas, hasLength(2));
    for (final delta in deltas) {
      expect(delta.txUuid, 'TX-1');
      expect(delta.confirmed, isFalse);
    }

    expect(await effective('B1', 'P1'), 7000);
    expect(await effective('B1', 'P2'), 3000);

    final entries = await db.select(db.localJournalEntries).get();
    expect(entries, hasLength(1));
    expect(entries.single.referenceType, 'branch_transfer');
    expect(entries.single.referenceId, 'T1');
    expect(await db.select(db.localJournalLines).get(), hasLength(2));

    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_branch_transfer');
    expect(outbox.goodsPhysicallyMoved, isTrue);
    final payload = jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
    expect(payload['p_action'], 'dispatch');
    expect(payload['p_transfer_id'], 'T1');
    expect(payload['p_from_branch_id'], 'B1');
    expect(payload['p_to_branch_id'], 'B2');
    expect(payload['p_sync_protocol_version'], 1);
    final payloadItems = payload['p_items'] as List<dynamic>;
    expect(payloadItems, hasLength(2));
    expect((payloadItems.first as Map<String, dynamic>)['item_id'],
        items.first.id);
  });

  test('receive increases destination stock and cannot be repeated',
      () async {
    await service.dispatch(dispatchRequest(lines: const [
      BranchTransferLineInput(productId: 'P1', quantityThousandths: 3000),
    ]));

    expect(await service.pendingIncoming('B2'), hasLength(1));
    expect(await service.pendingIncoming('B1'), isEmpty);

    final result = await service.receive(
      BranchTransferReceiveRequest(
        transferId: 'T1',
        branchId: 'B2',
        employeeId: 'U2',
        clientReceivedAt: DateTime.utc(2026, 12, 22, 11),
        isOwnerDevice: true,
      ),
    );

    expect(result.totalCostPiasters, 18000);
    expect(result.journal?.isBalanced, isTrue);

    final transfer = await db.select(db.localBranchTransfers).getSingle();
    expect(transfer.status, 'received');
    expect(transfer.receivedBy, 'U2');
    expect(transfer.receivedAt?.toUtc(), DateTime.utc(2026, 12, 22, 11));

    expect(await effective('B2', 'P1'), 3000);
    final inMovement = (await db.select(db.localStockMovements).get())
        .where((m) => m.movementType == 'branch_transfer_in')
        .single;
    expect(inMovement.branchId, 'B2');
    expect(inMovement.deltaQtyThousandths, 3000);
    expect(inMovement.referenceId, 'T1');

    final destinationDeltas = await (db.select(db.localStockDeltas)
          ..where((t) => t.branchId.equals('B2')))
        .get();
    expect(destinationDeltas.single.qtyDeltaThousandths, 3000);

    // Dispatch + receive journals.
    expect(await db.select(db.localJournalEntries).get(), hasLength(2));

    final outbox = await db.select(db.syncOutbox).get();
    expect(outbox, hasLength(2));
    final receivePayload =
        jsonDecode(outbox.last.payloadJson) as Map<String, dynamic>;
    expect(receivePayload['p_action'], 'receive');
    expect(receivePayload['p_transfer_id'], 'T1');
    expect(receivePayload['p_sync_protocol_version'], 1);

    expect(await service.pendingIncoming('B2'), isEmpty);

    await expectLater(
      service.receive(
        BranchTransferReceiveRequest(
          transferId: 'T1',
          branchId: 'B2',
          employeeId: 'U2',
          clientReceivedAt: DateTime.utc(2026, 12, 22, 12),
        ),
      ),
      throwsA(
        isA<ValidationFailure>().having(
          (e) => e.message,
          'message',
          contains('بالفعل'),
        ),
      ),
    );
    // The rejected second receive changed nothing.
    expect(await effective('B2', 'P1'), 3000);
    expect(await db.select(db.syncOutbox).get(), hasLength(2));
  });

  test('a transfer is rejected when source and destination match', () async {
    await expectLater(
      service.dispatch(dispatchRequest(toBranchId: 'B1')),
      throwsA(
        isA<ValidationFailure>().having(
          (e) => e.message,
          'message',
          contains('نفس الفرع'),
        ),
      ),
    );
    expect(await db.select(db.localBranchTransfers).get(), isEmpty);
  });

  test('dispatch rejects overselling the source branch', () async {
    await expectLater(
      service.dispatch(dispatchRequest(lines: const [
        BranchTransferLineInput(productId: 'P1', quantityThousandths: 10000),
      ])),
      throwsA(
        isA<ValidationFailure>().having(
          (e) => e.message,
          'message',
          allOf(contains('غير كافٍ'), contains('منتج 1')),
        ),
      ),
    );
    expect(await db.select(db.localBranchTransfers).get(), isEmpty);
    expect(await db.select(db.localStockMovements).get(), isEmpty);
    expect(await db.select(db.localStockDeltas).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), isEmpty);
    expect(await effective('B1', 'P1'), 10000);
  });

  test('an employee device transfers without costs or journal', () async {
    final result = await service.dispatch(
      dispatchRequest(
        lines: const [
          BranchTransferLineInput(productId: 'P1', quantityThousandths: 3000),
        ],
        isOwnerDevice: false,
      ),
    );

    expect(result.totalCostPiasters, 0);
    expect(result.journal, isNull);
    expect(await db.select(db.localBranchTransferItemCosts).get(), isEmpty);
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
    expect(await db.select(db.localBranchTransfers).get(), hasLength(1));
    expect(await effective('B1', 'P1'), 7000);

    final payload = jsonDecode(
      (await db.select(db.syncOutbox).getSingle()).payloadJson,
    ) as Map<String, dynamic>;
    expect(payload['p_action'], 'dispatch');
    expect(
      ((payload['p_items'] as List<dynamic>).first as Map<String, dynamic>)
          .containsKey('unit_cost_piasters'),
      isFalse,
    );

    // Receiving on the employee device also skips the Owner journal but still
    // moves the stock.
    await service.receive(
      BranchTransferReceiveRequest(
        transferId: 'T1',
        branchId: 'B2',
        employeeId: 'U2',
        clientReceivedAt: DateTime.utc(2026, 12, 22, 11),
        isOwnerDevice: false,
      ),
    );
    expect(await effective('B2', 'P1'), 3000);
    expect(await db.select(db.localJournalEntries).get(), isEmpty);
    expect(await db.select(db.syncOutbox).get(), hasLength(2));
  });

  test('listTransfers returns items with status, branch and cost filters',
      () async {
    await service.dispatch(dispatchRequest(lines: const [
      BranchTransferLineInput(productId: 'P1', quantityThousandths: 3000),
    ]));

    final all = await service.listTransfers();
    expect(all, hasLength(1));
    final view = all.single;
    expect(view.transfer.transferNumber, 'TRF-T1');
    expect(view.items.single.productName, 'منتج 1');
    expect(view.items.single.quantityThousandths, 3000);
    expect(view.items.single.unitCostPiasters, 6000);
    expect(view.totalCostPiasters, 18000);

    expect(await service.listTransfers(branchId: 'B1'), hasLength(1));
    expect(await service.listTransfers(branchId: 'B2'), hasLength(1));
    expect(await service.listTransfers(branchId: 'B3'), isEmpty);
    expect(
      await service.listTransfers(branchId: 'B1', status: 'received'),
      isEmpty,
    );
  });
}
