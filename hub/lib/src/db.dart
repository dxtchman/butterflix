import 'dart:convert';
import 'dart:io';

import 'package:butterflix_core/butterflix_core.dart';
import 'package:sqlite3/sqlite3.dart';

/// The Hub's SQLite store. Everything lives in one file under the data
/// directory, which the Hub keeps owner-only (it holds server sign-ins).
class HubDb {
  HubDb._(this._db);

  final Database _db;

  static HubDb open(String dataDir) {
    final dir = Directory(dataDir)..createSync(recursive: true);
    _ownerOnly(dir.path);
    final path = '${dir.path}/hub.db';
    final db = HubDb._(sqlite3.open(path));
    _ownerOnly(path);
    db._migrate();
    return db;
  }

  static HubDb memory() => HubDb._(sqlite3.openInMemory()).._migrate();

  static void _ownerOnly(String path) {
    if (Platform.isLinux || Platform.isMacOS) Process.runSync('chmod', ['go-rwx', path]);
  }

  void close() => _db.close();

  void _migrate() {
    _db.execute('PRAGMA journal_mode = WAL');
    _db.execute('''
      CREATE TABLE IF NOT EXISTS settings (key TEXT PRIMARY KEY, value TEXT NOT NULL);
      CREATE TABLE IF NOT EXISTS sessions (token_hash TEXT PRIMARY KEY, created INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS devices (
        id TEXT PRIMARY KEY, name TEXT NOT NULL, platform TEXT NOT NULL,
        token_hash TEXT NOT NULL UNIQUE, created INTEGER NOT NULL, last_seen INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS pairing (code TEXT PRIMARY KEY, expires INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS people (id TEXT PRIMARY KEY, json TEXT NOT NULL, updated INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS accounts (
        id TEXT PRIMARY KEY, json TEXT NOT NULL, token TEXT NOT NULL, updated INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS sync_cursor (account_id TEXT PRIMARY KEY, cursor INTEGER NOT NULL);
      CREATE TABLE IF NOT EXISTS events (
        id INTEGER PRIMARY KEY AUTOINCREMENT, at INTEGER NOT NULL, kind TEXT NOT NULL, message TEXT NOT NULL);
    ''');
  }

  static int get _now => DateTime.now().millisecondsSinceEpoch;

  // ---------------------------------------------------------------- settings

  String? setting(String key) {
    final rs = _db.select('SELECT value FROM settings WHERE key = ?', [key]);
    return rs.isEmpty ? null : rs.first['value'] as String;
  }

  void setSetting(String key, String value) => _db.execute(
    'INSERT INTO settings(key, value) VALUES(?, ?) ON CONFLICT(key) DO UPDATE SET value = excluded.value',
    [key, value],
  );

  // ---------------------------------------------------------------- sessions

  void addSession(String tokenHash) =>
      _db.execute('INSERT INTO sessions(token_hash, created) VALUES(?, ?)', [tokenHash, _now]);

  bool hasSession(String tokenHash, {Duration maxAge = const Duration(days: 30)}) {
    final rs = _db.select('SELECT created FROM sessions WHERE token_hash = ?', [tokenHash]);
    return rs.isNotEmpty && _now - (rs.first['created'] as int) < maxAge.inMilliseconds;
  }

  void removeSession(String tokenHash) => _db.execute('DELETE FROM sessions WHERE token_hash = ?', [tokenHash]);

  // ----------------------------------------------------------------- devices

  void addDevice({required String id, required String name, required String platform, required String tokenHash}) =>
      _db.execute('INSERT INTO devices(id, name, platform, token_hash, created, last_seen) VALUES(?, ?, ?, ?, ?, ?)', [
        id,
        name,
        platform,
        tokenHash,
        _now,
        _now,
      ]);

  Map<String, Object?>? deviceByToken(String tokenHash) {
    final rs = _db.select('SELECT id, name, platform FROM devices WHERE token_hash = ?', [tokenHash]);
    if (rs.isEmpty) return null;
    _db.execute('UPDATE devices SET last_seen = ? WHERE token_hash = ?', [_now, tokenHash]);
    return {'id': rs.first['id'], 'name': rs.first['name'], 'platform': rs.first['platform']};
  }

  List<Map<String, Object?>> devices() => [
    for (final r in _db.select('SELECT id, name, platform, created, last_seen FROM devices ORDER BY last_seen DESC'))
      {
        'id': r['id'],
        'name': r['name'],
        'platform': r['platform'],
        'created': r['created'],
        'lastSeen': r['last_seen'],
      },
  ];

  void removeDevice(String id) => _db.execute('DELETE FROM devices WHERE id = ?', [id]);

  // ----------------------------------------------------------------- pairing

  void addPairingCode(String code, Duration ttl) {
    _db.execute('DELETE FROM pairing WHERE expires < ?', [_now]);
    _db.execute('INSERT OR REPLACE INTO pairing(code, expires) VALUES(?, ?)', [code, _now + ttl.inMilliseconds]);
  }

  /// Single use: a valid code is deleted as it is redeemed.
  bool redeemPairingCode(String code) {
    final rs = _db.select('SELECT expires FROM pairing WHERE code = ?', [code]);
    if (rs.isEmpty) return false;
    _db.execute('DELETE FROM pairing WHERE code = ?', [code]);
    return (rs.first['expires'] as int) > _now;
  }

  // ------------------------------------------------- people and their accounts

  /// Profiles as the app describes them (id, name, color, accountIds…).
  List<Map<String, dynamic>> people() => [
    for (final r in _db.select('SELECT json FROM people ORDER BY updated')) jsonDecode(r['json'] as String),
  ];

  void upsertPerson(Map<String, dynamic> profile) => _db.execute(
    'INSERT INTO people(id, json, updated) VALUES(?, ?, ?) '
    'ON CONFLICT(id) DO UPDATE SET json = excluded.json, updated = excluded.updated',
    [profile['id'], jsonEncode(profile), _now],
  );

  void removePerson(String id) => _db.execute('DELETE FROM people WHERE id = ?', [id]);

  List<ServerAccount> accounts() => [
    for (final r in _db.select('SELECT json, token FROM accounts'))
      ServerAccount.fromJson(jsonDecode(r['json'] as String) as Map<String, dynamic>, token: r['token'] as String),
  ];

  void upsertAccount(ServerAccount a) => _db.execute(
    'INSERT INTO accounts(id, json, token, updated) VALUES(?, ?, ?, ?) '
    'ON CONFLICT(id) DO UPDATE SET json = excluded.json, token = excluded.token, updated = excluded.updated',
    [a.id, jsonEncode(a.toJson()), a.token, _now],
  );

  void removeAccount(String id) => _db.execute('DELETE FROM accounts WHERE id = ?', [id]);

  // ------------------------------------------------------------- sync cursors

  DateTime? cursor(String accountId) {
    final rs = _db.select('SELECT cursor FROM sync_cursor WHERE account_id = ?', [accountId]);
    return rs.isEmpty ? null : DateTime.fromMillisecondsSinceEpoch(rs.first['cursor'] as int);
  }

  void setCursor(String accountId, DateTime at) => _db.execute(
    'INSERT INTO sync_cursor(account_id, cursor) VALUES(?, ?) '
    'ON CONFLICT(account_id) DO UPDATE SET cursor = excluded.cursor',
    [accountId, at.millisecondsSinceEpoch],
  );

  // ------------------------------------------------------------------ events

  void log(String kind, String message) {
    _db.execute('INSERT INTO events(at, kind, message) VALUES(?, ?, ?)', [_now, kind, message]);
    _db.execute('DELETE FROM events WHERE id NOT IN (SELECT id FROM events ORDER BY id DESC LIMIT 500)');
  }

  List<Map<String, Object?>> events({int limit = 100, String? kind}) => [
    for (final r in _db.select(
      kind == null
          ? 'SELECT at, kind, message FROM events ORDER BY id DESC LIMIT ?'
          : 'SELECT at, kind, message FROM events WHERE kind = ? ORDER BY id DESC LIMIT ?',
      kind == null ? [limit] : [kind, limit],
    ))
      {'at': r['at'], 'kind': r['kind'], 'message': r['message']},
  ];
}
