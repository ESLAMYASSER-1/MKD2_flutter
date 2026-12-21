/// Idle-lock policy (default 10 minutes, configurable).
class IdleLockPolicy {
  final Duration timeout;

  const IdleLockPolicy({this.timeout = const Duration(minutes: 10)});
}

class IdleLockDecision {
  final bool locked;
  final Duration idleFor;
  final Duration remaining;

  const IdleLockDecision({
    required this.locked,
    required this.idleFor,
    required this.remaining,
  });
}

/// Evaluates idle lock. [nowUtc] must be the protected clock time
/// (`max(os_utc, last_known_utc_at + monotonic_elapsed)`).
IdleLockDecision evaluateIdleLock({
  required DateTime lastActivityUtc,
  required DateTime nowUtc,
  IdleLockPolicy policy = const IdleLockPolicy(),
}) {
  final idleFor = nowUtc.toUtc().difference(lastActivityUtc.toUtc());
  final remaining = policy.timeout - idleFor;
  return IdleLockDecision(
    locked: remaining <= Duration.zero,
    idleFor: idleFor.isNegative ? Duration.zero : idleFor,
    remaining: remaining.isNegative ? Duration.zero : remaining,
  );
}
