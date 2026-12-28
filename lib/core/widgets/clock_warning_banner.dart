import 'package:material_ui/material_ui.dart';

import '../theme/mkd_theme.dart';

/// Warning shown when the device clock is behind the last known server time.
class ClockWarningBanner extends StatelessWidget {
  const ClockWarningBanner({super.key});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: MkdTheme.warning.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: MkdTheme.warning.withValues(alpha: 0.35)),
      ),
      child: const Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(Icons.warning_amber_rounded, color: MkdTheme.warning),
          SizedBox(width: 10),
          Expanded(
            child: Text(
              'تحذير: ساعة الجهاز متأخرة عن آخر وقت معروف. يتم استخدام الوقت المحمي، ولن يتم تعديل التواريخ المطبوعة.',
              style: TextStyle(color: MkdTheme.warning, height: 1.4),
            ),
          ),
        ],
      ),
    );
  }
}
