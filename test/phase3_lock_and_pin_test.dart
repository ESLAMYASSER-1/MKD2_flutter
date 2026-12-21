import 'dart:math';

import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:shop_manager/data/local/local_security_state_store.dart';
import 'package:shop_manager/features/authentication/data/auth_gateway.dart';
import 'package:shop_manager/features/authentication/data/auth_repository.dart';
import 'package:shop_manager/features/authentication/domain/app_session.dart';
import 'package:shop_manager/features/authentication/domain/idle_lock.dart';
import 'package:shop_manager/features/authentication/domain/permission_set.dart';
import 'package:shop_manager/features/authentication/domain/pin_credential.dart';
import 'package:shop_manager/features/authentication/domain/session_lock.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';
import 'package:shop_manager/features/authentication/presentation/lock_screen.dart';

class _FakeAuthGateway implements AuthGateway {
  AuthUserSnapshot? user;
  int signOutCalls = 0;

  @override
  Future<AuthUserSnapshot?> currentUser() async => user;

  @override
  Future<AuthUserSnapshot> signIn({
    required String email,
    required String password,
  }) async {
    user = AuthUserSnapshot(
      id: 'u1',
      email: email,
      displayName: 'Employee 1',
      role: 'employee',
      branchId: 'B1',
      flags: const {},
      pinCredential: PinCredential.create('1234', random: Random(1), iterations: 1000),
    );
    return user!;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    user = null;
  }
}

AppSession _session({
  DateTime? lastOnline,
  Duration unverified = Duration.zero,
  PinCredential? pin,
}) =>
    AppSession(
      userId: 'u1',
      displayName: 'Employee',
      branchId: 'B1',
      permissions: const PermissionSet(isOwner: false),
      pinCredential: pin,
      lastOnlineVerifiedAtUtc: lastOnline,
      lastKnownUtcAt: lastOnline,
      unverifiedAppUsage: unverified,
    );

void main() {
  group('PIN credential', () {
    test('hashes, verifies and round-trips through encode/tryParse', () {
      final credential =
          PinCredential.create('1234', random: Random(7), iterations: 1000);
      expect(credential.verify('1234'), isTrue);
      expect(credential.verify('9999'), isFalse);
      expect(credential.verify(''), isFalse);

      final parsed = PinCredential.tryParse(credential.encode());
      expect(parsed, isNotNull);
      expect(parsed!.verify('1234'), isTrue);
      expect(parsed.salt, credential.salt);
      expect(parsed.hash, credential.hash);
    });

    test('rejects invalid PINs and malformed stored hashes', () {
      expect(() => PinCredential.create('12'), throwsArgumentError);
      expect(() => PinCredential.create('abcd'), throwsArgumentError);
      expect(PinCredential.tryParse(null), isNull);
      expect(PinCredential.tryParse(''), isNull);
      expect(PinCredential.tryParse('bcrypt\$10\$abc'), isNull);
      expect(PinCredential.tryParse('pbkdf2_sha256\$0\$a\$b'), isNull);
    });

    test('constant-time comparison', () {
      expect(constantTimeEquals([1, 2, 3], [1, 2, 3]), isTrue);
      expect(constantTimeEquals([1, 2, 3], [1, 2, 4]), isFalse);
      expect(constantTimeEquals([1, 2], [1, 2, 3]), isFalse);
    });
  });

  group('Idle lock', () {
    final activity = DateTime.utc(2026, 12, 21, 10);

    test('locks at the default 10 minutes and reports remaining time', () {
      final before = evaluateIdleLock(
        lastActivityUtc: activity,
        nowUtc: activity.add(const Duration(minutes: 9)),
      );
      expect(before.locked, isFalse);
      expect(before.remaining, const Duration(minutes: 1));

      final atLimit = evaluateIdleLock(
        lastActivityUtc: activity,
        nowUtc: activity.add(const Duration(minutes: 10)),
      );
      expect(atLimit.locked, isTrue);
      expect(atLimit.remaining, Duration.zero);

      final after = evaluateIdleLock(
        lastActivityUtc: activity,
        nowUtc: activity.add(const Duration(minutes: 11)),
      );
      expect(after.locked, isTrue);
      expect(after.remaining, Duration.zero);
    });

    test('a configurable timeout is honored', () {
      final decision = evaluateIdleLock(
        lastActivityUtc: activity,
        nowUtc: activity.add(const Duration(minutes: 6)),
        policy: const IdleLockPolicy(timeout: Duration(minutes: 5)),
      );
      expect(decision.locked, isTrue);
    });
  });

  group('Session lock', () {
    final verifiedAt = DateTime.utc(2026, 12, 21, 10);

    test('72h offline expiry locks and requires internet, even if not idle', () {
      final decision = evaluateSessionLock(
        session: _session(lastOnline: verifiedAt),
        osNowUtc: verifiedAt.add(const Duration(hours: 73)),
        lastActivityUtc: verifiedAt.add(const Duration(hours: 73)),
      );
      expect(decision.locked, isTrue);
      expect(decision.reason, SessionLockReason.offlineExpired);
      expect(decision.requiresInternet, isTrue);
      expect(decision.messageAr, contains('الإنترنت'));
    });

    test('idle timeout locks without requiring internet', () {
      final decision = evaluateSessionLock(
        session: _session(lastOnline: verifiedAt),
        osNowUtc: verifiedAt.add(const Duration(minutes: 11)),
        lastActivityUtc: verifiedAt,
      );
      expect(decision.locked, isTrue);
      expect(decision.reason, SessionLockReason.idle);
      expect(decision.requiresInternet, isFalse);
    });

    test('clock rollback warning is carried to the UI', () {
      final decision = evaluateSessionLock(
        session: _session(lastOnline: verifiedAt),
        osNowUtc: verifiedAt.subtract(const Duration(hours: 2)),
        lastActivityUtc: verifiedAt,
      );
      expect(decision.showClockTamperWarning, isTrue);
    });

    test('24h unverified clock cap requires internet', () {
      final decision = evaluateSessionLock(
        session: _session(
          lastOnline: verifiedAt,
          unverified: const Duration(hours: 24),
        ),
        osNowUtc: verifiedAt.add(const Duration(minutes: 1)),
        lastActivityUtc: verifiedAt,
      );
      expect(decision.reason, SessionLockReason.unverifiedClockCap);
      expect(decision.requiresInternet, isTrue);
    });
  });

  group('Foundation controller lock', () {
    test('idle lock unlocks only with the correct personal PIN', () async {
      final gateway = _FakeAuthGateway();
      final repo = AuthRepository(
        gateway: gateway,
        security: InMemorySecurityStateStore(),
        nowUtc: () => DateTime.utc(2026, 12, 21, 10),
      );
      final controller = FoundationController(auth: repo);
      await controller.signIn(email: 'e@example.test', password: 'x');

      // Pin the idle anchor so the test does not depend on the wall clock.
      controller.recordActivity(nowUtc: DateTime.utc(2026, 12, 21, 10));
      controller.refreshOfflineDecision(
        nowUtc: DateTime.utc(2026, 12, 21, 10, 11),
      );
      expect(controller.locked, isTrue);

      controller.unlockWithPin('9999');
      expect(controller.locked, isTrue);
      expect(controller.error, contains('Incorrect PIN'));

      controller.unlockWithPin('1234');
      expect(controller.locked, isFalse);
      expect(controller.error, isNull);

      await controller.signOut();
      expect(gateway.signOutCalls, 1);
      expect(controller.session, isNull);
    });

    test('PIN cannot bypass the 72h internet requirement', () async {
      final verifiedAt = DateTime.utc(2026, 12, 1, 10);
      final gateway = _FakeAuthGateway()
        ..user = AuthUserSnapshot(
          id: 'u1',
          email: 'e@example.test',
          displayName: 'Employee 1',
          role: 'employee',
          branchId: 'B1',
          flags: const {},
          pinCredential:
              PinCredential.create('1234', random: Random(1), iterations: 1000),
        );
      final repo = AuthRepository(
        gateway: gateway,
        security: InMemorySecurityStateStore(
          SecurityStateSnapshot(
            lastOnlineVerifiedAt: verifiedAt,
            lastKnownUtcAt: verifiedAt,
          ),
        ),
      );
      final controller = FoundationController(auth: repo);
      await controller.initialize();
      controller.refreshOfflineDecision(nowUtc: verifiedAt.add(const Duration(hours: 73)));
      expect(controller.locked, isTrue);
      expect(controller.lockDecision!.requiresInternet, isTrue);

      controller.unlockWithPin('1234');
      expect(controller.locked, isTrue);
      expect(controller.error, contains('Internet'));
    });
  });

  group('Lock screen widget', () {
    testWidgets('shows the reason and submits a PIN', (tester) async {
      final submitted = <String>[];
      final decision = evaluateSessionLock(
        session: _session(lastOnline: DateTime.utc(2026, 12, 21, 10)),
        osNowUtc: DateTime.utc(2026, 12, 21, 10, 11),
        lastActivityUtc: DateTime.utc(2026, 12, 21, 10),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LockScreen(
            decision: decision,
            onUnlock: submitted.add,
          ),
        ),
      );
      expect(find.textContaining('قفل الشاشة'), findsOneWidget);
      await tester.enterText(find.byType(TextField), '1234');
      await tester.tap(find.text('فتح'));
      expect(submitted, ['1234']);
    });

    testWidgets('internet-required lock hides the PIN input', (tester) async {
      final verifiedAt = DateTime.utc(2026, 12, 21, 10);
      final decision = evaluateSessionLock(
        session: _session(lastOnline: verifiedAt),
        osNowUtc: verifiedAt.add(const Duration(hours: 73)),
        lastActivityUtc: verifiedAt,
      );
      await tester.pumpWidget(
        MaterialApp(
          home: LockScreen(decision: decision, onUnlock: (_) {}),
        ),
      );
      expect(find.byType(TextField), findsNothing);
      expect(find.textContaining('اتصل بالإنترنت'), findsOneWidget);
    });
  });
}
