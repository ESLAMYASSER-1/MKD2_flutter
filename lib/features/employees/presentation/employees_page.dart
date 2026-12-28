import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../data/local/phase1_db.dart';
import '../../authentication/domain/permission_set.dart';
import '../application/employee_directory_service.dart';

const Map<PermissionFlag, String> _permissionLabels = {
  PermissionFlag.canPurchase: 'المشتريات',
  PermissionFlag.canExpense: 'المصروفات',
  PermissionFlag.canCancelInvoice: 'إلغاء الفواتير',
  PermissionFlag.canInventoryOps: 'عمليات المخزون',
  PermissionFlag.canOverride14dReturn: 'تجاوز مدة المرتجع',
  PermissionFlag.canReturnSetPart: 'إرجاع جزء من طقم',
  PermissionFlag.canTransferCashbox: 'تحويل الخزينة',
  PermissionFlag.canPayout: 'صرف المستحقات',
  PermissionFlag.canMarkTransportDone: 'إتمام التوصيل',
  PermissionFlag.canSellAboveStock: 'البيع أعلى من المخزون',
};

/// Owner directory of the mirrored user profiles: permissions, branch,
/// active flag and the workstation-local idle-lock PIN.
class EmployeesPage extends StatefulWidget {
  const EmployeesPage({
    super.key,
    required this.db,
    required this.currentUserId,
    required this.isOwnerDevice,
  });

  final Phase1Database db;
  final String currentUserId;
  final bool isOwnerDevice;

  @override
  State<EmployeesPage> createState() => _EmployeesPageState();
}

class _EmployeesPageState extends State<EmployeesPage> {
  final _search = TextEditingController();
  late final EmployeeDirectoryService _service = EmployeeDirectoryService(
    db: widget.db,
  );
  List<LocalUserProfile> _rows = const [];
  List<LocalBranche> _branches = const [];
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final rows = await _service.employees(query: _search.text);
    final branches = await widget.db.select(widget.db.localBranches).get();
    if (!mounted) return;
    setState(() {
      _rows = rows;
      _branches = branches;
      _loading = false;
    });
  }

  Future<void> _edit(LocalUserProfile employee) async {
    final saved = await showDialog<bool>(
      context: context,
      builder: (_) => _EmployeeEditorDialog(
        service: _service,
        employee: employee,
        branches: _branches,
        currentUserId: widget.currentUserId,
        isOwnerDevice: widget.isOwnerDevice,
      ),
    );
    if (saved != true || !mounted) return;
    await _load();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(const SnackBar(content: Text('تم حفظ بيانات الموظف.')));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final branchNames = {
      for (final branch in _branches)
        branch.id: '${branch.code} - ${branch.name}',
    };
    final activeCount = _rows.where((e) => e.isActive).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(16),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(18),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [scheme.primary, const Color(0xFF0A5C4B)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 44,
                  height: 44,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: const Icon(Icons.badge_outlined, color: Colors.white),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        'الموظفون والصلاحيات',
                        style: theme.textTheme.titleLarge?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        'إجمالي: ${_rows.length} • نشط: $activeCount',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
                IconButton(
                  tooltip: 'تحديث',
                  onPressed: _load,
                  icon: const Icon(Icons.refresh, color: Colors.white),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: TextField(
            controller: _search,
            onChanged: (_) {
              setState(() {});
              _load();
            },
            textInputAction: TextInputAction.search,
            decoration: InputDecoration(
              prefixIcon: const Icon(Icons.search_rounded),
              hintText: 'بحث بالاسم أو اسم المستخدم أو الدور',
              filled: true,
              fillColor: scheme.surfaceContainerLow,
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
              ),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(
                  color: scheme.outlineVariant.withValues(alpha: 0.9),
                ),
              ),
              suffixIcon: _search.text.isEmpty
                  ? null
                  : IconButton(
                      tooltip: 'مسح البحث',
                      icon: const Icon(Icons.close_rounded),
                      onPressed: () {
                        _search.clear();
                        setState(() {});
                        _load();
                      },
                    ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16),
          child: Text(
            'إنشاء حسابات الموظفين أو حذفها يتم عبر الخادم. هنا تعدّل الصلاحيات والفرع والرمز الخاص بهذا الجهاز.',
            style: theme.textTheme.bodySmall?.copyWith(
              color: scheme.onSurfaceVariant,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _rows.isEmpty
              ? Center(
                  child: Text(
                    _search.text.trim().isEmpty
                        ? 'لا يوجد موظفون.'
                        : 'لا يوجد موظفون مطابقون.',
                  ),
                )
              : ListView.separated(
                  padding: const EdgeInsets.all(16),
                  itemCount: _rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final employee = _rows[index];
                    final isOwner = employee.role == 'owner';
                    final granted = PermissionFlag.values
                        .where((flag) => isOwner || _flagValue(employee, flag))
                        .length;
                    return ListTile(
                      leading: CircleAvatar(child: Text(_initial(employee))),
                      title: Text(
                        employee.fullName ?? employee.username ?? employee.id,
                      ),
                      subtitle: Text(
                        '${isOwner ? 'المالك' : 'موظف'}'
                        '${employee.branchId == null ? '' : ' • ${branchNames[employee.branchId] ?? employee.branchId}'}'
                        ' • $granted صلاحية'
                        '${employee.isActive ? '' : ' • موقوف'}'
                        '${employee.pinHash == null ? '' : ' • له رمز دخول'}',
                      ),
                      trailing: IconButton(
                        tooltip: 'تعديل',
                        icon: const Icon(Icons.edit_outlined),
                        onPressed: () => _edit(employee),
                      ),
                    );
                  },
                ),
        ),
      ],
    );
  }

  static String _initial(LocalUserProfile employee) {
    final label = employee.fullName ?? employee.username ?? '';
    return label.isEmpty ? '?' : label.substring(0, 1);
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

class _EmployeeEditorDialog extends StatefulWidget {
  const _EmployeeEditorDialog({
    required this.service,
    required this.employee,
    required this.branches,
    required this.currentUserId,
    required this.isOwnerDevice,
  });

  final EmployeeDirectoryService service;
  final LocalUserProfile employee;
  final List<LocalBranche> branches;
  final String currentUserId;
  final bool isOwnerDevice;

  @override
  State<_EmployeeEditorDialog> createState() => _EmployeeEditorDialogState();
}

class _EmployeeEditorDialogState extends State<_EmployeeEditorDialog> {
  final _pin = TextEditingController();
  late final Map<PermissionFlag, bool> _permissions;
  String? _branchId;
  late bool _active;
  bool _saving = false;
  String? _error;

  bool get _isOwnerRow => widget.employee.role == 'owner';

  @override
  void initState() {
    super.initState();
    _branchId = widget.employee.branchId;
    _active = widget.employee.isActive;
    _permissions = {
      for (final flag in PermissionFlag.values)
        flag: _EmployeesPageState._flagValue(widget.employee, flag),
    };
  }

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await widget.service.updateEmployee(
        employeeId: widget.employee.id,
        actorId: widget.currentUserId,
        actorIsOwner: widget.isOwnerDevice,
        permissions: _isOwnerRow ? null : _permissions,
        branchId: _branchId,
        clearBranch: _branchId == null,
        isActive: _active,
      );
      if (_pin.text.trim().isNotEmpty) {
        await widget.service.setLocalPin(
          employeeId: widget.employee.id,
          pin: _pin.text.trim(),
        );
      }
      if (mounted) Navigator.of(context).pop(true);
    } on Failure catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _clearPin() async {
    try {
      await widget.service.clearLocalPin(widget.employee.id);
      if (!mounted) return;
      setState(() => _pin.clear());
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('تم حذف رمز الدخول لهذا الجهاز.')),
      );
    } on Failure catch (error) {
      if (mounted) setState(() => _error = error.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return AlertDialog(
      title: Text(
        widget.employee.fullName ?? widget.employee.username ?? 'موظف',
      ),
      content: SizedBox(
        width: 540,
        height: 520,
        child: ListView(
          children: [
            DropdownButtonFormField<String?>(
              initialValue: _branchId,
              decoration: const InputDecoration(
                labelText: 'الفرع',
                border: OutlineInputBorder(),
              ),
              items: [
                const DropdownMenuItem<String?>(
                  value: null,
                  child: Text('بدون فرع'),
                ),
                for (final branch in widget.branches)
                  DropdownMenuItem<String?>(
                    value: branch.id,
                    child: Text('${branch.code} - ${branch.name}'),
                  ),
              ],
              onChanged: (value) => setState(() => _branchId = value),
            ),
            SwitchListTile(
              value: _active,
              title: const Text('الحساب نشط'),
              subtitle: widget.employee.id == widget.currentUserId
                  ? const Text('لا يمكنك تعطيل حسابك الحالي.')
                  : null,
              onChanged: widget.employee.id == widget.currentUserId
                  ? null
                  : (value) => setState(() => _active = value),
            ),
            const Divider(),
            Text('الصلاحيات', style: theme.textTheme.titleSmall),
            if (_isOwnerRow)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 8),
                child: Text(
                  'المالك يملك كل الصلاحيات دائماً.',
                  style: theme.textTheme.bodySmall,
                ),
              )
            else
              for (final flag in PermissionFlag.values)
                SwitchListTile(
                  dense: true,
                  value: _permissions[flag] ?? false,
                  title: Text(_permissionLabels[flag] ?? flag.dbColumn),
                  onChanged: (value) =>
                      setState(() => _permissions[flag] = value),
                ),
            const Divider(),
            Text(
              'رمز الدخول (هذا الجهاز فقط)',
              style: theme.textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            Row(
              children: [
                Expanded(
                  child: TextField(
                    controller: _pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    decoration: const InputDecoration(
                      labelText: 'رمز جديد 4-12 رقماً (اتركه فارغاً للتجاهل)',
                      border: OutlineInputBorder(),
                    ),
                  ),
                ),
                const SizedBox(width: 8),
                OutlinedButton(
                  onPressed: _saving ? null : _clearPin,
                  child: const Text('حذف الرمز'),
                ),
              ],
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: TextStyle(color: theme.colorScheme.error)),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _saving ? null : () => Navigator.of(context).pop(false),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(
          onPressed: _saving ? null : _save,
          child: const Text('حفظ'),
        ),
      ],
    );
  }
}
