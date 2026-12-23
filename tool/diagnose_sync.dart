// Read-only diagnostic for the local encrypted database.
//
//   dart run tool/diagnose_sync.dart
//
// Prints the sync outbox, unconfirmed stock deltas, the branch stock mirror and
// the recent set conversions so a sync problem can be traced on a real device.
// It never writes: the connection is opened with `PRAGMA query_only = ON`.
import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:shop_manager/core/config/app_data_location.dart';
import 'package:shop_manager/core/security/windows_dpapi.dart';
import 'package:shop_manager/data/local/local_db_key_file.dart';
import 'package:sqlite3/sqlite3.dart';

Future<void> main() async {
  final location = await AppDataLocation.resolve();
  final dataDir =
      location?.dataDirectory ?? AppDataLocation.defaultDataDirectory();
  final dbFile = File(p.join(dataDir.path, 'mkd2_local.db'));
  if (!dbFile.existsSync()) {
    stderr.writeln('No local database at ${dbFile.path}');
    exitCode = 1;
    return;
  }
  if (!WindowsDpapi.isSupported) {
    stderr.writeln('Windows DPAPI is required.');
    exitCode = 1;
    return;
  }
  final keyFile =
      LocalDbKeyFile(file: File(p.join(dataDir.path, 'local_db_key_dpapi_blob')));
  final key = await keyFile.readKey();

  final db = sqlite3.open(dbFile.path);
  try {
    db.execute("PRAGMA key = '${encodeLocalDbKey(key)}';");
    db.execute('PRAGMA query_only = ON;');

    void dump(String title, String sql) {
      stdout.writeln('\n== $title ==');
      for (final row in db.select(sql)) {
        stdout.writeln(row);
      }
    }

    dump(
      'sync outbox (newest 25)',
      'select id, event_type, status, committed_server_sync_seq, retry_count, '
          'last_error, created_at from sync_outbox order by created_at desc limit 25',
    );
    dump(
      'stock deltas by product',
      'select branch_id, product_id, confirmed, count(*) as rows, '
          'sum(qty_delta_thousandths) as qty_delta, '
          'sum(reserved_delta_thousandths) as reserved_delta '
          'from local_stock_deltas group by branch_id, product_id, confirmed '
          'order by confirmed, product_id',
    );
    dump(
      'branch stock mirror',
      'select branch_id, product_id, server_quantity_thousandths, '
          'server_reserved_qty_thousandths, sync_seq from local_branch_stock '
          'order by product_id',
    );
    dump(
      'recent set conversions',
      'select id, conversion_number, direction, quantity_thousandths, '
          'set_product_id, client_created_at from local_set_conversions '
          'order by client_created_at desc limit 5',
    );
    dump(
      'sync cursors',
      'select table_name, last_sync_seq, last_synced_at from sync_cursors',
    );
    dump(
      'products (code / name / branch stock)',
      'select pr.id, pr.code, pr.name, bs.server_quantity_thousandths as branch_qty '
          'from local_products pr left join local_branch_stock bs on bs.product_id = pr.id '
          'order by pr.code limit 40',
    );

    dump(
      'recent invoices',
      'select id, invoice_number, customer_id, branch_id, total_piasters, '
          'paid_piasters, remaining_piasters, status, sale_type, sync_status, '
          'client_created_at from local_sales_invoices '
          'order by client_created_at desc limit 10',
    );
    dump(
      'recent payments',
      'select id, receipt_number, customer_id, branch_id, amount_piasters, '
          'direction, client_created_at from local_sales_payments '
          'order by client_created_at desc limit 10',
    );
    dump(
      'recent returns',
      'select id, return_number, original_invoice_id, receiving_branch_id, '
          'total_return_piasters, cash_refund_piasters, client_created_at '
          'from local_sales_returns order by client_created_at desc limit 10',
    );
    dump(
      'counts',
      'select '
          '(select count(*) from local_sales_invoices) as invoices, '
          '(select count(*) from local_sales_invoice_items) as invoice_items, '
          '(select count(*) from local_sales_payments) as payments, '
          '(select count(*) from local_sales_returns) as returns, '
          '(select count(*) from local_customers) as customers, '
          '(select count(*) from sync_outbox) as outbox',
    );

    dump(
      'customer balance vs open invoices',
      "select c.name, c.balance_piasters as stored_balance, "
      "coalesce((select sum(i.total_piasters - i.paid_piasters "
      "  - coalesce((select sum(a.amount_piasters) from local_payment_allocations a where a.invoice_id = i.id), 0) "
      "  - coalesce((select sum(r.debt_reduced_piasters) from local_sales_returns r where r.original_invoice_id = i.id and r.status = 'posted'), 0) "
      "  ) from local_sales_invoices i where i.customer_id = c.id and i.status = 'posted'), 0) as derived_open, "
      "(select count(*) from local_sales_invoices i where i.customer_id = c.id and i.status = 'posted') as open_invoices "
      "from local_customers c order by c.name",
    );

    dump(
      'payments vs allocations by customer',
      "select c.name, "
      "coalesce((select sum(py.amount_piasters) from local_sales_payments py where py.customer_id = c.id), 0) as payments, "
      "coalesce((select sum(a.amount_piasters) from local_payment_allocations a join local_sales_payments py on py.id = a.payment_id where py.customer_id = c.id), 0) as allocated "
      "from local_customers c order by c.name",
    );

    dump(
      'unbalanced journal entries',
      'select e.id, sum(l.debit_piasters) as debit, '
          'sum(l.credit_piasters) as credit from local_journal_entries e '
          'join local_journal_lines l on l.entry_id = e.id '
          'group by e.id having sum(l.debit_piasters) <> sum(l.credit_piasters) '
          'limit 20',
    );
    dump(
      'invoices where paid + remaining <> total',
      'select id, invoice_number, total_piasters, paid_piasters, '
          'remaining_piasters from local_sales_invoices '
          'where paid_piasters + remaining_piasters <> total_piasters limit 20',
    );
    dump(
      'negative branch stock',
      'select branch_id, product_id, server_quantity_thousandths '
          'from local_branch_stock where server_quantity_thousandths < 0 limit 20',
    );

    dump(
      'reversal invoices',
      "select id, invoice_number, customer_id, total_piasters, paid_piasters, "
      "remaining_piasters, status, sale_type, reversal_of "
      "from local_sales_invoices where sale_type = 'reversal' "
      "order by client_created_at desc limit 10",
    );
    dump(
      'cash movements of cancellations and their originals',
      "select id, branch_id, direction, amount_piasters, source_type, source_id, created_at "
      "from local_cashbox_movements "
      "where source_type in ('invoice_cancel', 'sale') "
      "order by created_at desc limit 20",
    );

    dump(
      'invoices with services vs cashbox',
      "select i.invoice_number, i.total_piasters, i.paid_piasters, "
      "i.remaining_piasters, "
      "(select coalesce(sum(m.amount_piasters), 0) from local_cashbox_movements m "
      " where m.source_id = i.id and m.source_type = 'sale') as cash_in, "
      "(select coalesce(sum(s.amount_piasters), 0) from local_sales_invoice_services s "
      " where s.invoice_id = i.id) as services, "
      "i.customer_id "
      "from local_sales_invoices i "
      "where exists (select 1 from local_sales_invoice_services s where s.invoice_id = i.id) "
      "order by i.client_created_at desc limit 8",
    );
    dump(
      'party balances vs payouts',
      "select 'plumber' as kind, id, name, balance_piasters from local_plumbers "
      "union all select 'driver', id, name, balance_piasters from local_drivers",
    );

    stdout.writeln('\n== rejected document payloads ==');
    final rejected = db.select(
      'select event_type, payload_json, last_error from sync_outbox '
      "where status = 'rejected_review' order by created_at desc limit 30",
    );
    final customerIds =
        db.select('select id from local_customers').map((r) => r['id']).toSet();
    for (final row in rejected) {
      final payload =
          jsonDecode(row['payload_json'] as String) as Map<String, dynamic>;
      final items = (payload['p_items'] as List?) ?? const [];
      final customerId = payload['p_customer_id'] as String?;
      stdout.writeln({
        'event': row['event_type'],
        'error': row['last_error'],
        'paid': payload['p_paid_piasters'],
        'total': payload['p_client_total_piasters'],
        'customer': customerId == null
            ? null
            : '$customerId (${customerIds.contains(customerId) ? 'local' : 'MISSING'})',
        'items': [
          for (final item in items)
            '${(item as Map)['product_id']} x${item['quantity']}'
        ],
      });
    }
  } finally {
    db.close();
  }
}
