import 'package:material_ui/material_ui.dart';

/// Material 3, Arabic-first design system tokens.
abstract final class MkdTheme {
  static const Color seed = Color(0xFF0B6E5A);
  static const Color sand = Color(0xFFF6F1E7);
  static const Color ink = Color(0xFF1F2933);
  static const Color warning = Color(0xFFB45309);
  static const Color danger = Color(0xFFB91C1C);
  static const String arabicFont = 'NotoSansArabic';

  static ThemeData light() {
    final scheme = ColorScheme.fromSeed(
      seedColor: seed,
      brightness: Brightness.light,
    );
    final base = ThemeData(
      useMaterial3: true,
      colorScheme: scheme,
      fontFamily: arabicFont,
      scaffoldBackgroundColor: sand,
    );
    return base.copyWith(
      textTheme: base.textTheme.apply(bodyColor: ink, displayColor: ink),
      appBarTheme: AppBarTheme(
        backgroundColor: scheme.primary,
        foregroundColor: scheme.onPrimary,
        centerTitle: false,
        elevation: 0,
      ),
      dividerTheme: const DividerThemeData(space: 1, thickness: 1),
    );
  }
}
