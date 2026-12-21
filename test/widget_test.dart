import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/app/mkd_app.dart';

void main() {
  testWidgets('foundation shell renders Arabic RTL context tiles',
      (WidgetTester tester) async {
    await tester.pumpWidget(const MkdApp());

    expect(find.text('مدير المتجر'), findsOneWidget);
    expect(find.text('غير متصل'), findsOneWidget);
    expect(find.text('الفرع'), findsOneWidget);
    expect(find.text('الجلسة'), findsOneWidget);
    expect(find.text('المزامنة'), findsOneWidget);
    expect(find.text('قاعدة البيانات المحلية'), findsOneWidget);
  });
}
