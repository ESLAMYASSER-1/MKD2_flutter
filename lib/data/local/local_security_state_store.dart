import 'package:drift/drift.dart';

import 'phase1_db.dart';

/// Clock/session state kept in the encrypted local DB.
///
/// The DPAPI-protected database key blob is intentionally NOT part of this
/// snapshot: it lives in a protected file outside the encrypted database.
class SecurityStateSnapshot {
  final DateTime? lastKnownUtcAt;
  final DateTime? monotonicCheckpointUtcAt;
  final bool isTimeUnverifiedMode;
  final int unverifiedAppUsageMs;
  final DateTime? lastOnlineVerifiedAt;
  final String? workstationCode;
  final int localSchemaVersion;
  final DateTime? lastBackupAt;

  const SecurityStateSnapshot({
    this.lastKnownUtcAt,
    this.monotonicCheckpointUtcAt,
    this.isTimeUnverifiedMode = false,
    this.unverifiedAppUsageMs = 0,
    this.lastOnlineVerifiedAt,
    this.workstationCode,
    this.localSchemaVersion = 3,
    this.lastBackupAt,
  });

  SecurityStateSnapshot copyWith({
    DateTime? lastKnownUtcAt,
    DateTime? monotonicCheckpointUtcAt,
    bool? isTimeUnverifiedMode,
    int? unverifiedAppUsageMs,
    DateTime? lastOnlineVerifiedAt,
    bool clearLastOnlineVerifiedAt = false,
    String? workstationCode,
    int? localSchemaVersion,
    DateTime? lastBackupAt,
  }) =>
      SecurityStateSnapshot(
        lastKnownUtcAt: lastKnownUtcAt ?? this.lastKnownUtcAt,
        monotonicCheckpointUtcAt:
            monotonicCheckpointUtcAt ?? this.monotonicCheckpointUtcAt,
        isTimeUnverifiedMode:
            isTimeUnverifiedMode ?? this.isTimeUnverifiedMode,
        unverifiedAppUsageMs:
            unverifiedAppUsageMs ?? this.unverifiedAppUsageMs,
        lastOnlineVerifiedAt: clearLastOnlineVerifiedAt
            ? null
            : lastOnlineVerifiedAt ?? this.lastOnlineVerifiedAt,
        workstationCode: workstationCode ?? this.workstationCode,
        localSchemaVersion: localSchemaVersion ?? this.localSchemaVersion,
        lastBackupAt: lastBackupAt ?? this.lastBackupAt,
      );
}

abstract interface class SecurityStateStore {
  Future<SecurityStateSnapshot> load();
  Future<void> save(SecurityStateSnapshot state);
  Future<void> recordOnlineVerification(DateTime nowUtc);
  Future<void> clearOnlineVerification();
}

class DriftSecurityStateStore implements SecurityStateStore {
  final Phase1Database db;

  const DriftSecurityStateStore(this.db);

  static const _singletonId = 'singleton';

  Future<LocalSecurityState?> _row() => (db.select(db.localSecurityStates)
        ..where((t) => t.id.equals(_singletonId)))
      .getSingleOrNull();

  @override
  Future<SecurityStateSnapshot> load() async {
    final row = await _row();
    if (row == null) return const SecurityStateSnapshot();
    return SecurityStateSnapshot(
      lastKnownUtcAt: row.lastKnownUtcAt,
      monotonicCheckpointUtcAt: row.monotonicCheckpointUtcAt,
      isTimeUnverifiedMode: row.isTimeUnverifiedMode,
      unverifiedAppUsageMs: row.unverifiedAppUsageMs,
      lastOnlineVerifiedAt: row.lastOnlineVerifiedAt,
      workstationCode: row.workstationCode,
      localSchemaVersion: row.localSchemaVersion,
      lastBackupAt: row.lastBackupAt,
    );
  }

  @override
  Future<void> save(SecurityStateSnapshot state) async {
    await db.into(db.localSecurityStates).insertOnConflictUpdate(
          LocalSecurityStatesCompanion(
            id: const Value(_singletonId),
            lastKnownUtcAt: Value(state.lastKnownUtcAt),
            monotonicCheckpointUtcAt: Value(state.monotonicCheckpointUtcAt),
            isTimeUnverifiedMode: Value(state.isTimeUnverifiedMode),
            unverifiedAppUsageMs: Value(state.unverifiedAppUsageMs),
            lastOnlineVerifiedAt: Value(state.lastOnlineVerifiedAt),
            workstationCode: Value(state.workstationCode),
            localSchemaVersion: Value(state.localSchemaVersion),
            lastBackupAt: Value(state.lastBackupAt),
          ),
        );
  }

  @override
  Future<void> recordOnlineVerification(DateTime nowUtc) async {
    final current = await load();
    await save(current.copyWith(
      lastOnlineVerifiedAt: nowUtc.toUtc(),
      lastKnownUtcAt: nowUtc.toUtc(),
      isTimeUnverifiedMode: false,
      unverifiedAppUsageMs: 0,
    ));
  }

  @override
  Future<void> clearOnlineVerification() async {
    final current = await load();
    await save(current.copyWith(clearLastOnlineVerifiedAt: true));
  }
}

class InMemorySecurityStateStore implements SecurityStateStore {
  SecurityStateSnapshot _state;

  InMemorySecurityStateStore([this._state = const SecurityStateSnapshot()]);

  @override
  Future<SecurityStateSnapshot> load() async => _state;

  @override
  Future<void> save(SecurityStateSnapshot state) async => _state = state;

  @override
  Future<void> recordOnlineVerification(DateTime nowUtc) async {
    _state = _state.copyWith(
      lastOnlineVerifiedAt: nowUtc.toUtc(),
      lastKnownUtcAt: nowUtc.toUtc(),
      isTimeUnverifiedMode: false,
      unverifiedAppUsageMs: 0,
    );
  }

  @override
  Future<void> clearOnlineVerification() async {
    _state = _state.copyWith(clearLastOnlineVerifiedAt: true);
  }
}
