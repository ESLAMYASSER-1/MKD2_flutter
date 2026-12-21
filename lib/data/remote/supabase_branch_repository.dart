import 'package:supabase_flutter/supabase_flutter.dart';

import '../../domain/entities/branch.dart';
import '../../domain/repositories/branch_repository.dart';
import 'supabase_gateways.dart';

class SupabaseBranchRepository implements BranchRepository {
  final SupabaseClient client;

  const SupabaseBranchRepository(this.client);

  @override
  Future<List<Branch>> listActive() async {
    try {
      // Select all columns; is_active may not exist on an older base schema.
      final rows = await client
          .from('branches')
          .select()
          .order('code', ascending: true);
      return rows
          .where((row) => row['is_active'] != false)
          .map(
            (row) => Branch(
              id: row['id'] as String,
              code: row['code'] as String,
              name: row['name'] as String,
              isActive: row['is_active'] != false,
            ),
          )
          .toList();
    } on PostgrestException catch (error) {
      throw mapPostgrestException(error);
    } catch (error) {
      throw mapTransportException(error);
    }
  }
}
