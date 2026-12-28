import 'package:material_ui/material_ui.dart';

import '../../../core/errors/failures.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../data/local/phase1_db.dart';
import '../../opening_balances/presentation/opening_balances_page.dart';
import '../../balance_review/presentation/balance_review_page.dart';
import '../application/settings_service.dart';

/// Owner settings page: invoice data, branches, expense categories,
/// accounting periods and app info. The shell decides who may open it.
class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.db,
    required this.branchId,
    this.employeeId = '',
    this.isOwner = true,
    this.printPreferences,
    this.onFactoryReset,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwner;
  final PrintPreferencesStore? printPreferences;

  /// Wipes every local trace and exits. Null hides the reset card.
  final Future<void> Function()? onFactoryReset;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  static const Map<String, String> _paperSizeLabels = {
    'a3': 'A3',
    'a4': 'A4',
    'a5': 'A5',
    'a6': 'A6',
    'letter': 'Letter',
    'thermal80': 'حرارة 80 مم',
    'thermal58': 'حرارة 58 مم',
  };

  static const Map<String, String> _columnLabels = {
    'index': 'رقم المسلسل',
    'code': 'كود الصنف',
    'quantity': 'الكمية',
    'unit_price': 'سعر الوحدة',
    'line_total': 'إجمالي البند',
    'discount': 'الخصم',
    'customer': 'اسم العميل',
    'employee': 'اسم الموظف',
    'warranty': 'الضمان',
  };

  static const List<String> _monthNames = [
    'يناير',
    'فبراير',
    'مارس',
    'أبريل',
    'مايو',
    'يونيو',
    'يوليو',
    'أغسطس',
    'سبتمبر',
    'أكتوبر',
    'نوفمبر',
    'ديسمبر',
  ];

  late final SettingsService _service = SettingsService(db: widget.db);
  final _storeName = TextEditingController();
  final _headerText = TextEditingController();
  final _footerText = TextEditingController();
  String _paperSize = SettingsService.defaultPaperSize;
  bool _showPreviousBalance = true;
  bool _showOverdueInstallments = true;
  List<LocalBranche> _branches = const [];
  List<LocalExpenseCategory> _categories = const [];
  List<LocalAccountingPeriod> _periods = const [];
  AboutInfo? _about;
  PrintPreferences _printPrefs = const PrintPreferences();
  bool _loading = true;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
    _loadPrintPreferences();
  }

  Future<void> _loadPrintPreferences() async {
    final store = widget.printPreferences;
    if (store == null) return;
    final prefs = await store.load();
    if (!mounted) return;
    setState(() => _printPrefs = prefs);
  }

  Future<void> _toggleColumn(String columnId, bool visible) async {
    final hidden = {..._printPrefs.hiddenInvoiceColumns};
    if (visible) {
      hidden.remove(columnId);
    } else {
      hidden.add(columnId);
    }
    final next = _printPrefs.copyWith(hiddenInvoiceColumns: hidden);
    await widget.printPreferences?.save(next);
    if (!mounted) return;
    setState(() => _printPrefs = next);
  }

  @override
  void dispose() {
    _storeName.dispose();
    _headerText.dispose();
    _footerText.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    final settings = await _service.invoiceSettings(branchId: widget.branchId);
    final branches = await _service.branches();
    final categories = await _service.expenseCategories();
    final periods = await _service.accountingPeriods();
    final about = await _service.about();
    if (!mounted) return;
    setState(() {
      _storeName.text = settings.storeName;
      _headerText.text = settings.headerText;
      _footerText.text = settings.footerText;
      _paperSize = SettingsService.paperSizes.contains(settings.paperSize)
          ? settings.paperSize
          : SettingsService.defaultPaperSize;
      _showPreviousBalance = settings.showPreviousBalance;
      _showOverdueInstallments = settings.showOverdueInstallments;
      _branches = branches;
      _categories = categories;
      _periods = periods;
      _about = about;
      _loading = false;
    });
  }

  String get _currentBranchLabel {
    for (final branch in _branches) {
      if (branch.id == widget.branchId) {
        return '${branch.code} - ${branch.name}';
      }
    }
    return widget.branchId;
  }

  Future<void> _reloadCategories() async {
    final categories = await _service.expenseCategories();
    if (!mounted) return;
    setState(() => _categories = categories);
  }

  Future<void> _saveInvoiceSettings() async {
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final saved = await _service.saveInvoiceSettings(
        branchId: widget.branchId,
        storeName: _storeName.text,
        headerText: _headerText.text,
        footerText: _footerText.text,
        paperSize: _paperSize,
        showPreviousBalance: _showPreviousBalance,
        showOverdueInstallments: _showOverdueInstallments,
      );
      if (!mounted) return;
      setState(() {
        _storeName.text = saved.storeName;
        _headerText.text = saved.headerText;
        _footerText.text = saved.footerText;
      });
      _showMessage('تم حفظ بيانات الفاتورة.');
    } on Failure catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (error) {
      if (!mounted) return;
      setState(() => _error = error.toString());
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _addCategory() async {
    final name = TextEditingController();
    var confidential = false;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (dialogContext, setDialogState) => AlertDialog(
          title: const Text('إضافة فئة مصروفات'),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                TextField(
                  controller: name,
                  autofocus: true,
                  decoration: const InputDecoration(
                    labelText: 'اسم الفئة',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 8),
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('خاصة بالمالك'),
                  subtitle: const Text('لا تظهر للموظفين'),
                  value: confidential,
                  onChanged: (value) =>
                      setDialogState(() => confidential = value),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.of(dialogContext).pop(true),
              child: const Text('إضافة'),
            ),
          ],
        ),
      ),
    );
    final categoryName = name.text;
    name.dispose();
    if (confirmed != true || !mounted) return;
    try {
      await _service.addExpenseCategory(
        name: categoryName,
        confidentialToOwner: confidential,
      );
      await _reloadCategories();
      _showMessage('تمت إضافة فئة المصروفات.');
    } on Failure catch (error) {
      _showMessage(error.message);
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  Future<void> _toggleCategory(
    LocalExpenseCategory category,
    bool active,
  ) async {
    try {
      await _service.setExpenseCategoryActive(category.id, active);
      await _reloadCategories();
      _showMessage(active ? 'تم تنشيط الفئة.' : 'تم إيقاف الفئة.');
    } on Failure catch (error) {
      _showMessage(error.message);
    } catch (error) {
      _showMessage(error.toString());
    }
  }

  void _showMessage(String message) {
    if (!mounted) return;
    ScaffoldMessenger.of(context)
        .showSnackBar(SnackBar(content: Text(message)));
  }

  static String _monthLabel(String yearMonth) {
    final parts = yearMonth.split('-');
    if (parts.length != 2) return yearMonth;
    final month = int.tryParse(parts[1]);
    if (month == null || month < 1 || month > 12) return yearMonth;
    return '${_monthNames[month - 1]} ${parts[0]}';
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    if (_loading) {
      return const Center(child: CircularProgressIndicator());
    }
    return ListView(
      padding: const EdgeInsets.all(24),
      children: [
        Container(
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
                child: const Icon(Icons.settings_outlined, color: Colors.white),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'الإعدادات',
                      style: theme.textTheme.titleLarge?.copyWith(
                        color: Colors.white,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      'بيانات الفاتورة، الفروع، فئات المصروفات، الفترات المحاسبية ومعلومات التطبيق.',
                      style: theme.textTheme.bodySmall?.copyWith(
                        color: Colors.white.withValues(alpha: 0.85),
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        _SettingsCard(
          title: 'بيانات الفاتورة',
          icon: Icons.receipt_long_outlined,
          child: _buildInvoiceForm(),
        ),
        _SettingsCard(
          title: 'أعمدة الفاتورة المطبوعة',
          icon: Icons.view_column_outlined,
          child: _buildColumns(theme),
        ),
        _SettingsCard(
          title: 'الفروع',
          icon: Icons.storefront_outlined,
          child: _buildBranches(theme),
        ),
        _SettingsCard(
          title: 'فئات المصروفات',
          icon: Icons.category_outlined,
          child: _buildCategories(theme),
        ),
        _SettingsCard(
          title: 'الأرصدة الافتتاحية',
          icon: Icons.account_balance_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'إدخال أرصدة بداية التشغيل: المخزون بالتكلفة، الخزينة، '
                'العملاء والموردون والسباكون. تُرحّل كقيد افتتاحي على 3101.',
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => OpeningBalancesPage(
                      db: widget.db,
                      branchId: widget.branchId,
                      employeeId: widget.employeeId,
                      isOwner: widget.isOwner,
                    ),
                  ),
                ),
                icon: const Icon(Icons.account_balance_outlined),
                label: const Text('فتح الأرصدة الافتتاحية'),
              ),
            ],
          ),
        ),
        _SettingsCard(
          title: 'مراجعة الأرصدة',
          icon: Icons.balance_outlined,
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'مقارنة رصيد كل عميل المسجل مع المتبقي المشتق من فواتيره '
                'ومدفوعاته، مع إمكانية تسوية الفروق بقيد افتتاحي موثق.',
              ),
              const SizedBox(height: 8),
              ElevatedButton.icon(
                onPressed: () => Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => BalanceReviewPage(
                      db: widget.db,
                      branchId: widget.branchId,
                      employeeId: widget.employeeId,
                      isOwner: widget.isOwner,
                    ),
                  ),
                ),
                icon: const Icon(Icons.balance_outlined),
                label: const Text('فتح مراجعة الأرصدة'),
              ),
            ],
          ),
        ),
        _SettingsCard(
          title: 'الفترات المحاسبية',
          icon: Icons.event_available_outlined,
          child: _buildPeriods(theme),
        ),
        _SettingsCard(
          title: 'عن التطبيق',
          icon: Icons.info_outline,
          child: _buildAbout(theme),
        ),
        _SettingsCard(
          title: 'إعادة صيانة كاملة',
          icon: Icons.warning_amber_outlined,
          child: _buildFactoryReset(theme),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.only(top: 4),
            child: Text(
              _error!,
              style: TextStyle(color: theme.colorScheme.error),
            ),
          ),
      ],
    );
  }

  Widget _buildFactoryReset(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'تحذير: هذا يمسح كل البيانات المحلية على هذا الجهاز (قاعدة البيانات المشفرة، '
          'مفتاح التشغيل، النسخ الاحتياطية المحلية، وجلسة الدخول) ويعيد البرنامج '
          'إلى حالة أول تشغيل. البيانات المحفوظة على الخادم لا تُحذف. '
          'احفظ نسخة احتياطية أولًا إن كنت تحتاجها.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        OutlinedButton.icon(
          style: OutlinedButton.styleFrom(
            foregroundColor: theme.colorScheme.error,
          ),
          onPressed: widget.onFactoryReset == null
              ? null
              : _confirmFactoryReset,
          icon: const Icon(Icons.delete_forever_outlined),
          label: const Text('إعادة صيانة وحذف البيانات المحلية'),
        ),
      ],
    );
  }

  Future<void> _confirmFactoryReset() async {
    final confirmation = TextEditingController();
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => StatefulBuilder(
        builder: (context, setDialogState) => AlertDialog(
          title: const Text('إعادة صيانة كاملة'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'سيتم حذف قاعدة البيانات المحلية والنسخ الاحتياطية المحلية وجلسة '
                'الدخول، ثم يُغلق البرنامج ويعود لأول تشغيل عند فتحه من جديد.',
              ),
              const SizedBox(height: 12),
              const Text('اكتب كلمة «حذف» للتأكيد:'),
              TextField(
                controller: confirmation,
                onChanged: (_) => setDialogState(() {}),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(dialogContext).pop(false),
              child: const Text('إلغاء'),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Theme.of(context).colorScheme.error,
              ),
              onPressed: confirmation.text.trim() == 'حذف'
                  ? () => Navigator.of(dialogContext).pop(true)
                  : null,
              child: const Text('حذف كل البيانات وإغلاق البرنامج'),
            ),
          ],
        ),
      ),
    );
    if (confirmed == true) {
      await widget.onFactoryReset?.call();
    }
  }

  Widget _buildColumns(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'فعّل أو أوقف عرض الأعمدة في الفواتير المطبوعة من هذا الجهاز.',
          style: theme.textTheme.bodySmall,
        ),
        const SizedBox(height: 8),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            for (final columnId in PrintPreferences.invoiceColumnIds)
              FilterChip(
                label: Text(_columnLabels[columnId] ?? columnId),
                selected: _printPrefs.showsInvoiceColumn(columnId),
                onSelected: (selected) => _toggleColumn(columnId, selected),
              ),
          ],
        ),
      ],
    );
  }

  Widget _buildInvoiceForm() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextField(
          controller: _storeName,
          decoration: const InputDecoration(
            labelText: 'اسم المتجر',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _headerText,
          maxLines: 2,
          minLines: 1,
          decoration: const InputDecoration(
            labelText: 'نص رأس الفاتورة',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        TextField(
          controller: _footerText,
          maxLines: 2,
          minLines: 1,
          decoration: const InputDecoration(
            labelText: 'نص تذييل الفاتورة',
            border: OutlineInputBorder(),
            isDense: true,
          ),
        ),
        const SizedBox(height: 12),
        Wrap(
          spacing: 16,
          runSpacing: 8,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            SizedBox(
              width: 280,
              child: DropdownButtonFormField<String>(
                initialValue: _paperSize,
                decoration: const InputDecoration(
                  labelText: 'حجم الورق',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  for (final size in SettingsService.paperSizes)
                    DropdownMenuItem(
                      value: size,
                      child: Text(_paperSizeLabels[size] ?? size),
                    ),
                ],
                onChanged: (value) => setState(
                  () => _paperSize = value ?? SettingsService.defaultPaperSize,
                ),
              ),
            ),
            SizedBox(
              width: 260,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('إظهار الرصيد السابق'),
                value: _showPreviousBalance,
                onChanged: (value) =>
                    setState(() => _showPreviousBalance = value),
              ),
            ),
            SizedBox(
              width: 260,
              child: SwitchListTile(
                contentPadding: EdgeInsets.zero,
                title: const Text('إظهار الأقساط المتأخرة'),
                value: _showOverdueInstallments,
                onChanged: (value) =>
                    setState(() => _showOverdueInstallments = value),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: FilledButton.icon(
            onPressed: _saving ? null : _saveInvoiceSettings,
            icon: const Icon(Icons.save_outlined),
            label: Text(_saving ? 'جارٍ الحفظ...' : 'حفظ بيانات الفاتورة'),
          ),
        ),
      ],
    );
  }

  Widget _buildBranches(ThemeData theme) {
    if (_branches.isEmpty) {
      return Text('لا توجد فروع محلية.', style: theme.textTheme.bodyMedium);
    }
    return Column(
      children: [
        for (final branch in _branches)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              Icons.storefront_outlined,
              color: theme.colorScheme.primary,
            ),
            title: Text('${branch.code} - ${branch.name}'),
            subtitle: Text(
              [
                if ((branch.address ?? '').trim().isNotEmpty)
                  branch.address!.trim(),
                if ((branch.phone ?? '').trim().isNotEmpty)
                  branch.phone!.trim(),
              ].join(' • '),
            ),
            trailing: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                if (branch.id == widget.branchId) ...[
                  _StatusBadge(
                    label: 'الفرع الحالي',
                    color: theme.colorScheme.primary,
                  ),
                  const SizedBox(width: 8),
                ],
                _StatusBadge(
                  label: branch.isActive ? 'نشط' : 'موقوف',
                  color: branch.isActive
                      ? theme.colorScheme.primary
                      : theme.colorScheme.outline,
                ),
              ],
            ),
          ),
      ],
    );
  }

  Widget _buildCategories(ThemeData theme) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Align(
          alignment: AlignmentDirectional.centerEnd,
          child: OutlinedButton.icon(
            onPressed: _addCategory,
            icon: const Icon(Icons.add),
            label: const Text('إضافة فئة'),
          ),
        ),
        if (_categories.isEmpty)
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              'لا توجد فئات مصروفات بعد.',
              style: theme.textTheme.bodyMedium,
            ),
          )
        else
          for (final category in _categories)
            SwitchListTile(
              dense: true,
              contentPadding: EdgeInsets.zero,
              title: Text(category.name ?? category.id),
              subtitle: Text(
                category.isConfidentialToOwner
                    ? 'خاصة بالمالك'
                    : 'ظاهرة للموظفين',
              ),
              value: category.isActive,
              onChanged: (value) => _toggleCategory(category, value),
            ),
      ],
    );
  }

  Widget _buildPeriods(ThemeData theme) {
    if (_periods.isEmpty) {
      return Text(
        'لا توجد فترات محاسبية مسجلة.',
        style: theme.textTheme.bodyMedium,
      );
    }
    return Column(
      children: [
        for (final period in _periods)
          ListTile(
            dense: true,
            contentPadding: EdgeInsets.zero,
            leading: Icon(
              period.isLocked ? Icons.lock_outline : Icons.lock_open_outlined,
              color: period.isLocked
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
            title: Text(_monthLabel(period.yearMonth)),
            subtitle: period.isLocked && period.lockedBy != null
                ? Text('قفلها: ${period.lockedBy}')
                : null,
            trailing: _StatusBadge(
              label: period.isLocked ? 'مقفلة' : 'مفتوحة',
              color: period.isLocked
                  ? theme.colorScheme.error
                  : theme.colorScheme.primary,
            ),
          ),
      ],
    );
  }

  Widget _buildAbout(ThemeData theme) {
    final about = _about;
    final workstation = about?.workstationCode;
    final schema = about?.schemaVersion;
    return Column(
      children: [
        _InfoRow(
          label: 'اسم التطبيق',
          value: about?.appName ?? SettingsService.appName,
        ),
        _InfoRow(
          label: 'إصدار مخطط البيانات المحلي',
          value: schema?.toString() ?? 'غير متاح',
        ),
        _InfoRow(
          label: 'رمز محطة العمل',
          value: workstation == null || workstation.isEmpty
              ? 'غير متاح'
              : workstation,
        ),
        const SizedBox(height: 4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            'الفرع الحالي: $_currentBranchLabel',
            style: theme.textTheme.bodySmall,
          ),
        ),
      ],
    );
  }
}

class _SettingsCard extends StatelessWidget {
  const _SettingsCard({
    required this.title,
    required this.icon,
    required this.child,
  });

  final String title;
  final IconData icon;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Card(
      margin: const EdgeInsets.only(bottom: 16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Icon(icon, color: theme.colorScheme.primary),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(title, style: theme.textTheme.titleMedium),
                ),
              ],
            ),
            const SizedBox(height: 12),
            child,
          ],
        ),
      ),
    );
  }
}

class _StatusBadge extends StatelessWidget {
  const _StatusBadge({required this.label, required this.color});

  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.1),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: color.withValues(alpha: 0.5)),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
        child: Text(label, style: TextStyle(color: color, fontSize: 12)),
      ),
    );
  }
}

class _InfoRow extends StatelessWidget {
  const _InfoRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Row(
        children: [
          Expanded(child: Text(label)),
          const SizedBox(width: 12),
          Flexible(
            child: Text(
              value,
              style: theme.textTheme.labelLarge,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ],
      ),
    );
  }
}
