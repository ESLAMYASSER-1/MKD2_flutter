import 'dart:convert';

import 'package:drift/drift.dart' show BooleanExpressionOperators, Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/local_stock_delta_ledger.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/remote/supabase_gateways.dart';
import 'package:shop_manager/data/synchronization/foundation_pull_appliers.dart';
import 'package:shop_manager/data/synchronization/sync_engine.dart';
import 'package:shop_manager/data/synchronization/sync_transport.dart';
import 'package:shop_manager/features/sales/application/invoice_balance_ledger.dart';
import 'package:shop_manager/features/sales/application/pos_credit_payment_service.dart';
import 'package:shop_manager/features/sales/application/pos_deposit_service.dart';
import 'package:shop_manager/features/sales/application/pos_invoice_cancel_service.dart';
import 'package:shop_manager/features/sales/application/pos_return_service.dart';
import 'package:shop_manager/features/suppliers/application/supplier_directory_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class _ScriptedTransport implements SyncTransport {
  _ScriptedTransport({
    this.onPush,
    this.onPull,
  });

  final Future<PushResult> Function(
    String eventType,
    Map<String, dynamic> payload,
  )? onPush;

  final Future<PullPage> Function(String table, int afterSyncSeq, int limit)?
      onPull;

  final List<String> pushedTxUuids = [];

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async {
    pushedTxUuids.add('${payload['p_client_tx_uuid'] ?? ''}');
    if (onPush != null) {
      return onPush!(eventType, payload);
    }
    return const PushResult.committed(committedServerSyncSeq: 1);
  }

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    if (onPull != null) {
      return onPull!(table, afterSyncSeq, limit);
    }
    return const PullPage(rows: []);
  }
}

Future<void> _seedBasics(Phase1Database db) async {
  final now = DateTime.utc(2026, 12, 24, 10, 0);
  await db.into(db.localBranches).insert(
        LocalBranchesCompanion.insert(
          id: 'b1',
          code: 'B1',
          name: 'Main',
          updatedAt: Value(now),
        ),
      );
  await db.into(db.localUserProfiles).insert(
        LocalUserProfilesCompanion.insert(
          id: 'u1',
          fullName: const Value('Cashier'),
          role: const Value('employee'),
          pinHash: const Value('h'),
          branchId: const Value('b1'),
          updatedAt: Value(now),
        ),
      );
  await db.into(db.localProducts).insert(
        LocalProductsCompanion.insert(
          id: 'p1',
          code: 'P1',
          name: 'Item 1',
          sellingPricePiasters: 10000,
          updatedAt: Value(now),
        ),
      );
  await db.into(db.localBranchStock).insert(
        LocalBranchStockCompanion.insert(
          branchId: 'b1',
          productId: 'p1',
          serverQuantityThousandths: const Value(10000), // 10 units
          updatedAt: Value(now),
        ),
      );
  await db.into(db.localCustomers).insert(
        LocalCustomersCompanion.insert(
          id: 'c1',
          name: const Value('Customer 1'),
          balancePiasters: const Value(5000),
          lastActivityAt: Value(now),
        ),
      );
  await db.into(db.localSuppliers).insert(
        LocalSuppliersCompanion.insert(
          id: 's1',
          name: const Value('Supplier 1'),
          balancePiasters: const Value(7000),
          lastActivityAt: Value(now),
        ),
      );
}

void main() {
  group('Step 2 Sync Audit Reproductions', () {
    test(
      'R1: failed branch_stock pull must NOT confirm local stock deltas via maxCursor of another table',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);

        final ledger = LocalStockDeltaLedger(db);
        await ledger.applyDelta(
          txUuid: 'tx-local-1',
          branchId: 'b1',
          productId: 'p1',
          qtyDeltaThousandths: -2000,
        );
        await db.into(db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: 'ob-local-1',
                clientTxUuid: 'tx-local-1',
                eventType: 'sync_sale',
                payloadJson: jsonEncode({'p_client_tx_uuid': 'tx-local-1'}),
                createdAt: DateTime.utc(2026, 12, 24, 10, 0),
              ),
            );

        final transport = _ScriptedTransport(
          onPush: (eventType, payload) async =>
              const PushResult.committed(committedServerSyncSeq: 500),
          onPull: (table, afterSyncSeq, limit) async {
            if (table == 'branch_stock') {
              throw Exception('Network drop mid-pull');
            }
            if (table == 'customers' && afterSyncSeq == 0) {
              return const PullPage(
                rows: [
                  PullRow(
                    table: 'customers',
                    syncSeq: 999,
                    data: {
                      'id': 'c1',
                      'name': 'Customer 1',
                      'balance_piasters': 5000,
                      'sync_seq': 999,
                    },
                  ),
                ],
              );
            }
            return const PullPage(rows: []);
          },
        );

        final engine = SyncEngine(
          db: db,
          transport: transport,
          appliers: foundationPullAppliers(db),
        );

        await engine.runOnce(tables: const ['branch_stock', 'customers']);

        final deltas = await db.select(db.localStockDeltas).get();
        expect(deltas, hasLength(1));
        expect(
          deltas.single.confirmed,
          isFalse,
          reason:
              'Local stock delta must remain unconfirmed when branch_stock pull failed',
        );
        final effective = await ledger.effectiveStock(
          serverQuantityThousandths: 10000,
          serverReservedThousandths: 0,
          branchId: 'b1',
          productId: 'p1',
        );
        expect(effective.effectiveSellableThousandths, 8000);
      },
    );

    test(
      'R2: infinite transient retry reaches bounded retry pause instead of retrying forever',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);

        await db.into(db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: 'ob-fail',
                clientTxUuid: 'tx-fail-1',
                eventType: 'sync_party',
                payloadJson: jsonEncode({'p_client_tx_uuid': 'tx-fail-1'}),
                createdAt: DateTime.utc(2026, 12, 24, 9, 0),
                retryCount: const Value(5), // already hit max retries
              ),
            );

        final transport = _ScriptedTransport(
          onPush: (eventType, payload) async =>
              const PushResult.transientError('503'),
        );
        final engine = SyncEngine(
          db: db,
          transport: transport,
          appliers: const {},
        );

        await engine.pushPending();
        final row = await (db.select(db.syncOutbox)
              ..where((t) => t.id.equals('ob-fail')))
            .getSingle();
        expect(
          row.status,
          isNot(OutboxDbStatus.pending),
          reason: 'Outbox row exceeding max retry threshold must stop auto-polling forever',
        );
      },
    );

    test(
      'R3: crash mid-pull-apply rolls back partial rows and does not advance cursor',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);

        final transport = _ScriptedTransport(
          onPull: (table, afterSyncSeq, limit) async {
            if (table == 'customers' && afterSyncSeq == 0) {
              return const PullPage(
                rows: [
                  PullRow(
                    table: 'customers',
                    syncSeq: 10,
                    data: {
                      'id': 'c-new-1',
                      'name': 'New Customer 1',
                      'sync_seq': 10,
                    },
                  ),
                  PullRow(
                    table: 'customers',
                    syncSeq: 11,
                    data: {
                      'id': 'c-crash',
                      'name': 'Crash Row',
                      'sync_seq': 11,
                    },
                  ),
                ],
              );
            }
            return const PullPage(rows: []);
          },
        );

        final baseAppliers = foundationPullAppliers(db);
        final engine = SyncEngine(
          db: db,
          transport: transport,
          appliers: {
            'customers': (row) async {
              if (row['id'] == 'c-crash') {
                throw StateError('Simulated crash mid-apply');
              }
              await baseAppliers['customers']!(row);
            },
          },
        );

        await expectLater(engine.pullTable('customers'), throwsStateError);

        final row1 = await (db.select(db.localCustomers)
              ..where((t) => t.id.equals('c-new-1')))
            .getSingleOrNull();
        final cursor = await (db.select(db.syncCursors)
              ..where((t) => t.tableKey.equals('customers')))
            .getSingleOrNull();

        expect(
          row1,
          isNull,
          reason:
              'Row 1 in a failing pull page must roll back cleanly so partial state never persists',
        );
        expect(cursor?.lastSyncSeq ?? 0, 0);
      },
    );

    test(
      'R4: cashbox_movements and payment_allocations reconcile without duplicating local rows on pull',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);

        final now = DateTime.utc(2026, 12, 24, 10, 5);
        await db.into(db.localCashboxShifts).insert(
              LocalCashboxShiftsCompanion.insert(
                id: 'shift-1',
                branchId: const Value('b1'),
                openedBy: const Value('u1'),
                openedAt: Value(now),
              ),
            );
        await db.into(db.localSalesInvoices).insert(
              LocalSalesInvoicesCompanion.insert(
                id: 'inv-1',
                clientTxUuid: 'tx-inv-1',
                invoiceNumber: 'INV-1',
                branchId: 'b1',
                customerId: const Value('c1'),
                employeeId: const Value('u1'),
                subtotalPiasters: const Value(5000),
                totalPiasters: 5000,
                paidPiasters: 0,
                remainingPiasters: const Value(5000),
                clientCreatedAt: now,
                syncSeq: const Value(10),
              ),
            );

        var seqId = 1;
        final payService = PosCreditPaymentService(
          db: db,
          newId: () => 'local-id-${seqId++}',
        );
        await payService.pay(
          PosCreditPaymentRequest(
            paymentId: 'pay-local-1',
            clientTxUuid: 'tx-pay-1',
            receiptNumber: 'RCPT-1',
            customerId: 'c1',
            branchId: 'b1',
            employeeId: 'u1',
            shiftId: 'shift-1',
            amountPiasters: 3000,
            paymentMethod: 'cash',
            clientCreatedAt: now,
            isOwnerDevice: true,
          ),
        );

        final appliers = foundationPullAppliers(db);
        // Server assigns its own row id for cashbox_movements & payment_allocations
        await appliers['cashbox_movements']!({
          'id': 'srv-cm-1',
          'client_tx_uuid': 'tx-pay-1',
          'branch_id': 'b1',
          'shift_id': 'shift-1',
          'payment_method': 'cash',
          'direction': 'in',
          'amount_piasters': 3000,
          'source_type': 'payment',
          'source_id': 'pay-local-1',
          'client_created_at': now.toIso8601String(),
          'sync_seq': 15,
        });
        await appliers['payment_allocations']!({
          'id': 'srv-alloc-1',
          'payment_id': 'pay-local-1',
          'invoice_id': 'inv-1',
          'amount_piasters': 3000,
          'sync_seq': 16,
        });

        final movements = await db.select(db.localCashboxMovements).get();
        final allocations = await db.select(db.localPaymentAllocations).get();
        expect(
          movements,
          hasLength(1),
          reason:
              'Pulled cashbox_movement matching local client_tx_uuid must update, not duplicate',
        );
        expect(
          allocations,
          hasLength(1),
          reason:
              'Pulled payment_allocation matching (payment_id, invoice_id) must update, not duplicate',
        );
      },
    );

    test(
      'R5: deposit create includes p_invoice_id and cancel sets dependsOnTxUuid + p_client_tx_uuid',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);
        final now = DateTime.utc(2026, 12, 24, 10, 10);

        var seqId = 1;
        final depositService = PosDepositService(
          db: db,
          newId: () => 'dep-id-${seqId++}',
        );
        await depositService.createDeposit(
          PosDepositRequest(
            invoiceId: 'dep-inv-1',
            clientTxUuid: 'tx-dep-1',
            invoiceNumber: 'DEP-1',
            branchId: 'b1',
            employeeId: 'u1',
            customerId: 'c1',
            lines: const [
              DepositLineInput(
                productId: 'p1',
                productCode: 'P1',
                productName: 'Item 1',
                quantityThousandths: 2000,
                unitPricePiasters: 10000,
              ),
            ],
            depositPaidPiasters: 5000,
            clientCreatedAt: now,
            isOwnerDevice: true,
          ),
        );

        await depositService.cancel(
          PosDepositCancelRequest(
            invoiceId: 'dep-inv-1',
            branchId: 'b1',
            employeeId: 'u1',
            clientCreatedAt: now,
            refundPaymentMethod: 'cash',
            reason: 'test',
            isOwnerDevice: true,
          ),
        );

        final outbox = await db.select(db.syncOutbox).get();
        final createRow = outbox.firstWhere((r) => r.eventType == 'sync_sale');
        final createPayload =
            jsonDecode(createRow.payloadJson) as Map<String, Object?>;
        expect(createPayload['p_invoice_id'], 'dep-inv-1');

        final cancelRow =
            outbox.firstWhere((r) => r.eventType == 'sync_deposit_cancel');
        final cancelPayload =
            jsonDecode(cancelRow.payloadJson) as Map<String, Object?>;
        expect(cancelRow.dependsOnTxUuid, 'tx-dep-1');
        expect(cancelPayload['p_client_tx_uuid'], cancelRow.clientTxUuid);
      },
    );

    test(
      'R6: invoice and supplier open balances must NOT double-subtract server-updated paid amounts',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);
        final now = DateTime.utc(2026, 12, 24, 10, 15);

        // Server pushed invoice updated after 3000 collection -> paid=3000, remaining=2000
        await db.into(db.localSalesInvoices).insert(
              LocalSalesInvoicesCompanion.insert(
                id: 'inv-synced',
                clientTxUuid: 'tx-inv-synced',
                invoiceNumber: 'INV-SYNCED',
                branchId: 'b1',
                customerId: const Value('c1'),
                employeeId: const Value('u1'),
                subtotalPiasters: const Value(5000),
                totalPiasters: 5000,
                paidPiasters: 3000,
                remainingPiasters: const Value(2000),
                clientCreatedAt: now,
                syncSeq: const Value(25),
              ),
            );
        await db.into(db.localSalesPayments).insert(
              LocalSalesPaymentsCompanion.insert(
                id: 'pay-synced',
                clientTxUuid: const Value('tx-pay-synced'),
                receiptNumber: const Value('RCPT-SYNCED'),
                customerId: const Value('c1'),
                branchId: const Value('b1'),
                employeeId: const Value('u1'),
                amountPiasters: const Value(3000),
                paymentMethod: const Value('cash'),
                clientCreatedAt: Value(now),
                syncSeq: const Value(25),
              ),
            );
        await db.into(db.localPaymentAllocations).insert(
              LocalPaymentAllocationsCompanion.insert(
                id: 'alloc-synced',
                paymentId: 'pay-synced',
                invoiceId: const Value('inv-synced'),
                amountPiasters: const Value(3000),
                syncSeq: const Value(25),
              ),
            );

        final inv = await (db.select(db.localSalesInvoices)
              ..where((t) => t.id.equals('inv-synced')))
            .getSingle();
        expect(
          await openAmountOf(db, inv),
          2000,
          reason:
              'Open amount must equal remaining 2000 instead of double-subtracting allocation',
        );

        // Server pushed purchase updated after 2000 supplier payment -> total=7000, paid=5000
        await db.into(db.localPurchases).insert(
              LocalPurchasesCompanion.insert(
                id: 'pur-synced',
                clientTxUuid: const Value('tx-pur-synced'),
                purchaseNumber: const Value('PUR-1'),
                branchId: const Value('b1'),
                supplierId: const Value('s1'),
                employeeId: const Value('u1'),
                totalPiasters: const Value(7000),
                paidPiasters: const Value(5000),
                paymentMethod: const Value('cash'),
                clientCreatedAt: Value(now),
                syncSeq: const Value(30),
              ),
            );
        await db.into(db.localSupplierPayments).insert(
              LocalSupplierPaymentsCompanion.insert(
                id: 'spay-synced',
                clientTxUuid: const Value('tx-spay-synced'),
                paymentNumber: const Value('SPAY-1'),
                supplierId: const Value('s1'),
                branchId: const Value('b1'),
                employeeId: const Value('u1'),
                amountPiasters: const Value(2000),
                paymentMethod: const Value('cash'),
                clientCreatedAt: Value(now),
                syncSeq: const Value(30),
              ),
            );
        await db.into(db.localSupplierPaymentAllocations).insert(
              LocalSupplierPaymentAllocationsCompanion.insert(
                id: 'salloc-synced',
                paymentId: 'spay-synced',
                purchaseId: 'pur-synced',
                amountPiasters: const Value(2000),
                syncSeq: const Value(30),
              ),
            );

        final outstanding =
            await SupplierDirectoryService(db: db).outstandingBySupplier();
        expect(
          outstanding['s1'],
          2000,
          reason:
              'Supplier outstanding must be 2000 (7000 - 5000), not 0 from double subtraction',
        );
      },
    );

    test(
      'R7: PGRST301 JWT expiry and 503 gateway errors map as transient, 426 stays upgradeRequired',
      () {
        final jwtErr = mapPostgrestException(
          const PostgrestException(message: 'JWT expired', code: 'PGRST301'),
        );
        expect(jwtErr.transient, isTrue);

        final gatewayErr = mapPostgrestException(
          const PostgrestException(message: 'Service Unavailable', code: '503'),
        );
        expect(gatewayErr.transient, isTrue);

        final gateErr = mapPostgrestException(
          const PostgrestException(
            message: '426 upgrade required',
            code: '426',
          ),
        );
        expect(gateErr.upgradeRequired, isTrue);
        expect(gateErr.transient, isFalse);
      },
    );

    test(
      'R8: foundationPullAppliers includes missing core operational and conflict tables',
      () {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        final appliers = foundationPullAppliers(db);
        for (final table in const [
          'expenses',
          'quotations',
          'quotation_items',
          'branch_transfers',
          'branch_transfer_items',
          'deliveries',
          'delivery_items',
          'inventory_adjustments',
          'inventory_adjustment_items',
          'set_conversions',
          'set_conversion_items',
          'cashbox_transfers',
          'plumber_payouts',
          'driver_payouts',
          'owner_reimbursements',
          'stock_movements',
          'sync_conflicts',
        ]) {
          expect(
            appliers.containsKey(table),
            isTrue,
            reason: 'Missing applier for $table',
          );
        }
      },
    );

    test(
      'R9: PosInvoiceCancelService sets dependsOnTxUuid linking to original sale tx',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);
        final now = DateTime.utc(2026, 12, 24, 10, 20);
        await db.into(db.localSalesInvoices).insert(
              LocalSalesInvoicesCompanion.insert(
                id: 'inv-orig',
                clientTxUuid: 'tx-inv-orig',
                invoiceNumber: 'INV-ORIG',
                branchId: 'b1',
                employeeId: const Value('u1'),
                subtotalPiasters: const Value(10000),
                totalPiasters: 10000,
                paidPiasters: 10000,
                remainingPiasters: const Value(0),
                clientCreatedAt: now,
              ),
            );
        await db.into(db.localSalesInvoiceItems).insert(
              LocalSalesInvoiceItemsCompanion.insert(
                id: 'line-orig',
                invoiceId: 'inv-orig',
                productId: 'p1',
                qtyThousandths: 1000,
                unitPricePiasters: 10000,
                lineTotalPiasters: 10000,
              ),
            );

        var seq = 1;
        final cancelSvc =
            PosInvoiceCancelService(db: db, newId: () => 'rev-item-${seq++}');
        await cancelSvc.cancel(
          PosInvoiceCancelRequest(
            invoiceId: 'inv-orig',
            reversalInvoiceId: 'inv-rev',
            clientTxUuid: 'tx-inv-rev',
            branchId: 'b1',
            employeeId: 'u1',
            clientCreatedAt: now,
            isOwnerDevice: true,
            canCancelInvoice: true,
          ),
        );
        final outbox = await db.select(db.syncOutbox).get();
        final revRow =
            outbox.firstWhere((r) => r.clientTxUuid == 'tx-inv-rev');
        expect(revRow.dependsOnTxUuid, 'tx-inv-orig');
      },
    );

    test(
      'R10: 1200 sale / 800 paid / 400 remaining + 320 return leaves 80 open before AND after sync',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);
        final now = DateTime.utc(2026, 12, 24, 11, 0);

        await db.into(db.localCashboxShifts).insert(
              LocalCashboxShiftsCompanion.insert(
                id: 'shift-1',
                branchId: const Value('b1'),
                openedBy: const Value('u1'),
                openedAt: Value(now),
              ),
            );
        await (db.update(db.localCustomers)..where((t) => t.id.equals('c1')))
            .write(const LocalCustomersCompanion(balancePiasters: Value(40000)));
        await db.into(db.localSalesInvoices).insert(
              LocalSalesInvoicesCompanion.insert(
                id: 'inv-1200',
                clientTxUuid: 'tx-inv-1200',
                invoiceNumber: 'POS-1200',
                branchId: 'b1',
                customerId: const Value('c1'),
                employeeId: const Value('u1'),
                subtotalPiasters: const Value(120000),
                totalPiasters: 120000,
                paidPiasters: 80000,
                remainingPiasters: const Value(40000),
                clientCreatedAt: now,
                syncSeq: const Value(10),
              ),
            );
        await db.into(db.localSalesInvoiceItems).insert(
              LocalSalesInvoiceItemsCompanion.insert(
                id: 'line-1200',
                invoiceId: 'inv-1200',
                productId: 'p1',
                qtyThousandths: 15000, // 15 units * 80.00 = 1200.00
                unitPricePiasters: 8000,
                lineTotalPiasters: 120000,
                syncSeq: const Value(10),
              ),
            );

        var seq = 1;
        final retSvc = PosReturnService(db: db, newId: () => 'ret-${seq++}');
        final ret = await retSvc.createReturn(
          PosReturnRequest(
            returnId: 'ret-320',
            clientTxUuid: 'tx-ret-320',
            returnNumber: 'RET-320',
            originalInvoiceId: 'inv-1200',
            branchId: 'b1',
            employeeId: 'u1',
            lines: const [
              PosReturnLineInput(
                invoiceItemId: 'line-1200',
                productId: 'p1',
                productName: 'Item 1',
                quantityThousandths: 4000, // 4 * 80.00 = 320.00
              ),
            ],
            refundPaymentMethod: 'cash',
            clientCreatedAt: now,
          ),
        );
        expect(ret.debtReducedPiasters, 32000);
        expect(ret.cashRefundPiasters, 0);

        final invBefore = await (db.select(db.localSalesInvoices)
              ..where((t) => t.id.equals('inv-1200')))
            .getSingle();
        expect(await openAmountOf(db, invBefore), 8000);

        // Simulate server pull after debt-first RPC commit:
        final appliers = foundationPullAppliers(db);
        await appliers['sales_invoices']!({
          'id': 'inv-1200',
          'client_tx_uuid': 'tx-inv-1200',
          'invoice_number': 'POS-1200',
          'branch_id': 'b1',
          'customer_id': 'c1',
          'employee_id': 'u1',
          'sale_type': 'standard',
          'status': 'posted',
          'subtotal_piasters': 120000,
          'discount_piasters': 0,
          'total_piasters': 120000,
          'paid_piasters': 80000,
          'remaining_piasters': 8000,
          'client_created_at': now.toIso8601String(),
          'sync_seq': 20,
        });
        await appliers['sales_returns']!({
          'id': 'ret-320',
          'client_tx_uuid': 'tx-ret-320',
          'return_number': 'RET-320',
          'original_invoice_id': 'inv-1200',
          'receiving_branch_id': 'b1',
          'employee_id': 'u1',
          'status': 'posted',
          'refund_payment_method': 'cash',
          'total_return_piasters': 32000,
          'debt_reduced_piasters': 32000,
          'cash_refund_piasters': 0,
          'client_created_at': now.toIso8601String(),
          'sync_seq': 20,
        });

        final invAfter = await (db.select(db.localSalesInvoices)
              ..where((t) => t.id.equals('inv-1200')))
            .getSingle();
        expect(await openAmountOf(db, invAfter), 8000);
      },
    );

    test(
      'R11: cashbox_shifts pull handles jsonb Map values for electronic_totals_json',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);
        final appliers = foundationPullAppliers(db);
        await appliers['cashbox_shifts']!({
          'id': 'shift-jsonb',
          'branch_id': 'b1',
          'opened_by': 'u1',
          'status': 'closed',
          'opening_cash_piasters': 10000,
          'electronic_totals_json': <String, dynamic>{'instapay': 5000},
          'sync_seq': 42,
        });
        final row = await (db.select(db.localCashboxShifts)
              ..where((t) => t.id.equals('shift-jsonb')))
            .getSingle();
        expect(jsonDecode(row.electronicTotalsJson), {'instapay': 5000});
      },
    );

    test(
      'R12: 27 in stock, sell 7 -> sync confirms delta even when RPC sync_seq > branch_stock.sync_seq (shows 20, not 13)',
      () async {
        final db = Phase1Database(NativeDatabase.memory());
        addTearDown(db.close);
        await _seedBasics(db);
        await (db.update(db.localBranchStock)
              ..where((t) => t.branchId.equals('b1') & t.productId.equals('p1')))
            .write(
          const LocalBranchStockCompanion(
            serverQuantityThousandths: Value(27000),
          ),
        );

        final ledger = LocalStockDeltaLedger(db);
        await ledger.applyDelta(
          txUuid: 'tx-sell-7',
          branchId: 'b1',
          productId: 'p1',
          qtyDeltaThousandths: -7000,
        );
        await db.into(db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: 'ob-sell-7',
                clientTxUuid: 'tx-sell-7',
                eventType: 'sync_sale',
                payloadJson: jsonEncode({'p_client_tx_uuid': 'tx-sell-7'}),
                createdAt: DateTime.utc(2026, 12, 24, 12, 0),
              ),
            );

        final transport = _ScriptedTransport(
          // Server RPC returns 107 (after journal_lines), while branch_stock row got 100
          onPush: (eventType, payload) async =>
              const PushResult.committed(committedServerSyncSeq: 107),
          onPull: (table, afterSyncSeq, limit) async {
            if (table == 'branch_stock' && afterSyncSeq < 100) {
              return const PullPage(
                rows: [
                  PullRow(
                    table: 'branch_stock',
                    syncSeq: 100,
                    data: {
                      'branch_id': 'b1',
                      'product_id': 'p1',
                      'quantity': 20,
                      'reserved_qty': 0,
                      'sync_seq': 100,
                    },
                  ),
                ],
              );
            }
            return const PullPage(rows: []);
          },
        );

        final engine = SyncEngine(
          db: db,
          transport: transport,
          appliers: foundationPullAppliers(db),
        );
        await engine.runOnce(tables: const ['branch_stock']);

        final bs = await (db.select(db.localBranchStock)
              ..where((t) => t.branchId.equals('b1') & t.productId.equals('p1')))
            .getSingle();
        final effective = await ledger.effectiveStock(
          serverQuantityThousandths: bs.serverQuantityThousandths,
          serverReservedThousandths: bs.serverReservedQtyThousandths,
          branchId: 'b1',
          productId: 'p1',
        );
        expect(effective.effectiveSellableThousandths, 20000);
      },
    );
  });
}
