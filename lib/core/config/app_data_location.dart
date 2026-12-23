import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;

/// Where the app keeps its local data (encrypted database, key blob, backups).
///
/// The pointer file always lives in the default location under `LOCALAPPDATA`
/// (`MKD2ShopManager/data_location.json`), so a data folder moved to another
/// drive is still found on the next start. A factory reset deletes it, which
/// brings the first-run chooser back.
class AppDataLocation {
  static const String defaultDirectoryName = 'MKD2ShopManager';
  static const String pointerFileName = 'data_location.json';
  static const String databaseFileName = 'mkd2_local.db';

  final Directory dataDirectory;

  const AppDataLocation({required this.dataDirectory});

  static Directory defaultDataDirectory() => Directory(
        p.join(
          Platform.environment['LOCALAPPDATA'] ?? Directory.current.path,
          defaultDirectoryName,
        ),
      );

  static File pointerFile() =>
      File(p.join(defaultDataDirectory().path, pointerFileName));

  /// Stored pointer, or the default folder when it already holds a database
  /// (an existing installation must never be sent to the first-run chooser).
  /// [pointer] overrides the pointer file for tests.
  static Future<AppDataLocation?> resolve({File? pointer}) async {
    final stored = await read(pointer: pointer);
    if (stored != null) return stored;
    final defaultDir = defaultDataDirectory();
    if (await File(p.join(defaultDir.path, databaseFileName)).exists()) {
      return AppDataLocation(dataDirectory: defaultDir);
    }
    return null;
  }

  static Future<AppDataLocation?> read({File? pointer}) async {
    final file = pointer ?? pointerFile();
    if (!await file.exists()) return null;
    try {
      final json = jsonDecode(await file.readAsString()) as Map<String, dynamic>;
      final data = (json['dataDirectory'] as String?)?.trim();
      if (data == null || data.isEmpty) return null;
      return AppDataLocation(dataDirectory: Directory(data));
    } catch (_) {
      return null;
    }
  }

  static Future<void> save(AppDataLocation location, {File? pointer}) async {
    final file = pointer ?? pointerFile();
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsString(
      jsonEncode({'dataDirectory': location.dataDirectory.path}),
      flush: true,
    );
    if (await file.exists()) await file.delete();
    await temp.rename(file.path);
  }

  static Future<void> clear({File? pointer}) async {
    final file = pointer ?? pointerFile();
    if (await file.exists()) await file.delete();
  }
}
