import 'permission_set.dart';
import 'pin_credential.dart';

/// Signed-in user and device session state.
class AppSession {
  final String userId;
  final String displayName;
  final String? branchId;
  final PermissionSet permissions;
  final PinCredential? pinCredential;
  final bool isOnline;
  final DateTime? lastOnlineVerifiedAtUtc;
  final DateTime? lastKnownUtcAt;
  final Duration monotonicElapsed;
  final Duration unverifiedAppUsage;

  const AppSession({
    required this.userId,
    required this.displayName,
    required this.permissions,
    this.branchId,
    this.pinCredential,
    this.isOnline = false,
    this.lastOnlineVerifiedAtUtc,
    this.lastKnownUtcAt,
    this.monotonicElapsed = Duration.zero,
    this.unverifiedAppUsage = Duration.zero,
  });

  bool get isOwner => permissions.isOwner;

  AppSession copyWith({
    bool? isOnline,
    DateTime? lastOnlineVerifiedAtUtc,
    DateTime? lastKnownUtcAt,
    Duration? monotonicElapsed,
    Duration? unverifiedAppUsage,
  }) =>
      AppSession(
        userId: userId,
        displayName: displayName,
        branchId: branchId,
        permissions: permissions,
        pinCredential: pinCredential,
        isOnline: isOnline ?? this.isOnline,
        lastOnlineVerifiedAtUtc:
            lastOnlineVerifiedAtUtc ?? this.lastOnlineVerifiedAtUtc,
        lastKnownUtcAt: lastKnownUtcAt ?? this.lastKnownUtcAt,
        monotonicElapsed: monotonicElapsed ?? this.monotonicElapsed,
        unverifiedAppUsage: unverifiedAppUsage ?? this.unverifiedAppUsage,
      );
}
