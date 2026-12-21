/// Project-wide limits from the Shop Manager specification.
abstract final class AppLimits {
  static const int piastersPerEgp = 100;

  /// Sync protocol version accepted by the server.
  static const int syncProtocolVersion = 1;

  /// Offline login/session limit (Part 1 §3.6).
  static const Duration offlineSessionLimit = Duration(hours: 72);

  /// UTC clock backward shift warning tolerance.
  static const Duration clockBackwardTolerance = Duration(minutes: 5);

  /// Cumulative unverified-clock usage before internet is required.
  static const Duration maxUnverifiedAppUsage = Duration(hours: 24);

  /// Database size alert percentage / hard limit.
  static const int dbAlertPercent = 70;
  static const int dbLimitBytes = 524288000;

  /// Return window in days.
  static const int returnWindowDays = 14;

  /// Default quotation validity in days.
  static const int quotationValidityDays = 14;
}
