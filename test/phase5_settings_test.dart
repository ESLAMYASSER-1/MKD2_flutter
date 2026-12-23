import 'dart:convert';

import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/core/errors/failures.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/settings/application/settings_service.dart';
import 'package:shop_manager/features/settings/presentation/settings_page.dart';

void main() {
  late Phase1Database db;
  late SettingsService service;
  var counter = 0;

  setUp(() {
    counter = 0;
    db = Phase1Database(NativeDatabase.memory());
    service = SettingsService(
      db: db,
      newId: () => 'id-${++counter}',
      nowUtc: () => DateTime.utc(2026, 12, 22, 9),
    );
  });

  tearDown(() => db.close());

  group('invoice settings', () {
    test('falls back from the branch row to the branch-less row to defaults',
        () async {
      final defaults = await service.invoiceSettings(branchId: 'B1');
      expect(defaults.paperSize, 'a4');
      expect(defaults.showPreviousBalance, isTrue);
      expect(defaults.showOverdueInstallments, isTrue);
      expect(defaults.storeName, '');
      expect(defaults.id, isNull);

      await db.into(db.localInvoiceSettings).insert(
            LocalInvoiceSettingsCompanion.insert(
              id: 'global',
              storeName: const Value('المتجر العام'),
              paperSize: const Value('a5'),
            ),
          );

      final global = await service.invoiceSettings(branchId: 'B1');
      expect(global.storeName, 'المتجر العام');
      expect(global.paperSize, 'a5');
      expect(global.branchId, isNull);

      await db.into(db.localInvoiceSettings).insert(
            LocalInvoiceSettingsCompanion.insert(
              id: 'branch',
              branchId: const Value('B1'),
              storeName: const Value('فرع أول'),
              paperSize: const Value('thermal80'),
            ),
          );

      final branch = await service.invoiceSettings(branchId: 'B1');
      expect(branch.storeName, 'فرع أول');
      expect(branch.paperSize, 'thermal80');
      expect(branch.branchId, 'B1');

      // Other branches still see the branch-less row.
      final other = await service.invoiceSettings(branchId: 'B2');
      expect(other.storeName, 'المتجر العام');
      expect(other.branchId, isNull);
    });

    test('save upserts one row and queues a sync_invoice_settings event',
        () async {
      final saved = await service.saveInvoiceSettings(
        branchId: 'B1',
        storeName: 'متجر النور',
        headerText: 'أهلاً',
        footerText: 'شكراً',
        paperSize: 'thermal80',
        showPreviousBalance: false,
        showOverdueInstallments: false,
      );

      expect(saved.storeName, 'متجر النور');
      expect(saved.paperSize, 'thermal80');
      expect(saved.showPreviousBalance, isFalse);
      expect(saved.showOverdueInstallments, isFalse);

      final rows = await db.select(db.localInvoiceSettings).get();
      expect(rows, hasLength(1));
      expect(rows.single.branchId, 'B1');

      var outbox = await db.select(db.syncOutbox).get();
      expect(outbox, hasLength(1));
      expect(outbox.single.eventType, 'sync_invoice_settings');
      var payload =
          jsonDecode(outbox.single.payloadJson) as Map<String, dynamic>;
      expect(payload['p_id'], rows.single.id);
      expect(payload['p_branch_id'], 'B1');
      expect(payload['p_store_name'], 'متجر النور');
      expect(payload['p_header_text'], 'أهلاً');
      expect(payload['p_footer_text'], 'شكراً');
      expect(payload['p_paper_size'], 'thermal80');
      expect(payload['p_show_previous_balance'], isFalse);
      expect(payload['p_show_overdue_installments'], isFalse);
      expect(payload['p_sync_protocol_version'], 1);

      await service.saveInvoiceSettings(
        branchId: 'B1',
        storeName: 'متجر النور 2',
        paperSize: 'a5',
      );

      final after = await db.select(db.localInvoiceSettings).get();
      expect(after, hasLength(1));
      expect(after.single.id, rows.single.id);
      expect(after.single.storeName, 'متجر النور 2');
      expect(after.single.paperSize, 'a5');
      outbox = await db.select(db.syncOutbox).get();
      expect(outbox, hasLength(2));
      payload = jsonDecode(outbox.last.payloadJson) as Map<String, dynamic>;
      expect(payload['p_paper_size'], 'a5');
    });

    test('rejects an unsupported paper size without writing', () async {
      await expectLater(
        service.saveInvoiceSettings(paperSize: 'b5x'),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await db.select(db.localInvoiceSettings).get(), isEmpty);
      expect(await db.select(db.syncOutbox).get(), isEmpty);
    });
  });

  group('expense categories', () {
    test('add stores confidentiality and queues an upsert', () async {
      final category = await service.addExpenseCategory(
        name: '  كهرباء  ',
        confidentialToOwner: true,
      );

      expect(category.name, 'كهرباء');
      expect(category.isConfidentialToOwner, isTrue);
      expect(category.isActive, isTrue);

      final outbox = await db.select(db.syncOutbox).getSingle();
      expect(outbox.eventType, 'sync_expense_category');
      final payload =
          jsonDecode(outbox.payloadJson) as Map<String, dynamic>;
      expect(payload['p_action'], 'upsert');
      expect(payload['p_id'], category.id);
      expect(payload['p_name'], 'كهرباء');
      expect(payload['p_is_confidential_to_owner'], isTrue);
      expect(payload['p_is_active'], isTrue);
      expect(payload['p_sync_protocol_version'], 1);
    });

    test('toggle updates the row and queues the toggle action', () async {
      final category = await service.addExpenseCategory(name: 'إيجار');
      final toggled =
          await service.setExpenseCategoryActive(category.id, false);

      expect(toggled.isActive, isFalse);
      final rows = await db.select(db.localExpenseCategories).get();
      expect(rows.single.isActive, isFalse);

      final events = await db.select(db.syncOutbox).get();
      expect(events, hasLength(2));
      final payload =
          jsonDecode(events.last.payloadJson) as Map<String, dynamic>;
      expect(payload['p_action'], 'toggle');
      expect(payload['p_id'], category.id);
      expect(payload['p_is_active'], isFalse);
      expect(payload['p_sync_protocol_version'], 1);
    });

    test('rejects empty and duplicate names', () async {
      await expectLater(
        service.addExpenseCategory(name: '   '),
        throwsA(isA<ValidationFailure>()),
      );
      await service.addExpenseCategory(name: 'ماء');
      await expectLater(
        service.addExpenseCategory(name: ' ماء '),
        throwsA(isA<ValidationFailure>()),
      );
      expect(await db.select(db.localExpenseCategories).get(), hasLength(1));
      expect(await db.select(db.syncOutbox).get(), hasLength(1));
    });

    test('lists categories ordered by name', () async {
      await service.addExpenseCategory(name: 'ب');
      await service.addExpenseCategory(name: 'أ');
      final names =
          (await service.expenseCategories()).map((c) => c.name).toList();
      expect(names, ['أ', 'ب']);
    });
  });

  group('accounting periods', () {
    test('lists locked and unlocked months newest first', () async {
      await db.into(db.localAccountingPeriods).insert(
            LocalAccountingPeriodsCompanion.insert(yearMonth: '2026-01'),
          );
      await db.into(db.localAccountingPeriods).insert(
            LocalAccountingPeriodsCompanion.insert(
              yearMonth: '2026-02',
              isLocked: const Value(true),
              lockedBy: const Value('owner-1'),
              lockedAt: Value(DateTime.utc(2026, 3, 1)),
            ),
          );

      final periods = await service.accountingPeriods();
      expect(periods.map((p) => p.yearMonth), ['2026-02', '2026-01']);
      expect(periods.first.isLocked, isTrue);
      expect(periods.first.lockedBy, 'owner-1');
      expect(periods.last.isLocked, isFalse);
    });
  });

  group('branches and about', () {
    test('branches are ordered by code and about reads local state',
        () async {
      await db.into(db.localBranches).insert(
            LocalBranchesCompanion.insert(
              id: 'B2',
              code: '02',
              name: 'فرع ثانٍ',
            ),
          );
      await db.into(db.localBranches).insert(
            LocalBranchesCompanion.insert(
              id: 'B1',
              code: '01',
              name: 'فرع أول',
            ),
          );

      expect((await service.branches()).map((b) => b.id), ['B1', 'B2']);

      final empty = await service.about();
      expect(empty.appName, 'مدير المتجر');
      expect(empty.schemaVersion, isNull);
      expect(empty.workstationCode, isNull);

      await db.into(db.localSecurityStates).insert(
            LocalSecurityStatesCompanion.insert(
              workstationCode: const Value('WS-01'),
              localSchemaVersion: const Value(4),
            ),
          );

      final about = await service.about();
      expect(about.schemaVersion, 4);
      expect(about.workstationCode, 'WS-01');
    });
  });

  group('settings page', () {
    Future<void> pumpPage(WidgetTester tester) async {
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(body: SettingsPage(db: db, branchId: 'B1')),
          ),
        ),
      );
      await tester.pumpAndSettle();
    }

    testWidgets('renders every owner card at 800px width', (tester) async {
      await db.into(db.localBranches).insert(
            LocalBranchesCompanion.insert(
              id: 'B1',
              code: '01',
              name: 'الفرع الرئيسي',
            ),
          );
      await db.into(db.localExpenseCategories).insert(
            LocalExpenseCategoriesCompanion.insert(
              id: 'C1',
              name: const Value('كهرباء'),
            ),
          );
      await db.into(db.localAccountingPeriods).insert(
            LocalAccountingPeriodsCompanion.insert(
              yearMonth: '2026-01',
              isLocked: const Value(true),
            ),
          );
      await db.into(db.localSecurityStates).insert(
            LocalSecurityStatesCompanion.insert(
              workstationCode: const Value('WS-01'),
            ),
          );

      await pumpPage(tester);

      final listScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;

      expect(find.text('بيانات الفاتورة'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('الفروع'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('01 - الفرع الرئيسي'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('فئات المصروفات'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('كهرباء'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('الفترات المحاسبية'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('يناير 2026'), findsOneWidget);
      await tester.scrollUntilVisible(
        find.text('عن التطبيق'),
        200,
        scrollable: listScrollable,
      );
      expect(find.text('WS-01'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('saving the invoice form writes the row and the outbox',
        (tester) async {
      await pumpPage(tester);

      await tester.enterText(find.byType(TextField).first, 'متجر جديد');
      await tester.tap(find.text('حفظ بيانات الفاتورة'));
      await tester.pumpAndSettle();

      final row = await db.select(db.localInvoiceSettings).getSingle();
      expect(row.storeName, 'متجر جديد');
      expect(row.branchId, 'B1');
      final outbox = await db.select(db.syncOutbox).getSingle();
      expect(outbox.eventType, 'sync_invoice_settings');

      // Let the success snackbar expire before the test ends.
      await tester.pump(const Duration(seconds: 5));
      await tester.pumpAndSettle();
    });
    testWidgets('factory reset asks for confirmation and calls back',
        (tester) async {
      var called = false;
      tester.view.physicalSize = const Size(800, 1200);
      tester.view.devicePixelRatio = 1.0;
      addTearDown(tester.view.reset);
      await tester.pumpWidget(
        MaterialApp(
          home: Directionality(
            textDirection: TextDirection.rtl,
            child: Scaffold(
              body: SettingsPage(
                db: db,
                branchId: 'B1',
                onFactoryReset: () async => called = true,
              ),
            ),
          ),
        ),
      );
      await tester.pumpAndSettle();

      final listScrollable = find
          .descendant(
            of: find.byType(ListView),
            matching: find.byType(Scrollable),
          )
          .first;
      await tester.scrollUntilVisible(
        find.text('إعادة صيانة وحذف البيانات المحلية'),
        300,
        scrollable: listScrollable,
      );
      await tester.ensureVisible(find.text('إعادة صيانة وحذف البيانات المحلية'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('إعادة صيانة وحذف البيانات المحلية'));
      await tester.pumpAndSettle();

      final confirm =
          find.widgetWithText(FilledButton, 'حذف كل البيانات وإغلاق البرنامج');
      expect(tester.widget<FilledButton>(confirm).onPressed, isNull,
          reason: 'the confirmation word is required');
      await tester.enterText(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byType(TextField),
        ),
        'حذف',
      );
      await tester.pump();
      await tester.tap(confirm);
      await tester.pumpAndSettle();
      expect(called, isTrue);
    });
  });
}
