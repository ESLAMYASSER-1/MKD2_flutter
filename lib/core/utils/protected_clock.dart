/// Protected UTC clock (Part 1 §3.6 / Part 4 §2.4).
///
/// The app never trusts the raw Windows clock alone: it uses
/// `max(os_utc, last_known_utc_at + monotonic_elapsed)` so moving the OS clock
/// backward cannot bypass elapsed-time checks (72h offline limit, 24h
/// unverified cap).
DateTime protectedNowUtc({
  required DateTime osNowUtc,
  required DateTime? lastKnownUtcAt,
  Duration monotonicElapsed = Duration.zero,
}) {
  final os = osNowUtc.toUtc();
  if (lastKnownUtcAt == null) return os;
  final monotonicFloor = lastKnownUtcAt.toUtc().add(monotonicElapsed);
  return os.isAfter(monotonicFloor) ? os : monotonicFloor;
}

/// True when the OS clock is more than [tolerance] behind the last known time.
bool isClockRolledBack({
  required DateTime osNowUtc,
  required DateTime? lastKnownUtcAt,
  Duration tolerance = const Duration(minutes: 5),
}) {
  if (lastKnownUtcAt == null) return false;
  return osNowUtc.toUtc().isBefore(lastKnownUtcAt.toUtc().subtract(tolerance));
}
