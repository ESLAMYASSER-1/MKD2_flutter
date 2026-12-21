import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/features/sales/application/pos_cart_controller.dart';
import 'package:shop_manager/features/sales/application/pos_checkout_service.dart';

void main() {
  test('a saved cart draft is restored with its lines and totals', () {
    final cart = PosCartController();
    expect(cart.isEmpty, isTrue);

    cart.save(
      quantities: {'P1': 2000, 'P2': 1000},
      lineDiscountTexts: {'P1': '5.00'},
      invoiceDiscountText: '10',
      paidText: '20',
      customerId: 'C1',
      paymentMethod: 'card',
      services: const PosSaleServices(deliveryFeePiasters: 500),
    );

    expect(cart.isEmpty, isFalse);
    expect(cart.quantities['P1'], 2000);
    expect(cart.lineDiscountTexts['P1'], '5.00');
    expect(cart.totalQuantityThousandths, 3000);
    expect(cart.invoiceDiscountText, '10');
    expect(cart.paidText, '20');
    expect(cart.customerId, 'C1');
    expect(cart.paymentMethod, 'card');
    expect(cart.services.totalPiasters, 500);
  });

  test('clearing empties the sale but keeps the customer and method', () {
    final cart = PosCartController()
      ..save(
        quantities: {'P1': 1000},
        lineDiscountTexts: {},
        invoiceDiscountText: '5',
        paidText: '10',
        customerId: 'C1',
        paymentMethod: 'instapay',
        services: const PosSaleServices(plumberCommissionPiasters: 100),
      )
      ..clear();

    expect(cart.isEmpty, isTrue);
    expect(cart.invoiceDiscountText, '');
    expect(cart.paidText, '');
    expect(cart.services.totalPiasters, 0);
    expect(cart.customerId, 'C1');
    expect(cart.paymentMethod, 'instapay');
  });

  test('the controller copies the maps instead of aliasing them', () {
    final source = {'P1': 1000};
    final cart = PosCartController()
      ..save(
        quantities: source,
        lineDiscountTexts: {},
        invoiceDiscountText: '',
        paidText: '',
        customerId: null,
        paymentMethod: 'cash',
        services: const PosSaleServices(),
      );
    source['P1'] = 9000;
    expect(cart.quantities['P1'], 1000);
  });
}
