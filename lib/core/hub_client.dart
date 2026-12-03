import 'dart:convert';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import 'media_server.dart';
import 'models.dart';
import 'profiles.dart';
import 'state.dart';

/// This device's link to a Butterflix Hub.
class HubLink {
  const HubLink({required this.url, required this.name, required this.token});

  final String url;
  final String name;
  final String token;
}

/// Pairs with a Butterflix Hub and moves profiles and server sign-ins between
/// this device and the Hub, so the household is set up once and the Hub can
/// keep watch state in step across servers.
class HubLinkNotifier extends AsyncNotifier<HubLink?> {
  static const _secret = 'hub';

  @override
  Future<HubLink?> build() async {
    final prefs = ref.watch(prefsProvider);
    final url = prefs.getString('hub.url');
    if (url == null) return null;
    final token = await ref.read(accountStoreProvider).readSecret(_secret);
    if (token.isEmpty) return null;
    return HubLink(url: url, name: prefs.getString('hub.name') ?? 'Butterflix Hub', token: token);
  }

  Api get _api => ref.read(apiProvider);

  Map<String, String> _auth(HubLink link) => {'Authorization': 'Bearer ${link.token}'};

  Future<void> pair(String address, String code) async {
    final url = normalizeServerUrl(address);
    final client = ref.read(clientInfoProvider);
    final json = expectMap(
      await _api.post(
        Uri.parse('$url/api/device/pair'),
        body: {'code': code.trim(), 'name': client.deviceName, 'platform': client.platform},
      ),
      'pairing',
    );
    final token = '${json['token'] ?? ''}';
    if (token.isEmpty) throw ApiException("The Hub didn't accept this device.");
    final name = '${(json['hub'] as Map?)?['name'] ?? 'Butterflix Hub'}';
    await ref.read(accountStoreProvider).writeSecret(_secret, token);
    final prefs = ref.read(prefsProvider);
    await prefs.setString('hub.url', url);
    await prefs.setString('hub.name', name);
    state = AsyncData(HubLink(url: url, name: name, token: token));
  }

  Future<void> disconnect() async {
    await ref.read(accountStoreProvider).writeSecret(_secret, '');
    final prefs = ref.read(prefsProvider);
    await prefs.remove('hub.url');
    await prefs.remove('hub.name');
    state = const AsyncData(null);
  }

  /// Uploads every profile on this device and the sign-ins they use.
  Future<(int, int)> share() async {
    final link = state.value;
    if (link == null) throw ApiException('Not connected to a Hub.');
    final accounts = (ref.read(accountsProvider).value ?? const <ServerAccount>[])
        .where((a) => a.kind != ServerKind.demo && a.token.isNotEmpty)
        .toList();
    final saved = ref.read(profilesProvider);
    final people = saved.isEmpty ? [ref.read(activeProfileProvider)] : saved;
    final json = expectMap(
      await _api
          .fetch(
            'PUT',
            Uri.parse('${link.url}/api/device/household'),
            headers: _auth(link),
            body: {
              'people': [
                for (final p in people)
                  {
                    ...p.toJson(),
                    'accountIds': p.accountIds ?? [for (final a in accounts) a.id],
                  },
              ],
              'accounts': [
                for (final a in accounts) {...a.toJson(), 'token': a.token},
              ],
            },
          )
          .then((r) => r.body),
      'sharing',
    );
    return ((json['people'] as num?)?.toInt() ?? 0, (json['accounts'] as num?)?.toInt() ?? 0);
  }

  /// Adds the Hub's profiles and sign-ins to this device (new phone or TV:
  /// pair, tap once, everyone's here).
  Future<(int, int)> download() async {
    final link = state.value;
    if (link == null) throw ApiException('Not connected to a Hub.');
    final json = expectMap(
      await _api.get(Uri.parse('${link.url}/api/device/household'), headers: _auth(link)),
      'the household',
    );
    var accounts = 0;
    for (final j in (json['accounts'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
      final token = '${j['token'] ?? ''}';
      if (token.isEmpty) continue;
      await ref.read(accountsProvider.notifier).add(ServerAccount.fromJson(j, token: token));
      accounts++;
    }
    final existing = {for (final p in ref.read(profilesProvider)) p.id};
    var people = 0;
    for (final j in (json['people'] as List? ?? const []).whereType<Map<String, dynamic>>()) {
      final p = Profile.fromJson(j);
      if (existing.contains(p.id)) {
        ref.read(profilesProvider.notifier).update(p);
      } else {
        ref.read(profilesProvider.notifier).importProfile(p);
      }
      people++;
    }
    return (people, accounts);
  }
}

final hubLinkProvider = AsyncNotifierProvider<HubLinkNotifier, HubLink?>(HubLinkNotifier.new);

/// For tests and the Hub's own JSON: profile list as the Hub stores it.
String encodePeople(List<Profile> people) => jsonEncode([for (final p in people) p.toJson()]);

/// Opens a WebSocket to the paired Hub (Watch Together, remote control).
Future<WebSocketChannel> connectHubSocket(Ref ref) async {
  final link = await ref.read(hubLinkProvider.future);
  if (link == null) throw ApiException('Connect to your Butterflix Hub first (Settings → Butterflix Hub).');
  return openHubSocket(link);
}

Future<WebSocketChannel> openHubSocket(HubLink link) async {
  final base = Uri.parse(link.url);
  final ws = base.replace(
    scheme: base.scheme == 'https' ? 'wss' : 'ws',
    path: '${base.path}/ws',
    queryParameters: {'token': link.token},
  );
  final channel = WebSocketChannel.connect(ws);
  await channel.ready.timeout(const Duration(seconds: 8));
  return channel;
}
