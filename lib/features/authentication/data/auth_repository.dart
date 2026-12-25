import '../../../data/local/local_security_state_store.dart';
import '../../../data/remote/remote_gateway.dart';
import '../domain/app_session.dart';
import '../domain/permission_set.dart';
import 'auth_gateway.dart';

/// Maps an authenticated server user onto the local [AppSession], keeping the
/// 72-hour offline rule anchored to the last online verification.
///
/// When the server profile cannot be fetched (offline) the last snapshot saved
/// in the encrypted local database is used instead, so a restart without
/// internet still restores the session.
class AuthRepository {
  final AuthGateway gateway;
  final SecurityStateStore security;
  final Future<AuthUserSnapshot?> Function()? cachedProfile;
  final Future<void> Function(AuthUserSnapshot)? saveProfile;
  final Future<void> Function()? clearProfile;
  final DateTime Function() nowUtc;

  AuthRepository({
    required this.gateway,
    required this.security,
    this.cachedProfile,
    this.saveProfile,
    this.clearProfile,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<AppSession?> restore() async {
    final state = await security.load();
    try {
      final user = await gateway.currentUser();
      if (user == null) return null;
      await saveProfile?.call(user);
      // Connectivity is not tracked after this call, so the restored session
      // stays "offline" and keeps the 72-hour anchor honest.
      return _toSession(user, state: state, isOnline: false);
    } on RemoteException catch (error) {
      if (!error.transient) rethrow;
      final cached = await cachedProfile?.call();
      if (cached == null) rethrow;
      return _toSession(cached, state: state, isOnline: false);
    }
  }

  Future<AppSession> signIn({
    required String email,
    required String password,
  }) async {
    final user = await gateway.signIn(email: email, password: password);
    await security.recordOnlineVerification(nowUtc().toUtc());
    await saveProfile?.call(user);
    final state = await security.load();
    return _toSession(user, state: state, isOnline: true);
  }

  Future<void> signOut() async {
    try {
      await clearProfile?.call();
    } catch (_) {}
    await gateway.signOut();
    await security.clearOnlineVerification();
  }

  /// Called after a successful server round-trip while the app is online.
  Future<void> recordOnlineVerification() =>
      security.recordOnlineVerification(nowUtc().toUtc());

  Future<SecurityStateSnapshot> loadSecurityState() => security.load();

  /// Persists the accumulated unverified-app-usage and the latest protected
  /// clock reading so a restart / clock rollback cannot reset the 24h cap.
  Future<void> persistOfflineUsage({
    required Duration unverifiedAppUsage,
    required DateTime protectedNowUtc,
  }) async {
    final current = await security.load();
    await security.save(
      current.copyWith(
        unverifiedAppUsageMs: unverifiedAppUsage.inMilliseconds,
        lastKnownUtcAt: protectedNowUtc.toUtc(),
        monotonicCheckpointUtcAt: nowUtc().toUtc(),
        isTimeUnverifiedMode: true,
      ),
    );
  }

  AppSession _toSession(
    AuthUserSnapshot user, {
    required SecurityStateSnapshot state,
    required bool isOnline,
  }) =>
      AppSession(
        userId: user.id,
        displayName: user.displayName,
        branchId: user.branchId,
        permissions: PermissionSet.fromFlags(
          isOwner: user.isOwner,
          flags: user.flags,
        ),
        pinCredential: user.pinCredential,
        isOnline: isOnline,
        lastOnlineVerifiedAtUtc: state.lastOnlineVerifiedAt,
        lastKnownUtcAt: state.lastKnownUtcAt,
        unverifiedAppUsage:
            Duration(milliseconds: state.unverifiedAppUsageMs),
      );
}
