import '../../../core/constants/app_limits.dart';
import '../../../core/utils/protected_clock.dart';
import 'app_session.dart';

/// Result of evaluating an offline session against the protected clock.
class OfflineSessionDecision {
  final bool allowed;
  final bool expired;
  final bool clockRollbackWarning;
  final bool internetRequired;
  final DateTime protectedNowUtc;
  final Duration remaining;

  const OfflineSessionDecision({
    required this.allowed,
    required this.expired,
    required this.clockRollbackWarning,
    required this.internetRequired,
    required this.protectedNowUtc,
    required this.remaining,
  });
}

/// 72-hour offline login rule (Part 1 §3.6) plus the 24-hour unverified-clock cap.
///
/// Evaluated against the protected clock, never the raw OS clock.
OfflineSessionDecision evaluateOfflineSession({
  required AppSession session,
  required DateTime osNowUtc,
}) {
  final protectedNow = protectedNowUtc(
    osNowUtc: osNowUtc,
    lastKnownUtcAt: session.lastKnownUtcAt,
    monotonicElapsed: session.monotonicElapsed,
  );
  final rollback = isClockRolledBack(
    osNowUtc: osNowUtc,
    lastKnownUtcAt: session.lastKnownUtcAt,
    tolerance: AppLimits.clockBackwardTolerance,
  );

  if (session.isOnline) {
    return OfflineSessionDecision(
      allowed: true,
      expired: false,
      clockRollbackWarning: rollback,
      internetRequired: false,
      protectedNowUtc: protectedNow,
      remaining: AppLimits.offlineSessionLimit,
    );
  }

  final verifiedAt = session.lastOnlineVerifiedAtUtc;
  if (verifiedAt == null) {
    return OfflineSessionDecision(
      allowed: false,
      expired: true,
      clockRollbackWarning: rollback,
      internetRequired: true,
      protectedNowUtc: protectedNow,
      remaining: Duration.zero,
    );
  }

  final elapsed = protectedNow.difference(verifiedAt.toUtc());
  final remaining = AppLimits.offlineSessionLimit - elapsed;
  final expired = remaining.isNegative;
  final internetRequired = expired ||
      session.unverifiedAppUsage >= AppLimits.maxUnverifiedAppUsage;

  return OfflineSessionDecision(
    allowed: !internetRequired,
    expired: expired,
    clockRollbackWarning: rollback,
    internetRequired: internetRequired,
    protectedNowUtc: protectedNow,
    remaining: expired ? Duration.zero : remaining,
  );
}
