import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

class BackupDecryptionException implements Exception {
  final String message;

  const BackupDecryptionException(this.message);

  @override
  String toString() => 'BackupDecryptionException: $message';
}

/// AES-256-GCM backup encryption with a PBKDF2-HMAC-SHA256 passphrase key.
///
/// File layout (all integers big-endian):
///   0..7   magic "MKD2BK1\0"
///   8      format version
///   9..12  PBKDF2 iterations
///   13..28 salt (16 bytes)
///   29..40 nonce (12 bytes)
///   41..   AES-GCM ciphertext + 16-byte tag
///
/// The header is authenticated as GCM additional data. The local database key
/// (DPAPI blob) is never part of a backup or its manifest.
class BackupCrypto {
  static const int formatVersion = 1;
  static const int defaultIterations = 200000;
  static const int saltLength = 16;
  static const int nonceLength = 12;
  static const int macBits = 128;
  static const int keyLength = 32;
  static const int _headerLength = 41;
  static const List<int> magic = [0x4d, 0x4b, 0x44, 0x32, 0x42, 0x4b, 0x31, 0x00];
  static const String algorithm = 'AES-256-GCM';

  const BackupCrypto();

  Uint8List _deriveKey(String passphrase, Uint8List salt, int iterations) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, iterations, keyLength));
    return derivator.process(Uint8List.fromList(utf8.encode(passphrase)));
  }

  static void _writeUint32(Uint8List target, int offset, int value) {
    target[offset] = (value >> 24) & 0xff;
    target[offset + 1] = (value >> 16) & 0xff;
    target[offset + 2] = (value >> 8) & 0xff;
    target[offset + 3] = value & 0xff;
  }

  static int _readUint32(Uint8List source, int offset) =>
      (source[offset] << 24) |
      (source[offset + 1] << 16) |
      (source[offset + 2] << 8) |
      source[offset + 3];

  Uint8List encrypt({
    required Uint8List plaintext,
    required String passphrase,
    int iterations = defaultIterations,
    Random? random,
  }) {
    if (passphrase.isEmpty) {
      throw ArgumentError('The backup recovery passphrase cannot be empty.');
    }
    final rng = random ?? Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(saltLength, (_) => rng.nextInt(256)),
    );
    final nonce = Uint8List.fromList(
      List<int>.generate(nonceLength, (_) => rng.nextInt(256)),
    );

    final header = Uint8List(_headerLength);
    header.setAll(0, magic);
    header[8] = formatVersion;
    _writeUint32(header, 9, iterations);
    header.setAll(13, salt);
    header.setAll(29, nonce);

    final key = _deriveKey(passphrase, salt, iterations);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        true,
        AEADParameters(KeyParameter(key), macBits, nonce, header),
      );
    final ciphertext = cipher.process(plaintext);
    return Uint8List.fromList([...header, ...ciphertext]);
  }

  Uint8List decrypt({
    required Uint8List blob,
    required String passphrase,
  }) {
    if (blob.length <= _headerLength + (macBits ~/ 8)) {
      throw const BackupDecryptionException('Backup file is truncated.');
    }
    for (var i = 0; i < magic.length; i++) {
      if (blob[i] != magic[i]) {
        throw const BackupDecryptionException('Not a Shop Manager backup file.');
      }
    }
    if (blob[8] != formatVersion) {
      throw BackupDecryptionException(
        'Unsupported backup format version ${blob[8]}.',
      );
    }
    final iterations = _readUint32(blob, 9);
    if (iterations < 10000 || iterations > 1000000) {
      throw const BackupDecryptionException('Invalid backup key derivation cost.');
    }
    final salt = Uint8List.sublistView(blob, 13, 13 + saltLength);
    final nonce = Uint8List.sublistView(blob, 29, 29 + nonceLength);
    final header = Uint8List.sublistView(blob, 0, _headerLength);
    final ciphertext = Uint8List.sublistView(blob, _headerLength);

    final key = _deriveKey(passphrase, salt, iterations);
    final cipher = GCMBlockCipher(AESEngine())
      ..init(
        false,
        AEADParameters(KeyParameter(key), macBits, nonce, header),
      );
    try {
      return cipher.process(ciphertext);
    } on Exception {
      throw const BackupDecryptionException(
        'Wrong recovery passphrase or corrupted backup.',
      );
    }
  }
}
