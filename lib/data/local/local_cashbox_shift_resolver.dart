import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import 'phase1_db.dart';

/// Resolves the branch's single open cashbox shift.
///
/// One cash drawer (and therefore one open shift) is shared by every PC of a
/// branch, so documents must attach to the existing open shift instead of
/// opening a new one per operation. When no shift exists yet (the POS was used
/// before the treasury screen opened one) a zero-cash shift is opened so
/// offline sales keep working; the treasury screen can later close it with a
/// counted cash total.
class LocalCashboxShiftResolver {
  final Phase1Database db;
  final String Function() newId;

  LocalCashboxShiftResolver(this.db, {String Function()? newId})
    : newId = newId ?? (() => const Uuid().v4());

  Future<LocalCashboxShift?> findOpenShift(String branchId) {
    return (db.select(db.localCashboxShifts)
          ..where((t) => t.branchId.equals(branchId) & t.status.equals('open'))
          ..orderBy([(t) => OrderingTerm.asc(t.openedAt)])
          ..limit(1))
        .getSingleOrNull();
  }

  Future<LocalCashboxShift> resolveOrOpen({
    required String branchId,
    required String employeeId,
    required DateTime at,
    String? shiftId,
  }) async {
    if (shiftId != null) {
      final explicit = await (db.select(
        db.localCashboxShifts,
      )..where((t) => t.id.equals(shiftId))).getSingleOrNull();
      if (explicit == null) {
        throw StateError('Cashbox shift $shiftId was not found locally.');
      }
      return explicit;
    }
    final open = await findOpenShift(branchId);
    if (open != null) return open;
    final id = newId();
    final tx = newId();
    await db
        .into(db.localCashboxShifts)
        .insert(
          LocalCashboxShiftsCompanion.insert(
            id: id,
            clientTxUuid: Value(tx),
            branchId: Value(branchId),
            openedBy: Value(employeeId),
            openedAt: Value(at.toUtc()),
          ),
        );
    // The server must know this shift under the same id, otherwise later
    // expenses/close payloads (which carry the local shift id) are rejected.
    await db.into(db.syncOutbox).insert(
          SyncOutboxCompanion.insert(
            id: newId(),
            clientTxUuid: tx,
            eventType: 'sync_shift_open_close',
            payloadJson: jsonEncode({
              'p_action': 'open',
              'p_client_tx_uuid': tx,
              'p_shift_id': id,
              'p_branch_id': branchId,
              'p_opened_by': employeeId,
              'p_opening_cash_piasters': 0,
              'p_opened_at': at.toUtc().toIso8601String(),
              'p_sync_protocol_version': 1,
            }),
            createdAt: at.toUtc(),
          ),
        );
    return (db.select(
      db.localCashboxShifts,
    )..where((t) => t.id.equals(id))).getSingle();
  }
}
