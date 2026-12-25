import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/synchronization/foundation_pull_appliers.dart';
import 'package:shop_manager/data/synchronization/sync_engine.dart';
import 'package:shop_manager/data/synchronization/sync_transport.dart';

PullRow pullRow(String table, int seq, Map<String, Object?> data) =>
    PullRow(table: table, syncSeq: seq, data: data);

Map<String, Object?> obj(Map<String, Object?> overrides) =>
    Map<String, Object?>.from(overrides);

/// Transport that serves the configured rows after the given cursor
/// (rows with `sync_seq <= afterSyncSeq` are filtered out).
class SeqAwareTransport implements SyncTransport {
  final Map<String, List<PullRow>> tableRows;
  SeqAwareTransport(this.tableRows);

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async =>
      const PushResult.committed(committedServerSyncSeq: 1);

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    final all = [...(tableRows[table] ?? const <PullRow>[])];
    all.sort((a, b) => a.syncSeq.compareTo(b.syncSeq));
    final remaining = all.where((r) => r.syncSeq > afterSyncSeq).toList();
    final page = remaining.take(limit).toList();
    return PullPage(rows: page, hasMore: remaining.length > page.length);
  }
}

/// Transport whose first pull returns [firstPage] and every later pull
/// returns [laterPage] (used to simulate a server that re-sends a row at
/// the page boundary).
class DupBoundaryTransport implements SyncTransport {
  final Map<String, List<PullRow>> firstPage;
  final Map<String, List<PullRow>> laterPage;
  DupBoundaryTransport({required this.firstPage, required this.laterPage});

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async =>
      const PushResult.committed(committedServerSyncSeq: 1);

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    if (afterSyncSeq == 0) {
      return PullPage(
        rows: [...(firstPage[table] ?? const <PullRow>[])],
        hasMore: true,
      );
    }
    return PullPage(
      rows: [...(laterPage[table] ?? const <PullRow>[])],
      hasMore: false,
    );
  }
}

class ThrowingPullTransport implements SyncTransport {
  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async =>
      const PushResult.committed(committedServerSyncSeq: 1);

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async {
    throw StateError('pull boom');
  }
}

class OutboxTransport implements SyncTransport {
  final Map<String, PushResult> results;
  OutboxTransport(this.results);

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async {
    final tx = payload['tx'] as String;
    return results[tx] ??
        const PushResult.committed(committedServerSyncSeq: 1);
  }

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async => const PullPage(rows: [], hasMore: false);
}

void main() {
  late Phase1Database db;

  setUp(() => db = Phase1Database(NativeDatabase.memory()));
  tearDown(() => db.close());

  group('pull page handling', () {
    test('rows sharing a sync_seq in one page are all applied', () async {
      final applied = <String>[];
      final transport = SeqAwareTransport({
        'products': [
          pullRow('products', 1, obj({'id': 'A'})),
          pullRow('products', 1, obj({'id': 'B'})),
        ],
      });
      final engine = SyncEngine(
        db: db,
        transport: transport,
        appliers: {
          'products': (row) async => applied.add(row['id'] as String),
        },
      );

      final report = await engine.pullTable('products');
      expect(applied, ['A', 'B']);
      expect(report.cursor, 1);
    });

    test('a row re-sent at the page boundary is skipped, newer row applied',
        () async {
      final applied = <String>[];
      final transport = DupBoundaryTransport(
        firstPage: {
          'products': [pullRow('products', 1, obj({'id': 'A'}))],
        },
        laterPage: {
          'products': [
            pullRow('products', 1, obj({'id': 'A'})),
            pullRow('products', 2, obj({'id': 'B'})),
          ],
        },
      );
      final engine = SyncEngine(
        db: db,
        transport: transport,
        appliers: {
          'products': (row) async => applied.add(row['id'] as String),
        },
      );

      final report = await engine.pullTable('products');
      expect(applied, ['A', 'B']);
      expect(report.cursor, 2);
    });

    test('a pull that throws is reported with an error and cursor -1',
        () async {
      final engine = SyncEngine(
        db: db,
        transport: ThrowingPullTransport(),
        appliers: const {},
      );
      final report = await engine.runOnce(tables: ['branches']);
      expect(report.pulls, hasLength(1));
      expect(report.pulls.single.error, isNotNull);
      expect(report.pulls.single.cursor, -1);
      expect(await db.select(db.syncCursors).get(), isEmpty);
    });
  });

  group('outbox dependency statuses', () {
    Future<void> insertOutbox(
      Phase1Database db, {
      required String id,
      required String tx,
      String? dependsOn,
      String status = 'pending',
      int minute = 0,
    }) async {
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: id,
              clientTxUuid: tx,
              dependsOnTxUuid: Value(dependsOn),
              eventType: 'sync_document',
              payloadJson: jsonEncode({'tx': tx}),
              status: Value(status),
              createdAt: DateTime.utc(2026, 12, 21, 10, minute),
            ),
          );
    }

    test('persisted rejected/voided rows block dependents; transient blocks '
        'until it commits', () async {
      await insertOutbox(
          db, id: 'o1', tx: 'txA', status: 'rejected_review', minute: 0);
      await insertOutbox(db, id: 'o2', tx: 'txB', dependsOn: 'txA', minute: 1);
      await insertOutbox(db, id: 'o3', tx: 'txE', minute: 2);
      await insertOutbox(db, id: 'o4', tx: 'txD', dependsOn: 'txE', minute: 3);
      await insertOutbox(db, id: 'o5', tx: 'txC', minute: 4);

      final transport = OutboxTransport({
        'txC': const PushResult.committed(committedServerSyncSeq: 1),
        'txE': const PushResult.transientError('timeout'),
      });
      final engine = SyncEngine(db: db, transport: transport, appliers: const {});

      final report = await engine.pushPending();
      expect(report.pushed, 1); // txC
      expect(report.held, 2); // txB (txA rejected), txD (txE transient)
      expect(report.transientErrors, 1); // txE
      final statuses = {
        for (final r in await db.select(db.syncOutbox).get())
          r.clientTxUuid: r.status,
      };
      expect(statuses['txA'], OutboxDbStatus.rejectedReview);
      expect(statuses['txB'], OutboxDbStatus.heldDependency);
      expect(statuses['txC'], OutboxDbStatus.synced);
      expect(statuses['txD'], OutboxDbStatus.heldDependency);
      expect(statuses['txE'], OutboxDbStatus.pending);

      // txE commits: txD unblocks.
      final transport2 = OutboxTransport({
        'txE': const PushResult.committed(committedServerSyncSeq: 2),
      });
      final engine2 = SyncEngine(db: db, transport: transport2, appliers: const {});
      final report2 = await engine2.pushPending();
      expect(report2.pushed, 2); // txE then txD
      expect(report2.held, 1); // txB still blocked by txA
    });
  });

  group('server/local id relinking', () {
    test('pulled invoice and item relink to the local ids', () async {
      await db.into(db.localSalesInvoices).insert(
            LocalSalesInvoicesCompanion.insert(
              id: 'LOCAL-INV',
              clientTxUuid: 'TX-1',
              invoiceNumber: 'INV-1',
              branchId: 'B1',
              totalPiasters: 1000,
              paidPiasters: 0,
              clientCreatedAt: DateTime.utc(2026, 12, 22),
            ),
          );
      await db.into(db.localSalesInvoiceItems).insert(
            LocalSalesInvoiceItemsCompanion.insert(
              id: 'LOCAL-ITEM',
              invoiceId: 'LOCAL-INV',
              productId: 'P1',
              qtyThousandths: 2000,
              unitPricePiasters: 500,
              lineTotalPiasters: 1000,
            ),
          );

      final appliers = foundationPullAppliers(db);
      final invoiceApplier = appliers['sales_invoices']!;
      await invoiceApplier({
        'id': 'SERVER-INV',
        'client_tx_uuid': 'TX-1',
        'invoice_number': 'INV-1',
        'branch_id': 'B1',
        'total_piasters': 1000,
        'paid_piasters': 0,
        'sync_seq': 5,
      });
      final itemApplier = appliers['sales_invoice_items']!;
      await itemApplier({
        'id': 'SERVER-ITEM',
        'invoice_id': 'SERVER-INV',
        'product_id': 'P1',
        'quantity': 2,
        'unit_price_piasters': 500,
        'line_total_piasters': 1000,
        'sync_seq': 6,
      });

      final invoices = await db.select(db.localSalesInvoices).get();
      expect(invoices.single.id, 'LOCAL-INV');
      final items = await db.select(db.localSalesInvoiceItems).get();
      expect(items.single.id, 'LOCAL-ITEM');
      final maps = await db.select(db.localSyncIdMap).get();
      expect(
        maps.map((m) => '${m.entityType}:${m.serverId}'),
        containsAll([
          'sales_invoices:SERVER-INV',
          'sales_invoice_items:SERVER-ITEM',
        ]),
      );
    });
  });

  group('metadata preservation for purchases and journal', () {
    test('a pulled purchase keeps local reversal metadata', () async {
      final reversalAt = DateTime.utc(2026, 12, 20);
      await db.into(db.localPurchases).insert(
            LocalPurchasesCompanion.insert(
              id: 'PUR1',
              status: const Value('received'),
              paymentSource: const Value('cashbox'),
              subtotalPiasters: const Value(1000),
              discountPiasters: const Value(0),
              taxPiasters: const Value(0),
              totalPiasters: const Value(1000),
              paidPiasters: const Value(0),
              reversalOf: const Value('REV-X'),
              reversedBy: const Value('U1'),
              reversedAt: Value(reversalAt),
              reversalReason: const Value('why'),
            ),
          );
      final appliers = foundationPullAppliers(db);
      final purchaseApplier = appliers['purchases']!;
      await purchaseApplier({
        'id': 'PUR1',
        'client_tx_uuid': 'TX-P',
        'purchase_number': 'PUR-1',
        'branch_id': 'B1',
        'status': 'received',
        'sync_seq': 5,
      });

      final rows = await db.select(db.localPurchases).get();
      expect(rows.single.reversalOf, 'REV-X');
      expect(rows.single.reversedBy, 'U1');
      expect(rows.single.reversedAt!.toUtc(), reversalAt);
      expect(rows.single.reversalReason, 'why');
    });

    test('a pulled journal entry relinks to the local entry and keeps '
        'local presentation flags', () async {
      await db.into(db.localPurchases).insert(
            LocalPurchasesCompanion.insert(
              id: 'PUR1',
              status: const Value('received'),
              paymentSource: const Value('cashbox'),
              subtotalPiasters: const Value(1000),
              discountPiasters: const Value(0),
              taxPiasters: const Value(0),
              totalPiasters: const Value(1000),
              paidPiasters: const Value(0),
            ),
          );
      await db.into(db.localJournalEntries).insert(
            LocalJournalEntriesCompanion.insert(
              id: 'E1',
              branchId: const Value('B1'),
              referenceType: const Value('purchase'),
              referenceId: const Value('PUR1'),
              description: const Value('local desc'),
              isLatePeriodAdjustment: const Value(true),
              excludeFromPeriodReports: const Value(false),
              syncSeq: const Value(0),
            ),
          );
      await db.into(db.localJournalLines).insert(
            LocalJournalLinesCompanion.insert(
              id: 'L1',
              entryId: 'E1',
              accountCode: '1301',
              debitPiasters: const Value(1000),
              creditPiasters: const Value(0),
              syncSeq: const Value(0),
            ),
          );

      final appliers = foundationPullAppliers(db);
      final entryApplier = appliers['journal_entries']!;
      await entryApplier({
        'id': 'SE1',
        'reference_type': 'purchase',
        'reference_id': 'PUR1',
        'branch_id': 'B1',
        'description': 'server desc',
        'created_by': 'U1',
        'is_late_period_adjustment': false,
        'exclude_from_period_reports': false,
        'sync_seq': 6,
      });
      final lineApplier = appliers['journal_lines']!;
      await lineApplier({
        'id': 'SL1',
        'entry_id': 'SE1',
        'account_code': '1301',
        'debit_piasters': 1000,
        'credit_piasters': 0,
        'sync_seq': 7,
      });

      final entries = await db.select(db.localJournalEntries).get();
      expect(entries.single.id, 'E1');
      expect(entries.single.isLatePeriodAdjustment, isTrue);
      expect(entries.single.description, 'server desc');
      final lines = await db.select(db.localJournalLines).get();
      expect(lines.single.id, 'L1');
      expect(lines.single.entryId, 'E1');
      expect(lines.single.syncSeq, 7);
    });
  });
}
