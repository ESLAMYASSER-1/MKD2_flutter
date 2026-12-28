import 'package:material_ui/material_ui.dart';

import '../utils/discount_calc.dart';

/// Discount text field paired with a mode picker (cash amount or percent).
///
/// The parent owns [controller] and [mode] and converts the text to piasters
/// with [resolveDiscountPiasters] using the base amount it applies to.
class DiscountInput extends StatelessWidget {
  const DiscountInput({
    super.key,
    required this.controller,
    required this.mode,
    required this.onModeChanged,
    this.onChanged,
    this.label = 'خصم',
    this.isDense = true,
    this.outlined = true,
  });

  final TextEditingController controller;
  final DiscountMode mode;
  final ValueChanged<DiscountMode> onModeChanged;
  final ValueChanged<String>? onChanged;
  final String label;
  final bool isDense;
  final bool outlined;

  @override
  Widget build(BuildContext context) {
    final border = outlined
        ? const OutlineInputBorder()
        : const UnderlineInputBorder();
    return Row(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        Expanded(
          child: TextField(
            controller: controller,
            keyboardType: const TextInputType.numberWithOptions(decimal: true),
            decoration: InputDecoration(
              labelText: '$label (${mode.shortLabelAr})',
              isDense: isDense,
              border: border,
            ),
            onChanged: onChanged,
          ),
        ),
        const SizedBox(width: 6),
        SizedBox(
          width: 104,
          child: DropdownButtonFormField<DiscountMode>(
            key: ValueKey(mode),
            initialValue: mode,
            isExpanded: true,
            decoration: InputDecoration(
              labelText: 'النوع',
              isDense: isDense,
              border: border,
            ),
            items: const [
              DropdownMenuItem(
                value: DiscountMode.cash,
                child: Text('مبلغ', overflow: TextOverflow.ellipsis),
              ),
              DropdownMenuItem(
                value: DiscountMode.percent,
                child: Text('نسبة %', overflow: TextOverflow.ellipsis),
              ),
            ],
            onChanged: (value) {
              if (value != null) onModeChanged(value);
            },
          ),
        ),
      ],
    );
  }
}
