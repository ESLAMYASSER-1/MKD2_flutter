import 'package:material_ui/material_ui.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/phase1_db.dart';
import 'package:shop_manager/features/sales/presentation/customer_picker.dart';

LocalCustomer customer(String id, String name, String phone) => LocalCustomer(
      id: id,
      name: name,
      phone: phone,
      isContractor: false,
      creditLimitPiasters: 0,
      balancePiasters: 0,
      isArchivedHidden: false,
      syncSeq: 0,
    );

void main() {
  testWidgets('customer picker filters by name and returns the selection',
      (tester) async {
    CustomerPickerResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickCustomer(
                context,
                customers: [
                  customer('C1', 'أحمد علي', '0100'),
                  customer('C2', 'محمد حسن', '0200'),
                ],
                selectedId: 'C2',
              );
            },
            child: const Text('فتح'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('فتح'));
    await tester.pumpAndSettle();
    expect(find.text('اختيار العميل'), findsOneWidget);
    expect(find.text('أحمد علي'), findsOneWidget);
    expect(find.text('محمد حسن'), findsOneWidget);

    await tester.enterText(find.byType(TextField), '0200');
    await tester.pump();
    expect(find.text('محمد حسن'), findsOneWidget);
    expect(find.text('أحمد علي'), findsNothing);

    await tester.tap(find.text('محمد حسن'));
    await tester.pumpAndSettle();
    expect(result, isNotNull);
    expect(result!.customerId, 'C2');
    expect(result!.createNew, isFalse);
  });

  testWidgets('cash option returns a null customer', (tester) async {
    CustomerPickerResult? result;
    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => ElevatedButton(
            onPressed: () async {
              result = await pickCustomer(context, customers: const []);
            },
            child: const Text('فتح'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('فتح'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('عميل نقدي'));
    await tester.pumpAndSettle();
    expect(result!.customerId, isNull);
    expect(result!.createNew, isFalse);
  });
}
