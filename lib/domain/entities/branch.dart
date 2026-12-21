/// A shop branch. Employees are fixed to their assigned branch; the Owner may
/// switch the active branch context.
class Branch {
  final String id;
  final String code;
  final String name;
  final bool isActive;

  const Branch({
    required this.id,
    required this.code,
    required this.name,
    this.isActive = true,
  });
}
