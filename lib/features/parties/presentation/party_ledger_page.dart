import 'dart:convert';

import 'package:drift/drift.dart' hide Column;
import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../../core/printing/phase1_arabic_print.dart' show formatEgp;
import '../../../data/local/phase1_db.dart';

enum PartyLedgerKind {
  plumber(title: 'السباكون', single: 'السباك'),
  driver(title: 'السائقون', single: 'السائق');

  final String title;
  final String single;

  const PartyLedgerKind({required this.title, required this.single});
}

/// One plumber/driver row normalized from its table.
class _Party {
  final String id;
  final String? name;
  final String? phone;
  final String? notes;
  final int balancePiasters;
  final bool isActive;

  const _Party({
    required this.id,
    required this.name,
    required this.phone,
    required this.notes,
    required this.balancePiasters,
    required this.isActive,
  });

  String get displayName => (name == null || name!.isEmpty) ? id : name!;
}

/// One payout row normalized from the plumber/driver payout table.
class _Payout {
  final String id;
  final String? number;
  final int amountPiasters;
  final String status;
  final String? paymentMethod;
  final String? reversalOf;
  final DateTime? createdAt;

  const _Payout({
    required this.id,
    required this.number,
    required this.amountPiasters,
    required this.status,
    required this.paymentMethod,
    required this.reversalOf,
    required this.createdAt,
  });
}

/// Read-only directory and payout history for plumbers or drivers.
///
/// The server owns these parties (writes stay RPC-only and the app has no
/// create/edit RPC for them yet), so this screen shows balances, contact data
/// and every payout mirrored locally.
class PartyLedgerPage extends StatefulWidget {
  const PartyLedgerPage({super.key, required this.db, required this.kind});

  final Phase1Database db;
  final PartyLedgerKind kind;

  @override
  State<PartyLedgerPage> createState() => _PartyLedgerPageState();
}

class _PartyLedgerPageState extends State<PartyLedgerPage> {
  final _search = TextEditingController();
  List<_Party> _rows = const [];
  bool _loading = true;
  String? _error;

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
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final query = _search.text.trim();
      final List<_Party> rows;
      if (widget.kind == PartyLedgerKind.plumber) {
        final select = widget.db.select(widget.db.localPlumbers)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]);
        if (query.isNotEmpty) {
          select.where((t) => t.name.contains(query) | t.phone.contains(query));
        }
        rows = [
          for (final row in await select.get())
            _Party(
              id: row.id,
              name: row.name,
              phone: row.phone,
              notes: row.notes,
              balancePiasters: row.balancePiasters,
              isActive: row.isActive,
            ),
        ];
      } else {
        final select = widget.db.select(widget.db.localDrivers)
          ..orderBy([(t) => OrderingTerm.asc(t.name)]);
        if (query.isNotEmpty) {
          select.where((t) => t.name.contains(query) | t.phone.contains(query));
        }
        rows = [
          for (final row in await select.get())
            _Party(
              id: row.id,
              name: row.name,
              phone: row.phone,
              notes: null,
              balancePiasters: row.balancePiasters,
              isActive: row.isActive,
            ),
        ];
      }
      if (!mounted) return;
      setState(() {
        _rows = rows;
        _loading = false;
      });
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = '$error';
      });
    }
  }

  Future<List<_Payout>> _payoutsOf(_Party party) async {
    if (widget.kind == PartyLedgerKind.plumber) {
      final rows =
          await (widget.db.select(widget.db.localPlumberPayouts)
                ..where((t) => t.plumberId.equals(party.id))
                ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
              .get();
      return [
        for (final row in rows)
          _Payout(
            id: row.id,
            number: row.payoutNumber,
            amountPiasters: row.amountPiasters,
            status: row.status,
            paymentMethod: row.paymentMethod,
            reversalOf: row.reversalOf,
            createdAt: row.createdAt,
          ),
      ];
    }
    final rows =
        await (widget.db.select(widget.db.localDriverPayouts)
              ..where((t) => t.driverId.equals(party.id))
              ..orderBy([(t) => OrderingTerm.desc(t.createdAt)]))
            .get();
    return [
      for (final row in rows)
        _Payout(
          id: row.id,
          number: row.payoutNumber,
          amountPiasters: row.amountPiasters,
          status: row.status,
          paymentMethod: row.paymentMethod,
          reversalOf: row.reversalOf,
          createdAt: row.createdAt,
        ),
    ];
  }

  Future<void> _open(_Party party) async {
    final payouts = await _payoutsOf(party);
    if (!mounted) return;
    final edit = await showDialog<bool>(
      context: context,
      builder: (dialogContext) => AlertDialog(
        title: Text('${widget.kind.single}: ${party.displayName}'),
        content: SizedBox(
          width: 520,
          child: ListView(
            shrinkWrap: true,
            children: [
              _detail('الهاتف', party.phone ?? '-'),
              _detail('الرصيد', formatEgp(party.balancePiasters)),
              _detail('الحالة', party.isActive ? 'نشط' : 'موقوف'),
              if (party.notes != null && party.notes!.trim().isNotEmpty)
                _detail('ملاحظات', party.notes!),
              const Divider(height: 24),
              Text(
                'الدفعات',
                style: Theme.of(dialogContext).textTheme.titleSmall,
              ),
              if (payouts.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(8),
                  child: Text('لا توجد دفعات مسجلة على هذا الجهاز.'),
                )
              else
                for (final payout in payouts)
                  ListTile(
                    dense: true,
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.payments_outlined),
                    title: Text(payout.number ?? payout.id),
                    subtitle: Text(
                      '${payout.createdAt?.toString().split('.').first ?? ''} • '
                      '${payout.paymentMethod ?? ''}'
                      '${payout.reversalOf == null ? '' : ' • معكوسة'}',
                    ),
                    trailing: Text(formatEgp(payout.amountPiasters)),
                  ),
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.of(dialogContext).pop(false),
            child: const Text('إغلاق'),
          ),
          ElevatedButton.icon(
            onPressed: () => Navigator.of(dialogContext).pop(true),
            icon: const Icon(Icons.edit_outlined),
            label: const Text('تعديل'),
          ),
        ],
      ),
    );
    if (edit == true && mounted) {
      await _edit(party);
    }
  }

  Future<void> _edit([_Party? party]) async {
    final result =
        await showDialog<({String name, String phone, String? notes})>(
          context: context,
          builder: (_) => _PartyEditorDialog(kind: widget.kind, party: party),
        );
    if (result == null || !mounted) return;

    final id = party?.id ?? const Uuid().v4();
    final now = DateTime.now().toUtc();
    await widget.db.transaction(() async {
      if (widget.kind == PartyLedgerKind.plumber) {
        if (party == null) {
          await widget.db
              .into(widget.db.localPlumbers)
              .insert(
                LocalPlumbersCompanion.insert(
                  id: id,
                  name: Value(result.name),
                  phone: Value(result.phone),
                  notes: Value(result.notes),
                ),
              );
        } else {
          await (widget.db.update(
            widget.db.localPlumbers,
          )..where((t) => t.id.equals(id))).write(
            LocalPlumbersCompanion(
              name: Value(result.name),
              phone: Value(result.phone),
              notes: Value(result.notes),
            ),
          );
        }
      } else {
        if (party == null) {
          await widget.db
              .into(widget.db.localDrivers)
              .insert(
                LocalDriversCompanion.insert(
                  id: id,
                  name: Value(result.name),
                  phone: Value(result.phone),
                ),
              );
        } else {
          await (widget.db.update(
            widget.db.localDrivers,
          )..where((t) => t.id.equals(id))).write(
            LocalDriversCompanion(
              name: Value(result.name),
              phone: Value(result.phone),
            ),
          );
        }
      }
      await widget.db
          .into(widget.db.syncOutbox)
          .insert(
            SyncOutboxCompanion.insert(
              id: const Uuid().v4(),
              clientTxUuid: const Uuid().v4(),
              eventType: 'sync_party',
              payloadJson: jsonEncode({
                'party_type': widget.kind == PartyLedgerKind.plumber
                    ? 'plumber'
                    : 'driver',
                'id': id,
                'name': result.name,
                'phone': result.phone,
                if (widget.kind == PartyLedgerKind.plumber)
                  'notes': result.notes,
              }),
              createdAt: now,
            ),
          );
    });
    await _load();
  }

  Widget _detail(String label, String value) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 2),
    child: Row(
      children: [
        SizedBox(width: 90, child: Text(label)),
        Expanded(child: Text(value)),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    final isPlumber = widget.kind == PartyLedgerKind.plumber;
    final icon = isPlumber
        ? Icons.plumbing_outlined
        : Icons.delivery_dining_outlined;
    final activeCount = _rows.where((p) => p.isActive).length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsetsDirectional.fromSTEB(16, 16, 16, 8),
          child: Container(
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(16),
              gradient: LinearGradient(
                begin: AlignmentDirectional.topStart,
                end: AlignmentDirectional.bottomEnd,
                colors: [scheme.primary, const Color(0xFF0A5C4B)],
              ),
            ),
            child: Row(
              children: [
                Container(
                  width: 40,
                  height: 40,
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.16),
                    borderRadius: BorderRadius.circular(10),
                  ),
                  child: Icon(icon, color: Colors.white),
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        widget.kind.title,
                        style: theme.textTheme.titleMedium?.copyWith(
                          color: Colors.white,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        'إجمالي: ${_rows.length} • نشط: $activeCount',
                        style: theme.textTheme.bodySmall?.copyWith(
                          color: Colors.white.withValues(alpha: 0.85),
                        ),
                      ),
                    ],
                  ),
                ),
                FilledButton.icon(
                  onPressed: () => _edit(),
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: scheme.primary,
                  ),
                  icon: const Icon(Icons.add),
                  label: Text('إضافة ${widget.kind.single}'),
                ),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
          child: Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _search,
                  onChanged: (_) {
                    setState(() {});
                    _load();
                  },
                  textInputAction: TextInputAction.search,
                  decoration: InputDecoration(
                    prefixIcon: const Icon(Icons.search_rounded),
                    hintText: 'بحث بالاسم أو الهاتف',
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
                        ? IconButton(
                            tooltip: 'تحديث',
                            icon: const Icon(Icons.refresh),
                            onPressed: _load,
                          )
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
            ],
          ),
        ),
        if (_error != null)
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Text(_error!, style: TextStyle(color: scheme.error)),
          ),
        Expanded(
          child: _loading
              ? const Center(child: CircularProgressIndicator())
              : _rows.isEmpty
              ? Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Icon(icon, size: 40, color: scheme.onSurfaceVariant),
                        const SizedBox(height: 10),
                        Text(
                          _search.text.trim().isEmpty
                              ? 'لا يوجد ${widget.kind.title} بعد.'
                              : 'لا توجد نتائج مطابقة.',
                          style: theme.textTheme.titleSmall,
                        ),
                      ],
                    ),
                  ),
                )
              : ListView.separated(
                  itemCount: _rows.length,
                  separatorBuilder: (_, _) => const Divider(height: 1),
                  itemBuilder: (context, index) {
                    final party = _rows[index];
                    return ListTile(
                      leading: Icon(icon),
                      title: Text(party.displayName),
                      subtitle: Text(
                        '${party.phone ?? '-'}'
                        '${party.isActive ? '' : ' • موقوف'}',
                      ),
                      trailing: Text(
                        formatEgp(party.balancePiasters),
                        style: theme.textTheme.titleSmall?.copyWith(
                          color: party.balancePiasters == 0
                              ? null
                              : party.balancePiasters > 0
                              ? Colors.red
                              : Colors.green,
                        ),
                      ),
                      onTap: () => _open(party),
                    );
                  },
                ),
        ),
      ],
    );
  }
}

class _PartyEditorDialog extends StatefulWidget {
  const _PartyEditorDialog({required this.kind, this.party});

  final PartyLedgerKind kind;
  final _Party? party;

  @override
  State<_PartyEditorDialog> createState() => _PartyEditorDialogState();
}

class _PartyEditorDialogState extends State<_PartyEditorDialog> {
  late final _name = TextEditingController(text: widget.party?.name ?? '');
  late final _phone = TextEditingController(text: widget.party?.phone ?? '');
  late final _notes = TextEditingController(text: widget.party?.notes ?? '');
  String? _error;

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _notes.dispose();
    super.dispose();
  }

  void _save() {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'الاسم مطلوب.');
      return;
    }
    Navigator.of(context).pop((
      name: name,
      phone: _phone.text.trim(),
      notes: widget.kind == PartyLedgerKind.plumber ? _notes.text.trim() : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final isEdit = widget.party != null;
    return AlertDialog(
      title: Text('${isEdit ? 'تعديل' : 'إضافة'} ${widget.kind.single}'),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: _name,
              decoration: const InputDecoration(
                labelText: 'الاسم',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 12),
            TextField(
              controller: _phone,
              decoration: const InputDecoration(
                labelText: 'الهاتف',
                border: OutlineInputBorder(),
              ),
            ),
            if (widget.kind == PartyLedgerKind.plumber) ...[
              const SizedBox(height: 12),
              TextField(
                controller: _notes,
                maxLines: 2,
                decoration: const InputDecoration(
                  labelText: 'ملاحظات',
                  border: OutlineInputBorder(),
                ),
              ),
            ],
            if (_error != null) ...[
              const SizedBox(height: 12),
              Text(
                _error!,
                style: TextStyle(color: Theme.of(context).colorScheme.error),
              ),
            ],
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
        ElevatedButton(onPressed: _save, child: const Text('حفظ')),
      ],
    );
  }
}
