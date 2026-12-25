import 'dart:io';

import 'package:drift/drift.dart' show Value;
import 'package:material_ui/material_ui.dart';
import 'package:path/path.dart' as p;

import '../../../core/config/app_data_location.dart';
import '../../../core/printing/print_preferences.dart';
import '../../../data/local/local_security_state_store.dart';
import '../../../data/local/phase1_db.dart';
import '../../../data/remote/remote_gateway.dart';
import '../../../data/synchronization/foundation_sync_tables.dart';
import '../../../data/synchronization/sync_engine.dart';
import '../../../domain/entities/branch.dart';
import '../../../domain/repositories/branch_repository.dart';
import '../../branches/domain/branch_context.dart';
import '../../settings/data/backup_service.dart';
import '../data/auth_repository.dart';
import '../domain/app_session.dart';
import '../domain/idle_lock.dart';
import '../domain/offline_session_policy.dart';
import '../domain/permission_set.dart';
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
  Directory? _backupDirectory;
  final Stopwatch _monotonic = Stopwatch();
  Duration _unverifiedBaseline = Duration.zero;
  DateTime? _lastUsagePersistUtc;
  int _pinFailedAttempts = 0;
  DateTime? _pinLockUntilUtc;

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
  bool get locked => _lockDecision?.locked ?? (_session != null);
  bool get busy => _busy;
  String? get error => _error;
  String? get syncSummary => _syncSummary;

  /// Live progress while a sync run is active, null otherwise.
  SyncProgress? get syncProgress => _syncProgress;
  bool get isConfigured => auth != null;
  bool get isSignedIn => _session != null;
  List<String> get effectiveSyncTables {
    final s = _session;
    if (s == null) return syncTables;
    return foundationSyncTables(
      isOwner: s.isOwner,
      canPurchase: s.permissions.can(PermissionFlag.canPurchase),
    );
  }

  bool get canSync => sync != null && effectiveSyncTables.isNotEmpty;
  bool get canBackup => backupService != null && localDatabaseFile != null;
  String? get backupSummary => _backupSummary;

  /// User-chosen backup destination; null keeps the managed folders.
  Directory? get backupDirectory => _backupDirectory;

  File? get _backupDirectoryConfig => localDatabaseFile == null
      ? null
      : File(p.join(localDatabaseFile!.parent.path, 'backup_directory.txt'));

  /// Remembers the chosen backup folder across restarts.
  Future<void> selectBackupDirectory(Directory? directory) async {
    _backupDirectory = directory;
    final config = _backupDirectoryConfig;
    if (config != null) {
      if (directory == null) {
        if (await config.exists()) await config.delete();
      } else {
        await config.parent.create(recursive: true);
        await config.writeAsString(directory.path, flush: true);
      }
    }
    notifyListeners();
  }

  Future<Directory?> _resolvedBackupDirectory() async {
    if (_backupDirectory != null) return _backupDirectory;
    final config = _backupDirectoryConfig;
    if (config == null || !await config.exists()) return null;
    final path = (await config.readAsString()).trim();
    if (path.isEmpty) return null;
    return _backupDirectory = Directory(path);
  }

  Future<void> initialize() async {
    if (auth == null) return;
    await _run(() async {
      _session = await auth!.restore();
      _lastActivityUtc = DateTime.now().toUtc();
      _pinFailedAttempts = 0;
      _pinLockUntilUtc = null;
      try {
        await _startUsageTracking();
      } catch (_) {
        // Keep going; lock evaluation below must still run.
      }
      await _loadBranchesSafely();
      _evaluateLock(forcePersist: true);
    });
    // Safety net: never leave a restored session without a lock decision.
    if (_session != null && _lockDecision == null) {
      _evaluateLock(forcePersist: true);
      notifyListeners();
    }
    if (_session != null && !locked && canSync) {
      triggerBackgroundSyncIfNeeded();
    }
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
      _pinFailedAttempts = 0;
      _pinLockUntilUtc = null;
      try {
        await _startUsageTracking(resetBaseline: true);
      } catch (_) {}
      await _loadBranchesSafely();
      _evaluateLock(forcePersist: true);
    });
    if (_session != null && _lockDecision == null) {
      _evaluateLock(forcePersist: true);
      notifyListeners();
    }
    if (_session != null && !locked && canSync) {
      triggerBackgroundSyncIfNeeded();
    }
  }

  /// Triggers an automatic sync when signed in, unlocked, and not already busy.
  Future<void> triggerBackgroundSyncIfNeeded() async {
    if (_busy || _session == null || locked || !canSync) return;
    await runSync(tables: effectiveSyncTables);
  }

  Future<void> signOut() async {
    if (auth == null) return;
    await _run(() async {
      await _persistUsage(force: true);
      await auth!.signOut();
      _monotonic
        ..stop()
        ..reset();
      _unverifiedBaseline = Duration.zero;
      _lastUsagePersistUtc = null;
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

  /// Loads branches without letting a network failure mask the session/lock
  /// decision (offline startup must still evaluate the 72h/24h rule).
  Future<void> _loadBranchesSafely() async {
    try {
      await _loadBranches();
    } catch (_) {
      final current = _session;
      if (current == null) {
        _branchContext = null;
        return;
      }
      _branchContext = resolveBranchContext(
        branches: const [],
        userBranchId: current.branchId,
        isOwner: current.isOwner,
        requestedBranchId: _requestedBranchId,
      );
    }
  }

  Future<void> _startUsageTracking({bool resetBaseline = false}) async {
    _monotonic
      ..stop()
      ..reset()
      ..start();
    _lastUsagePersistUtc = null;
    if (auth == null) {
      _unverifiedBaseline = Duration.zero;
      return;
    }
    final state = await auth!.loadSecurityState();
    _unverifiedBaseline =
        resetBaseline ? Duration.zero : Duration(milliseconds: state.unverifiedAppUsageMs);
  }

  Duration get _currentUnverifiedUsage => _unverifiedBaseline + _monotonic.elapsed;

  Future<void> _persistUsage({bool force = false}) async {
    final current = _session;
    if (auth == null || current == null) return;
    if (current.isOnline) return;
    final now = DateTime.now().toUtc();
    final last = _lastUsagePersistUtc;
    if (!force && last != null && now.difference(last) < const Duration(seconds: 30)) {
      return;
    }
    _lastUsagePersistUtc = now;
    final protectedNow = (_lockDecision?.offline.protectedNowUtc ?? now).toUtc();
    await auth!.persistOfflineUsage(
      unverifiedAppUsage: _currentUnverifiedUsage,
      protectedNowUtc: protectedNow,
    );
  }

  Future<void> runSync({required List<String> tables}) async {
    if (sync == null) {
      _error = 'Sync engine is not available.';
      notifyListeners();
      return;
    }
    final targetTables = tables.isEmpty ? effectiveSyncTables : tables;
    _syncProgress = const SyncProgress(
      label: 'بدء المزامنة',
      value: 0,
    );
    notifyListeners();
    try {
      await _run(() async {
        final report = await sync!.runOnce(
          tables: targetTables,
          onProgress: (progress) {
            _syncProgress = progress;
            notifyListeners();
          },
        );
        // A successful server round trip renews the 72-hour offline window.
        // A failed pull leaves the mirror incomplete, so do not renew it and
        // surface the failure instead of reporting an empty successful pull.
        final failedPulls =
            report.pulls.where((pull) => pull.error != null).toList();
        if (failedPulls.isEmpty && auth != null) {
          await auth!.recordOnlineVerification();
          final renewedAt = DateTime.now().toUtc();
          _unverifiedBaseline = Duration.zero;
          _monotonic
            ..reset()
            ..start();
          _session = _session?.copyWith(
            lastOnlineVerifiedAtUtc: renewedAt,
            lastKnownUtcAt: renewedAt,
            monotonicElapsed: Duration.zero,
            unverifiedAppUsage: Duration.zero,
          );
        }
        final pulledRows =
            report.pulls.fold<int>(0, (sum, p) => sum + p.appliedRows);
        _syncSummary = 'pushed ${report.push.pushed}, held ${report.push.held}, '
            'rejected ${report.push.rejected}, retry ${report.push.transientErrors}, '
            'pulled $pulledRows';
        if (failedPulls.isNotEmpty) {
          final details = failedPulls
              .map((pull) => '${pull.table}: ${pull.error}')
              .join('; ');
          _syncSummary = '$_syncSummary, failed ${failedPulls.length}';
          _error = 'Sync pull failed for ${failedPulls.length} table(s): $details';
        }
      });
    } finally {
      _syncProgress = null;
      notifyListeners();
    }
  }

  /// Re-queues every rejected outbox row.
  ///
  /// Server RPCs are idempotent by client tx uuid, so retrying a document can
  /// never duplicate it: a row that did commit comes back `already_committed`.
  Future<int> requeueRejected() async {
    final database = localDatabase;
    if (database == null) return 0;
    final count = await (database.update(database.syncOutbox)
          ..where((t) => t.status.equals('rejected_review')))
        .write(
      const SyncOutboxCompanion(
        status: Value('pending'),
        lastError: Value(null),
        retryCount: Value(0),
      ),
    );
    notifyListeners();
    return count;
  }

  /// Re-queues the rejected rows and runs a sync so they are pushed again.
  Future<void> retryRejectedAndSync({required List<String> tables}) async {
    final count = await requeueRejected();
    _syncSummary = 'أُعيد إدخال $count عملية مرفوضة للمحاولة.';
    notifyListeners();
    await runSync(tables: tables);
  }

  /// Repairs a pull state left far ahead of the server by the old runaway
  /// bootstrap, then re-pulls every table. Appliers are idempotent upserts, so
  /// re-reading the mirror is safe.
  Future<void> fullResync({required List<String> tables}) async {
    if (sync == null) {
      _error = 'Sync engine is not available.';
      notifyListeners();
      return;
    }
    await _run(() => sync!.resetPullState());
    if (_error != null) return;
    await runSync(tables: tables);
  }

  /// Encrypted Owner backup with the recovery passphrase.
  Future<void> createBackup(String passphrase) async {
    if (_session != null && !_session!.isOwner) {
      _error = 'هذه العملية للمالك فقط.';
      notifyListeners();
      return;
    }
    if (!canBackup) {
      _error = 'Backup is not configured.';
      notifyListeners();
      return;
    }
    await _run(() async {
      final result = await backupService!.createBackup(
        databaseFile: localDatabaseFile!,
        liveDatabase: localDatabase,
        targetDirectory: await _resolvedBackupDirectory(),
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
    if (_session != null && !_session!.isOwner) {
      _error = 'هذه العملية للمالك فقط.';
      notifyListeners();
      return;
    }
    if (!canBackup) {
      _error = 'Backup is not configured.';
      notifyListeners();
      return;
    }
    await _run(() async {
      final latest = await backupService!.latestBackup(
        directory: await _resolvedBackupDirectory(),
      );
      if (latest == null) {
        throw StateError('No backup found.');
      }
      final result = await backupService!.restoreBackup(
        backupFile: latest,
        passphrase: passphrase,
        targetDatabaseFile: localDatabaseFile!,
      );
      _backupSummary =
          'تمت الاستعادة (${result.restoredBytes} بايت). أعد تشغيل التطبيق لتطبيقها.';
    });
  }

  /// Wipes every local trace (database, key blob, backups, saved session) and
  /// exits so the next start shows the folder chooser again.
  Future<void> factoryReset() async {
    final current = _session;
    if (current != null && !current.isOwner) return;
    final dataDirectory = localDatabaseFile?.parent;
    try {
      await auth?.signOut();
    } catch (_) {
      // The local wipe must go on even when the server is unreachable.
    }
    try {
      await localDatabase?.close();
    } catch (_) {
      // Best effort: the process exits right after.
    }
    if (dataDirectory != null && await dataDirectory.exists()) {
      await dataDirectory.delete(recursive: true);
    }
    await AppDataLocation.clear();
    exit(0);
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
    final nowUtc = DateTime.now().toUtc();
    final lockUntil = _pinLockUntilUtc;
    if (lockUntil != null && nowUtc.isBefore(lockUntil)) {
      final seconds = lockUntil.difference(nowUtc).inSeconds + 1;
      _error = 'محاولات كثيرة. حاول بعد $seconds ثانية.';
      notifyListeners();
      return;
    }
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
      _pinFailedAttempts++;
      if (_pinFailedAttempts >= 5) {
        final step = (_pinFailedAttempts - 4).clamp(1, 6);
        final delaySeconds = [30, 60, 120, 300, 600, 900][step - 1];
        _pinLockUntilUtc = nowUtc.add(Duration(seconds: delaySeconds));
        _error = 'رمز PIN غير صحيح. تم الإيقاف مؤقتًا لمدة $delaySeconds ثانية.';
      } else {
        _error = 'Incorrect PIN.';
      }
      notifyListeners();
      return;
    }
    _pinFailedAttempts = 0;
    _pinLockUntilUtc = null;
    _error = null;
    final now = _lockDecision?.offline.protectedNowUtc ?? DateTime.now().toUtc();
    _lastActivityUtc = now;
    _evaluateLock(nowUtc: now);
    notifyListeners();
  }

  void _evaluateLock({DateTime? nowUtc, bool forcePersist = false}) {
    final current = _session;
    if (current == null) {
      _offline = null;
      _lockDecision = null;
      return;
    }
    final elapsed = _monotonic.isRunning ? _monotonic.elapsed : Duration.zero;
    final effective = current.copyWith(
      monotonicElapsed: elapsed,
      unverifiedAppUsage:
          current.isOnline ? Duration.zero : _currentUnverifiedUsage,
    );
    _session = effective;
    _lockDecision = evaluateSessionLock(
      session: effective,
      osNowUtc: nowUtc ?? DateTime.now().toUtc(),
      lastActivityUtc: _lastActivityUtc,
      idlePolicy: idlePolicy,
    );
    _offline = _lockDecision!.offline;
    // Best-effort persistence; never block the UI tick.
    _persistUsage(force: forcePersist).catchError((_) {});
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
