// Owner: package B. PIN hashing for LocalParentAuth (docs/family-app/04-parent-auth.md §7.2,
// docs/family-app/02-technical.md §4 "PIN storage").

import 'dart:convert';
import 'dart:isolate';
import 'dart:math';

import 'package:cryptography/cryptography.dart';
import 'package:cryptography/dart.dart';

/// The iteration count for new hashes.
///
/// 03 §4.B(a) starts from 120 000 and says to lower it when a mid-range phone takes over 500 ms. Pure-Dart
/// PBKDF2-HMAC-SHA256 from package:cryptography (no cryptography_flutter, 03 §3.4) measured 480 ms for 120 000
/// iterations on one x86 server core in AOT; a mid-range phone core is assumed about 2–2.5× slower (≈1–1.2 s), so
/// 50 000 keeps the check near 400–500 ms there (200 ms on the measuring machine). The count is stored per hash, so
/// raising it later rehashes on the next right PIN.
const int defaultPinIterations = 50000;

/// The stored record `pin.v1` (04 §7.1).
class PinRecord {
  const PinRecord({required this.iterations, required this.salt, required this.hash, required this.setAt});

  static const String alg = 'pbkdf2-sha256';

  final int iterations;
  final List<int> salt;
  final List<int> hash;
  final DateTime setAt;

  Map<String, Object?> toJson() => {
    'alg': alg,
    'iterations': iterations,
    'salt': base64.encode(salt),
    'hash': base64.encode(hash),
    'setAt': setAt.toUtc().millisecondsSinceEpoch,
  };

  /// null when malformed.
  static PinRecord? fromJson(Object? j) {
    if (j is! Map || j['alg'] != alg) return null;
    final it = j['iterations'];
    final salt = j['salt'];
    final hash = j['hash'];
    final setAt = j['setAt'];
    if (it is! int || it < 1 || salt is! String || hash is! String || setAt is! int) return null;
    try {
      return PinRecord(
        iterations: it,
        salt: base64.decode(salt),
        hash: base64.decode(hash),
        setAt: DateTime.fromMillisecondsSinceEpoch(setAt, isUtc: true).toLocal(),
      );
    } on FormatException {
      return null;
    }
  }
}

/// Derives PBKDF2-HMAC-SHA256 keys. The default runs in a background isolate ([Isolate.run]) so the UI never
/// stalls; tests can use [PinHasher.inline].
class PinHasher {
  const PinHasher({this.useIsolate = true});

  /// Same isolate (widget tests, where a real isolate would need runAsync).
  static const PinHasher inline = PinHasher(useIsolate: false);

  final bool useIsolate;

  /// The input of 04 §7.1.
  static String input(String installId, String pin) => 'family-pin:$installId:$pin';

  Future<List<int>> derive(String installId, String pin, List<int> salt, int iterations) {
    final password = input(installId, pin);
    final saltCopy = List<int>.of(salt);
    if (!useIsolate) return _derive(password, saltCopy, iterations);
    return Isolate.run(() => _derive(password, saltCopy, iterations));
  }

  Future<PinRecord> create(String installId, String pin, int iterations, DateTime now) async {
    final rnd = Random.secure();
    final salt = List<int>.generate(16, (_) => rnd.nextInt(256));
    final hash = await derive(installId, pin, salt, iterations);
    return PinRecord(iterations: iterations, salt: salt, hash: hash, setAt: now);
  }

  Future<bool> verify(PinRecord record, String installId, String pin) async {
    final got = await derive(installId, pin, record.salt, record.iterations);
    return constantTimeEquals(got, record.hash);
  }
}

Future<List<int>> _derive(String password, List<int> salt, int iterations) async {
  final key = await DartPbkdf2(
    macAlgorithm: DartHmac.sha256(),
    iterations: iterations,
    bits: 256,
  ).deriveKey(secretKey: SecretKey(utf8.encode(password)), nonce: salt);
  return key.extractBytes();
}

/// Compares without an early exit.
bool constantTimeEquals(List<int> a, List<int> b) {
  if (a.length != b.length) return false;
  var diff = 0;
  for (var i = 0; i < a.length; i++) {
    diff |= a[i] ^ b[i];
  }
  return diff == 0;
}

/// 04 §5.1: four digits, not all the same, not a straight run up or down (0123 … 6789, 9876 … 3210).
bool isWeakPinValue(String pin) {
  if (!RegExp(r'^\d{4}$').hasMatch(pin)) return true;
  final d = pin.codeUnits.map((c) => c - 0x30).toList();
  if (d.every((x) => x == d[0])) return true;
  bool run(int step) => [for (var i = 1; i < 4; i++) d[i] - d[i - 1]].every((x) => x == step);
  return run(1) || run(-1);
}
