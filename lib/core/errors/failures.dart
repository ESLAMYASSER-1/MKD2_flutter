/// Typed failures shared by domain, data and presentation layers.
sealed class Failure implements Exception {
  final String message;
  final Object? cause;

  const Failure(this.message, {this.cause});

  @override
  String toString() => '$runtimeType: $message';
}

final class OfflineFailure extends Failure {
  const OfflineFailure([super.message = 'No connection', Object? cause])
      : super(cause: cause);
}

final class AuthExpiredFailure extends Failure {
  const AuthExpiredFailure([super.message = 'Session expired', Object? cause])
      : super(cause: cause);
}

final class ClockTamperFailure extends Failure {
  const ClockTamperFailure(
      [super.message = 'Clock tamper detected', Object? cause])
      : super(cause: cause);
}

final class ValidationFailure extends Failure {
  const ValidationFailure(super.message, {super.cause});
}

final class ConflictFailure extends Failure {
  final String conflictType;

  const ConflictFailure(this.conflictType, {String? message, super.cause})
      : super(message ?? conflictType);
}

final class SyncFailure extends Failure {
  final bool transient;

  const SyncFailure(super.message, {required this.transient, super.cause});
}

final class PermissionFailure extends Failure {
  const PermissionFailure([super.message = 'Permission denied', Object? cause])
      : super(cause: cause);
}
