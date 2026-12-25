import 'package:drift/drift.dart';

import '../../features/authentication/data/auth_gateway.dart';
import '../../features/authentication/domain/pin_credential.dart';
import 'phase1_db.dart';

/// Last signed-in user snapshot kept in the encrypted local database, so the
/// app can restore a session (permissions and the workstation PIN) with no
/// network and still enforce the 72-hour offline rule.
///
/// It writes into the existing `local_user_profiles` mirror without touching
/// the pulled sync cursor, and never clears a PIN that only exists locally.
class LocalProfileCache {
  final Phase1Database db;

  const LocalProfileCache(this.db);

  Future<AuthUserSnapshot?> read(String userId) async {
    final row = await (db.select(db.localUserProfiles)
          ..where((t) => t.id.equals(userId)))
        .getSingleOrNull();
    if (row == null) return null;
    return AuthUserSnapshot(
      id: row.id,
      email: row.email ?? '',
      displayName: row.fullName ?? row.username ?? '',
      role: row.role,
      branchId: row.branchId,
      flags: {
        'can_purchase': row.canPurchase,
        'can_expense': row.canExpense,
        'can_cancel_invoice': row.canCancelInvoice,
        'can_inventory_ops': row.canInventoryOps,
        'can_override_14d_return': row.canOverride14dReturn,
        'can_return_set_part': row.canReturnSetPart,
        'can_transfer_cashbox': row.canTransferCashbox,
        'can_payout': row.canPayout,
        'can_mark_transport_done': row.canMarkTransportDone,
        'can_sell_above_stock': row.canSellAboveStock,
      },
      pinCredential: PinCredential.tryParse(row.pinHash),
    );
  }

  Future<void> write(AuthUserSnapshot user) async {
    await db.into(db.localUserProfiles).insertOnConflictUpdate(
          LocalUserProfilesCompanion(
            id: Value(user.id),
            email: Value(user.email.isEmpty ? null : user.email),
            fullName:
                Value(user.displayName.isEmpty ? null : user.displayName),
            role: Value(user.role),
            branchId: Value(user.branchId),
            // Absent fields keep the pulled mirror value; the PIN is
            // workstation-local and is never cleared by a server snapshot.
            pinHash: user.pinCredential == null
                ? const Value.absent()
                : Value(user.pinCredential!.encode()),
            canPurchase: Value(user.flags['can_purchase'] == true),
            canExpense: Value(user.flags['can_expense'] == true),
            canCancelInvoice: Value(user.flags['can_cancel_invoice'] == true),
            canInventoryOps: Value(user.flags['can_inventory_ops'] == true),
            canOverride14dReturn:
                Value(user.flags['can_override_14d_return'] == true),
            canReturnSetPart:
                Value(user.flags['can_return_set_part'] == true),
            canTransferCashbox:
                Value(user.flags['can_transfer_cashbox'] == true),
            canPayout: Value(user.flags['can_payout'] == true),
            canMarkTransportDone:
                Value(user.flags['can_mark_transport_done'] == true),
            canSellAboveStock:
                Value(user.flags['can_sell_above_stock'] == true),
          ),
        );
  }

  Future<void> clear(String userId) async {
    await (db.delete(db.localUserProfiles)..where((t) => t.id.equals(userId))).go();
  }
}
