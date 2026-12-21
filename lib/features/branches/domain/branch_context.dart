import '../../../domain/entities/branch.dart';

/// Active branch for the current user.
///
/// Employees are pinned to their assigned branch (`canSwitchBranch = false`).
/// The Owner may switch between active branches.
class BranchContext {
  final List<Branch> branches;
  final String? selectedBranchId;
  final bool canSwitchBranch;

  const BranchContext({
    required this.branches,
    required this.selectedBranchId,
    required this.canSwitchBranch,
  });

  Branch? get selected {
    for (final branch in branches) {
      if (branch.id == selectedBranchId) return branch;
    }
    return null;
  }

  bool contains(String branchId) =>
      branches.any((branch) => branch.id == branchId && branch.isActive);
}

BranchContext resolveBranchContext({
  required List<Branch> branches,
  required String? userBranchId,
  required bool isOwner,
  String? requestedBranchId,
}) {
  final active = branches.where((branch) => branch.isActive).toList();
  if (!isOwner) {
    return BranchContext(
      branches: active,
      selectedBranchId: userBranchId,
      canSwitchBranch: false,
    );
  }
  String? selected = requestedBranchId;
  if (selected == null ||
      !active.any((branch) => branch.id == selected)) {
    selected = userBranchId != null &&
            active.any((branch) => branch.id == userBranchId)
        ? userBranchId
        : (active.isEmpty ? null : active.first.id);
  }
  return BranchContext(
    branches: active,
    selectedBranchId: selected,
    canSwitchBranch: true,
  );
}
