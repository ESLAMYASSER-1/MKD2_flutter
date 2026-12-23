import 'dart:async';
import 'dart:io';

import 'package:file_selector/file_selector.dart';
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../core/config/app_data_location.dart';
import '../core/theme/mkd_theme.dart';

/// Shows the first-run folder chooser and completes with the chosen location
/// (null only if the app is closed before choosing).
Future<AppDataLocation?> runDataLocationSetup({String? initialError}) {
  final completer = Completer<AppDataLocation?>();
  runApp(_SetupApp(completer: completer, initialError: initialError));
  return completer.future;
}

class _SetupApp extends StatelessWidget {
  const _SetupApp({required this.completer, this.initialError});

  final Completer<AppDataLocation?> completer;
  final String? initialError;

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
      home: _SetupPage(completer: completer, initialError: initialError),
    );
  }
}

class _SetupPage extends StatefulWidget {
  const _SetupPage({required this.completer, this.initialError});

  final Completer<AppDataLocation?> completer;
  final String? initialError;

  @override
  State<_SetupPage> createState() => _SetupPageState();
}

class _SetupPageState extends State<_SetupPage> {
  late final TextEditingController _path =
      TextEditingController(text: AppDataLocation.defaultDataDirectory().path);
  late String? _error = widget.initialError;
  bool _busy = false;
  bool _done = false;

  @override
  void dispose() {
    _path.dispose();
    super.dispose();
  }

  Future<void> _browse() async {
    final initial = _path.text.trim();
    final chosen = await getDirectoryPath(
      initialDirectory: initial.isEmpty ? null : initial,
      confirmButtonText: 'اختيار هذا المجلد',
      canCreateDirectories: true,
    );
    if (chosen != null && mounted) {
      setState(() => _path.text = chosen);
    }
  }

  Future<void> _continue() async {
    final path = _path.text.trim();
    if (path.isEmpty) {
      setState(() => _error = 'اختر مجلدًا لحفظ البيانات.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    final directory = Directory(path);
    try {
      await directory.create(recursive: true);
      final probe = File(p.join(directory.path, '.mkd2_write_probe'));
      await probe.writeAsString('ok', flush: true);
      await probe.delete();
    } catch (error) {
      if (!mounted) return;
      setState(() {
        _busy = false;
        _error = 'تعذر الكتابة في هذا المجلد: $error';
      });
      return;
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _done = true;
    });
    widget.completer.complete(AppDataLocation(dataDirectory: directory));
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 640),
          child: Padding(
            padding: const EdgeInsets.all(32),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(Icons.storefront_outlined, size: 56, color: MkdTheme.seed),
                const SizedBox(height: 16),
                Text('مرحبًا بك في مدير المتجر',
                    textAlign: TextAlign.center,
                    style: theme.textTheme.headlineSmall),
                const SizedBox(height: 8),
                Text(
                  'اختر المجلد الذي تُحفظ فيه بيانات البرنامج على هذا الجهاز '
                  '(قاعدة البيانات المشفّرة والنسخ الاحتياطية). '
                  'يمكنك تغييره لاحقًا من الإعدادات بعد إعادة الصيانة.',
                  textAlign: TextAlign.center,
                  style: theme.textTheme.bodyMedium,
                ),
                const SizedBox(height: 24),
                TextField(
                  controller: _path,
                  enabled: !_busy && !_done,
                  textDirection: TextDirection.ltr,
                  decoration: const InputDecoration(
                    labelText: 'مجلد البيانات',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                Wrap(
                  spacing: 12,
                  runSpacing: 8,
                  alignment: WrapAlignment.center,
                  children: [
                    OutlinedButton.icon(
                      onPressed: _busy || _done ? null : _browse,
                      icon: const Icon(Icons.folder_open_outlined),
                      label: const Text('اختيار مجلد'),
                    ),
                    FilledButton.icon(
                      onPressed: _busy || _done ? null : _continue,
                      icon: const Icon(Icons.check),
                      label: const Text('متابعة'),
                    ),
                  ],
                ),
                if (_busy) ...[
                  const SizedBox(height: 16),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_done) ...[
                  const SizedBox(height: 16),
                  const Center(child: CircularProgressIndicator()),
                ],
                if (_error != null) ...[
                  const SizedBox(height: 16),
                  Text(
                    _error!,
                    textAlign: TextAlign.center,
                    style: TextStyle(color: theme.colorScheme.error),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
