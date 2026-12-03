import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:butterflix/core/hub_client.dart';
import 'package:butterflix/core/media_server.dart';
import 'package:butterflix/core/models.dart';
import 'package:butterflix/core/profiles.dart';
import 'package:butterflix/core/state.dart';
import 'package:butterflix_hub/butterflix_hub.dart';
import 'package:shelf/shelf.dart' as shelf;
import 'package:shared_preferences/shared_preferences.dart';

/// The real Hub, in memory, reached through the app's own HTTP client.
http.Client hubClient(shelf.Handler hub) => MockClient((req) async {
  final res = await hub(
    shelf.Request(
      req.method,
      Uri.parse('http://hub${req.url.path}?${req.url.query}'),
      body: req.body,
      headers: req.headers,
    ),
  );
  return http.Response(await res.readAsString(), res.statusCode, headers: res.headers);
});

Future<ProviderContainer> device(shelf.Handler hub, Map<String, Object> prefs) async {
  SharedPreferences.setMockInitialValues(prefs);
  FlutterSecureStorage.setMockInitialValues({});
  final p = await SharedPreferences.getInstance();
  final c = ProviderContainer(
    overrides: [prefsProvider.overrideWithValue(p), apiProvider.overrideWithValue(Api(hubClient(hub)))],
  );
  await c.read(accountsProvider.future);
  return c;
}

void main() {
  test('pair, share from one device, set up a second device from the Hub', () async {
    final db = HubDb.memory();
    const client = ClientInfo(deviceId: 'hub', platform: 'Hub');
    final auth = HubAuth(db);
    final hub = HubServer(db: db, auth: auth, sync: SyncEngine(db, client), rooms: Rooms(db), client: client).handler;

    const jf = ServerAccount(
      kind: ServerKind.jellyfin,
      serverId: 'fe24',
      serverName: 'Andyfin',
      baseUrl: 'https://andyfin.example',
      userId: 'u1',
      userName: 'andy',
      token: 'secret-token',
    );
    // Device 1 already has Andy's sign-in.
    final phone = await device(hub, {
      'accounts.v1': jsonEncode([jf.toJson()]),
      'token.fallback.${jf.id}': jf.token,
    });
    final link = phone.read(hubLinkProvider.notifier);
    await phone.read(hubLinkProvider.future);
    await expectLater(link.pair('http://hub', '000000'), throwsA(isA<ApiException>()));
    await link.pair('http://hub', auth.newPairingCode());
    expect(phone.read(hubLinkProvider).value?.name, 'Butterflix Hub');
    final (people, accounts) = await link.share();
    expect((people, accounts), (1, 1));
    expect(db.accounts().single.token, 'secret-token');
    expect(db.people().single['name'], 'Andy');

    // Device 2: brand new TV, pairs and downloads the household.
    final tv = await device(hub, {});
    await tv.read(hubLinkProvider.future);
    await tv.read(hubLinkProvider.notifier).pair('http://hub', auth.newPairingCode());
    expect(await tv.read(hubLinkProvider.notifier).download(), (1, 1));
    final tvAccounts = tv.read(accountsProvider).value!;
    expect(tvAccounts.single.serverName, 'Andyfin');
    expect(tvAccounts.single.token, 'secret-token');
    expect(tv.read(profilesProvider).single.name, 'Andy');
    expect(tv.read(serversProvider).keys, [jf.id], reason: 'the imported profile sees its server');
  });
}
