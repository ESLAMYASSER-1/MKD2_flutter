import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/synchronization/sync_engine.dart';
import 'package:shop_manager/data/synchronization/sync_transport.dart';

class _FakeTransport implements SyncTransport {
  _FakeTransport({this.rowsToPull = 0});

  final int rowsToPull;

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
    final all = [
      for (var i = 1; i <= rowsToPull; i++)
        PullRow(table: table, syncSeq: i, data: const {}),
    ];
    final remaining =
        all.where((row) => row.syncSeq > afterSyncSeq).toList();
    final page = remaining.take(limit).toList();
    return PullPage(rows: page, hasMore: remaining.length > page.length);
  }
}

/// Always returns the same page with `hasMore: true`, like a bootstrap pull of
/// a table without sync_seq used to.
class _LoopingTransport implements SyncTransport {
  int calls = 0;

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
    calls++;
    return PullPage(
      rows: [
        PullRow(table: table, syncSeq: 1, data: const {}),
        PullRow(table: table, syncSeq: 2, data: const {}),
      ],
      hasMore: true,
    );
  }
}

void main() {
  late Phase1Database db;

  setUp(() => db = Phase1Database(NativeDatabase.memory()));
  tearDown(() => db.close());

  test('fraction is clamped and indeterminate without a value', () {
    expect(const SyncProgress(label: 'x').fraction, 0);
    expect(const SyncProgress(label: 'x').indeterminate, isTrue);
    expect(const SyncProgress(label: 'x', value: 0.5).fraction, 0.5);
    expect(const SyncProgress(label: 'x', value: 2).fraction, 1.0);
  });

  test('a page that applies nothing new stops instead of looping', () async {
    final transport = _LoopingTransport();
    final engine = SyncEngine(
      db: db,
      transport: transport,
      appliers: {'products': (_) async {}},
      pullBatchSize: 2,
    );

    final report = await engine.pullTable('products');

    expect(report.appliedRows, 2);
    expect(transport.calls, 2, reason: 'second page applies nothing new');
  });

  test('runOnce moves step by step through pushed rows and pulled rows',
      () async {
    for (final tx in ['TX-1', 'TX-2']) {
      await db.into(db.syncOutbox).insert(
            SyncOutboxCompanion.insert(
              id: 'O-$tx',
              clientTxUuid: tx,
              eventType: 'sync_sale',
              payloadJson: '{}',
              createdAt: DateTime.utc(2026, 12, 22),
            ),
          );
    }
    final engine = SyncEngine(
      db: db,
      transport: _FakeTransport(rowsToPull: 25),
      appliers: {
        'products': (_) async {},
        'branch_stock': (_) async {},
      },
    );

    final progress = <SyncProgress>[];
    await engine.runOnce(
      tables: ['products', 'branch_stock'],
      onProgress: progress.add,
    );

    expect(progress, isNotEmpty);
    expect(progress.last.label, 'اكتملت المزامنة');
    expect(progress.last.fraction, 1.0);
    // Pull progress is reported row by row (10, 20, page end 25), not once
    // per table.
    expect(
      progress.where((p) => p.label.contains('صف')).length,
      greaterThanOrEqualTo(3),
    );
    for (var i = 1; i < progress.length; i++) {
      expect(
        progress[i].fraction,
        greaterThanOrEqualTo(progress[i - 1].fraction),
      );
    }
  });
}
