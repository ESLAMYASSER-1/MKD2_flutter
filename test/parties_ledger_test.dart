import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/parties/presentation/party_ledger_page.dart';

void main() {
  late Phase1Database db;

  setUp(() => db = Phase1Database(NativeDatabase.memory()));
  tearDown(() => db.close());

  Future<void> pump(WidgetTester tester, PartyLedgerKind kind) async {
    tester.view.physicalSize = const Size(900, 1000);
    tester.view.devicePixelRatio = 1.0;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        home: Directionality(
          textDirection: TextDirection.rtl,
          child: Scaffold(body: PartyLedgerPage(db: db, kind: kind)),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('the plumbers screen lists plumbers and their payouts',
      (tester) async {
    await db.into(db.localPlumbers).insert(
          LocalPlumbersCompanion.insert(
            id: 'PL-1',
            name: const Value('خالد السباك'),
            phone: const Value('01000000000'),
            balancePiasters: const Value(25000),
          ),
        );
    await db.into(db.localPlumberPayouts).insert(
          LocalPlumberPayoutsCompanion.insert(
            id: 'PO-1',
            plumberId: const Value('PL-1'),
            payoutNumber: const Value('PAY-1'),
            amountPiasters: const Value(10000),
            createdAt: Value(DateTime.utc(2026, 12, 20)),
          ),
        );

    await pump(tester, PartyLedgerKind.plumber);
    expect(find.text('خالد السباك'), findsOneWidget);
    expect(find.text('250.00 ج.م'), findsOneWidget);

    await tester.tap(find.text('خالد السباك'));
    await tester.pumpAndSettle();
    expect(find.text('PAY-1'), findsOneWidget);
    expect(find.text('100.00 ج.م'), findsOneWidget);
  });

  testWidgets('the drivers screen lists drivers', (tester) async {
    await db.into(db.localDrivers).insert(
          LocalDriversCompanion.insert(
            id: 'DR-1',
            name: const Value('أحمد السائق'),
            phone: const Value('01111111111'),
          ),
        );

    await pump(tester, PartyLedgerKind.driver);
    expect(find.text('أحمد السائق'), findsOneWidget);
    expect(find.text('01111111111'), findsOneWidget);
  });

  testWidgets('adding a plumber writes the row and a sync event',
      (tester) async {
    await pump(tester, PartyLedgerKind.plumber);

    await tester.tap(find.byIcon(Icons.add));
    await tester.pumpAndSettle();
    final dialogFields = find.descendant(
      of: find.byType(AlertDialog),
      matching: find.byType(TextField),
    );
    await tester.enterText(dialogFields.at(0), 'سباك جديد');
    await tester.enterText(dialogFields.at(1), '01011111111');
    await tester.tap(find.text('حفظ'));
    await tester.pumpAndSettle();

    final row = await db.select(db.localPlumbers).getSingle();
    expect(row.name, 'سباك جديد');
    expect(row.phone, '01011111111');
    final outbox = await db.select(db.syncOutbox).getSingle();
    expect(outbox.eventType, 'sync_party');
    expect(outbox.payloadJson, contains('"party_type":"plumber"'));
    expect(find.text('سباك جديد'), findsOneWidget);
  });
}
