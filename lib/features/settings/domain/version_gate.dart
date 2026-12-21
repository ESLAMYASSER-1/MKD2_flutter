/// Server app-config snapshot used by the version gate (Part 1 §3.6).
class ServerVersionConfig {
  final int minSyncProtocolVersion;
  final String minAppVersion;

  const ServerVersionConfig({
    required this.minSyncProtocolVersion,
    required this.minAppVersion,
  });
}

enum VersionGateStatus { ok, upgradeRequired }

class VersionGateDecision {
  final VersionGateStatus status;
  final String messageAr;
  final bool keepOutboxIntact;
  final bool canContinueReading;

  const VersionGateDecision({
    required this.status,
    required this.messageAr,
    required this.keepOutboxIntact,
    required this.canContinueReading,
  });

  bool get upgradeRequired => status == VersionGateStatus.upgradeRequired;
}

/// Compares dotted versions numerically (`1.2.10` > `1.2.9`); non-numeric
/// suffixes are ignored. Returns -1, 0 or 1.
int compareAppVersions(String a, String b) {
  List<int> parse(String value) => value
      .split('.')
      .map((part) => int.tryParse(RegExp(r'^\d+').stringMatch(part) ?? '') ?? 0)
      .toList();
  final left = parse(a);
  final right = parse(b);
  final length = left.length > right.length ? left.length : right.length;
  for (var i = 0; i < length; i++) {
    final l = i < left.length ? left[i] : 0;
    final r = i < right.length ? right[i] : 0;
    if (l != r) return l < r ? -1 : 1;
  }
  return 0;
}

/// Evaluates the sync protocol / app version gate.
///
/// A 426 never discards pending outbox rows: the client keeps them and prompts
/// for an updated installer.
VersionGateDecision evaluateVersionGate({
  required int clientSyncProtocolVersion,
  required String clientAppVersion,
  ServerVersionConfig? server,
}) {
  if (server == null) {
    return const VersionGateDecision(
      status: VersionGateStatus.ok,
      messageAr: '',
      keepOutboxIntact: true,
      canContinueReading: true,
    );
  }
  final protocolTooOld =
      clientSyncProtocolVersion < server.minSyncProtocolVersion;
  final appTooOld = compareAppVersions(clientAppVersion, server.minAppVersion) < 0;
  if (!protocolTooOld && !appTooOld) {
    return const VersionGateDecision(
      status: VersionGateStatus.ok,
      messageAr: '',
      keepOutboxIntact: true,
      canContinueReading: true,
    );
  }
  return VersionGateDecision(
    status: VersionGateStatus.upgradeRequired,
    messageAr:
        'يلزم تحديث التطبيق قبل المزامنة (الحد الأدنى للإصدار ${server.minAppVersion} '
        'وبروتوكول ${server.minSyncProtocolVersion}). لن يتم حذف العمليات غير المرسلة.',
    keepOutboxIntact: true,
    canContinueReading: true,
  );
}
