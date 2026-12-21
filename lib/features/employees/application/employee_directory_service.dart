import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../authentication/domain/permission_set.dart';
import '../../authentication/domain/pin_credential.dart';

/// One editable permission flag of an employee.
class EmployeePermissionState {
  final PermissionFlag flag;
  final bool granted;

  const EmployeePermissionState({required this.flag, required this.granted});
}

/// Local employee directory and permission/PIN administration.
///
/// Creating or deleting accounts is a server (Supabase Auth) operation, so
/// this service only edits the mirrored profile and queues the server event;
/// the PIN hash is workstation-local and never queued.
class EmployeeDirectoryService {
  final Phase1Database db;
  final String Function() newId;

  EmployeeDirectoryService({required this.db, String Function()? newId})
    : newId = newId ?? (() => const Uuid().v4());

  Future<List<LocalUserProfile>> employees({
    String query = '',
    bool activeOnly = false,
  }) async {
    final select = db.select(db.localUserProfiles)
      ..orderBy([(t) => OrderingTerm.asc(t.fullName)]);
    if (activeOnly) {
      select.where((t) => t.isActive.equals(true));
    }
    final rows = await select.get();
    final trimmed = query.trim().toLowerCase();
    if (trimmed.isEmpty) return rows;
    return rows
        .where(
          (row) => [
            row.fullName ?? '',
            row.username ?? '',
            row.email ?? '',
            row.role,
          ].join(' ').toLowerCase().contains(trimmed),
        )
        .toList();
  }

  Future<LocalUserProfile> employee(String id) async {
    final row = await (db.select(
      db.localUserProfiles,
    )..where((t) => t.id.equals(id))).getSingleOrNull();
    if (row == null) {
      throw const ValidationFailure('الموظف غير موجود.');
    }
    return row;
  }

  Future<List<EmployeePermissionState>> permissionStates(String id) async {
    final row = await employee(id);
    return [
      for (final flag in PermissionFlag.values)
        EmployeePermissionState(flag: flag, granted: _flagValue(row, flag)),
    ];
  }

  /// Owner-only profile edit: permissions, branch and active flag. Queues one
  /// `sync_user_profile` event; the server remains authoritative for auth.
  Future<void> updateEmployee({
    required String employeeId,
    required String actorId,
    required bool actorIsOwner,
    Map<PermissionFlag, bool>? permissions,
    String? branchId,
    bool clearBranch = false,
    bool? isActive,
    DateTime? now,
  }) async {
    if (!actorIsOwner) {
      throw const PermissionFailure('إدارة الموظفين خاصة بالمالك.');
    }
    final employeeRow = await employee(employeeId);
    if (employeeId == actorId && isActive == false) {
      throw const ValidationFailure('لا يمكنك تعطيل حسابك الحالي.');
    }
    final at = (now ?? DateTime.now()).toUtc();
    final nextActive = isActive ?? employeeRow.isActive;

    Value<bool> flagValue(PermissionFlag flag) {
      final value = permissions?[flag];
      return value == null ? const Value.absent() : Value(value);
    }

    await db.transaction(() async {
      await (db.update(
        db.localUserProfiles,
      )..where((t) => t.id.equals(employeeId))).write(
        LocalUserProfilesCompanion(
          canPurchase: flagValue(PermissionFlag.canPurchase),
          canExpense: flagValue(PermissionFlag.canExpense),
          canCancelInvoice: flagValue(PermissionFlag.canCancelInvoice),
          canInventoryOps: flagValue(PermissionFlag.canInventoryOps),
          canOverride14dReturn: flagValue(PermissionFlag.canOverride14dReturn),
          canReturnSetPart: flagValue(PermissionFlag.canReturnSetPart),
          canTransferCashbox: flagValue(PermissionFlag.canTransferCashbox),
          canPayout: flagValue(PermissionFlag.canPayout),
          canMarkTransportDone: flagValue(PermissionFlag.canMarkTransportDone),
          canSellAboveStock: flagValue(PermissionFlag.canSellAboveStock),
          branchId: clearBranch
              ? const Value(null)
              : (branchId == null ? const Value.absent() : Value(branchId)),
          isActive: Value(nextActive),
          updatedAt: Value(at),
        ),
      );
      final tx = newId();
      await db
          .into(db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              id: newId(),
              clientTxUuid: tx,
              eventType: 'sync_user_profile',
              payloadJson: jsonEncode({
                'p_client_tx_uuid': tx,
                'p_employee_id': employeeId,
                'p_branch_id': clearBranch
                    ? null
                    : (branchId ?? employeeRow.branchId),
                'p_role': employeeRow.role,
                'p_is_active': nextActive,
                'p_flags': {
                  for (final flag in PermissionFlag.values)
                    flag.dbColumn:
                        permissions?[flag] ?? _flagValue(employeeRow, flag),
                },
                'p_changed_by': actorId,
                'p_client_created_at': at.toIso8601String(),
                'p_sync_protocol_version': 1,
              }),
              createdAt: at,
            ),
          );
    });
  }

  /// Sets the workstation-local idle-lock PIN (PBKDF2 hash, never synced).
  Future<void> setLocalPin({
    required String employeeId,
    required String pin,
  }) async {
    await employee(employeeId);
    try {
      PinCredential.validatePin(pin);
    } on ArgumentError {
      throw const ValidationFailure(
        'رمز الدخول يجب أن يكون من 4 إلى 12 رقماً.',
      );
    }
    final credential = PinCredential.create(pin);
    await (db.update(db.localUserProfiles)
          ..where((t) => t.id.equals(employeeId)))
        .write(LocalUserProfilesCompanion(pinHash: Value(credential.encode())));
  }

  Future<void> clearLocalPin(String employeeId) async {
    await employee(employeeId);
    await (db.update(db.localUserProfiles)
          ..where((t) => t.id.equals(employeeId)))
        .write(const LocalUserProfilesCompanion(pinHash: Value(null)));
  }

  static bool _flagValue(LocalUserProfile row, PermissionFlag flag) =>
      switch (flag) {
        PermissionFlag.canPurchase => row.canPurchase,
        PermissionFlag.canExpense => row.canExpense,
        PermissionFlag.canCancelInvoice => row.canCancelInvoice,
        PermissionFlag.canInventoryOps => row.canInventoryOps,
        PermissionFlag.canOverride14dReturn => row.canOverride14dReturn,
        PermissionFlag.canReturnSetPart => row.canReturnSetPart,
        PermissionFlag.canTransferCashbox => row.canTransferCashbox,
        PermissionFlag.canPayout => row.canPayout,
        PermissionFlag.canMarkTransportDone => row.canMarkTransportDone,
        PermissionFlag.canSellAboveStock => row.canSellAboveStock,
      };
}
