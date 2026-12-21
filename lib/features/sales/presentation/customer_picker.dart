import 'package:material_ui/material_ui.dart';

import '../../../data/local/phase1_db.dart';

/// Outcome of the customer picker: either an existing customer (or null for a
/// cash customer) or a request to open the new-customer form.
class CustomerPickerResult {
  final String? customerId;
  final bool createNew;

  const CustomerPickerResult.customer(this.customerId) : createNew = false;
  const CustomerPickerResult.createNew()
      : customerId = null,
        createNew = true;
}

Future<CustomerPickerResult?> pickCustomer(
  BuildContext context, {
  required List<LocalCustomer> customers,
  String? selectedId,
}) =>
    showDialog<CustomerPickerResult>(
      context: context,
      builder: (context) => CustomerPickerDialog(
        customers: customers,
        selectedId: selectedId,
      ),
    );

/// Searchable customer list (name or phone) with a cash option and a shortcut
/// to create a new customer.
class CustomerPickerDialog extends StatefulWidget {
  const CustomerPickerDialog({
    super.key,
    required this.customers,
    this.selectedId,
  });

  final List<LocalCustomer> customers;
  final String? selectedId;

  @override
  State<CustomerPickerDialog> createState() => _CustomerPickerDialogState();
}

class _CustomerPickerDialogState extends State<CustomerPickerDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim();
    final filtered = query.isEmpty
        ? widget.customers
        : widget.customers
            .where(
              (customer) =>
                  (customer.name ?? '').contains(query) ||
                  (customer.phone ?? '').contains(query),
            )
            .toList();
    return AlertDialog(
      title: const Text('اختيار العميل'),
      content: SizedBox(
        width: 420,
        height: 420,
        child: Column(
          children: [
            TextField(
              controller: _search,
              autofocus: true,
              onChanged: (_) => setState(() {}),
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'بحث بالاسم أو الهاتف',
                border: OutlineInputBorder(),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView(
                children: [
                  ListTile(
                    leading: const Icon(Icons.payments_outlined),
                    title: const Text('عميل نقدي'),
                    selected: widget.selectedId == null,
                    onTap: () => Navigator.of(context)
                        .pop(const CustomerPickerResult.customer(null)),
                  ),
                  const Divider(height: 1),
                  for (final customer in filtered)
                    ListTile(
                      leading: const Icon(Icons.person_outline),
                      title: Text(customer.name ?? customer.id),
                      subtitle: (customer.phone ?? '').isEmpty
                          ? null
                          : Text(customer.phone!),
                      selected: customer.id == widget.selectedId,
                      onTap: () => Navigator.of(context)
                          .pop(CustomerPickerResult.customer(customer.id)),
                    ),
                  if (filtered.isEmpty)
                    const Padding(
                      padding: EdgeInsets.all(16),
                      child: Text('لا يوجد عملاء مطابقون.'),
                    ),
                ],
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton.icon(
          onPressed: () => Navigator.of(context)
              .pop(const CustomerPickerResult.createNew()),
          icon: const Icon(Icons.person_add_alt),
          label: const Text('عميل جديد'),
        ),
        TextButton(
          onPressed: () => Navigator.of(context).pop(),
          child: const Text('إلغاء'),
        ),
      ],
    );
  }
}
