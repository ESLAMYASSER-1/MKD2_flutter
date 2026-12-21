import 'dart:convert';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/remote/remote_gateway.dart';
import 'package:shop_manager/data/synchronization/conflict_mapper.dart';
import 'package:shop_manager/data/synchronization/daily_count_audit.dart';
import 'package:shop_manager/data/synchronization/supabase_sync_transport.dart';
import 'package:shop_manager/data/synchronization/sync_conflict_repository.dart';
import 'package:shop_manager/data/synchronization/sync_engine.dart';
import 'package:shop_manager/data/synchronization/sync_transport.dart';
import 'package:shop_manager/features/settings/domain/version_gate.dart';

class _FakeRpc implements RemoteRpcGateway {
  Object? Function(String name, Map<String, dynamic> params)? handler;

  @override
  Future<Object?> call(String rpcName, Map<String, dynamic> params) async =>
      handler?.call(rpcName, params);
}

class _FakeTables implements RemoteTableGateway {
  @override
  Future<List<Map<String, Object?>>> selectAfter({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async =>
      const [];
}

class _FakeTransport implements SyncTransport {
  final List<String> pushed = [];
  final List<PushResult> results;

  _FakeTransport(this.results);

  @override
  Future<PushResult> push({
    required String eventType,
    required Map<String, dynamic> payload,
  }) async {
    pushed.add(eventType);
    return results.length > pushed.length - 1
        ? results[pushed.length - 1]
        : const PushResult.committed(committedServerSyncSeq: 1);
  }

  @override
  Future<PullPage> pull({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async =>
      const PullPage(rows: []);
}

class _FakeCounts implements RemoteRecordCountGateway {
  final Map<String, int> counts;

  _FakeCounts(this.counts);

  @override
  Future<Map<String, int>> countByTable() async => counts;
}

void main() {
  group('Version gate', () {
    test('unknown server config allows the client', () {
      final decision = evaluateVersionGate(
        clientSyncProtocolVersion: 1,
        clientAppVersion: '1.0.0',
      );
      expect(decision.upgradeRequired, isFalse);
    });

    test('old protocol or old app version requires an upgrade and keeps outbox', () {
      const server = ServerVersionConfig(
        minSyncProtocolVersion: 2,
        minAppVersion: '1.2.10',
      );
      final protocol = evaluateVersionGate(
        clientSyncProtocolVersion: 1,
        clientAppVersion: '1.2.10',
        server: server,
      );
      expect(protocol.upgradeRequired, isTrue);
      expect(protocol.keepOutboxIntact, isTrue);
      expect(protocol.canContinueReading, isTrue);
      expect(protocol.messageAr, contains('تحديث'));

      final app = evaluateVersionGate(
        clientSyncProtocolVersion: 2,
        clientAppVersion: '1.2.9',
        server: server,
      );
      expect(app.upgradeRequired, isTrue);

      final ok = evaluateVersionGate(
        clientSyncProtocolVersion: 2,
        clientAppVersion: '1.2.10',
        server: server,
      );
      expect(ok.upgradeRequired, isFalse);
    });

    test('numeric version comparison', () {
      expect(compareAppVersions('1.2.10', '1.2.9'), 1);
      expect(compareAppVersions('1.2', '1.2.0'), 0);
      expect(compareAppVersions('2.0', '10.0'), -1);
      expect(compareAppVersions('1.2.3+4', '1.2.3'), 0);
    });
  });

  group('Conflict mapper', () {
    final createdAt = DateTime.utc(2026, 12, 21, 10);

    test('only rejections become conflicts', () {
      for (final result in const [
        PushResult.committed(committedServerSyncSeq: 1),
        PushResult.transientError('timeout'),
        PushResult.upgradeRequired(),
      ]) {
        expect(
          conflictFromPushResult(
            id: 'c1',
            clientTxUuid: 'tx1',
            result: result,
            createdAt: createdAt,
          ),
          isNull,
        );
      }
      final rejected = conflictFromPushResult(
        id: 'c1',
        clientTxUuid: 'tx1',
        result: const PushResult.rejected(
          conflictType: 'quotation_already_converted',
          errorCode: 'rejected',
        ),
        createdAt: createdAt,
      );
      expect(rejected!.conflictType, 'quotation_already_converted');
      expect(rejected.payload['error_code'], 'rejected');

      final unknown = conflictFromPushResult(
        id: 'c2',
        clientTxUuid: 'tx2',
        result: const PushResult.rejected(),
        createdAt: createdAt,
      );
      expect(unknown!.conflictType, 'rejected_operation');
    });

    test('parses server rows and applies Owner resolutions', () {
      final record = syncConflictFromRow({
        'id': 'c1',
        'conflict_type': 'duplicate_return',
        'client_tx_uuid': 'tx1',
        'branch_id': 'B1',
        'payload': {'qty': 5},
        'status': 'pending',
        'created_at': '2026-12-21T10:00:00Z',
      });
      expect(record, isNotNull);
      expect(record!.payload['qty'], 5);

      final retry = resolveConflict(
        conflict: record,
        action: ConflictResolutionAction.retry,
        nowUtc: createdAt,
        notes: 'retry it',
        resolvedBy: 'owner',
      );
      expect(retry.outboxAction, 'retry_pending');
      expect(retry.record.status, SyncConflictStatus.resolved);
      expect(retry.record.resolutionNotes, 'retry it');

      final voided = resolveConflict(
        conflict: record,
        action: ConflictResolutionAction.voidDependency,
        nowUtc: createdAt,
      );
      expect(voided.outboxAction, 'void_dependency');

      final ignored = resolveConflict(
        conflict: record,
        action: ConflictResolutionAction.ignore,
        nowUtc: createdAt,
      );
      expect(ignored.record.status, SyncConflictStatus.ignored);
    });
  });

  group('426 handling', () {
    test('transport maps 426 and upgrade_required payloads', () async {
      final rpc = _FakeRpc();
      final transport =
          SupabaseSyncTransport(rpc: rpc, tables: _FakeTables());

      rpc.handler = (_, _) => throw RemoteException.permanent(
            'Upgrade Required',
            code: '426',
            upgradeRequired: true,
          );
      final fromError = await transport.push(eventType: 'sync_sale', payload: const {});
      expect(fromError.upgradeRequired, isTrue);

      rpc.handler = (_, _) => {'status': 'upgrade_required'};
      final fromPayload = await transport.push(eventType: 'sync_sale', payload: const {});
      expect(fromPayload.upgradeRequired, isTrue);
    });

    test('engine stops pushing and keeps rows intact on 426', () async {
      final db = Phase1Database(NativeDatabase.memory());
      addTearDown(db.close);
      for (final (id, tx) in [('o1', 'txA'), ('o2', 'txB')]) {
        await db.into(db.syncOutbox).insert(
              SyncOutboxCompanion.insert(
                id: id,
                clientTxUuid: tx,
                eventType: 'sync_sale',
                payloadJson: jsonEncode({'tx': tx}),
                createdAt: DateTime.utc(2026, 12, 21, 10),
              ),
            );
      }
      final transport = _FakeTransport(const [PushResult.upgradeRequired()]);
      final engine =
          SyncEngine(db: db, transport: transport, appliers: const {});

      final report = await engine.pushPending();
      expect(report.upgradeRequired, isTrue);
      expect(transport.pushed.length, 1); // second entry never attempted
      final rows = await db.select(db.syncOutbox).get();
      expect(rows.every((row) => row.status == OutboxDbStatus.pending), isTrue);
      expect(rows.firstWhere((row) => row.id == 'o1').lastError, '426');
    });
  });

  group('Conflict persistence and daily count audit', () {
    late Phase1Database db;

    setUp(() => db = Phase1Database(NativeDatabase.memory()));
    tearDown(() => db.close());

    test('engine records a rejection in the Owner review queue', () async {
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: 'o1',
              clientTxUuid: 'txA',
              eventType: 'sync_sale',
              payloadJson: jsonEncode({'p_branch_id': 'B1'}),
              createdAt: DateTime.utc(2026, 12, 21, 10),
            ),
          );
      final transport = _FakeTransport(const [
        PushResult.rejected(conflictType: 'stock_shortage', errorCode: 'flagged'),
      ]);
      final engine = SyncEngine(
        db: db,
        transport: transport,
        appliers: const {},
        conflictSink: SyncConflictRepository(db),
      );
      await engine.pushPending();

      final pending = await SyncConflictRepository(db).pending();
      expect(pending.length, 1);
      expect(pending.single.conflictType, 'stock_shortage');
      expect(pending.single.branchId, 'B1');
    });

    test('daily audit compares counts and stores the audit time', () async {
      final auditor = DailyCountAuditor(
        db: db,
        remote: _FakeCounts({'a': 1, 'b': 3, 'c': 1}),
        nowUtc: () => DateTime.utc(2026, 12, 21, 11),
      );
      final report = await auditor.run(localCounts: {'a': 1, 'b': 2});
      expect(report.alertOwner, isTrue);
      expect(report.mismatches['b'], (2, 3));
      expect(report.mismatches['c'], (0, 1));

      final cursor = await db.select(db.syncCursors).getSingle();
      expect(cursor.tableKey, DailyCountAuditor.auditCursorKey);
      expect(cursor.lastDailyCountAuditAt!.toUtc(), DateTime.utc(2026, 12, 21, 11));
    });

    test('local row counts are read from the trusted table map', () async {
      await db.into(db.localProducts).insert(
            LocalProductsCompanion.insert(
              id: 'p1',
              code: 'C1',
              name: 'Product',
              sellingPricePiasters: 100,
            ),
          );
      final auditor = DailyCountAuditor(
        db: db,
        remote: _FakeCounts(const {}),
      );
      final counts = await auditor.countLocalRows({'products': 'local_products'});
      expect(counts, {'products': 1});
    });
  });
}
