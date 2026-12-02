import 'dart:convert';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';

import 'db.dart';

/// Admin password, browser sessions, device tokens and pairing codes.
///
/// Only hashes are stored: the password with PBKDF2-HMAC-SHA256, tokens
/// with SHA-256 (they are random 256-bit values, so a fast hash is fine).
class HubAuth {
  HubAuth(this._db);

  final HubDb _db;
  static final _random = Random.secure();
  static const _iterations = 120000;

  bool get needsSetup => _db.setting('admin.hash') == null;

  void setPassword(String password) {
    if (password.length < 8) throw ArgumentError('Use at least 8 characters.');
    final salt = _bytes(16);
    _db.setSetting('admin.salt', base64Encode(salt));
    _db.setSetting('admin.hash', base64Encode(_pbkdf2(password, salt)));
  }

  bool checkPassword(String password) {
    final salt = _db.setting('admin.salt'), hash = _db.setting('admin.hash');
    if (salt == null || hash == null) return false;
    return _equal(_pbkdf2(password, base64Decode(salt)), base64Decode(hash));
  }

  /// A new browser session; returns the cookie value.
  String newSession() {
    final token = newToken();
    _db.addSession(hashToken(token));
    return token;
  }

  bool validSession(String? token) => token != null && token.isNotEmpty && _db.hasSession(hashToken(token));

  void endSession(String token) => _db.removeSession(hashToken(token));

  /// Six digits, valid for ten minutes, single use.
  String newPairingCode() {
    final code = (_random.nextInt(900000) + 100000).toString();
    _db.addPairingCode(code, const Duration(minutes: 10));
    return code;
  }

  static String newToken() => base64Url.encode(_bytes(32)).replaceAll('=', '');

  static String hashToken(String token) => sha256.convert(utf8.encode(token)).toString();

  static Uint8List _bytes(int n) => Uint8List.fromList(List.generate(n, (_) => _random.nextInt(256)));

  static List<int> _pbkdf2(String password, List<int> salt) {
    final hmac = Hmac(sha256, utf8.encode(password));
    var u = hmac.convert([...salt, 0, 0, 0, 1]).bytes;
    final out = List<int>.from(u);
    for (var i = 1; i < _iterations; i++) {
      u = hmac.convert(u).bytes;
      for (var j = 0; j < out.length; j++) {
        out[j] ^= u[j];
      }
    }
    return out;
  }

  static bool _equal(List<int> a, List<int> b) {
    if (a.length != b.length) return false;
    var diff = 0;
    for (var i = 0; i < a.length; i++) {
      diff |= a[i] ^ b[i];
    }
    return diff == 0;
  }
}
