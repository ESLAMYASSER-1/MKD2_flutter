import 'package:flutter_test/flutter_test.dart';
import 'package:shop_manager/data/local/local_security_state_store.dart';
import 'package:shop_manager/data/remote/remote_gateway.dart';
import 'package:shop_manager/data/synchronization/supabase_sync_transport.dart';
import 'package:shop_manager/features/authentication/data/auth_gateway.dart';
import 'package:shop_manager/features/authentication/data/auth_repository.dart';
import 'package:shop_manager/features/authentication/domain/offline_session_policy.dart';
import 'package:shop_manager/features/authentication/domain/permission_set.dart';
import 'package:shop_manager/features/authentication/presentation/foundation_controller.dart';

class FakeRpcGateway implements RemoteRpcGateway {
  final List<(String, Map<String, dynamic>)> calls = [];
  Object? Function(String name, Map<String, dynamic> params)? handler;

  @override
  Future<Object?> call(String rpcName, Map<String, dynamic> params) async {
    calls.add((rpcName, params));
    return handler?.call(rpcName, params);
  }
}

class FakeTableGateway implements RemoteTableGateway {
  final Map<String, List<Map<String, Object?>>> rows = {};

  @override
  Future<List<Map<String, Object?>>> selectAfter({
    required String table,
    required int afterSyncSeq,
    required int limit,
  }) async =>
      (rows[table] ?? const [])
          .where((row) => ((row['sync_seq'] as int?) ?? 0) > afterSyncSeq)
          .take(limit)
          .toList();
}

class FakeAuthGateway implements AuthGateway {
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
      flags: const {'can_payout': true, 'can_purchase': false},
    );
    return user!;
  }

  @override
  Future<void> signOut() async {
    signOutCalls++;
    user = null;
  }
}

void main() {
  group('Phase 3: Supabase sync transport', () {
    test('push maps RPC names and commit/transient/rejected outcomes', () async {
      final rpc = FakeRpcGateway();
      final transport = SupabaseSyncTransport(
        rpc: rpc,
        tables: FakeTableGateway(),
      );

      rpc.handler = (_, _) => {'status': 'committed', 'sync_seq': 7};
      final committed = await transport.push(
        eventType: 'sync_transport_done',
        payload: const {'service_id': 's1'},
      );
      expect(committed.committed, isTrue);
      expect(committed.committedServerSyncSeq, 7);
      expect(rpc.calls.single.$1, 'rpc_sync_transport_done');

      rpc.handler = (_, _) => {
            'status': 'rejected',
            'conflict_type': 'quotation_already_converted',
          };
      final rejected = await transport.push(
        eventType: 'sync_sale',
        payload: const {},
      );
      expect(rejected.committed, isFalse);
      expect(rejected.transient, isFalse);
      expect(rejected.conflictType, 'quotation_already_converted');

      rpc.handler = (_, _) =>
          throw RemoteException.transient('timeout', code: '08006');
      final transient = await transport.push(
        eventType: 'sync_sale',
        payload: const {},
      );
      expect(transient.transient, isTrue);
      expect(transient.errorCode, '08006');

      rpc.handler = (_, _) =>
          throw RemoteException.permanent('permission denied', code: '42501');
      final permanent = await transport.push(
        eventType: 'sync_sale',
        payload: const {},
      );
      expect(permanent.committed, isFalse);
      expect(permanent.transient, isFalse);
      expect(permanent.errorCode, '42501: permission denied');
    });

    test('offline sale keeps the Phase 1 RPC name', () {
      expect(defaultRpcNameForEvent('sync_offline_sale'), 'sync_offline_sale');
      expect(defaultRpcNameForEvent('sync_sale'), 'rpc_sync_sale');
    });

    test('pull sorts by sync_seq and reports hasMore at a full page', () async {
      final tables = FakeTableGateway();
      final transport = SupabaseSyncTransport(rpc: FakeRpcGateway(), tables: tables);
      tables.rows['sales_invoices'] = [
        {'id': 'i2', 'sync_seq': 2},
        {'id': 'i1', 'sync_seq': 1},
      ];
      final page = await transport.pull(
        table: 'sales_invoices',
        afterSyncSeq: 0,
        limit: 3,
      );
      expect(page.rows.map((r) => r.data['id']), ['i1', 'i2']);
      expect(page.hasMore, isFalse);

      tables.rows['sales_invoices'] = [
        {'id': 'i1', 'sync_seq': 1},
        {'id': 'i2', 'sync_seq': 2},
      ];
      final full = await transport.pull(
        table: 'sales_invoices',
        afterSyncSeq: 0,
        limit: 2,
      );
      expect(full.hasMore, isTrue);
    });

    test('pull rejects a row without sync_seq', () async {
      final tables = FakeTableGateway();
      tables.rows['sales_invoices'] = [
        {'id': 'bad'},
      ];
      final transport =
          SupabaseSyncTransport(rpc: FakeRpcGateway(), tables: tables);
      await expectLater(
        transport.pull(table: 'sales_invoices', afterSyncSeq: -1, limit: 10),
        throwsStateError,
      );
    });
  });

  group('Phase 3: auth repository', () {
    final verifiedAt = DateTime.utc(2026, 12, 20, 9);

    test('restore keeps the offline session anchored to the stored verification', () async {
      final gateway = FakeAuthGateway()
        ..user = const AuthUserSnapshot(
          id: 'u1',
          email: 'e@example.test',
          displayName: 'Employee 1',
          role: 'employee',
          branchId: 'B1',
          flags: {'can_payout': true},
        );
      final security = InMemorySecurityStateStore(
        SecurityStateSnapshot(
          lastOnlineVerifiedAt: verifiedAt,
          lastKnownUtcAt: verifiedAt,
        ),
      );
      final repo = AuthRepository(gateway: gateway, security: security);

      final session = await repo.restore();
      expect(session, isNotNull);
      expect(session!.isOnline, isFalse);
      expect(session.branchId, 'B1');
      expect(session.permissions.can(PermissionFlag.canPayout), isTrue);
      expect(session.lastOnlineVerifiedAtUtc, verifiedAt);

      final expired = evaluateOfflineSession(
        session: session,
        osNowUtc: verifiedAt.add(const Duration(hours: 73)),
      );
      expect(expired.expired, isTrue);
    });

    test('signIn records online verification; signOut clears it', () async {
      final gateway = FakeAuthGateway();
      final security = InMemorySecurityStateStore();
      final now = DateTime.utc(2026, 12, 21, 10);
      final repo = AuthRepository(
        gateway: gateway,
        security: security,
        nowUtc: () => now,
      );

      final session = await repo.signIn(email: 'e@example.test', password: 'x');
      expect(session.isOnline, isTrue);
      expect((await security.load()).lastOnlineVerifiedAt, now);

      await repo.signOut();
      expect(gateway.signOutCalls, 1);
      expect((await security.load()).lastOnlineVerifiedAt, isNull);
    });
  });

  group('Phase 3: foundation controller', () {
    test('not configured: sign-in reports an error and never throws', () async {
      final controller = FoundationController.notConfigured();
      expect(controller.isConfigured, isFalse);
      await controller.signIn(email: 'a', password: 'b');
      expect(controller.error, isNotNull);
      expect(controller.session, isNull);
    });

    test('configured: initialize restores session and computes offline decision', () async {
      // Relative to now: a fixed date would expire 72 hours later and break
      // the test (the offline window is wall-clock based).
      final verifiedAt =
          DateTime.now().toUtc().subtract(const Duration(hours: 1));
      final gateway = FakeAuthGateway()
        ..user = const AuthUserSnapshot(
          id: 'u1',
          email: 'e@example.test',
          displayName: 'Employee 1',
          role: 'employee',
          branchId: 'B1',
          flags: {},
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

      expect(controller.session, isNotNull);
      expect(controller.offline, isNotNull);
      expect(controller.offline!.expired, isFalse);
      expect(controller.error, isNull);
    });
  });
}
