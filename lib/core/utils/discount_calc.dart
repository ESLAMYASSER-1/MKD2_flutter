/// How a discount field's number is interpreted: a cash amount in EGP or a
/// percentage of the amount it is applied to.
enum DiscountMode { cash, percent }

extension DiscountModeLabel on DiscountMode {
  String get labelAr => this == DiscountMode.percent ? 'نسبة %' : 'نقدي (جنيه)';
  String get shortLabelAr => this == DiscountMode.percent ? '%' : 'جنيه';
}

/// Parses Arabic/European decimal text into a number, rejecting garbage as 0.
double parseDiscountNumber(String text) {
  final normalized = text.trim().replaceAll('٫', '.').replaceAll(',', '.');
  final value = double.tryParse(normalized);
  if (value == null || value.isNaN || value.isInfinite || value < 0) return 0;
  return value;
}

/// Converts a textual EGP amount to piasters.
int discountTextToPiasters(String text) =>
    (parseDiscountNumber(text) * 100).round();

/// Resolves a discount field into piasters given its mode and the base amount
/// it applies to. A percentage is clamped to 0..100 and rounded to the nearest
/// piaster; a cash amount is used as entered.
int resolveDiscountPiasters({
  required String text,
  required DiscountMode mode,
  required int basePiasters,
}) {
  final value = parseDiscountNumber(text);
  if (value <= 0 || basePiasters <= 0) return 0;
  if (mode == DiscountMode.cash) return (value * 100).round();
  final percent = value > 100 ? 100.0 : value;
  return (basePiasters * percent / 100).round();
}
