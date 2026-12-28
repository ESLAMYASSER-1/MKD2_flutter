import 'package:material_ui/material_ui.dart';

import '../../../core/printing/print_preferences.dart';
import '../../../data/local/phase1_db.dart';
import '../../customers/presentation/customers_page.dart';
import '../../suppliers/presentation/suppliers_page.dart';
import 'party_ledger_page.dart';

/// The «العملاء والموردون» section: customers, suppliers, plumbers and
/// drivers side by side.
class PartiesPage extends StatelessWidget {
  const PartiesPage({
    super.key,
    required this.db,
    required this.branchId,
    required this.employeeId,
    required this.isOwnerDevice,
    this.canCancelInvoice = false,
    this.canPurchase = false,
    this.printPreferences,
  });

  final Phase1Database db;
  final String branchId;
  final String employeeId;
  final bool isOwnerDevice;
  final bool canCancelInvoice;
  final bool canPurchase;
  final PrintPreferencesStore? printPreferences;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final scheme = theme.colorScheme;
    return DefaultTabController(
      length: 4,
      child: Column(
        children: [
          Material(
            color: scheme.surface,
            child: DecoratedBox(
              decoration: BoxDecoration(
                border: Border(
                  bottom: BorderSide(
                    color: scheme.outlineVariant.withValues(alpha: 0.7),
                  ),
                ),
              ),
              child: TabBar(
                labelColor: scheme.primary,
                unselectedLabelColor: scheme.onSurfaceVariant,
                indicatorSize: TabBarIndicatorSize.tab,
                dividerColor: Colors.transparent,
                tabs: const [
                  Tab(
                    icon: Icon(Icons.people_outline, size: 18),
                    text: 'العملاء',
                  ),
                  Tab(
                    icon: Icon(Icons.local_shipping_outlined, size: 18),
                    text: 'الموردون',
                  ),
                  Tab(
                    icon: Icon(Icons.plumbing_outlined, size: 18),
                    text: 'السباكون',
                  ),
                  Tab(
                    icon: Icon(Icons.delivery_dining_outlined, size: 18),
                    text: 'السائقون',
                  ),
                ],
              ),
            ),
          ),
          Expanded(
            child: TabBarView(
              children: [
                CustomersPage(
                  db: db,
                  branchId: branchId,
                  employeeId: employeeId,
                  isOwnerDevice: isOwnerDevice,
                  canCancelInvoice: canCancelInvoice,
                  printPreferences: printPreferences,
                ),
                SuppliersPage(
                  db: db,
                  branchId: branchId,
                  employeeId: employeeId,
                  isOwnerDevice: isOwnerDevice,
                  canPurchase: canPurchase,
                  printPreferences: printPreferences,
                ),
                PartyLedgerPage(db: db, kind: PartyLedgerKind.plumber),
                PartyLedgerPage(db: db, kind: PartyLedgerKind.driver),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
