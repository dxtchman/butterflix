import 'dart:convert';
import 'dart:io';

import 'package:butterflix_core/butterflix_core.dart';
import 'package:shelf/shelf.dart';
import 'package:shelf_router/shelf_router.dart';
import 'package:shelf_static/shelf_static.dart';

import 'auth.dart';
import 'db.dart';
import 'rooms.dart';
import 'sync_engine.dart';

const hubVersion = '0.2.0';

/// HTTP API for the admin panel (cookie session) and for paired Butterflix
/// apps (bearer device token), plus the panel's static files.
class HubServer {
  HubServer({
    required this.db,
    required this.auth,
    required this.sync,
    required this.rooms,
    required this.client,
    this.webDir,
    MediaServer Function(ServerAccount)? connect,
  }) : _connect = connect ?? ((a) => a.kind == ServerKind.plex ? PlexServer(a, client) : EmbyFamilyServer(a, client));

  final HubDb db;
  final HubAuth auth;
  final SyncEngine sync;
  final Rooms rooms;
  final ClientInfo client;
  final String? webDir;
  final MediaServer Function(ServerAccount) _connect;
  final _started = DateTime.now();

  static const _cookie = 'butterflix_hub';

  Handler get handler {
    final api = Router()
      // ---- admin panel
      ..get('/api/admin/state', _state)
      ..post('/api/admin/setup', _setup)
      ..post('/api/admin/login', _login)
      ..post('/api/admin/logout', _logout)
      ..get('/api/admin/status', _admin(_status))
      ..post('/api/admin/pairing', _admin(_pairing))
      ..delete('/api/admin/devices/<id>', (Request r, String id) => _admin((_) => _removeDevice(id))(r))
      ..delete('/api/admin/people/<id>', (Request r, String id) => _admin((_) => _removePerson(id))(r))
      ..post('/api/admin/sync/run', _admin(_runSync))
      ..put('/api/admin/sync', _admin(_configureSync))
      ..get('/api/admin/events', _admin(_events))
      ..post('/api/admin/password', _admin(_changePassword))
      // ---- paired apps
      ..post('/api/device/pair', _pair)
      ..get('/api/device/household', _device(_household))
      ..put('/api/device/household', _device(_saveHousehold))
      ..get('/api/device/ping', _device((r, d) async => _json({'ok': true, 'hub': _hubInfo})))
      // ---- Watch Together / remote control
      ..get('/ws', rooms.handler(_deviceFromToken))
      ..get('/api/health', (Request r) => _json({'ok': true, 'version': hubVersion}));

    final cascade = Cascade().add(api.call);
    final web = webDir;
    final withStatic = web != null && Directory(web).existsSync()
        ? cascade.add(createStaticHandler(web, defaultDocument: 'index.html'))
        : cascade;
    return const Pipeline().addMiddleware(_securityHeaders).addHandler(withStatic.handler);
  }

  Map<String, Object> get _hubInfo => {'name': db.setting('hub.name') ?? 'Butterflix Hub', 'version': hubVersion};

  static Middleware get _securityHeaders =>
      (inner) => (request) async {
        final response = await inner(request);
        return response.change(
          headers: {
            'X-Content-Type-Options': 'nosniff',
            'X-Frame-Options': 'DENY',
            'Referrer-Policy': 'no-referrer',
            if (!request.url.path.startsWith('api') && request.url.path != 'ws')
              'Content-Security-Policy': "default-src 'self'; style-src 'self' 'unsafe-inline'; img-src 'self' data:",
          },
        );
      };

  // ------------------------------------------------------------- helpers

  static Response _json(Object body, {int status = 200}) => Response(
    status,
    body: jsonEncode(body),
    headers: {'content-type': 'application/json', 'cache-control': 'no-store'},
  );

  static Response _error(String message, {int status = 400}) => _json({'error': message}, status: status);

  static Future<Map<String, dynamic>> _body(Request r) async {
    final text = await r.readAsString();
    if (text.isEmpty) return {};
    final decoded = jsonDecode(text);
    return decoded is Map<String, dynamic> ? decoded : {};
  }

  String? _sessionToken(Request r) {
    final header = r.headers['cookie'] ?? '';
    for (final part in header.split(';')) {
      final kv = part.trim().split('=');
      if (kv.length == 2 && kv[0] == _cookie) return kv[1];
    }
    return null;
  }

  Handler _admin(Future<Response> Function(Request) inner) => (request) async {
    if (!auth.validSession(_sessionToken(request))) return _error('Sign in to the admin panel.', status: 401);
    return inner(request);
  };

  Map<String, Object?>? _deviceFromToken(String? token) =>
      token == null || token.isEmpty ? null : db.deviceByToken(HubAuth.hashToken(token));

  Handler _device(Future<Response> Function(Request, Map<String, Object?>) inner) => (request) async {
    final header = request.headers['authorization'] ?? '';
    final device = _deviceFromToken(header.startsWith('Bearer ') ? header.substring(7) : null);
    if (device == null) return _error('This device is not paired with the Hub.', status: 401);
    return inner(request, device);
  };

  // --------------------------------------------------------------- admin

  Future<Response> _state(Request r) async =>
      _json({'needsSetup': auth.needsSetup, 'signedIn': auth.validSession(_sessionToken(r)), 'hub': _hubInfo});

  Future<Response> _setup(Request r) async {
    if (!auth.needsSetup) return _error('Already set up.', status: 409);
    final body = await _body(r);
    try {
      auth.setPassword('${body['password'] ?? ''}');
    } on ArgumentError catch (e) {
      return _error('${e.message}');
    }
    final name = '${body['name'] ?? ''}'.trim();
    if (name.isNotEmpty) db.setSetting('hub.name', name);
    db.log('admin', 'Hub set up');
    return _signedIn();
  }

  Future<Response> _login(Request r) async {
    final body = await _body(r);
    if (!auth.checkPassword('${body['password'] ?? ''}')) {
      await Future<void>.delayed(const Duration(milliseconds: 600)); // slow down guessing
      return _error('Wrong password.', status: 401);
    }
    return _signedIn();
  }

  Response _signedIn() {
    final token = auth.newSession();
    return _json({
      'ok': true,
    }).change(headers: {'set-cookie': '$_cookie=$token; HttpOnly; SameSite=Strict; Path=/; Max-Age=2592000'});
  }

  Future<Response> _logout(Request r) async {
    final token = _sessionToken(r);
    if (token != null) auth.endSession(token);
    return _json({
      'ok': true,
    }).change(headers: {'set-cookie': '$_cookie=; HttpOnly; SameSite=Strict; Path=/; Max-Age=0'});
  }

  Future<Response> _changePassword(Request r) async {
    final body = await _body(r);
    if (!auth.checkPassword('${body['current'] ?? ''}')) return _error('Current password is wrong.', status: 401);
    try {
      auth.setPassword('${body['password'] ?? ''}');
    } on ArgumentError catch (e) {
      return _error('${e.message}');
    }
    db.log('admin', 'Admin password changed');
    return _json({'ok': true});
  }

  Future<Response> _status(Request r) async {
    final accounts = db.accounts();
    final people = db.people();
    // One entry per server, checked with any account that uses it.
    final byServer = <String, ServerAccount>{};
    for (final a in accounts.where((a) => a.kind != ServerKind.demo)) {
      byServer.putIfAbsent('${a.kind.name}:${a.serverId}', () => a);
    }
    final servers = await Future.wait(
      byServer.values.map((a) async {
        final started = DateTime.now();
        try {
          final libs = await _connect(a).libraries().timeout(const Duration(seconds: 8));
          return {
            'name': a.serverName,
            'kind': a.kind.label,
            'url': a.baseUrl,
            'ok': true,
            'libraries': libs.length,
            'ms': DateTime.now().difference(started).inMilliseconds,
          };
        } catch (e) {
          return {'name': a.serverName, 'kind': a.kind.label, 'url': a.baseUrl, 'ok': false, 'error': '$e'};
        }
      }),
    );
    return _json({
      'hub': _hubInfo,
      'uptimeSeconds': DateTime.now().difference(_started).inSeconds,
      'servers': servers,
      'people': [
        for (final p in people)
          {
            'id': p['id'],
            'name': p['name'],
            'color': p['color'] ?? 0,
            'kids': p['kids'] == true,
            'private': p['private'] == true,
            'servers': [
              for (final a in accounts)
                if ((p['accountIds'] as List?)?.contains(a.id) ?? true) {'server': a.serverName, 'user': a.userName},
            ],
          },
      ],
      'devices': db.devices(),
      'sync': {
        'enabled': sync.enabled,
        'intervalMinutes': sync.intervalMinutes,
        'lastRun': sync.lastRun?.millisecondsSinceEpoch,
        'nextRun': sync.nextRun?.millisecondsSinceEpoch,
        'lastChanges': sync.lastChanges,
      },
      'rooms': rooms.summary(),
    });
  }

  Future<Response> _pairing(Request r) async {
    final code = auth.newPairingCode();
    db.log('admin', 'Pairing code created');
    return _json({'code': code, 'expiresInSeconds': 600});
  }

  Future<Response> _removeDevice(String id) async {
    db.removeDevice(id);
    db.log('admin', 'Device removed');
    return _json({'ok': true});
  }

  Future<Response> _removePerson(String id) async {
    db.removePerson(id);
    db.log('admin', 'Person removed from the Hub');
    return _json({'ok': true});
  }

  Future<Response> _runSync(Request r) async => _json({'changes': await sync.run()});

  Future<Response> _configureSync(Request r) async {
    final body = await _body(r);
    sync.configure(enabled: body['enabled'] as bool?, intervalMinutes: (body['intervalMinutes'] as num?)?.toInt());
    return _json({'ok': true});
  }

  Future<Response> _events(Request r) async =>
      _json({'events': db.events(limit: 200, kind: r.url.queryParameters['kind'])});

  // -------------------------------------------------------------- devices

  Future<Response> _pair(Request r) async {
    final body = await _body(r);
    final code = '${body['code'] ?? ''}'.trim();
    if (!db.redeemPairingCode(code)) {
      await Future<void>.delayed(const Duration(milliseconds: 600));
      return _error('That code is wrong or has expired. Make a new one in the admin panel.', status: 401);
    }
    final token = HubAuth.newToken();
    final id = ClientInfo.newId();
    final name = '${body['name'] ?? 'Butterflix'}'.trim();
    db.addDevice(id: id, name: name, platform: '${body['platform'] ?? ''}', tokenHash: HubAuth.hashToken(token));
    db.log('device', 'Paired $name');
    return _json({'deviceId': id, 'token': token, 'hub': _hubInfo});
  }

  /// Profiles and server sign-ins for a newly paired device, so a whole
  /// household is set up by signing in once.
  Future<Response> _household(Request r, Map<String, Object?> device) async => _json({
    'people': db.people(),
    'accounts': [
      for (final a in db.accounts()) {...a.toJson(), 'token': a.token},
    ],
  });

  Future<Response> _saveHousehold(Request r, Map<String, Object?> device) async {
    final body = await _body(r);
    var people = 0, accounts = 0;
    for (final p in (body['people'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
      if (p['id'] == null) continue;
      db.upsertPerson(p);
      people++;
    }
    for (final j in (body['accounts'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
      final token = '${j['token'] ?? ''}';
      if (token.isEmpty) continue;
      db.upsertAccount(ServerAccount.fromJson(j, token: token));
      accounts++;
    }
    db.log('device', '${device['name']} shared $people profile(s) and $accounts sign-in(s)');
    return _json({'ok': true, 'people': people, 'accounts': accounts});
  }
}
