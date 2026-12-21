import 'package:drift/drift.dart';

import '../local/phase1_db.dart';
import 'sync_engine.dart';

/// Pull appliers available in the foundation (more tables arrive with the full
/// Drift schema).
int _thousandths(Object? value) {
  if (value is num) return (value * 1000).round();
  return ((double.tryParse('${value ?? 0}') ?? 0) * 1000).round();
}

Map<String, PullRowApplier> foundationPullAppliers(Phase1Database db) => {
      'products': (row) async {
        await db.into(db.localProducts).insertOnConflictUpdate(
              LocalProductsCompanion.insert(
                id: row['id'] as String,
                code: row['code'] as String,
                name: row['name'] as String,
                sellingPricePiasters:
                    (row['selling_price_piasters'] as num).toInt(),
                category: Value(row['category'] as String? ?? 'عام'),
                unit: Value(row['unit'] as String? ?? 'قطعة'),
                contractorPricePiasters: Value(
                  (row['contractor_price_piasters'] as num?)?.toInt() ?? 0,
                ),
                isSet: Value(row['is_set'] == true),
                brand: Value(row['brand'] as String?),
                manufacturer: Value(row['manufacturer'] as String?),
                description: Value(row['description'] as String?),
                color: Value(row['color'] as String?),
                size: Value(row['size'] as String?),
                model: Value(row['model'] as String?),
                defaultWarrantyMonths: Value(
                  (row['default_warranty_months'] as num?)?.toInt() ?? 0,
                ),
                minStockThousandths:
                    Value(_thousandths(row['min_stock'] ?? 0)),
                isActive: Value(row['is_active'] != false),
                syncSeq: Value((row['sync_seq'] as num?)?.toInt() ?? 0),
              ),
            );
      },
      'branch_stock': (row) async {
        await db.into(db.localBranchStock).insertOnConflictUpdate(
              LocalBranchStockCompanion.insert(
                branchId: row['branch_id'] as String,
                productId: row['product_id'] as String,
                serverQuantityThousandths:
                    Value(_thousandths(row['quantity'])),
                serverReservedQtyThousandths:
                    Value(_thousandths(row['reserved_qty'] ?? 0)),
                syncSeq: Value((row['sync_seq'] as num?)?.toInt() ?? 0),
              ),
            );
      },
      'sales_invoices': (row) async {
        final createdAt = row['client_created_at'];
        await db.into(db.localSalesInvoices).insertOnConflictUpdate(
              LocalSalesInvoicesCompanion(
                id: Value(row['id'] as String),
                clientTxUuid: Value(row['client_tx_uuid'] as String),
                invoiceNumber: Value(row['invoice_number'] as String),
                branchId: Value(row['branch_id'] as String),
                totalPiasters:
                    Value((row['total_piasters'] as num).toInt()),
                paidPiasters: Value((row['paid_piasters'] as num).toInt()),
                syncStatus: const Value('synced'),
                clientCreatedAt: Value(
                  createdAt is DateTime
                      ? createdAt
                      : DateTime.parse(createdAt as String),
                ),
              ),
            );
      },
    };
