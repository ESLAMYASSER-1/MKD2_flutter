import 'package:material_ui/material_ui.dart';

import '../core/theme/mkd_theme.dart';
import '../features/authentication/presentation/foundation_controller.dart';
import 'foundation_home_page.dart';

/// Application root: Material 3 Arabic-first RTL shell.
class MkdApp extends StatelessWidget {
  const MkdApp({super.key, this.home, this.controller});

  final Widget? home;
  final FoundationController? controller;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'مدير المتجر',
      debugShowCheckedModeBanner: false,
      theme: MkdTheme.light(),
      builder: (context, child) => Directionality(
        textDirection: TextDirection.rtl,
        child: child ?? const SizedBox.shrink(),
      ),
      home: home ?? FoundationHomePage(controller: controller),
    );
  }
}
