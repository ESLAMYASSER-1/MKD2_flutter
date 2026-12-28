import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/core/utils/discount_calc.dart';

void main() {
  test('cash discount is the entered EGP amount in piasters', () {
    expect(
      resolveDiscountPiasters(
        text: '12.50',
        mode: DiscountMode.cash,
        basePiasters: 10000,
      ),
      1250,
    );
  });

  test('percent discount is a share of the base amount', () {
    expect(
      resolveDiscountPiasters(
        text: '10',
        mode: DiscountMode.percent,
        basePiasters: 25000,
      ),
      2500,
    );
    expect(
      resolveDiscountPiasters(
        text: '١٠',
        mode: DiscountMode.percent,
        basePiasters: 25000,
      ),
      0,
    );
  });

  test('percent discount is clamped to 100% and ignores invalid text', () {
    expect(
      resolveDiscountPiasters(
        text: '150',
        mode: DiscountMode.percent,
        basePiasters: 5000,
      ),
      5000,
    );
    expect(
      resolveDiscountPiasters(
        text: 'abc',
        mode: DiscountMode.percent,
        basePiasters: 5000,
      ),
      0,
    );
  });
}
