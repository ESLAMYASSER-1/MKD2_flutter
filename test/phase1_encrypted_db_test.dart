import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' show InsertMode, Value;
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shop_manager/data/local/phase1_db.dart';

void main() {
  late Directory tempDir;

  setUp(() async {
    tempDir = await Directory.systemTemp.createTemp('shop_manager_phase1_db_');
  });

  tearDown(() async {
    if (await tempDir.exists()) {
      await tempDir.delete(recursive: true);
    }
  });

  test('Encrypted Drift DB (sqlite3mc) works on Windows, rejects wrong key, searches 5000 items < 1s, and records offline sale atomically', () async {
    final dbFile = File(p.join(tempDir.path, 'phase1_encrypted.sqlite'));
    const correctKey = 'ShopManager#Phase1!2026';

    // 1. Open encrypted DB & seed 5,000 variants
    final db = Phase1Database.encryptedFile(dbFile, encryptionKey: correctKey);
    final entries = List.generate(5000, (i) {
      final idx = i + 1;
      return LocalProductsCompanion.insert(
        id: 'prod-$idx',
        code: 'SW-${idx.toString().padLeft(5, '0')}',
        name: idx == 3456
            ? 'خلاط مطبخ ديورافيت كروم موديل 3456'
            : 'طقم حمام خزف أبيض موديل $idx',
        sellingPricePiasters: 150000 + (idx % 100) * 100,
        stockQtyThousandths: const Value(10000), // 10.000 units
      );
    });

    await db.batch((batch) {
      batch.insertAll(db.localProducts, entries, mode: InsertMode.insertOrReplace);
    });

    // 2. Measure product search latency across 5,000 items
    final sw = Stopwatch()..start();
    final arabicMatches = await db.searchProducts('ديورافيت');
    final codeMatches = await db.searchProducts('SW-03456');
    sw.stop();

    expect(arabicMatches.length, 1);
    expect(arabicMatches.first.code, 'SW-03456');
    expect(codeMatches.length, 1);
    expect(sw.elapsedMilliseconds, lessThan(1000),
        reason: 'Search across 5,000 variants took ${sw.elapsedMilliseconds}ms');

    // 3. Record offline sale atomically (invoice + items + stock movement + outbox)
    await db.recordOfflineSale(
      invoiceId: 'inv-1',
      clientTxUuid: '11111111-2222-4333-8444-555555555555',
      invoiceNumber: 'B1-W1-000001',
      branchId: '11111111-1111-4111-8111-111111111101',
      discountPiasters: 5000,
      paidPiasters: 100000,
      items: const [
        OfflineSaleItemInput(
          itemId: 'item-1',
          productId: 'prod-3456',
          qtyThousandths: 2000, // 2 units
          unitPricePiasters: 155600,
        ),
      ],
      clientCreatedAt: DateTime.utc(2026, 12, 13, 20, 30),
      outboxId: 'outbox-1',
      movementIdPrefix: 'mov-1',
    );

    final invoices = await db.select(db.localSalesInvoices).get();
    final outboxRows = await db.select(db.syncOutbox).get();
    final updatedProd = (await db.searchProducts('SW-03456')).single;

    expect(invoices.length, 1);
    expect(invoices.first.syncStatus, 'pending');
    expect(invoices.first.totalPiasters, 2 * 155600 - 5000);
    expect(outboxRows.length, 1);
    expect(outboxRows.first.status, 'pending');
    expect(updatedProd.stockQtyThousandths, 8000); // 10 - 2 = 8

    await db.close();

    // 4. Verify file bytes on disk do NOT start with plaintext SQLite header
    final headerBytes = await dbFile.openRead(0, 16).first;
    final headerText = ascii.decode(headerBytes, allowInvalid: true);
    expect(headerText.startsWith('SQLite format 3'), isFalse,
        reason: 'Database file must be encrypted on disk, not plaintext SQLite.');

    // 5. Verify opening with wrong encryption key fails
    final wrongDb = Phase1Database.encryptedFile(dbFile, encryptionKey: 'wrong-key');
    await expectLater(
      () async => await wrongDb.select(wrongDb.localProducts).get(),
      throwsA(anything),
    );
    await wrongDb.close();

    // 6. Verify reopening with correct key succeeds and preserves data
    final reopenedDb = Phase1Database.encryptedFile(dbFile, encryptionKey: correctKey);
    final reopenedOutbox = await reopenedDb.select(reopenedDb.syncOutbox).get();
    expect(reopenedOutbox.length, 1);
    await reopenedDb.close();
  });
}
