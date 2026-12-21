import 'package:drift/drift.dart';

import '../../../data/local/phase1_db.dart';

/// Multi-condition invoice search. Every non-empty field must match (AND):
/// for example customer "أحمد" + item "خلاط" returns only that customer's
/// invoices that contain the item.
class InvoiceSearchCriteria {
  final String invoiceNumber;
  final String customer;
  final String product;

  const InvoiceSearchCriteria({
    this.invoiceNumber = '',
    this.customer = '',
    this.product = '',
  });

  bool get isEmpty =>
      invoiceNumber.trim().isEmpty &&
      customer.trim().isEmpty &&
      product.trim().isEmpty;
}

/// Newest first. Returns an empty list as soon as one condition cannot match.
Future<List<LocalSalesInvoice>> searchLocalInvoices(
  Phase1Database db,
  InvoiceSearchCriteria criteria, {
  int limit = 30,
}) async {
  final select = db.select(db.localSalesInvoices)
    ..orderBy([(t) => OrderingTerm.desc(t.clientCreatedAt)])
    ..limit(limit);
  final table = db.localSalesInvoices;
  Expression<bool>? predicate;
  void add(Expression<bool> expression) {
    predicate = predicate == null ? expression : predicate! & expression;
  }

  final invoiceNumber = criteria.invoiceNumber.trim();
  if (invoiceNumber.isNotEmpty) {
    add(table.invoiceNumber.contains(invoiceNumber));
  }

  final customer = criteria.customer.trim();
  if (customer.isNotEmpty) {
    final customers = await (db.select(db.localCustomers)
          ..where((c) => c.name.contains(customer) | c.phone.contains(customer)))
        .get();
    final ids = customers.map((c) => c.id).toList();
    if (ids.isEmpty) return const [];
    add(table.customerId.isIn(ids));
  }

  final product = criteria.product.trim();
  if (product.isNotEmpty) {
    final products = await (db.select(db.localProducts)
          ..where((p) => p.name.contains(product) | p.code.contains(product)))
        .get();
    final productIds = products.map((p) => p.id).toList();
    if (productIds.isEmpty) return const [];
    final items = await (db.select(db.localSalesInvoiceItems)
          ..where((t) => t.productId.isIn(productIds)))
        .get();
    final invoiceIds = items.map((item) => item.invoiceId).toSet().toList();
    if (invoiceIds.isEmpty) return const [];
    add(table.id.isIn(invoiceIds));
  }

  if (predicate != null) {
    select.where((_) => predicate!);
  }
  return select.get();
}
