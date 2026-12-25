import 'package:drift/drift.dart';

import '../../data/local/phase1_db.dart';

/// Generates collision-free offline document numbers prefixed with this
/// workstation's assigned code (e.g. `POS-PC1-20261225-0001`).
///
/// Counter state is persisted atomically in `sync_cursors` (`__doc_seq__`)
/// inside a Drift transaction so rapid offline checkouts on the same PC or
/// across multiple PCs never collide.
class WorkstationDocumentNumbers {
  final Phase1Database db;

  const WorkstationDocumentNumbers(this.db);

  static const String _cursorKey = '__doc_seq__';

  Future<String> nextNumber(String prefix) async {
    return db.transaction(() async {
      final sec = await (db.select(db.localSecurityStates)
            ..where((t) => t.id.equals('default')))
          .getSingleOrNull();
      final rawWs = (sec?.workstationCode ?? '').trim();
      final ws = rawWs.isEmpty
          ? 'PC'
          : rawWs.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '');
      final cursorRow = await (db.select(db.syncCursors)
            ..where((t) => t.tableKey.equals(_cursorKey)))
          .getSingleOrNull();
      final nextSeq = (cursorRow?.lastSyncSeq ?? 0) + 1;
      final now = DateTime.now().toUtc();
      await db.into(db.syncCursors).insertOnConflictUpdate(
            SyncCursorsCompanion.insert(
              tableKey: _cursorKey,
              lastSyncSeq: Value(nextSeq),
            ),
          );
      final stamp =
          '${now.year}${now.month.toString().padLeft(2, '0')}${now.day.toString().padLeft(2, '0')}';
      return '$prefix-$ws-$stamp-${nextSeq.toString().padLeft(4, '0')}';
    });
  }
}
