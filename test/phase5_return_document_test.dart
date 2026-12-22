import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/presentation/invoice_actions.dart';

void main() {
  late Phase1Database db;
  final at = DateTime.utc(2026, 12, 22, 10);

  setUp(() async {
    db = Phase1Database(NativeDatabase.memory());
    await db.into(db.localProducts).insert(
          LocalProductsCompanion.insert(
            id: 'P1',
            code: 'P-1',
            name: 'صنف',
            sellingPricePiasters: 5000,
          ),
        );
    await db.into(db.localSalesReturns).insert(
          LocalSalesReturnsCompanion.insert(
            id: 'RET-1',
            returnNumber: const Value('RET-0001'),
            originalInvoiceId: const Value('INV-1'),
            totalReturnPiasters: const Value(10000),
            cashRefundPiasters: const Value(4000),
            debtReducedPiasters: const Value(6000),
            clientCreatedAt: Value(at),
          ),
        );
    await db.into(db.localSalesReturnItems).insert(
          LocalSalesReturnItemsCompanion.insert(
            id: 'RI-1',
            returnId: 'RET-1',
            productId: const Value('P1'),
            quantityThousandths: const Value(2000),
            netUnitRefundPiasters: const Value(5000),
          ),
        );
  });

  tearDown(() => db.close());

  test('the return document is complete and titled', () async {
    final returnRow = await db.select(db.localSalesReturns).getSingle();
    final items = await db.select(db.localSalesReturnItems).get();
    final products = {
      for (final product in await db.select(db.localProducts).get())
        product.id: product,
    };

    final document = returnDocument(
      returnRow: returnRow,
      items: items,
      products: products,
      storeName: 'مدير المتجر',
      branchName: 'الفرع الرئيسي',
      employeeName: 'موظف',
      customerName: 'عميل',
      originalInvoiceNumber: 'INV-1',
      previousDebtPiasters: 6000,
      currentDebtPiasters: 0,
    );

    expect(document.documentTitle, 'مرتجع مبيعات');
    expect(document.invoiceNumber, 'RET-0001');
    expect(document.referenceNote, 'الفاتورة الأصلية: INV-1');
    expect(document.customerName, 'عميل');
    expect(document.lines.single.name, 'صنف');
    expect(document.lines.single.code, 'P-1');
    expect(document.lines.single.quantity, 2);
    expect(document.lines.single.lineTotalPiasters, 10000);
    expect(document.totalPiasters, 10000);
    expect(document.paidPiasters, 4000);
    expect(document.remainingPiasters, 6000);
    // The customer sees what each number means.
    expect(document.subtotalLabel, 'قيمة المرتجع');
    expect(document.totalLabel, 'صافي المرتجع');
    expect(document.paidLabel, 'المسترد نقداً');
    expect(document.remainingLabel, 'المخصوم من الدين');
    expect(
      document.balanceLabels,
      ['الرصيد السابق: 60.00', 'الرصيد الحالي: 0.00'],
    );
  });
}
