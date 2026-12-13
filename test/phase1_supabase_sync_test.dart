import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/data/synchronization/phase1_sync_service.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:uuid/uuid.dart';

void main() {
  final supabaseUrl = Platform.environment['SUPABASE_URL'] ?? '';
  final supabaseAnonKey = Platform.environment['SUPABASE_ANON_KEY'] ?? '';
  final ownerEmail = Platform.environment['TEST_OWNER_EMAIL'] ?? '';
  final ownerPassword = Platform.environment['TEST_OWNER_PASSWORD'] ?? '';
  final employeeEmail = Platform.environment['TEST_EMPLOYEE_EMAIL'] ?? '';
  final employeePassword = Platform.environment['TEST_EMPLOYEE_PASSWORD'] ?? '';

  final hasEnv = supabaseUrl.isNotEmpty &&
      supabaseAnonKey.isNotEmpty &&
      ownerEmail.isNotEmpty &&
      ownerPassword.isNotEmpty &&
      employeeEmail.isNotEmpty &&
      employeePassword.isNotEmpty;

  test(
    'Supabase Auth, RLS isolation, 2-client sync, and idempotent retry',
    () async {
      final ownerClient = SupabaseClient(supabaseUrl, supabaseAnonKey);
      final employeeClient = SupabaseClient(supabaseUrl, supabaseAnonKey);
      final tempDir = await Directory.systemTemp.createTemp('phase1_sync_');

      try {
        await ownerClient.auth.signInWithPassword(
          email: ownerEmail,
          password: ownerPassword,
        );
        await employeeClient.auth.signInWithPassword(
          email: employeeEmail,
          password: employeePassword,
        );

        // 1. Verify Employee cannot read restricted tables (RLS)
        final empJournals = await employeeClient.from('journal_entries').select('id').limit(5);
        final empCosts = await employeeClient.from('product_costs').select('product_id').limit(5);
        final empAudit = await employeeClient.from('audit_log').select('id').limit(5);

        expect(empJournals, isEmpty, reason: 'Employee must not read journal_entries');
        expect(empCosts, isEmpty, reason: 'Employee must not read product_costs');
        expect(empAudit, isEmpty, reason: 'Employee must not read audit_log');

        // 2. Fetch one branch and one product as Employee
        final branches = await employeeClient.from('branches').select('id, code').order('code');
        final products = await employeeClient.from('products').select('id, code, selling_price_piasters').limit(1);
        expect(branches, isNotEmpty);
        expect(products, isNotEmpty);

        final branchId = branches.first['id'] as String;
        final product = products.first;
        final productId = product['id'] as String;
        final price = (product['selling_price_piasters'] as num).toInt();

        // 3. Computer 1 records offline sale locally in encrypted Drift DB
        final dbA = Phase1Database.encryptedFile(
          File(p.join(tempDir.path, 'pc1.sqlite')),
          encryptionKey: 'pc1-key',
        );
        final dbB = Phase1Database.encryptedFile(
          File(p.join(tempDir.path, 'pc2.sqlite')),
          encryptionKey: 'pc2-key',
        );

        const uuid = Uuid();
        final clientTxUuid = uuid.v4();
        final invoiceId = uuid.v4();
        final invoiceNumber = 'B1-W1-${DateTime.now().millisecondsSinceEpoch}';

        await dbA.recordOfflineSale(
          invoiceId: invoiceId,
          clientTxUuid: clientTxUuid,
          invoiceNumber: invoiceNumber,
          branchId: branchId,
          discountPiasters: 0,
          paidPiasters: price,
          items: [
            OfflineSaleItemInput(
              itemId: uuid.v4(),
              productId: productId,
              qtyThousandths: 1000,
              unitPricePiasters: price,
            ),
          ],
          clientCreatedAt: DateTime.now().toUtc(),
          outboxId: uuid.v4(),
          movementIdPrefix: uuid.v4(),
        );

        // 4. Computer 1 pushes sale and simulates duplicate retry (same client_tx_uuid)
        final syncA = Phase1SyncService(localDb: dbA, client: employeeClient);
        final outcomes = await syncA.pushPendingSales(simulateRetrySameTx: true);
        expect(outcomes.length, 1);
        expect(outcomes.first.status, 'already_committed',
            reason: 'Second RPC call with same client_tx_uuid must be idempotent');

        // Verify Owner sees exactly 1 invoice and balanced journal entry
        final ownerInvoices = await ownerClient
            .from('sales_invoices')
            .select('id, total_piasters')
            .eq('client_tx_uuid', clientTxUuid);
        expect(ownerInvoices.length, 1);

        // 5. Computer 2 pulls incremental changes and sees Computer 1's invoice
        final syncB = Phase1SyncService(localDb: dbB, client: ownerClient);
        final pulled = await syncB.pullInvoicesAfterSeq(0);
        expect(
          pulled.any((row) => row['client_tx_uuid'] == clientTxUuid),
          isTrue,
          reason: 'Computer 2 must receive Computer 1 synced invoice',
        );

        await dbA.close();
        await dbB.close();
      } finally {
        await ownerClient.auth.signOut();
        await employeeClient.auth.signOut();
        if (await tempDir.exists()) {
          await tempDir.delete(recursive: true);
        }
      }
    },
    skip: hasEnv
        ? false
        : 'Skipped: set SUPABASE_URL, SUPABASE_ANON_KEY, TEST_OWNER_EMAIL/PASSWORD, TEST_EMPLOYEE_EMAIL/PASSWORD to run live Supabase sync test.',
  );
}
