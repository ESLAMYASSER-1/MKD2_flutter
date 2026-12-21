import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import '../../core/security/windows_dpapi.dart';
import '../../domain/phase2_rules.dart'
    show LocalDbKeyPolicy, generateLocalDbKeyBytes;

/// Hex passphrase for sqlite3mc (the raw 256-bit key is never stored in clear).
String encodeLocalDbKey(Uint8List key) =>
    key.map((b) => b.toRadixString(16).padLeft(2, '0')).join();

/// DPAPI-protected database key blob stored in a protected file **outside** the
/// encrypted database.
class LocalDbKeyFile {
  final File file;
  final WindowsDpapi? dpapi;
  WindowsDpapi? _resolvedDpapi;

  LocalDbKeyFile({required this.file, this.dpapi});

  WindowsDpapi get _api {
    final existing = dpapi ?? _resolvedDpapi;
    if (existing != null) return existing;
    if (!WindowsDpapi.isSupported) {
      throw UnsupportedError(
        'Windows DPAPI is required to read the local database key.',
      );
    }
    return _resolvedDpapi = WindowsDpapi();
  }

  Future<bool> exists() => file.exists();

  Future<Uint8List> readKey() async {
    final blob = await file.readAsBytes();
    return _api.unprotect(blob);
  }

  /// Generates a new random 256-bit key, protects it with DPAPI (CurrentUser)
  /// and writes only the protected blob.
  Future<Uint8List> createKey({Random? random}) async {
    final key = Uint8List.fromList(generateLocalDbKeyBytes(random: random));
    final blob = _api.protect(key);
    await file.parent.create(recursive: true);
    final temp = File('${file.path}.tmp');
    await temp.writeAsBytes(blob, flush: true);
    if (await file.exists()) {
      await file.delete();
    }
    await temp.rename(file.path);
    return key;
  }

  Future<void> delete() async {
    if (await file.exists()) await file.delete();
  }

  /// Documented protected-file location kind (Part 1 §3.6).
  String get storageKind => LocalDbKeyPolicy.blobStorageKind;
}
