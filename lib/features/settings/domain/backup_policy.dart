/// Backup retention policy (Part 1 §3.7): 30 daily + 12 monthly copies, kept in
/// two locations, encrypted with the Owner's recovery passphrase.
class BackupPolicy {
  static const int dailyRetention = 30;
  static const int monthlyRetention = 12;
  static const String fileExtension = '.mkdb';
  static const String manifestExtension = '.json';
}

class BackupFileInfo {
  final String path;
  final DateTime createdAt;
  final bool isMonthly;

  const BackupFileInfo({
    required this.path,
    required this.createdAt,
    required this.isMonthly,
  });
}

class BackupRetentionPlan {
  final List<BackupFileInfo> keep;
  final List<BackupFileInfo> delete;

  const BackupRetentionPlan({required this.keep, required this.delete});
}

String backupFileName({
  required DateTime createdAt,
  required bool isMonthly,
}) {
  final utc = createdAt.toUtc();
  String two(int value) => value.toString().padLeft(2, '0');
  final stamp = '${utc.year}${two(utc.month)}${two(utc.day)}'
      'T${two(utc.hour)}${two(utc.minute)}${two(utc.second)}Z';
  return '${isMonthly ? 'monthly' : 'daily'}_$stamp${BackupPolicy.fileExtension}';
}

final RegExp _backupNamePattern = RegExp(
  r'^(daily|monthly)_(\d{4})(\d{2})(\d{2})T(\d{2})(\d{2})(\d{2})Z\.mkdb$',
);

/// Parses a backup file name; returns null for unrelated files.
BackupFileInfo? parseBackupFileName(String path) {
  final name = path.split(RegExp(r'[\\/]')).last;
  final match = _backupNamePattern.firstMatch(name);
  if (match == null) return null;
  final createdAt = DateTime.utc(
    int.parse(match.group(2)!),
    int.parse(match.group(3)!),
    int.parse(match.group(4)!),
    int.parse(match.group(5)!),
    int.parse(match.group(6)!),
    int.parse(match.group(7)!),
  );
  return BackupFileInfo(
    path: path,
    createdAt: createdAt,
    isMonthly: match.group(1) == 'monthly',
  );
}

/// Keeps the newest 30 daily and 12 monthly backups; everything else is deleted.
BackupRetentionPlan planBackupRetention({
  required List<BackupFileInfo> existing,
  int dailyRetention = BackupPolicy.dailyRetention,
  int monthlyRetention = BackupPolicy.monthlyRetention,
}) {
  final sorted = [...existing]
    ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
  final keep = <BackupFileInfo>{};
  var daily = 0;
  var monthly = 0;
  for (final file in sorted) {
    if (file.isMonthly) {
      if (monthly < monthlyRetention) {
        keep.add(file);
        monthly++;
      }
    } else if (daily < dailyRetention) {
      keep.add(file);
      daily++;
    }
  }
  return BackupRetentionPlan(
    keep: sorted.where(keep.contains).toList(),
    delete: sorted.where((file) => !keep.contains(file)).toList(),
  );
}
