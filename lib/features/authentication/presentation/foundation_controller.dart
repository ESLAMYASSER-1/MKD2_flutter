import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../../../core/printing/print_preferences.dart';
import '../../../data/local/local_security_state_store.dart';
import '../../../data/local/phase1_db.dart';
import '../../../data/remote/remote_gateway.dart';
import '../../../data/synchronization/sync_engine.dart';
import '../../../domain/entities/branch.dart';
import '../../../domain/repositories/branch_repository.dart';
import '../../branches/domain/branch_context.dart';
import '../../settings/data/backup_service.dart';
import '../data/auth_repository.dart';
import '../domain/app_session.dart';
import '../domain/idle_lock.dart';
import '../domain/offline_session_policy.dart';
import '../domain/session_lock.dart';

/// Foundation shell state: session, 72h offline decision, idle PIN lock and sync status.
class FoundationController extends ChangeNotifier {
  final AuthRepository? auth;
  final SyncEngine? sync;
  final BranchRepository? branchRepository;
  final BackupService? backupService;
  final File? localDatabaseFile;
  final Phase1Database? localDatabase;
  final RemoteRpcGateway? remoteRpc;
  final PrintPreferencesStore? printPreferences;
  final List<String> syncTables;
  final String? startupError;
  final IdleLockPolicy idlePolicy;

  AppSession? _session;
  OfflineSessionDecision? _offline;
  SessionLockDecision? _lockDecision;
  BranchContext? _branchContext;
  String? _requestedBranchId;
  DateTime _lastActivityUtc = DateTime.now().toUtc();
  bool _busy = false;
  String? _error;
  String? _syncSummary;
  String? _backupSummary;
  SyncProgress? _syncProgress;

  FoundationController({
    this.auth,
    this.sync,
    this.branchRepository,
    this.backupService,
    this.localDatabaseFile,
    this.localDatabase,
    this.remoteRpc,
    this.printPreferences,
    this.syncTables = const [],
    this.startupError,
    this.idlePolicy = const IdleLockPolicy(),
  });

  FoundationController.notConfigured({this.startupError})
      : auth = null,
        sync = null,
        branchRepository = null,
        backupService = null,
        localDatabaseFile = null,
        localDatabase = null,
        remoteRpc = null,
        printPreferences = null,
        syncTables = const [],
        idlePolicy = const IdleLockPolicy();

  AppSession? get session => _session;
  OfflineSessionDecision? get offline => _offline;
  SessionLockDecision? get lockDecision => _lockDecision;
  BranchContext? get branchContext => _branchContext;
  bool get locked => _lockDecision?.locked ?? false;
  bool get busy => _busy;
  String? get error => _error;
  String? get syncSummary => _syncSummary;

  /// Live progress while a sync run is active, null otherwise.
  SyncProgress? get syncProgress => _syncProgress;
  bool get isConfigured => auth != null;
  bool get isSignedIn => _session != null;
  bool get canSync => sync != null && syncTables.isNotEmpty;
  bool get canBackup => backupService != null && localDatabaseFile != null;
  String? get backupSummary => _backupSummary;

  Future<void> initialize() async {
    if (auth == null) return;
    await _run(() async {
      _session = await auth!.restore();
      _lastActivityUtc = DateTime.now().toUtc();
      await _loadBranches();
      _evaluateLock();
    });
  }

  Future<void> signIn({
    required String email,
    required String password,
  }) async {
    if (auth == null) {
      _error = 'Server connection is not configured.';
      notifyListeners();
      return;
    }
    await _run(() async {
      _session = await auth!.signIn(email: email, password: password);
      _lastActivityUtc = DateTime.now().toUtc();
      await _loadBranches();
      _evaluateLock();
    });
  }

  Future<void> signOut() async {
    if (auth == null) return;
    await _run(() async {
      await auth!.signOut();
      _session = null;
      _offline = null;
      _lockDecision = null;
      _branchContext = null;
      _requestedBranchId = null;
      _syncSummary = null;
    });
  }

  /// Owner-only branch switch; employees stay pinned to their branch.
  void selectBranch(String branchId) {
    final context = _branchContext;
    final current = _session;
    if (context == null || current == null || !context.canSwitchBranch) return;
    if (!context.contains(branchId)) return;
    _requestedBranchId = branchId;
    _branchContext = resolveBranchContext(
      branches: context.branches,
      userBranchId: current.branchId,
      isOwner: current.isOwner,
      requestedBranchId: branchId,
    );
    notifyListeners();
  }

  Future<void> _loadBranches() async {
    final current = _session;
    if (current == null) {
      _branchContext = null;
      return;
    }
    final List<Branch> branches = branchRepository == null
        ? const []
        : await branchRepository!.listActive();
    _branchContext = resolveBranchContext(
      branches: branches,
      userBranchId: current.branchId,
      isOwner: current.isOwner,
      requestedBranchId: _requestedBranchId,
    );
  }

  Future<void> runSync({required List<String> tables}) async {
    if (sync == null) {
      _error = 'Sync engine is not available.';
      notifyListeners();
      return;
    }
    _syncProgress = const SyncProgress(
      label: 'بدء المزامنة',
      value: 0,
    );
    notifyListeners();
    try {
      await _run(() async {
        final report = await sync!.runOnce(
          tables: tables,
          onProgress: (progress) {
            _syncProgress = progress;
            notifyListeners();
          },
        );
        _syncSummary = 'pushed ${report.push.pushed}, held ${report.push.held}, '
            'rejected ${report.push.rejected}, retry ${report.push.transientErrors}, '
            'pulled ${report.pulls.fold<int>(0, (sum, p) => sum + p.appliedRows)}';
      });
    } finally {
      _syncProgress = null;
      notifyListeners();
    }
  }

  /// Encrypted Owner backup with the recovery passphrase.
  Future<void> createBackup(String passphrase) async {
    if (!canBackup) {
      _error = 'Backup is not configured.';
      notifyListeners();
      return;
    }
    await _run(() async {
      final result = await backupService!.createBackup(
        databaseFile: localDatabaseFile!,
        passphrase: passphrase,
      );
      _backupSummary =
          'تم إنشاء النسخة: ${result.manifest.fileName} (${result.manifest.sizeBytes} بايت)';
      final database = localDatabase;
      if (database != null) {
        final store = DriftSecurityStateStore(database);
        final state = await store.load();
        await store.save(
          state.copyWith(lastBackupAt: DateTime.now().toUtc()),
        );
      }
    });
  }

  /// Restores the newest backup. A `.pre_restore` copy of the current DB is kept.
  Future<void> restoreLatestBackup(String passphrase) async {
    if (!canBackup) {
      _error = 'Backup is not configured.';
      notifyListeners();
      return;
    }
    await _run(() async {
      final latest = await backupService!.latestBackup();
      if (latest == null) {
        throw StateError('No backup found.');
      }
      final result = await backupService!.restoreBackup(
        backupFile: latest,
        passphrase: passphrase,
        targetDatabaseFile: localDatabaseFile!,
      );
      _backupSummary =
          'تمت الاستعادة (${result.restoredBytes} بايت). أعد تشغيل التطبيق.';
    });
  }

  /// Any user interaction resets the idle timer.
  void recordActivity({DateTime? nowUtc}) {
    final now = nowUtc ??
        _lockDecision?.offline.protectedNowUtc ??
        DateTime.now().toUtc();
    _lastActivityUtc = now;
    _evaluateLock(nowUtc: now);
    notifyListeners();
  }

  /// Re-evaluates the lock on a timer / app resume.
  void refreshOfflineDecision({DateTime? nowUtc}) {
    _evaluateLock(nowUtc: nowUtc);
    notifyListeners();
  }

  /// Unlocks with the user's own PIN. A PIN can never bypass the 72h/24h
  /// internet requirement.
  void unlockWithPin(String pin) {
    final current = _session;
    if (current == null) return;
    if (_lockDecision?.requiresInternet ?? false) {
      _error = 'Internet connection is required to continue.';
      notifyListeners();
      return;
    }
    final credential = current.pinCredential;
    if (credential == null) {
      _error = 'No personal PIN is configured for this user.';
      notifyListeners();
      return;
    }
    if (!credential.verify(pin)) {
      _error = 'Incorrect PIN.';
      notifyListeners();
      return;
    }
    _error = null;
    final now = _lockDecision?.offline.protectedNowUtc ?? DateTime.now().toUtc();
    _lastActivityUtc = now;
    _evaluateLock(nowUtc: now);
    notifyListeners();
  }

  void _evaluateLock({DateTime? nowUtc}) {
    final current = _session;
    if (current == null) {
      _offline = null;
      _lockDecision = null;
      return;
    }
    _lockDecision = evaluateSessionLock(
      session: current,
      osNowUtc: nowUtc ?? DateTime.now().toUtc(),
      lastActivityUtc: _lastActivityUtc,
      idlePolicy: idlePolicy,
    );
    _offline = _lockDecision!.offline;
  }

  Future<void> _run(Future<void> Function() action) async {
    _busy = true;
    _error = null;
    notifyListeners();
    try {
      await action();
    } catch (error) {
      _error = error.toString();
    } finally {
      _busy = false;
      notifyListeners();
    }
  }
}
