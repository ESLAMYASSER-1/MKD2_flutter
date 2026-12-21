import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../core/theme/mkd_theme.dart';
import '../../features/authentication/presentation/foundation_controller.dart';
import '../../features/authentication/presentation/lock_screen.dart';

/// Phase 3 foundation shell: sign-in, branch/permission context and sync state.
///
/// Feature screens replace the placeholder tiles one module at a time.
class FoundationHomePage extends StatefulWidget {
  const FoundationHomePage({super.key, this.controller});

  final FoundationController? controller;

  @override
  State<FoundationHomePage> createState() => _FoundationHomePageState();
}

class _FoundationHomePageState extends State<FoundationHomePage> {
  late final FoundationController _controller;
  late final bool _ownsController;
  final _email = TextEditingController();
  final _password = TextEditingController();
  Timer? _idleTimer;

  @override
  void initState() {
    super.initState();
    _ownsController = widget.controller == null;
    _controller = widget.controller ?? FoundationController.notConfigured();
    if (_controller.isConfigured) {
      unawaited(_controller.initialize());
      _idleTimer = Timer.periodic(
        const Duration(seconds: 30),
        (_) => _controller.refreshOfflineDecision(),
      );
    }
  }

  @override
  void dispose() {
    _idleTimer?.cancel();
    _email.dispose();
    _password.dispose();
    if (_ownsController) _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _controller,
      builder: (context, _) {
        final session = _controller.session;
        final offline = _controller.offline;
        final theme = Theme.of(context);
        final lock = _controller.lockDecision;
        if (session != null && _controller.locked && lock != null) {
          return LockScreen(
            decision: lock,
            hasPin: session.pinCredential != null,
            onUnlock: _controller.unlockWithPin,
            onSignOut: _controller.signOut,
          );
        }
        return Listener(
          onPointerDown: (_) => _controller.recordActivity(),
          child: Scaffold(
          appBar: AppBar(
            title: const Text('مدير المتجر'),
            actions: [
              Padding(
                padding: const EdgeInsetsDirectional.only(end: 16),
                child: Center(
                  child: Text(
                    session == null
                        ? 'غير متصل'
                        : (session.isOnline ? 'متصل' : 'غير متصل'),
                  ),
                ),
              ),
            ],
          ),
          body: ListView(
            padding: const EdgeInsets.all(24),
            children: [
              Text('مرحلة الأساس', style: theme.textTheme.headlineSmall),
              const SizedBox(height: 8),
              Text(
                'المصادقة، الصلاحيات، الفروع، قاعدة البيانات المحلية، ومحرك المزامنة.',
                style: theme.textTheme.bodyMedium,
              ),
              const SizedBox(height: 24),
              if (offline?.clockRollbackWarning == true) ...[
                _InfoCard(
                  child: Text(
                    'تحذير: ساعة الجهاز متأخرة عن آخر وقت معروف. يتم استخدام الوقت المحمي، ولن يتم تعديل التواريخ المطبوعة.',
                    style: TextStyle(color: MkdTheme.warning),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (!_controller.isConfigured) ...[
                _InfoCard(
                  child: const Text(
                    'لم يتم ضبط اتصال الخادم بعد (SUPABASE_URL / SUPABASE_ANON_KEY).',
                  ),
                ),
                const SizedBox(height: 12),
              ] else if (session == null) ...[
                _InfoCard(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Text('تسجيل الدخول', style: theme.textTheme.titleMedium),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _email,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'البريد الإلكتروني',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      TextField(
                        controller: _password,
                        obscureText: true,
                        textDirection: TextDirection.ltr,
                        decoration: const InputDecoration(
                          labelText: 'كلمة المرور',
                          border: OutlineInputBorder(),
                        ),
                      ),
                      const SizedBox(height: 12),
                      ElevatedButton(
                        onPressed: _controller.busy
                            ? null
                            : () => _controller.signIn(
                                  email: _email.text.trim(),
                                  password: _password.text,
                                ),
                        child: const Text('تسجيل الدخول'),
                      ),
                    ],
                  ),
                ),
                const SizedBox(height: 12),
              ],
              if (_controller.error != null ||
                  _controller.startupError != null) ...[
                _InfoCard(
                  child: Text(
                    _controller.startupError ?? _controller.error!,
                    style: TextStyle(color: MkdTheme.danger),
                  ),
                ),
                const SizedBox(height: 12),
              ],
              _FoundationTile(
                icon: Icons.storefront_outlined,
                title: 'الفرع',
                value: session?.branchId ?? 'غير محدد',
              ),
              _FoundationTile(
                icon: Icons.person_outline,
                title: 'الجلسة',
                value: session == null
                    ? 'غير مسجل الدخول'
                    : (session.isOwner ? 'المالك' : 'موظف'),
              ),
              _FoundationTile(
                icon: Icons.timer_outlined,
                title: 'الوضع دون اتصال',
                value: offline == null
                    ? 'غير متاح'
                    : (offline.expired
                        ? 'انتهت الجلسة — يلزم الاتصال'
                        : 'متبقي ${_formatDuration(offline.remaining)}'),
              ),
              _FoundationTile(
                icon: Icons.sync,
                title: 'المزامنة',
                value: _controller.syncSummary ?? 'متوقفة',
              ),
              const _FoundationTile(
                icon: Icons.storage_outlined,
                title: 'قاعدة البيانات المحلية',
                value: 'جاهزة',
              ),
              if (session != null) ...[
                const SizedBox(height: 12),
                Row(
                  children: [
                    ElevatedButton.icon(
                      onPressed: _controller.busy || !_controller.canSync
                          ? null
                          : () => _controller.runSync(
                                tables: _controller.syncTables,
                              ),
                      icon: const Icon(Icons.sync),
                      label: const Text('مزامنة الآن'),
                    ),
                    const SizedBox(width: 12),
                    OutlinedButton(
                      onPressed:
                          _controller.busy ? null : _controller.signOut,
                      child: const Text('تسجيل الخروج'),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ));
      },
    );
  }

  static String _formatDuration(Duration duration) {
    final hours = duration.inHours;
    final minutes = duration.inMinutes.remainder(60);
    return '$hours س $minutes د';
  }
}

class _InfoCard extends StatelessWidget {
  const _InfoCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: theme.colorScheme.outlineVariant),
      ),
      child: Padding(padding: const EdgeInsets.all(16), child: child),
    );
  }
}

class _FoundationTile extends StatelessWidget {
  const _FoundationTile({
    required this.icon,
    required this.title,
    required this.value,
  });

  final IconData icon;
  final String title;
  final String value;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DecoratedBox(
        decoration: BoxDecoration(
          color: theme.colorScheme.surface,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: theme.colorScheme.outlineVariant),
        ),
        child: ListTile(
          leading: Icon(icon, color: MkdTheme.seed),
          title: Text(title),
          trailing: Text(value, style: theme.textTheme.labelLarge),
        ),
      ),
    );
  }
}
