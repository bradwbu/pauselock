import 'dart:async';
import 'dart:convert';
import 'dart:isolate';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:convert/convert.dart';
import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// Hashes passwords using Argon2id with a unique salt per password.
///
/// The encoded value contains its algorithm and cost parameters, allowing
/// verification and future cost upgrades without a separate database schema.
class PasswordHasher {
  PasswordHasher({
    int memoryKiB = 19456,
    int iterations = 2,
    int parallelism = 1,
    int hashLength = 32,
  })  : _memoryKiB = memoryKiB,
        _iterations = iterations,
        _parallelism = parallelism,
        _hashLength = hashLength {
    if (memoryKiB < 8 * parallelism || memoryKiB > 65536) {
      throw ArgumentError.value(memoryKiB, 'memoryKiB');
    }
    if (iterations < 1 || iterations > 10) {
      throw ArgumentError.value(iterations, 'iterations');
    }
    if (parallelism < 1 || parallelism > 4) {
      throw ArgumentError.value(parallelism, 'parallelism');
    }
    if (hashLength < 16 || hashLength > 64) {
      throw ArgumentError.value(hashLength, 'hashLength');
    }
  }

  final int _memoryKiB;
  final int _iterations;
  final int _parallelism;
  final int _hashLength;

  static const _version = 'argon2id-v1';

  /// Runs the memory-hard derivation off the request-handling isolate.
  Future<String> hash(String password) async {
    final salt = Uint8List.fromList(
      List.generate(16, (_) => Random.secure().nextInt(256)),
    );
    return Isolate.run(() => _derive(password, salt));
  }

  Future<bool> verify(String password, String encoded) async {
    try {
      final parts = encoded.split(r'$');
      if (parts.length != 4 || parts.first != _version) return false;
      if (parts[2].length > 32 || parts[3].length > 96) return false;
      final parameters = _parseParameters(parts[1]);
      if (parameters == null) return false;
      final salt = base64Url.decode(parts[2]);
      final expected = base64Url.decode(parts[3]);
      if (salt.length < 16 || expected.length != parameters.hashLength) {
        return false;
      }
      final actual = await Isolate.run(() async {
        final derived = await PasswordHasher(
          memoryKiB: parameters.memoryKiB,
          iterations: parameters.iterations,
          parallelism: parameters.parallelism,
          hashLength: parameters.hashLength,
        )._derive(password, salt);
        return base64Url.decode(derived.split(r'$').last);
      });
      return _constantTimeEquals(actual, expected);
    } on FormatException {
      return false;
    } on ArgumentError {
      return false;
    }
  }

  static bool isLegacySha256(String encoded) =>
      RegExp(r'^[a-f0-9]{64}$').hasMatch(encoded);

  static String legacySha256(String password) =>
      sha256.convert(utf8.encode('pauselock_salt_$password')).toString();

  static bool verifyLegacySha256(String password, String encoded) =>
      isLegacySha256(encoded) &&
      _constantTimeEquals(
        sha256.convert(utf8.encode('pauselock_salt_$password')).bytes,
        hex.decode(encoded),
      );

  Future<String> _derive(String password, List<int> salt) async {
    final algorithm = DartArgon2id(
      memory: _memoryKiB,
      iterations: _iterations,
      parallelism: _parallelism,
      hashLength: _hashLength,
      maxIsolates: 1,
    );
    final key = await (await algorithm.deriveKey(
      secretKey: SecretKey(utf8.encode(password)),
      nonce: salt,
    ))
        .extractBytes();
    final parameters = 'm=$_memoryKiB,t=$_iterations,'
        'p=$_parallelism,l=$_hashLength';
    return '$_version\$$parameters'
        '\$${base64Url.encode(salt)}'
        '\$${base64Url.encode(key)}';
  }

  static _Argon2Parameters? _parseParameters(String encoded) {
    final values = <String, int>{};
    for (final entry in encoded.split(',')) {
      final pair = entry.split('=');
      if (pair.length != 2) return null;
      final value = int.tryParse(pair[1]);
      if (value == null) return null;
      values[pair[0]] = value;
    }
    if (values.length != 4) return null;
    try {
      return _Argon2Parameters(
        memoryKiB: values['m']!,
        iterations: values['t']!,
        parallelism: values['p']!,
        hashLength: values['l']!,
      );
    } on ArgumentError {
      return null;
    }
  }

  static bool _constantTimeEquals(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var difference = 0;
    for (var i = 0; i < a.length; i++) {
      difference |= a[i] ^ b[i];
    }
    return difference == 0;
  }
}

class _Argon2Parameters {
  _Argon2Parameters({
    required int memoryKiB,
    required int iterations,
    required int parallelism,
    required int hashLength,
  })  : memoryKiB = memoryKiB,
        iterations = iterations,
        parallelism = parallelism,
        hashLength = hashLength {
    // Validation also caps attacker-controlled work during verification.
    PasswordHasher(
      memoryKiB: memoryKiB,
      iterations: iterations,
      parallelism: parallelism,
      hashLength: hashLength,
    );
  }

  final int memoryKiB;
  final int iterations;
  final int parallelism;
  final int hashLength;
}
