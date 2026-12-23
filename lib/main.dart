import 'dart:io';

import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;
import 'package:supabase_flutter/supabase_flutter.dart';

import 'app/first_run_setup.dart';
import 'app/mkd_app.dart';
import 'core/config/app_data_location.dart';
import 'core/config/supabase_config.dart';
import 'core/printing/print_preferences.dart';
import 'data/local/local_database_bootstrap.dart';
import 'data/local/local_db_key_file.dart';
import 'data/local/local_profile_cache.dart';
import 'data/local/local_security_state_store.dart';
import 'data/remote/supabase_branch_repository.dart';
import 'data/remote/supabase_gateways.dart';
import 'data/synchronization/foundation_pull_appliers.dart';
import 'data/synchronization/supabase_sync_transport.dart';
import 'data/synchronization/sync_engine.dart';
import 'domain/phase2_rules.dart' show LocalDbKeyPolicy;
import 'features/authentication/data/auth_gateway.dart';
import 'features/authentication/data/auth_repository.dart';
import 'features/authentication/presentation/foundation_controller.dart';
import 'features/settings/data/backup_service.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();

  final config = SupabaseConfig.fromEnvironment();

  // Data location: remembered pointer -> existing default folder -> first-run
  // chooser. An unreadable stored location (e.g. an unplugged USB drive) sends
  // the user back to the chooser with an explanation instead of crashing.
  var location = await AppDataLocation.resolve();
  String? locationError;
  while (true) {
    if (location != null) {
      try {
        await location.dataDirectory.create(recursive: true);
        break;
      } catch (error) {
        locationError =
            'تعذر الوصول إلى مجلد البيانات ${location.dataDirectory.path}: $error';
        location = null;
      }
    }
    location = await runDataLocationSetup(initialError: locationError);
    if (location == null) {
      exit(0);
    }
    await AppDataLocation.save(location);
  }
  final appDataDirectory = location.dataDirectory;

  final keyFile = LocalDbKeyFile(
    file: File(p.join(appDataDirectory.path, LocalDbKeyPolicy.blobFileName)),
  );
  final bootstrap = LocalDatabaseBootstrap(
    dataDirectory: appDataDirectory,
    keyFile: keyFile,
  );
  final openResult = await bootstrap.open();
  if (!openResult.isOpened) {
    runApp(
      MkdApp(
        controller: FoundationController.notConfigured(
          startupError: openResult.message,
        ),
      ),
    );
    return;
  }

  final database = openResult.database!;
  final security = DriftSecurityStateStore(database);
  final profileCache = LocalProfileCache(database);

  if (!config.isConfigured) {
    runApp(MkdApp(controller: FoundationController.notConfigured()));
    return;
  }

  await Supabase.initialize(url: config.url, publishableKey: config.anonKey);
  final client = Supabase.instance.client;

  runApp(
    MkdApp(
      controller: FoundationController(
        auth: AuthRepository(
          gateway: SupabaseAuthGateway(client),
          security: security,
          cachedProfile: () async {
            final userId = client.auth.currentUser?.id;
            return userId == null ? null : profileCache.read(userId);
          },
          saveProfile: profileCache.write,
        ),
        branchRepository: SupabaseBranchRepository(client),
        backupService: BackupService(
          primaryDirectory: Directory(p.join(appDataDirectory.path, 'backups')),
          secondLocationDirectory:
              Directory(p.join(appDataDirectory.path, 'backups_second_location')),
          databaseKeyProvider: () async =>
              encodeLocalDbKey(await keyFile.readKey()),
        ),
        localDatabaseFile: File(p.join(appDataDirectory.path, 'mkd2_local.db')),
        localDatabase: database,
        remoteRpc: SupabaseRpcGateway(client),
        printPreferences: PrintPreferencesStore(
          File(p.join(appDataDirectory.path, 'print_preferences.json')),
        ),
        sync: SyncEngine(
          db: database,
          transport: SupabaseSyncTransport(
            rpc: SupabaseRpcGateway(client),
            tables: SupabaseTableGateway(client),
          ),
          appliers: foundationPullAppliers(database),
        ),
        syncTables: const [
          'products',
          'branch_stock',
          'sales_invoices',
          'sales_invoice_items',
          'sales_payments',
          'payment_allocations',
          'sales_returns',
          'sales_return_items',
          'installment_schedules',
          'branches',
          'user_profiles',
          'invoice_settings',
          'customers',
          'suppliers',
          'plumbers',
          'drivers',
          'expense_categories',
        ],
      ),
    ),
  );
}
