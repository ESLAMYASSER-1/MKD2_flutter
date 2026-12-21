/// User permission flags (mirrors `user_profiles` columns).
enum PermissionFlag {
  canPurchase('can_purchase'),
  canExpense('can_expense'),
  canCancelInvoice('can_cancel_invoice'),
  canInventoryOps('can_inventory_ops'),
  canOverride14dReturn('can_override_14d_return'),
  canReturnSetPart('can_return_set_part'),
  canTransferCashbox('can_transfer_cashbox'),
  canPayout('can_payout'),
  canMarkTransportDone('can_mark_transport_done'),
  canSellAboveStock('can_sell_above_stock');

  final String dbColumn;

  const PermissionFlag(this.dbColumn);
}

/// Immutable permission set for the signed-in user.
///
/// The Owner has every permission. `can_mark_transport_done` is intentionally
/// NOT a gate: the confirmed C8 rule lets any employee mark a delivery row done,
/// so [canMarkTransportDone] ignores the flag for owner and employee.
class PermissionSet {
  final bool isOwner;
  final Set<PermissionFlag> granted;

  const PermissionSet({
    required this.isOwner,
    this.granted = const {},
  });

  factory PermissionSet.fromFlags({
    required bool isOwner,
    required Map<String, bool> flags,
  }) {
    final granted = <PermissionFlag>{
      for (final flag in PermissionFlag.values)
        if (flags[flag.dbColumn] ?? false) flag,
    };
    return PermissionSet(isOwner: isOwner, granted: granted);
  }

  bool can(PermissionFlag flag) => isOwner || granted.contains(flag);

  /// Confirmed C8: any active employee may mark a delivery row done (Owner too).
  bool canMarkTransportDone() => true;

  PermissionSet withFlag(PermissionFlag flag, bool value) {
    final next = {...granted};
    if (value) {
      next.add(flag);
    } else {
      next.remove(flag);
    }
    return PermissionSet(isOwner: isOwner, granted: next);
  }
}
