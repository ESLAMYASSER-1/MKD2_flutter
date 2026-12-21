import '../../../data/local/local_security_state_store.dart';
import '../domain/app_session.dart';
import '../domain/permission_set.dart';
import 'auth_gateway.dart';

/// Maps an authenticated server user onto the local [AppSession], keeping the
/// 72-hour offline rule anchored to the last online verification.
class AuthRepository {
  final AuthGateway gateway;
  final SecurityStateStore security;
  final DateTime Function() nowUtc;

  AuthRepository({
    required this.gateway,
    required this.security,
    DateTime Function()? nowUtc,
  }) : nowUtc = nowUtc ?? (() => DateTime.now().toUtc());

  Future<AppSession?> restore() async {
    final user = await gateway.currentUser();
    if (user == null) return null;
    final state = await security.load();
    return _toSession(user, state: state, isOnline: false);
  }

  Future<AppSession> signIn({
    required String email,
    required String password,
  }) async {
    final user = await gateway.signIn(email: email, password: password);
    await security.recordOnlineVerification(nowUtc().toUtc());
    final state = await security.load();
    return _toSession(user, state: state, isOnline: true);
  }

  Future<void> signOut() async {
    await gateway.signOut();
    await security.clearOnlineVerification();
  }

  /// Called after a successful server round-trip while the app is online.
  Future<void> recordOnlineVerification() =>
      security.recordOnlineVerification(nowUtc().toUtc());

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
