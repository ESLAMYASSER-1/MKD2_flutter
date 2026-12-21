import 'package:material_ui/material_ui.dart';

import '../../../core/theme/mkd_theme.dart';
import '../domain/session_lock.dart';

/// Idle PIN lock / session expiry screen.
class LockScreen extends StatefulWidget {
  const LockScreen({
    super.key,
    required this.decision,
    required this.onUnlock,
    this.hasPin = true,
    this.onSignOut,
  });

  final SessionLockDecision decision;
  final void Function(String pin) onUnlock;
  final bool hasPin;
  final VoidCallback? onSignOut;

  @override
  State<LockScreen> createState() => _LockScreenState();
}

class _LockScreenState extends State<LockScreen> {
  final _pin = TextEditingController();

  @override
  void dispose() {
    _pin.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final decision = widget.decision;
    return Scaffold(
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 460),
          child: Padding(
            padding: const EdgeInsets.all(24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Icon(
                  decision.requiresInternet ? Icons.wifi_off : Icons.lock_outline,
                  size: 56,
                  color: decision.requiresInternet
                      ? MkdTheme.danger
                      : MkdTheme.seed,
                ),
                const SizedBox(height: 16),
                Text(
                  decision.messageAr,
                  textAlign: TextAlign.center,
                  style: theme.textTheme.titleMedium,
                ),
                if (decision.showClockTamperWarning) ...[
                  const SizedBox(height: 12),
                  _Banner(
                    color: MkdTheme.warning,
                    text:
                        'تحذير: ساعة الجهاز متأخرة عن آخر وقت معروف. يتم احتساب الوقت المحمي ولن يتم تعديل التواريخ المطبوعة.',
                  ),
                ],
                if (decision.requiresInternet) ...[
                  const SizedBox(height: 12),
                  _Banner(
                    color: MkdTheme.danger,
                    text: 'اتصل بالإنترنت ثم سجّل الدخول من جديد للمتابعة.',
                  ),
                ] else if (widget.hasPin) ...[
                  const SizedBox(height: 20),
                  TextField(
                    controller: _pin,
                    obscureText: true,
                    keyboardType: TextInputType.number,
                    textAlign: TextAlign.center,
                    decoration: const InputDecoration(
                      labelText: 'الرقم السري',
                      border: OutlineInputBorder(),
                    ),
                    onSubmitted: widget.onUnlock,
                  ),
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: () => widget.onUnlock(_pin.text),
                    child: const Text('فتح'),
                  ),
                ] else ...[
                  const SizedBox(height: 12),
                  const Text(
                    'لم يتم إعداد رقم سري لهذا المستخدم بعد.',
                    textAlign: TextAlign.center,
                  ),
                ],
                if (widget.onSignOut != null) ...[
                  const SizedBox(height: 8),
                  TextButton(
                    onPressed: widget.onSignOut,
                    child: const Text('تسجيل الخروج'),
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

class _Banner extends StatelessWidget {
  const _Banner({required this.color, required this.text});

  final Color color;
  final String text;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(8),
        border: Border.all(color: color.withValues(alpha: 0.4)),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Text(text, style: TextStyle(color: color)),
      ),
    );
  }
}
