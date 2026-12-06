import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

/// Pure-Dart salted SHA-256 hashing and constant-time verification for local
/// account lock PINs/patterns.
///
/// Format: `sha256$v1$<32-hex-salt>$<64-hex-digest>`
class LocalPinHasher {
  LocalPinHasher._();

  static const String _prefix = 'v1\$';
  static const int _saltByteLength = 16;
  static const int _iterations = 10000;
  static final RegExp _hashPattern = RegExp(r'^v1\$[0-9a-f]{32}\$[0-9a-f]{64}$');

  /// Whether [stored] is already in the salted SHA-256 format.
  static bool isHashed(String stored) => _hashPattern.hasMatch(stored);

  /// Whether [stored] is a non-empty legacy plaintext PIN that should be upgraded.
  static bool needsMigration(String stored) => stored.isNotEmpty && !isHashed(stored);

  /// Hashes [pin] with a cryptographically random 16-byte salt (or [salt] for
  /// deterministic testing). Returns `''` if [pin] is empty.
  static String hash(String pin, {Uint8List? salt}) {
    if (pin.isEmpty) return '';
    final effectiveSalt = salt ?? _generateSalt();
    if (effectiveSalt.length != _saltByteLength) {
      throw ArgumentError('Salt must be $_saltByteLength bytes.');
    }
    final digest = _stretch(utf8.encode(pin), effectiveSalt);
    return '$_prefix${_bytesToHex(effectiveSalt)}\$${_bytesToHex(digest)}';
  }

  /// Ensures a non-empty [pin] is stored in hashed form without double-hashing.
  static String ensureHashed(String pin) {
    if (pin.isEmpty || isHashed(pin)) return pin;
    return hash(pin);
  }

  /// Verifies [candidate] against [stored] using constant-time comparison.
  /// Supports both hashed values and legacy plaintext PINs so existing users
  /// are not locked out prior to migration.
  static bool verify(String candidate, String stored) {
    if (candidate.isEmpty || stored.isEmpty) return false;

    if (isHashed(stored)) {
      final parts = stored.split('\$');
      if (parts.length != 3) return false;
      final salt = _hexToBytes(parts[1]);
      final expectedDigest = _hexToBytes(parts[2]);
      if (salt == null || expectedDigest == null || salt.length != _saltByteLength || expectedDigest.length != 32) {
        return false;
      }
      final candidateDigest = _stretch(utf8.encode(candidate), salt);
      return constantTimeEquals(candidateDigest, expectedDigest);
    }

    // Legacy plaintext fallback using constant-time byte comparison.
    return constantTimeEquals(
      Uint8List.fromList(utf8.encode(candidate)),
      Uint8List.fromList(utf8.encode(stored)),
    );
  }

  /// Constant-time comparison for two byte buffers.
  static bool constantTimeEquals(List<int> a, List<int> b) {
    final maxLen = a.length > b.length ? a.length : b.length;
    var diff = a.length ^ b.length;
    for (var i = 0; i < maxLen; i++) {
      final byteA = i < a.length ? a[i] : 0;
      final byteB = i < b.length ? b[i] : 0;
      diff |= byteA ^ byteB;
    }
    return diff == 0;
  }

  static Uint8List _generateSalt() {
    final random = Random.secure();
    final salt = Uint8List(_saltByteLength);
    for (var i = 0; i < _saltByteLength; i++) {
      salt[i] = random.nextInt(256);
    }
    return salt;
  }

  static Uint8List _stretch(List<int> secretBytes, Uint8List salt) {
    final initial = Uint8List(salt.length + secretBytes.length)
      ..setAll(0, salt)
      ..setAll(salt.length, secretBytes);
    var digest = sha256Bytes(initial);
    final roundBuffer = Uint8List(digest.length + salt.length + secretBytes.length);
    roundBuffer.setAll(digest.length, salt);
    roundBuffer.setAll(digest.length + salt.length, secretBytes);
    for (var i = 1; i < _iterations; i++) {
      roundBuffer.setAll(0, digest);
      digest = sha256Bytes(roundBuffer);
    }
    return digest;
  }

  /// Pure-Dart FIPS 180-4 SHA-256 digest of [input].
  static Uint8List sha256Bytes(List<int> input) {
    final length = input.length;
    final bitLength = length * 8;
    // Pad with 0x80, zeros, and 64-bit big-endian bit length to 64-byte multiple.
    final paddedLength = ((length + 9 + 63) ~/ 64) * 64;
    final padded = Uint8List(paddedLength);
    padded.setAll(0, input);
    padded[length] = 0x80;

    final byteData = ByteData.sublistView(padded);
    // Write 64-bit big-endian bit length safely across web & native.
    final highBits = (bitLength / 0x100000000).floor();
    final lowBits = bitLength & 0xFFFFFFFF;
    byteData.setUint32(paddedLength - 8, highBits, Endian.big);
    byteData.setUint32(paddedLength - 4, lowBits, Endian.big);

    var h0 = 0x6a09e667;
    var h1 = 0xbb67ae85;
    var h2 = 0x3c6ef372;
    var h3 = 0xa54ff53a;
    var h4 = 0x510e527f;
    var h5 = 0x9b05688c;
    var h6 = 0x1f83d9ab;
    var h7 = 0x5be0cd19;

    final w = Uint32List(64);

    for (var offset = 0; offset < paddedLength; offset += 64) {
      for (var i = 0; i < 16; i++) {
        w[i] = byteData.getUint32(offset + i * 4, Endian.big);
      }
      for (var i = 16; i < 64; i++) {
        final s0 = _rotr32(w[i - 15], 7) ^ _rotr32(w[i - 15], 18) ^ (w[i - 15] >>> 3);
        final s1 = _rotr32(w[i - 2], 17) ^ _rotr32(w[i - 2], 19) ^ (w[i - 2] >>> 10);
        w[i] = (w[i - 16] + s0 + w[i - 7] + s1) & 0xFFFFFFFF;
      }

      var a = h0;
      var b = h1;
      var c = h2;
      var d = h3;
      var e = h4;
      var f = h5;
      var g = h6;
      var h = h7;

      for (var i = 0; i < 64; i++) {
        final s1 = _rotr32(e, 6) ^ _rotr32(e, 11) ^ _rotr32(e, 25);
        final ch = (e & f) ^ ((~e & 0xFFFFFFFF) & g);
        final temp1 = (h + s1 + ch + _k[i] + w[i]) & 0xFFFFFFFF;
        final s0 = _rotr32(a, 2) ^ _rotr32(a, 13) ^ _rotr32(a, 22);
        final maj = (a & b) ^ (a & c) ^ (b & c);
        final temp2 = (s0 + maj) & 0xFFFFFFFF;

        h = g;
        g = f;
        f = e;
        e = (d + temp1) & 0xFFFFFFFF;
        d = c;
        c = b;
        b = a;
        a = (temp1 + temp2) & 0xFFFFFFFF;
      }

      h0 = (h0 + a) & 0xFFFFFFFF;
      h1 = (h1 + b) & 0xFFFFFFFF;
      h2 = (h2 + c) & 0xFFFFFFFF;
      h3 = (h3 + d) & 0xFFFFFFFF;
      h4 = (h4 + e) & 0xFFFFFFFF;
      h5 = (h5 + f) & 0xFFFFFFFF;
      h6 = (h6 + g) & 0xFFFFFFFF;
      h7 = (h7 + h) & 0xFFFFFFFF;
    }

    final result = Uint8List(32);
    final out = ByteData.sublistView(result);
    out.setUint32(0, h0, Endian.big);
    out.setUint32(4, h1, Endian.big);
    out.setUint32(8, h2, Endian.big);
    out.setUint32(12, h3, Endian.big);
    out.setUint32(16, h4, Endian.big);
    out.setUint32(20, h5, Endian.big);
    out.setUint32(24, h6, Endian.big);
    out.setUint32(28, h7, Endian.big);
    return result;
  }

  /// Hex-encoded SHA-256 digest of [input].
  static String sha256Hex(List<int> input) => _bytesToHex(sha256Bytes(input));

  static int _rotr32(int value, int bits) => ((value >>> bits) | ((value << (32 - bits)) & 0xFFFFFFFF)) & 0xFFFFFFFF;

  static String _bytesToHex(Uint8List bytes) {
    final buffer = StringBuffer();
    for (final byte in bytes) {
      buffer.write(byte.toRadixString(16).padLeft(2, '0'));
    }
    return buffer.toString();
  }

  static Uint8List? _hexToBytes(String hex) {
    if (hex.length.isOdd) return null;
    final out = Uint8List(hex.length ~/ 2);
    for (var i = 0; i < out.length; i++) {
      final parsed = int.tryParse(hex.substring(i * 2, i * 2 + 2), radix: 16);
      if (parsed == null) return null;
      out[i] = parsed;
    }
    return out;
  }

  static const List<int> _k = <int>[
    0x428a2f98, 0x71374491, 0xb5c0fbcf, 0xe9b5dba5, 0x3956c25b, 0x59f111f1, 0x923f82a4, 0xab1c5ed5,
    0xd807aa98, 0x12835b01, 0x243185be, 0x550c7dc3, 0x72be5d74, 0x80deb1fe, 0x9bdc06a7, 0xc19bf174,
    0xe49b69c1, 0xefbe4786, 0x0fc19dc6, 0x240ca1cc, 0x2de92c6f, 0x4a7484aa, 0x5cb0a9dc, 0x76f988da,
    0x983e5152, 0xa831c66d, 0xb00327c8, 0xbf597fc7, 0xc6e00bf3, 0xd5a79147, 0x06ca6351, 0x14292967,
    0x27b70a85, 0x2e1b2138, 0x4d2c6dfc, 0x53380d13, 0x650a7354, 0x766a0abb, 0x81c2c92e, 0x92722c85,
    0xa2bfe8a1, 0xa81a664b, 0xc24b8b70, 0xc76c51a3, 0xd192e819, 0xd6990624, 0xf40e3585, 0x106aa070,
    0x19a4c116, 0x1e376c08, 0x2748774c, 0x34b0bcb5, 0x391c0cb3, 0x4ed8aa4a, 0x5b9cca4f, 0x682e6ff3,
    0x748f82ee, 0x78a5636f, 0x84c87814, 0x8cc70208, 0x90befffa, 0xa4506ceb, 0xbef9a3f7, 0xc67178f2,
  ];
}
