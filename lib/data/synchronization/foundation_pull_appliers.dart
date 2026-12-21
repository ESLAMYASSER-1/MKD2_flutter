import 'package:drift/drift.dart';

import '../local/phase1_db.dart';
import 'sync_engine.dart';

/// Pull appliers available in the foundation (more tables arrive with the full
/// Drift schema).
Map<String, PullRowApplier> foundationPullAppliers(Phase1Database db) => {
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
