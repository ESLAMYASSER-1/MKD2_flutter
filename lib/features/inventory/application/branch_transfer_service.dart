import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/local_stock_cost_ledger.dart';
import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/accounting/accounting_journal_spec.dart';

/// One product line in a dispatch request.
class BranchTransferLineInput {
  final String productId;
  final int quantityThousandths;

  const BranchTransferLineInput({
    required this.productId,
    required this.quantityThousandths,
  });
}

class BranchTransferDispatchRequest {
  final String transferId;
  final String clientTxUuid;
  final String transferNumber;
  final String fromBranchId;
  final String toBranchId;
  final String employeeId;
  final List<BranchTransferLineInput> lines;
  final DateTime clientCreatedAt;
  final bool isOwnerDevice;

  const BranchTransferDispatchRequest({
    required this.transferId,
    required this.clientTxUuid,
    required this.transferNumber,
    required this.fromBranchId,
    required this.toBranchId,
    required this.employeeId,
    required this.lines,
    required this.clientCreatedAt,
    this.isOwnerDevice = false,
  });
}

class BranchTransferLineResult {
  final String itemId;
  final String productId;
  final int quantityThousandths;
  final int unitCostPiasters;

  const BranchTransferLineResult({
    required this.itemId,
    required this.productId,
    required this.quantityThousandths,
    required this.unitCostPiasters,
  });
}

class BranchTransferDispatchResult {
  final String transferId;
  final String transferNumber;
  final List<BranchTransferLineResult> lines;
  final int totalCostPiasters;
  final JournalEntrySpec? journal;

  const BranchTransferDispatchResult({
    required this.transferId,
    required this.transferNumber,
    required this.lines,
    required this.totalCostPiasters,
    this.journal,
  });
}

class BranchTransferReceiveRequest {
  final String transferId;
  final String branchId;
  final String employeeId;
  final DateTime clientReceivedAt;
  final bool isOwnerDevice;

  const BranchTransferReceiveRequest({
    required this.transferId,
    required this.branchId,
    required this.employeeId,
    required this.clientReceivedAt,
    this.isOwnerDevice = false,
  });
}

class BranchTransferReceiveResult {
  final String transferId;
  final String clientTxUuid;
  final int totalCostPiasters;
  final JournalEntrySpec? journal;

  const BranchTransferReceiveResult({
    required this.transferId,
    required this.clientTxUuid,
    required this.totalCostPiasters,
    this.journal,
  });
}

/// A transfer line joined with its product name and Owner-only unit cost.
class BranchTransferItemView {
  final String itemId;
  final String? productId;
  final String productName;
  final int quantityThousandths;
  final int unitCostPiasters;

  const BranchTransferItemView({
    required this.itemId,
    required this.productId,
    required this.productName,
    required this.quantityThousandths,
    required this.unitCostPiasters,
  });

  int get lineCostPiasters =>
      (quantityThousandths * unitCostPiasters + 500) ~/ 1000;
}

class BranchTransferView {
  final LocalBranchTransfer transfer;
  final List<BranchTransferItemView> items;

  const BranchTransferView({required this.transfer, required this.items});

  String get transferId => transfer.id;
  bool get isInTransit => transfer.status == 'in_transit';
  int get totalQuantityThousandths =>
      items.fold(0, (sum, item) => sum + item.quantityThousandths);
  int get totalCostPiasters =>
      items.fold(0, (sum, item) => sum + item.lineCostPiasters);
}

/// Inter-branch stock transfers (تحويلات المخزون بين الفروع).
///
/// Dispatch removes stock from the source branch (movement + negative local
/// delta), keeps it "in transit" and queues one server event. Receive puts it
/// into the destination branch exactly once and queues the matching event.
/// The Owner device also mirrors the 1302 in-transit journal legs.
class BranchTransferService {
  final Phase1Database db;
  final String Function() newId;
  final AccountingJournalEngine journalEngine;

  BranchTransferService({
    required this.db,
    String Function()? newId,
    this.journalEngine = const AccountingJournalEngine(),
  }) : newId = newId ?? (() => const Uuid().v4());

  static int _lineCost(int qtyThousandths, int unitCostPiasters) =>
      (qtyThousandths * unitCostPiasters + 500) ~/ 1000;

  /// Validates the lines against the source branch's effective stock, then
  /// writes the transfer, items (+ Owner costs), out movements/deltas,
  /// dispatch journal and outbox event atomically.
  Future<BranchTransferDispatchResult> dispatch(
    BranchTransferDispatchRequest request,
  ) async {
    if (request.fromBranchId == request.toBranchId) {
      throw const ValidationFailure('لا يمكن التحويل إلى نفس الفرع.');
    }
    if (request.lines.isEmpty) {
      throw const ValidationFailure('التحويل يحتاج إلى صنف واحد على الأقل.');
    }
    for (final line in request.lines) {
      if (line.quantityThousandths <= 0) {
        throw const ValidationFailure(
          'كمية التحويل يجب أن تكون أكبر من صفر.',
        );
      }
    }

    final ledger = LocalStockDeltaLedger(db);
    final prepared = <BranchTransferLineResult>[];
    var totalCost = 0;
    JournalEntrySpec? journal;

    await db.transaction(() async {
      // Stock guard on the SOURCE branch, same rule as the POS: server
      // quantity/reserved plus unconfirmed local deltas, checked cumulatively
      // so two lines of the same product cannot oversell together.
      final availableByProduct = <String, int>{};
      final requestedByProduct = <String, int>{};
      final shortages = <String>[];
      for (final line in request.lines) {
        final product = await (db.select(db.localProducts)
              ..where((t) => t.id.equals(line.productId)))
            .getSingleOrNull();
        final productName = product?.name ?? line.productId;
        var available = availableByProduct[line.productId];
        if (available == null) {
          final stock = await (db.select(db.localBranchStock)
                ..where((t) =>
                    t.branchId.equals(request.fromBranchId) &
                    t.productId.equals(line.productId)))
              .getSingleOrNull();
          final effective = await ledger.effectiveStock(
            serverQuantityThousandths:
                stock?.serverQuantityThousandths ?? 0,
            serverReservedThousandths:
                stock?.serverReservedQtyThousandths ?? 0,
            branchId: request.fromBranchId,
            productId: line.productId,
          );
          available = effective.effectiveSellableThousandths;
          availableByProduct[line.productId] = available;
        }
        final already = requestedByProduct[line.productId] ?? 0;
        if (available - already < line.quantityThousandths) {
          shortages.add(
            '• $productName: متاح ${(available - already) / 1000}، '
            'مطلوب ${line.quantityThousandths / 1000}',
          );
          continue;
        }
        requestedByProduct[line.productId] =
            already + line.quantityThousandths;

        final costRow = request.isOwnerDevice
            ? await (db.select(db.localBranchStockCosts)
                  ..where((t) =>
                      t.branchId.equals(request.fromBranchId) &
                      t.productId.equals(line.productId)))
                .getSingleOrNull()
            : null;
        final unitCost = costRow?.wacPiasters ?? 0;
        prepared.add(
          BranchTransferLineResult(
            itemId: newId(),
            productId: line.productId,
            quantityThousandths: line.quantityThousandths,
            unitCostPiasters: unitCost,
          ),
        );
        totalCost += _lineCost(line.quantityThousandths, unitCost);
      }
      if (shortages.isNotEmpty) {
        throw ValidationFailure(
          'مخزون الفرع المصدر غير كافٍ:\n${shortages.join('\n')}',
        );
      }

      journal = request.isOwnerDevice && totalCost > 0
          ? journalEngine.buildTransferDispatchEntry(
              fromBranchId: request.fromBranchId,
              transferCostPiasters: totalCost,
            )
          : null;

      await db.into(db.localBranchTransfers).insert(
            LocalBranchTransfersCompanion.insert(
              id: request.transferId,
              clientTxUuid: Value(request.clientTxUuid),
              transferNumber: Value(request.transferNumber),
              fromBranchId: Value(request.fromBranchId),
              toBranchId: Value(request.toBranchId),
              createdBy: Value(request.employeeId),
              status: const Value('in_transit'),
              createdAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );

      for (final line in prepared) {
        await db.into(db.localBranchTransferItems).insert(
              LocalBranchTransferItemsCompanion.insert(
                id: line.itemId,
                transferId: request.transferId,
                productId: Value(line.productId),
                quantityThousandths: Value(line.quantityThousandths),
              ),
            );
        if (request.isOwnerDevice) {
          await db.into(db.localBranchTransferItemCosts).insert(
                LocalBranchTransferItemCostsCompanion.insert(
                  transferItemId: line.itemId,
                  unitCostPiasters: Value(line.unitCostPiasters),
                ),
              );
        }
        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                documentLineId: Value(line.itemId),
                branchId: request.fromBranchId,
                productId: line.productId,
                deltaQtyThousandths: -line.quantityThousandths,
                movementType: const Value('branch_transfer_out'),
                referenceType: const Value('branch_transfer'),
                referenceId: request.transferId,
                createdBy: Value(request.employeeId),
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await ledger.applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.fromBranchId,
          productId: line.productId,
          qtyDeltaThousandths: -line.quantityThousandths,
        );
      }

      if (journal != null) {
        await _postJournal(
          branchId: request.fromBranchId,
          referenceType: 'branch_transfer',
          referenceId: request.transferId,
          journal: journal!,
          employeeId: request.employeeId,
          at: request.clientCreatedAt,
        );
      }

      await _queue(
        clientTxUuid: request.clientTxUuid,
        eventType: 'sync_branch_transfer',
        createdAt: request.clientCreatedAt,
        goodsPhysicallyMoved: true,
        payload: {
          'p_action': 'dispatch',
          'p_client_tx_uuid': request.clientTxUuid,
          'p_transfer_id': request.transferId,
          'p_transfer_number': request.transferNumber,
          'p_from_branch_id': request.fromBranchId,
          'p_to_branch_id': request.toBranchId,
          'p_created_by': request.employeeId,
          'p_client_created_at':
              request.clientCreatedAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
          'p_items': [
            for (final line in prepared)
              {
                'item_id': line.itemId,
                'product_id': line.productId,
                'quantity': line.quantityThousandths / 1000,
                if (request.isOwnerDevice)
                  'unit_cost_piasters': line.unitCostPiasters,
              },
          ],
        },
      );
    });

    return BranchTransferDispatchResult(
      transferId: request.transferId,
      transferNumber: request.transferNumber,
      lines: prepared,
      totalCostPiasters: totalCost,
      journal: journal,
    );
  }

  /// Receives an in-transit transfer addressed to [request.branchId].
  ///
  /// Writes the destination movements + positive deltas, marks the transfer
  /// received and queues the receive event. A second receive is rejected.
  Future<BranchTransferReceiveResult> receive(
    BranchTransferReceiveRequest request,
  ) async {
    final clientTxUuid = newId();
    var totalCost = 0;
    JournalEntrySpec? journal;
    var items = <LocalBranchTransferItem>[];

    await db.transaction(() async {
      final transfer = await (db.select(db.localBranchTransfers)
            ..where((t) => t.id.equals(request.transferId)))
          .getSingleOrNull();
      if (transfer == null) {
        throw const ValidationFailure('التحويل غير موجود.');
      }
      if (transfer.toBranchId != request.branchId) {
        throw const ValidationFailure('هذا التحويل ليس موجهًا لهذا الفرع.');
      }
      if (transfer.status != 'in_transit') {
        throw const ValidationFailure('تم استلام هذا التحويل بالفعل.');
      }
      items = await (db.select(db.localBranchTransferItems)
            ..where((t) => t.transferId.equals(request.transferId)))
          .get();
      if (items.isEmpty) {
        throw const ValidationFailure('التحويل لا يحتوي على أصناف.');
      }

      // The stored dispatch cost is what the 1302 receipt leg must clear.
      for (final item in items) {
        final cost = await (db.select(db.localBranchTransferItemCosts)
              ..where((t) => t.transferItemId.equals(item.id)))
            .getSingleOrNull();
        totalCost += _lineCost(
          item.quantityThousandths,
          cost?.unitCostPiasters ?? 0,
        );
      }
      journal = request.isOwnerDevice && totalCost > 0
          ? journalEngine.buildTransferReceiveEntry(
              toBranchId: request.branchId,
              transferCostPiasters: totalCost,
            )
          : null;

      await (db.update(db.localBranchTransfers)
            ..where((t) => t.id.equals(request.transferId)))
          .write(
        LocalBranchTransfersCompanion(
          status: const Value('received'),
          receivedBy: Value(request.employeeId),
          receivedAt: Value(request.clientReceivedAt.toUtc()),
        ),
      );

      final ledger = LocalStockDeltaLedger(db);
      for (final item in items) {
        final productId = item.productId;
        if (productId == null) continue;
        final cost = await (db.select(db.localBranchTransferItemCosts)
              ..where((t) => t.transferItemId.equals(item.id)))
            .getSingleOrNull();
        if (cost != null) {
          await LocalStockCostLedger(db).receive(
            branchId: request.branchId,
            productId: productId,
            qtyInThousandths: item.quantityThousandths,
            unitCostPiasters: cost.unitCostPiasters,
          );
        }
        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: clientTxUuid,
                documentLineId: Value(item.id),
                branchId: request.branchId,
                productId: productId,
                deltaQtyThousandths: item.quantityThousandths,
                movementType: const Value('branch_transfer_in'),
                referenceType: const Value('branch_transfer'),
                referenceId: request.transferId,
                createdBy: Value(request.employeeId),
                createdAt: request.clientReceivedAt.toUtc(),
              ),
            );
        await ledger.applyDelta(
          txUuid: clientTxUuid,
          branchId: request.branchId,
          productId: productId,
          qtyDeltaThousandths: item.quantityThousandths,
        );
      }

      if (journal != null) {
        await _postJournal(
          branchId: request.branchId,
          referenceType: 'branch_transfer',
          referenceId: request.transferId,
          journal: journal!,
          employeeId: request.employeeId,
          at: request.clientReceivedAt,
        );
      }

      await _queue(
        clientTxUuid: clientTxUuid,
        eventType: 'sync_branch_transfer',
        createdAt: request.clientReceivedAt,
        goodsPhysicallyMoved: true,
        payload: {
          'p_action': 'receive',
          'p_client_tx_uuid': clientTxUuid,
          'p_transfer_id': request.transferId,
          'p_to_branch_id': request.branchId,
          'p_received_by': request.employeeId,
          'p_received_at':
              request.clientReceivedAt.toUtc().toIso8601String(),
          'p_sync_protocol_version': 1,
          'p_items': [
            for (final item in items)
              {
                'item_id': item.id,
                'product_id': item.productId,
                'quantity': item.quantityThousandths / 1000,
              },
          ],
        },
      );
    });

    return BranchTransferReceiveResult(
      transferId: request.transferId,
      clientTxUuid: clientTxUuid,
      totalCostPiasters: totalCost,
      journal: journal,
    );
  }

  /// Transfers touching [branchId] (source or destination), newest first,
  /// with their items, product names and stored costs.
  Future<List<BranchTransferView>> listTransfers({
    String? branchId,
    String? status,
  }) async {
    final query = db.select(db.localBranchTransfers)
      ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]);
    if (branchId != null) {
      query.where((t) => t.fromBranchId.equals(branchId) | t.toBranchId.equals(branchId));
    }
    if (status != null) {
      query.where((t) => t.status.equals(status));
    }
    final transfers = await query.get();
    final productNames = {
      for (final product in await db.select(db.localProducts).get())
        product.id: product.name,
    };
    final views = <BranchTransferView>[];
    for (final transfer in transfers) {
      final items = await (db.select(db.localBranchTransferItems)
            ..where((t) => t.transferId.equals(transfer.id)))
          .get();
      final costs = items.isEmpty
          ? const <String, int>{}
          : {
              for (final cost in await (db.select(db.localBranchTransferItemCosts)
                    ..where(
                        (t) => t.transferItemId.isIn(items.map((i) => i.id))))
                  .get())
                cost.transferItemId: cost.unitCostPiasters,
            };
      views.add(
        BranchTransferView(
          transfer: transfer,
          items: [
            for (final item in items)
              BranchTransferItemView(
                itemId: item.id,
                productId: item.productId,
                productName: item.productId == null
                    ? 'صنف محذوف'
                    : (productNames[item.productId] ?? item.productId!),
                quantityThousandths: item.quantityThousandths,
                unitCostPiasters: costs[item.id] ?? 0,
              ),
          ],
        ),
      );
    }
    return views;
  }

  /// In-transit transfers addressed to [branchId], ready to be received.
  Future<List<BranchTransferView>> pendingIncoming(String branchId) async {
    final rows = await listTransfers(branchId: branchId, status: 'in_transit');
    return [
      for (final row in rows)
        if (row.transfer.toBranchId == branchId) row,
    ];
  }

  Future<void> _postJournal({
    required String branchId,
    required String referenceType,
    required String referenceId,
    required JournalEntrySpec journal,
    required String employeeId,
    required DateTime at,
  }) async {
    final entryId = newId();
    await db.into(db.localJournalEntries).insert(
          LocalJournalEntriesCompanion.insert(
            id: entryId,
            branchId: Value(branchId),
            referenceType: Value(referenceType),
            referenceId: Value(referenceId),
            description: Value(journal.description),
            createdBy: Value(employeeId),
            createdAt: Value(at.toUtc()),
          ),
        );
    for (final line in journal.lines) {
      await db.into(db.localJournalLines).insert(
            LocalJournalLinesCompanion.insert(
              id: newId(),
              entryId: entryId,
              accountCode: line.accountCode,
              debitPiasters: Value(line.debitPiasters),
              creditPiasters: Value(line.creditPiasters),
              partyType: Value(line.partyType),
              partyId: Value(line.partyId),
            ),
          );
    }
  }

  Future<void> _queue({
    required String clientTxUuid,
    required String eventType,
    required Map<String, dynamic> payload,
    required DateTime createdAt,
    bool goodsPhysicallyMoved = false,
  }) {
    return db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: newId(),
            clientTxUuid: clientTxUuid,
            eventType: eventType,
            payloadJson: jsonEncode(payload),
            goodsPhysicallyMoved: Value(goodsPhysicallyMoved),
            createdAt: createdAt.toUtc(),
          ),
        );
  }
}
