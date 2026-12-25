import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../data/remote/remote_gateway.dart';
import '../../../data/remote/supabase_gateways.dart';
import '../domain/pin_credential.dart';

/// Minimal signed-in user snapshot needed by the foundation.
class AuthUserSnapshot {
  final String id;
  final String email;
  final String displayName;
  final String role;
  final String? branchId;
  final Map<String, bool> flags;
  final PinCredential? pinCredential;

  const AuthUserSnapshot({
    required this.id,
    required this.email,
    required this.displayName,
    required this.role,
    required this.branchId,
    required this.flags,
    this.pinCredential,
  });

  bool get isOwner => role == 'owner';
}

abstract interface class AuthGateway {
  Future<AuthUserSnapshot?> currentUser();
  Future<AuthUserSnapshot> signIn({
    required String email,
    required String password,
  });
  Future<void> signOut();
}

class SupabaseAuthGateway implements AuthGateway {
  static const List<String> flagColumns = [
    'can_purchase',
    'can_expense',
    'can_cancel_invoice',
    'can_inventory_ops',
    'can_override_14d_return',
    'can_return_set_part',
    'can_transfer_cashbox',
    'can_payout',
    'can_mark_transport_done',
    'can_sell_above_stock',
  ];

  final SupabaseClient client;

  const SupabaseAuthGateway(this.client);

  Future<AuthUserSnapshot> _loadProfile(User user) async {
    try {
      // Select all columns instead of naming Phase 2 columns: the cloud project
      // may still be on the Phase 1 schema (no pin_hash / permission flags yet).
      // RLS limits this to the caller's own profile row.
      final row = await client
          .from('user_profiles')
          .select()
          .eq('id', user.id)
          .single();
      return AuthUserSnapshot(
        id: user.id,
        email: user.email ?? '',
        displayName: row['full_name'] as String? ?? '',
        role: row['role'] as String? ?? 'employee',
        branchId: row['branch_id'] as String?,
        flags: {
          for (final column in flagColumns) column: row[column] == true,
        },
        // PIN is workstation-local; never trust/overwrite from server.
        pinCredential: null,
      );
    } on PostgrestException catch (error) {
      if (error.code == 'PGRST116') {
        throw RemoteException.permanent(
          'No user_profiles row exists for this signed-in user.',
          code: 'profile_missing',
        );
      }
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }

  @override
  Future<AuthUserSnapshot?> currentUser() async {
    final user = client.auth.currentUser;
    if (user == null) return null;
    return _loadProfile(user);
  }

  @override
  Future<AuthUserSnapshot> signIn({
    required String email,
    required String password,
  }) async {
    try {
      final response = await client.auth.signInWithPassword(
        email: email,
        password: password,
      );
      final user = response.user;
      if (user == null) {
        throw RemoteException.permanent('Sign-in returned no user');
      }
      return await _loadProfile(user);
    } on AuthException catch (error) {
      throw RemoteException.permanent(error.message, code: error.code);
    } on PostgrestException catch (error) {
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }

  @override
  Future<void> signOut() async {
    try {
      await client.auth.signOut();
    } on AuthException catch (error) {
      throw RemoteException.permanent(error.message, code: error.code);
    } catch (error) {
      throw mapTransportException(error);
    }
  }
}
