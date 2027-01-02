import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../data/local/local_stock_delta_ledger.dart';
import '../../../data/local/phase1_db.dart';
import '../../../domain/phase2_round4_rules.dart'
    show
        SetAssemblyRecipeLine,
        SetConversionBlock,
        evaluateSetAssembly,
        evaluateSetDisassembly;
import '../../../domain/phase2_round5_rules.dart'
    show
        SetConversionRecipeLine,
        SetConversionStockDelta,
        buildSetConversionLocalStockDeltas;

class SetConversionException implements Exception {
  final String messageAr;

  const SetConversionException(this.messageAr);

  @override
  String toString() => 'SetConversionException: $messageAr';
}

class SetConversionRequest {
  final String conversionId;
  final String clientTxUuid;
  final String conversionNumber;
  final String branchId;
  final String employeeId;
  final String setProductId;

  /// `assembly` (components -> Set) or `disassembly` (Set -> components).
  final String direction;
  final int quantityThousandths;
  final DateTime clientCreatedAt;

  const SetConversionRequest({
    required this.conversionId,
    required this.clientTxUuid,
    required this.conversionNumber,
    required this.branchId,
    required this.employeeId,
    required this.setProductId,
    required this.direction,
    required this.quantityThousandths,
    required this.clientCreatedAt,
  });
}

class SetConversionResult {
  final String conversionId;
  final String direction;
  final List<SetConversionStockDelta> deltas;

  const SetConversionResult({
    required this.conversionId,
    required this.direction,
    required this.deltas,
  });
}

/// Physically assembles a Set from its components or disassembles it back,
/// writing the conversion document, stock movements + local deltas and the
/// outbox event.
class SetConversionService {
  final Phase1Database db;
  final String Function() newId;

  SetConversionService({required this.db, String Function()? newId})
      : newId = newId ?? (() => const Uuid().v4());

  Future<int> _sellable(String branchId, String productId) async {
    final stock = await (db.select(db.localBranchStock)
          ..where((t) =>
              t.branchId.equals(branchId) & t.productId.equals(productId)))
        .getSingleOrNull();
    final effective = await LocalStockDeltaLedger(db).effectiveStock(
      serverQuantityThousandths: stock?.serverQuantityThousandths ?? 0,
      serverReservedThousandths: stock?.serverReservedQtyThousandths ?? 0,
      branchId: branchId,
      productId: productId,
    );
    return effective.effectiveSellableThousandths;
  }

  Future<SetConversionResult> convert(SetConversionRequest request) async {
    if (request.quantityThousandths <= 0) {
      throw const SetConversionException('الكمية يجب أن تكون أكبر من صفر.');
    }
    if (request.direction != 'assembly' &&
        request.direction != 'disassembly') {
      throw const SetConversionException('اتجاه التحويل غير صحيح.');
    }
    late List<SetConversionStockDelta> deltas;

    await db.transaction(() async {
      final setProduct = await (db.select(db.localProducts)
            ..where((t) => t.id.equals(request.setProductId)))
          .getSingleOrNull();
      if (setProduct == null) {
        throw const SetConversionException('الطقم غير موجود.');
      }
      final recipeRows = await (db.select(db.localProductSetComponents)
            ..where((t) => t.setProductId.equals(request.setProductId)))
          .get();
      final recipe = [
        for (final row in recipeRows)
          SetConversionRecipeLine(
            componentProductId: row.componentProductId,
            qtyPerSetThousandths: row.quantityThousandths,
          ),
      ];
      if (recipe.isEmpty) {
        throw const SetConversionException(
          'لا توجد مكونات معرفة لهذا الطقم. عدّل المنتج وأضف المكونات.',
        );
      }

      if (request.direction == 'disassembly') {
        final setStock = await _sellable(request.branchId, request.setProductId);
        final block = evaluateSetDisassembly(
          setStockQtyThousandths: setStock,
          hasDefinedRecipe: true,
        );
        if (block == SetConversionBlock.blockedSetStock ||
            setStock < request.quantityThousandths) {
          throw SetConversionException(
            'مخزون الطقم غير كافٍ (متاح ${setStock / 1000}).',
          );
        }
      } else {
        final available = <String, int>{};
        for (final line in recipe) {
          available[line.componentProductId] =
              await _sellable(request.branchId, line.componentProductId);
        }
        final block = evaluateSetAssembly(
          availableQtyByProductId: available,
          recipe: [
            for (final line in recipe)
              SetAssemblyRecipeLine(
                productId: line.componentProductId,
                qtyThousandths:
                    request.quantityThousandths * line.qtyPerSetThousandths ~/ 1000,
              ),
          ],
        );
        if (block == SetConversionBlock.blockedComponentShort) {
          final products = await db.select(db.localProducts).get();
          final names = {for (final product in products) product.id: product.name};
          final short = <String>[];
          for (final line in recipe) {
            final required =
                request.quantityThousandths * line.qtyPerSetThousandths ~/ 1000;
            final have = available[line.componentProductId] ?? 0;
            if (have < required) {
              short.add(
                '• ${names[line.componentProductId] ?? line.componentProductId}: '
                'متاح ${have / 1000}، مطلوب ${required / 1000}',
              );
            }
          }
          throw SetConversionException(
            'مكونات غير كافية للتجميع:\n${short.join('\n')}',
          );
        }
      }

      deltas = buildSetConversionLocalStockDeltas(
        direction: request.direction,
        setProductId: request.setProductId,
        setQtyThousandths: request.quantityThousandths,
        recipe: recipe,
      );

      await db.into(db.localSetConversions).insert(
            LocalSetConversionsCompanion.insert(
              id: request.conversionId,
              clientTxUuid: Value(request.clientTxUuid),
              conversionNumber: Value(request.conversionNumber),
              branchId: Value(request.branchId),
              direction: request.direction,
              setProductId: Value(request.setProductId),
              quantityThousandths: Value(request.quantityThousandths),
              employeeId: Value(request.employeeId),
              clientCreatedAt: Value(request.clientCreatedAt.toUtc()),
            ),
          );
      await db.into(db.localSetConversionItems).insert(
            LocalSetConversionItemsCompanion.insert(
              id: newId(),
              conversionId: request.conversionId,
              productId: Value(request.setProductId),
              role: 'set',
              quantityThousandths: Value(request.quantityThousandths),
            ),
          );
      for (final line in recipe) {
        await db.into(db.localSetConversionItems).insert(
              LocalSetConversionItemsCompanion.insert(
                id: newId(),
                conversionId: request.conversionId,
                productId: Value(line.componentProductId),
                role: 'component',
                quantityThousandths: Value(
                  request.quantityThousandths *
                      line.qtyPerSetThousandths ~/
                      1000,
                ),
              ),
            );
      }

      for (final delta in deltas) {
        await db.into(db.localStockMovements).insert(
              LocalStockMovementsCompanion.insert(
                id: newId(),
                clientTxUuid: request.clientTxUuid,
                branchId: request.branchId,
                productId: delta.productId,
                deltaQtyThousandths: delta.qtyDeltaThousandths,
                movementType: const Value('set_conversion'),
                referenceId: request.conversionId,
                createdAt: request.clientCreatedAt.toUtc(),
              ),
            );
        await LocalStockDeltaLedger(db).applyDelta(
          txUuid: request.clientTxUuid,
          branchId: request.branchId,
          productId: delta.productId,
          qtyDeltaThousandths: delta.qtyDeltaThousandths,
          reservedDeltaThousandths: delta.reservedDeltaThousandths,
        );
      }

      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: request.clientTxUuid,
              eventType: 'sync_set_conversion',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': request.clientTxUuid,
                'p_conversion_id': request.conversionId,
                'p_conversion_number': request.conversionNumber,
                'p_branch_id': request.branchId,
                'p_direction': request.direction,
                'p_set_product_id': request.setProductId,
                'p_quantity': request.quantityThousandths / 1000,
                'p_client_created_at':
                    request.clientCreatedAt.toUtc().toIso8601String(),
                'p_sync_protocol_version': 1,
                'p_items': [
                  {
                    'product_id': request.setProductId,
                    'role': 'set',
                    'quantity': request.quantityThousandths / 1000,
                  },
                  for (final line in recipe)
                    {
                      'product_id': line.componentProductId,
                      'role': 'component',
                      'quantity': (request.quantityThousandths *
                              line.qtyPerSetThousandths ~/
                              1000) /
                          1000,
                    },
                ],
              }),
              goodsPhysicallyMoved: const Value(true),
              createdAt: request.clientCreatedAt.toUtc(),
            ),
          );
    });

    return SetConversionResult(
      conversionId: request.conversionId,
      direction: request.direction,
      deltas: deltas,
    );
  }
}
