import 'app_session.dart';
import 'idle_lock.dart';
import 'offline_session_policy.dart';

enum SessionLockReason { none, idle, offlineExpired, unverifiedClockCap }

class SessionLockDecision {
  final bool locked;
  final SessionLockReason reason;
  final bool requiresInternet;
  final bool showClockTamperWarning;
  final String messageAr;
  final OfflineSessionDecision offline;
  final IdleLockDecision idle;

  const SessionLockDecision({
    required this.locked,
    required this.reason,
    required this.requiresInternet,
    required this.showClockTamperWarning,
    required this.messageAr,
    required this.offline,
    required this.idle,
  });
}

/// Combines the 72h offline expiry, the 24h unverified-clock cap and the idle
/// PIN lock into one UI decision.
SessionLockDecision evaluateSessionLock({
  required AppSession session,
  required DateTime osNowUtc,
  required DateTime lastActivityUtc,
  IdleLockPolicy idlePolicy = const IdleLockPolicy(),
}) {
  final offline = evaluateOfflineSession(session: session, osNowUtc: osNowUtc);
  final idle = evaluateIdleLock(
    lastActivityUtc: lastActivityUtc,
    nowUtc: offline.protectedNowUtc,
    policy: idlePolicy,
  );
  final tamperWarning = offline.clockRollbackWarning;

  if (offline.expired) {
    return SessionLockDecision(
      locked: true,
      reason: SessionLockReason.offlineExpired,
      requiresInternet: true,
      showClockTamperWarning: tamperWarning,
      messageAr: 'انتهت صلاحية الجلسة دون اتصال. يلزم الاتصال بالإنترنت لتسجيل الدخول من جديد.',
      offline: offline,
      idle: idle,
    );
  }
  if (!offline.allowed) {
    return SessionLockDecision(
      locked: true,
      reason: SessionLockReason.unverifiedClockCap,
      requiresInternet: true,
      showClockTamperWarning: tamperWarning,
      messageAr: 'تم استخدام التطبيق 24 ساعة بدون تحقق من الوقت. يلزم الاتصال بالإنترنت.',
      offline: offline,
      idle: idle,
    );
  }
  if (idle.locked) {
    return SessionLockDecision(
      locked: true,
      reason: SessionLockReason.idle,
      requiresInternet: false,
      showClockTamperWarning: tamperWarning,
      messageAr: 'تم قفل الشاشة بسبب عدم النشاط. أدخل الرقم السري الخاص بك.',
      offline: offline,
      idle: idle,
    );
  }
  return SessionLockDecision(
    locked: false,
    reason: SessionLockReason.none,
    requiresInternet: false,
    showClockTamperWarning: tamperWarning,
    messageAr: '',
    offline: offline,
    idle: idle,
  );
}
