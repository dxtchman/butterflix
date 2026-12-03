import 'dart:convert';

import 'package:butterflix_core/butterflix_core.dart';
import 'package:butterflix_hub/butterflix_hub.dart';
import 'package:shelf/shelf.dart';
import 'package:test/test.dart';

/// A server with a handful of titles, recording what the Hub changes.
class FakeServer implements MediaServer {
  FakeServer(this.account, this.items);

  @override
  final ServerAccount account;
  final List<MediaItem> items;
  final changes = <String>[];

  @override
  Future<List<MediaItem>> history({int limit = 40}) async => items.where((i) => i.played).toList();

  @override
  Future<List<MediaItem>> continueWatching() async => items.where((i) => i.progress != null).toList();

  @override
  Future<List<MediaItem>> search(String query) async =>
      items.where((i) => i.title.toLowerCase().contains(query.toLowerCase())).toList();

  @override
  Future<List<MediaLibrary>> libraries() async => [
    MediaLibrary(accountId: account.id, id: 'm', title: 'Movies', kind: LibraryKind.movies),
  ];

  @override
  Future<void> setPlayed(MediaItem item, bool played) async => changes.add('${item.id}:played=$played');

  @override
  Future<void> setProgress(MediaItem item, Duration position) async => changes.add('${item.id}@${position.inMinutes}m');

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

ServerAccount account(String server, ServerKind kind) => ServerAccount(
  kind: kind,
  serverId: server,
  serverName: server,
  baseUrl: 'http://$server',
  userId: 'u',
  userName: 'andy',
  token: 'tok-$server',
);

MediaItem movie(ServerAccount a, String id, {bool played = false, Duration resume = Duration.zero, DateTime? at}) =>
    MediaItem(
      accountId: a.id,
      id: id,
      type: MediaType.movie,
      title: 'Glass Garden',
      year: 2023,
      runtime: const Duration(minutes: 120),
      played: played,
      resumePosition: resume,
      lastPlayed: at,
      providerIds: const {'imdb': 'tt1'},
    );

void main() {
  late HubDb db;
  late Map<String, FakeServer> servers;
  final jf = account('andyfin', ServerKind.jellyfin);
  final plex = account('plexbox', ServerKind.plex);

  setUp(() {
    db = HubDb.memory();
    servers = {};
  });

  HubServer hub() {
    const client = ClientInfo(deviceId: 'hub', platform: 'Hub');
    MediaServer connect(ServerAccount a) => servers[a.id]!;
    return HubServer(
      db: db,
      auth: HubAuth(db),
      sync: SyncEngine(db, client, connect: connect),
      rooms: Rooms(db),
      client: client,
      connect: connect,
    );
  }

  Future<Response> call(Handler h, String method, String path, {Object? body, Map<String, String>? headers}) async =>
      await h(
        Request(
          method,
          Uri.parse('http://hub$path'),
          body: body == null ? null : jsonEncode(body),
          headers: {if (body != null) 'content-type': 'application/json', ...?headers},
        ),
      );

  test('first run: set a password, then the admin API needs the session cookie', () async {
    final h = hub().handler;
    final state = jsonDecode(await (await call(h, 'GET', '/api/admin/state')).readAsString());
    expect(state['needsSetup'], isTrue);
    expect((await call(h, 'POST', '/api/admin/setup', body: {'password': 'short'})).statusCode, 400);
    final ok = await call(h, 'POST', '/api/admin/setup', body: {'password': 'correct horse', 'name': 'Andy Hub'});
    expect(ok.statusCode, 200);
    final cookie = ok.headers['set-cookie']!.split(';').first;
    expect(cookie, startsWith('butterflix_hub='));
    expect((await call(h, 'GET', '/api/admin/status')).statusCode, 401);
    expect((await call(h, 'GET', '/api/admin/status', headers: {'cookie': cookie})).statusCode, 200);
    expect((await call(h, 'POST', '/api/admin/login', body: {'password': 'nope'})).statusCode, 401);
    expect((await call(h, 'POST', '/api/admin/setup', body: {'password': 'again again'})).statusCode, 409);
  });

  test('pairing: a code works once, then the device shares and downloads the household', () async {
    final h = hub().handler;
    final auth = HubAuth(db);
    final code = auth.newPairingCode();
    final paired = await call(
      h,
      'POST',
      '/api/device/pair',
      body: {'code': code, 'name': 'Phone', 'platform': 'Android'},
    );
    expect(paired.statusCode, 200);
    final token = jsonDecode(await paired.readAsString())['token'] as String;
    expect((await call(h, 'POST', '/api/device/pair', body: {'code': code})).statusCode, 401, reason: 'single use');

    final bearer = {'authorization': 'Bearer $token'};
    expect((await call(h, 'GET', '/api/device/household')).statusCode, 401);
    final put = await call(
      h,
      'PUT',
      '/api/device/household',
      headers: bearer,
      body: {
        'people': [
          {
            'id': 'p1',
            'name': 'Andy',
            'accountIds': [jf.id, plex.id],
          },
        ],
        'accounts': [
          {...jf.toJson(), 'token': jf.token},
          {...plex.toJson(), 'token': plex.token},
        ],
      },
    );
    expect(put.statusCode, 200);
    final household = jsonDecode(await (await call(h, 'GET', '/api/device/household', headers: bearer)).readAsString());
    expect((household['people'] as List).single['name'], 'Andy');
    expect((household['accounts'] as List).map((a) => a['token']), containsAll(['tok-andyfin', 'tok-plexbox']));
  });

  test('watch sync copies "watched" and newer resume points to the other server', () async {
    final now = DateTime.now();
    servers[jf.id] = FakeServer(jf, [movie(jf, 'j1', played: true, at: now.subtract(const Duration(hours: 1)))]);
    servers[plex.id] = FakeServer(plex, [movie(plex, 'p1')]);
    db
      ..upsertAccount(jf)
      ..upsertAccount(plex)
      ..upsertPerson({
        'id': 'p1',
        'name': 'Andy',
        'accountIds': [jf.id, plex.id],
      });
    final engine = SyncEngine(db, const ClientInfo(deviceId: 'hub'), connect: (a) => servers[a.id]!);
    expect(await engine.run(), 1);
    expect(servers[plex.id]!.changes, ['p1:played=true']);
    expect(db.events(kind: 'sync').first['message'], contains('Sync: updated 1'));

    // Nothing new since the cursor: a second run changes nothing.
    servers[plex.id]!.changes.clear();
    expect(await engine.run(), 0);
    expect(servers[plex.id]!.changes, isEmpty);
  });

  test('resume points sync one way only when they really differ', () async {
    final now = DateTime.now();
    servers[jf.id] = FakeServer(jf, [
      movie(jf, 'j1', resume: const Duration(minutes: 50), at: now.subtract(const Duration(minutes: 10))),
    ]);
    servers[plex.id] = FakeServer(plex, [
      movie(plex, 'p1', resume: const Duration(minutes: 5), at: now.subtract(const Duration(days: 2))),
    ]);
    db
      ..upsertAccount(jf)
      ..upsertAccount(plex)
      ..upsertPerson({
        'id': 'p1',
        'name': 'Andy',
        'accountIds': [jf.id, plex.id],
      });
    final engine = SyncEngine(db, const ClientInfo(deviceId: 'hub'), connect: (a) => servers[a.id]!);
    await engine.run();
    expect(servers[plex.id]!.changes, ['p1@50m']);
    expect(servers[jf.id]!.changes, isEmpty, reason: "Plex's older position doesn't go back");
  });
}
