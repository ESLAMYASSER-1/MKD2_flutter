import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:pointycastle/export.dart';

/// Constant-time byte comparison.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// PBKDF2-HMAC-SHA256 hash of a personal idle-lock PIN.
///
/// Only the user's own PIN hash ever exists on a device; an employee PC must
/// never hold the Owner's PIN hash.
class PinCredential {
  static const String algorithm = 'pbkdf2_sha256';
  static const int defaultIterations = 120000;
  static const int saltLengthBytes = 16;
  static const int hashLengthBytes = 32;
  static const int minPinLength = 4;
  static const int maxPinLength = 12;

  final int iterations;
  final Uint8List salt;
  final Uint8List hash;

  const PinCredential({
    required this.iterations,
    required this.salt,
    required this.hash,
  });

  static void validatePin(String pin) {
    if (pin.length < minPinLength || pin.length > maxPinLength) {
      throw ArgumentError(
        'PIN must be $minPinLength-$maxPinLength characters.',
      );
    }
    if (!RegExp(r'^[0-9]+$').hasMatch(pin)) {
      throw ArgumentError('PIN must contain digits only.');
    }
  }

  static Uint8List _derive(
    String pin,
    Uint8List salt, {
    required int iterations,
  }) {
    final derivator = PBKDF2KeyDerivator(HMac(SHA256Digest(), 64))
      ..init(Pbkdf2Parameters(salt, iterations, hashLengthBytes));
    return derivator.process(Uint8List.fromList(utf8.encode(pin)));
  }

  factory PinCredential.create(
    String pin, {
    Random? random,
    int iterations = defaultIterations,
  }) {
    validatePin(pin);
    final rng = random ?? Random.secure();
    final salt = Uint8List.fromList(
      List<int>.generate(saltLengthBytes, (_) => rng.nextInt(256)),
    );
    return PinCredential(
      iterations: iterations,
      salt: salt,
      hash: _derive(pin, salt, iterations: iterations),
    );
  }

  bool verify(String pin) {
    if (pin.isEmpty) return false;
    final candidate = _derive(pin, salt, iterations: iterations);
    return constantTimeEquals(candidate, hash);
  }

  String encode() => '$algorithm\$$iterations\$'
      '${base64Encode(salt)}\$${base64Encode(hash)}';

  static PinCredential? tryParse(String? encoded) {
    if (encoded == null || encoded.isEmpty) return null;
    final parts = encoded.split(r'$');
    if (parts.length != 4 || parts[0] != algorithm) return null;
    final iterations = int.tryParse(parts[1]);
    if (iterations == null || iterations < 1000 || iterations > 1000000) {
      return null;
    }
    try {
      final salt = base64Decode(parts[2]);
      final hash = base64Decode(parts[3]);
      if (salt.length != saltLengthBytes || hash.length != hashLengthBytes) {
        return null;
      }
      return PinCredential(
        iterations: iterations,
        salt: salt,
        hash: hash,
      );
    } catch (_) {
      return null;
    }
  }
}
