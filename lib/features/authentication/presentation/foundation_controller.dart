import 'package:material_ui/material_ui.dart';

import '../../../data/synchronization/sync_engine.dart';
import '../data/auth_repository.dart';
import '../domain/app_session.dart';
import '../domain/offline_session_policy.dart';

/// Foundation shell state: session, 72h offline decision and sync status.
class FoundationController extends ChangeNotifier {
  final AuthRepository? auth;
  final SyncEngine? sync;
  final List<String> syncTables;
  final String? startupError;

  AppSession? _session;
  OfflineSessionDecision? _offline;
  bool _busy = false;
  String? _error;
  String? _syncSummary;

  FoundationController({
    this.auth,
    this.sync,
    this.syncTables = const [],
    this.startupError,
  });

  FoundationController.notConfigured({this.startupError})
      : auth = null,
        sync = null,
        syncTables = const [];

  AppSession? get session => _session;
  OfflineSessionDecision? get offline => _offline;
  bool get busy => _busy;
  String? get error => _error;
  String? get syncSummary => _syncSummary;
  bool get isConfigured => auth != null;
  bool get isSignedIn => _session != null;
  bool get canSync => sync != null && syncTables.isNotEmpty;

  Future<void> initialize() async {
    if (auth == null) return;
    await _run(() async {
      _session = await auth!.restore();
      _evaluateOffline();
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
      _evaluateOffline();
    });
  }

  Future<void> signOut() async {
    if (auth == null) return;
    await _run(() async {
      await auth!.signOut();
      _session = null;
      _offline = null;
      _syncSummary = null;
    });
  }

  Future<void> runSync({required List<String> tables}) async {
    if (sync == null) {
      _error = 'Sync engine is not available.';
      notifyListeners();
      return;
    }
    await _run(() async {
      final report = await sync!.runOnce(tables: tables);
      _syncSummary = 'pushed ${report.push.pushed}, held ${report.push.held}, '
          'rejected ${report.push.rejected}, retry ${report.push.transientErrors}, '
          'pulled ${report.pulls.fold<int>(0, (sum, p) => sum + p.appliedRows)}';
    });
  }

  /// Re-evaluates the offline session on a timer / app resume.
  void refreshOfflineDecision() {
    _evaluateOffline();
    notifyListeners();
  }

  void _evaluateOffline() {
    final current = _session;
    if (current == null) {
      _offline = null;
      return;
    }
    _offline = evaluateOfflineSession(
      session: current,
      osNowUtc: DateTime.now().toUtc(),
    );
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
