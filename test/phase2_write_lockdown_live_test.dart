import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

/// Round 3 #5 live acceptance test: direct REST INSERT/UPDATE/DELETE by `anon`
/// and by an Employee JWT must fail with permission denied on ALL public tables.
///
/// Env-gated like `phase1_supabase_sync_test.dart`; run only against a project
/// where migration `20261219000001_phase2_round3_schema_fixes.sql` is applied:
///   SUPABASE_URL=... SUPABASE_ANON_KEY=... TEST_EMPLOYEE_EMAIL=... TEST_EMPLOYEE_PASSWORD=...
void main() {
  final supabaseUrl = Platform.environment['SUPABASE_URL'] ?? '';
  final supabaseAnonKey = Platform.environment['SUPABASE_ANON_KEY'] ?? '';
  final employeeEmail = Platform.environment['TEST_EMPLOYEE_EMAIL'] ?? '';
  final employeePassword = Platform.environment['TEST_EMPLOYEE_PASSWORD'] ?? '';

  final hasEnv = supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      employeeEmail.isNotEmpty &&
      employeePassword.isNotEmpty;

  test(
    'Direct REST INSERT/UPDATE/DELETE fail for anon and employee on all public tables',
    () async {
      final anonClient = SupabaseClient(supabaseUrl, supabaseAnonKey);
      final employeeClient = SupabaseClient(supabaseUrl, supabaseAnonKey);
      try {
        await employeeClient.auth.signInWithPassword(
          email: employeeEmail,
          password: employeePassword,
        );

        // Probe every synced/public table exposed by the migration contract.
        const tables = [
          'branches',
          'user_profiles',
          'products',
          'product_costs',
          'product_set_components',
          'branch_stock',
          'stock_movements',
          'customers',
          'suppliers',
          'plumbers',
          'opening_balances',
          'quotations',
          'quotation_items',
          'sales_invoices',
          'sales_invoice_items',
          'deliveries',
          'delivery_items',
          'sales_payments',
          'installment_schedules',
          'sales_returns',
          'sales_return_items',
          'purchases',
          'purchase_items',
          'purchase_returns',
          'purchase_return_items',
          'supplier_payments',
          'branch_transfers',
          'branch_transfer_items',
          'cashbox_shifts',
          'cashbox_movements',
          'cashbox_transfers',
          'plumber_payouts',
          'driver_payouts',
          'expense_categories',
          'expenses',
          'owner_withdrawals',
          'journal_entries',
          'journal_lines',
          'archive_logs',
          'archive_deletion_markers',
          'sync_conflicts',
          'audit_log',
        ];

        for (final client in [anonClient, employeeClient]) {
          final label = identical(client, anonClient) ? 'anon' : 'employee';
          for (final table in tables) {
            // INSERT must be denied (42501 permission denied) or fail before business logic.
            Object? insertError;
            try {
              await client.from(table).insert({'id': '00000000-0000-4000-8000-000000000000'});
            } catch (e) {
              insertError = e;
            }
            expect(insertError, isNotNull, reason: '$label INSERT on $table must fail');

            Object? updateError;
            try {
              await client
                  .from(table)
                  .update({'id': '00000000-0000-4000-8000-000000000000'})
                  .eq('id', '00000000-0000-4000-8000-000000000000');
            } catch (e) {
              updateError = e;
            }
            expect(updateError, isNotNull, reason: '$label UPDATE on $table must fail');

            Object? deleteError;
            try {
              await client
                  .from(table)
                  .delete()
                  .eq('id', '00000000-0000-4000-8000-000000000000');
            } catch (e) {
              deleteError = e;
            }
            expect(deleteError, isNotNull, reason: '$label DELETE on $table must fail');
          }
        }
      } finally {
        await anonClient.dispose();
        await employeeClient.dispose();
      }
    },
    skip: hasEnv ? false : 'Set SUPABASE_URL, SUPABASE_ANON_KEY, TEST_EMPLOYEE_EMAIL, TEST_EMPLOYEE_PASSWORD to run live write-lockdown test.',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}
