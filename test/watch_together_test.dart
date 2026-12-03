import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:butterflix/core/hub_client.dart';
import 'package:butterflix/core/models.dart';
import 'package:butterflix/core/remote.dart';
import 'package:butterflix/core/state.dart';
import 'package:butterflix/core/watch_together.dart';
import 'package:butterflix_core/butterflix_core.dart' show ClientInfo;
import 'package:butterflix_hub/butterflix_hub.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:shelf/shelf_io.dart' as io;

/// A device that is already paired with the Hub at [url].
Future<ProviderContainer> pairedDevice(String url, String token, String id) async {
  SharedPreferences.setMockInitialValues({'hub.url': url, 'hub.name': 'Test Hub', 'deviceId': id});
  FlutterSecureStorage.setMockInitialValues({'token.hub': token});
  final prefs = await SharedPreferences.getInstance();
  final c = ProviderContainer(overrides: [prefsProvider.overrideWithValue(prefs)]);
  await c.read(hubLinkProvider.future);
  return c;
}

void main() {
  test('two devices watch together through a real Hub', () async {
    final db = HubDb.memory();
    const client = ClientInfo(deviceId: 'hub', platform: 'Hub');
    final rooms = Rooms(db);
    final hub = HubServer(db: db, auth: HubAuth(db), sync: SyncEngine(db, client), rooms: rooms, client: client);
    final server = await io.serve(hub.handler, '127.0.0.1', 0);
    final url = 'http://127.0.0.1:${server.port}';
    String token(String name) {
      final t = HubAuth.newToken();
      db.addDevice(id: name, name: name, platform: 'Test', tokenHash: HubAuth.hashToken(t));
      return t;
    }

    final hostDevice = await pairedDevice(url, token('Living room TV'), 'host');
    final host = hostDevice.read(watchTogetherProvider.notifier);
    const film = MediaItem(
      accountId: 'a',
      id: 'x',
      type: MediaType.movie,
      title: 'Glass Garden',
      year: 2023,
      providerIds: {'imdb': 'tt123'},
    );
    final code = await host.start(film);
    expect(code, hasLength(6));
    expect(rooms.summary().single['title'], 'Glass Garden');

    final guestDevice = await pairedDevice(url, token('Phone'), 'guest');
    final guest = guestDevice.read(watchTogetherProvider.notifier);
    final description = await guest.join(code.toLowerCase());
    expect(fromDescription(description).matchKey, film.matchKey, reason: 'the guest can find the same film');

    final received = guest.playback.first.timeout(const Duration(seconds: 5));
    host.sendPlayback(playing: true, position: const Duration(minutes: 12));
    final p = await received;
    expect(p.playing, isTrue);
    expect(p.position, const Duration(minutes: 12));

    guest.chat('this part!');
    guest.react('🔥');
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final chat = hostDevice.read(watchTogetherProvider).chat;
    expect(chat.map((l) => l.text), ['this part!', '🔥']);
    expect(hostDevice.read(watchTogetherProvider).members, hasLength(2));

    guest.leave();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(hostDevice.read(watchTogetherProvider).members, hasLength(1));
    expect(jsonEncode(rooms.summary()), contains(code));

    hostDevice.dispose();
    guestDevice.dispose();
    await server.close(force: true);
  });

  test('a phone controls a TV through the Hub', () async {
    final db = HubDb.memory();
    const client = ClientInfo(deviceId: 'hub', platform: 'Hub');
    final hub = HubServer(db: db, auth: HubAuth(db), sync: SyncEngine(db, client), rooms: Rooms(db), client: client);
    final server = await io.serve(hub.handler, '127.0.0.1', 0);
    final url = 'http://127.0.0.1:${server.port}';
    String token(String name) {
      final t = HubAuth.newToken();
      db.addDevice(id: name, name: name, platform: 'Test', tokenHash: HubAuth.hashToken(t));
      return t;
    }

    // The TV's player registers itself.
    final commands = <Map<String, dynamic>>[];
    final tv = await RemoteTarget.start(
      HubLink(url: url, name: 'Hub', token: token('Living room TV')),
      name: 'Living room TV',
      onCommand: commands.add,
    );
    expect(tv, isNotNull);

    final phone = await pairedDevice(url, token('Phone'), 'phone');
    final remote = phone.read(remoteControlProvider.notifier);
    await remote.connect();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final players = phone.read(remoteControlProvider);
    expect(players.single.name, 'Living room TV');

    remote.send(players.single.id, {'action': 'playpause'});
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(commands.single['action'], 'playpause');

    tv!.report(const RemoteStatus(title: 'Glass Garden', position: Duration(minutes: 3), playing: true));
    await Future<void>.delayed(const Duration(milliseconds: 300));
    final status = phone.read(remoteControlProvider).single.status;
    expect(status?.title, 'Glass Garden');
    expect(status?.playing, isTrue);

    tv.close();
    phone.dispose();
    await server.close(force: true);
  });
}
