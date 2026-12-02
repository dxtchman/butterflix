import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo.dart';
import 'jellyfin.dart';
import 'media_server.dart';
import 'models.dart';
import 'plex.dart';

/// Overridden in main() once preferences are loaded.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('prefsProvider'));

final clientInfoProvider = Provider<ClientInfo>((ref) {
  final prefs = ref.watch(prefsProvider);
  var id = prefs.getString('deviceId');
  if (id == null) {
    id = ClientInfo.newId();
    prefs.setString('deviceId', id);
  }
  return ClientInfo(deviceId: id);
});

// ------------------------------------------------------------------ theme

class ThemeChoice extends Notifier<String> {
  @override
  String build() => ref.watch(prefsProvider).getString('theme') ?? 'cinema';

  void set(String id) {
    state = id;
    ref.read(prefsProvider).setString('theme', id);
  }
}

final themeChoiceProvider = NotifierProvider<ThemeChoice, String>(ThemeChoice.new);

// --------------------------------------------------------------- accounts

/// Account details go to preferences; tokens go to the platform keyring
/// (Keychain, Credential Manager, Secret Service, Android Keystore). If the
/// keyring isn't available (e.g. a Linux session without one) the token
/// falls back to preferences so sign-in still works.
class AccountStore {
  AccountStore(this._prefs, [FlutterSecureStorage? secure])
    : _secure =
          secure ??
          const FlutterSecureStorage(
            // The data-protection keychain needs a signed app with a
            // keychain entitlement; the login keychain works everywhere.
            mOptions: MacOsOptions(usesDataProtectionKeychain: false),
          );

  final SharedPreferences _prefs;
  final FlutterSecureStorage _secure;

  static const _key = 'accounts.v1';

  Future<List<ServerAccount>> load() async {
    final raw = _prefs.getString(_key);
    if (raw == null) return [];
    final out = <ServerAccount>[];
    for (final j in (jsonDecode(raw) as List).whereType<Map<String, dynamic>>()) {
      final account = ServerAccount.fromJson(j);
      out.add(account.withToken(await _readToken(account.id)));
    }
    return out;
  }

  Future<void> save(List<ServerAccount> accounts) async {
    await _prefs.setString(_key, jsonEncode([for (final a in accounts) a.toJson()]));
    for (final a in accounts) {
      if (a.token.isNotEmpty) await _writeToken(a.id, a.token);
    }
  }

  Future<void> forget(ServerAccount account) async {
    try {
      await _secure.delete(key: 'token.${account.id}');
    } catch (_) {}
    await _prefs.remove('token.fallback.${account.id}');
  }

  Future<String> _readToken(String id) async {
    try {
      final t = await _secure.read(key: 'token.$id');
      if (t != null) return t;
    } catch (e) {
      debugPrint('Keyring read failed: $e');
    }
    return _prefs.getString('token.fallback.$id') ?? '';
  }

  Future<void> _writeToken(String id, String token) async {
    try {
      await _secure.write(key: 'token.$id', value: token);
      await _prefs.remove('token.fallback.$id');
    } catch (e) {
      debugPrint('Keyring write failed, keeping token in preferences: $e');
      await _prefs.setString('token.fallback.$id', token);
    }
  }
}

final accountStoreProvider = Provider<AccountStore>((ref) => AccountStore(ref.watch(prefsProvider)));

class Accounts extends AsyncNotifier<List<ServerAccount>> {
  @override
  Future<List<ServerAccount>> build() => ref.watch(accountStoreProvider).load();

  Future<void> add(ServerAccount account) async {
    final current = [...?state.value]..removeWhere((a) => a.id == account.id);
    // Adding a real server retires the demo library.
    if (account.kind != ServerKind.demo) current.removeWhere((a) => a.kind == ServerKind.demo);
    final next = [...current, account];
    await ref.read(accountStoreProvider).save(next);
    state = AsyncData(next);
  }

  Future<void> remove(ServerAccount account) async {
    final next = [...?state.value]..removeWhere((a) => a.id == account.id);
    await ref.read(accountStoreProvider).forget(account);
    await ref.read(accountStoreProvider).save(next);
    state = AsyncData(next);
  }
}

final accountsProvider = AsyncNotifierProvider<Accounts, List<ServerAccount>>(Accounts.new);

final apiProvider = Provider<Api>((ref) => Api());

final serversProvider = Provider<Map<String, MediaServer>>((ref) {
  final accounts = ref.watch(accountsProvider).value ?? const [];
  final client = ref.watch(clientInfoProvider);
  final api = ref.watch(apiProvider);
  return {
    for (final a in accounts)
      a.id: switch (a.kind) {
        ServerKind.jellyfin || ServerKind.emby => EmbyFamilyServer(a, client, api),
        ServerKind.plex => PlexServer(a, client, api),
        ServerKind.demo => DemoServer(),
      },
  };
});

MediaServer serverOf(WidgetRef ref, String accountId) {
  final server = ref.read(serversProvider)[accountId];
  if (server == null) throw ApiException('That server is no longer signed in.');
  return server;
}

// ------------------------------------------------------------------ home

class HomeData {
  const HomeData({required this.featured, required this.rows, required this.problems});

  final List<MediaItem> featured;
  final List<HomeRow> rows;

  /// One line per server that failed to load, shown above the rows.
  final List<String> problems;
}

class _ServerHome {
  _ServerHome(this.server);

  final MediaServer server;
  List<MediaItem> resume = const [];
  List<MediaItem> next = const [];
  List<(MediaLibrary, List<MediaItem>)> latest = const [];
  String? problem;
}

Future<_ServerHome> _loadServer(MediaServer server) async {
  final out = _ServerHome(server);
  try {
    final libraries = server.libraries();
    final resume = server.continueWatching();
    final next = server.nextUp().catchError((Object _) => <MediaItem>[]);
    final libs = await libraries;
    out.latest = await Future.wait(
      libs.map((l) async {
        try {
          return (l, await server.latest(l));
        } catch (_) {
          return (l, <MediaItem>[]);
        }
      }),
    );
    out.resume = await resume;
    out.next = await next;
  } catch (e) {
    out.problem = '${server.account.serverName}: $e';
  }
  return out;
}

final homeProvider = FutureProvider<HomeData>((ref) async {
  final servers = ref.watch(serversProvider).values.toList();
  final results = await Future.wait(servers.map(_loadServer));
  final multi = servers.length > 1;

  final resume = results.expand((r) => r.resume).toList()
    ..sort((a, b) => (b.lastPlayed ?? DateTime(0)).compareTo(a.lastPlayed ?? DateTime(0)));
  final seen = resume.map((i) => i.key).toSet();
  final next = results.expand((r) => r.next).where((i) => seen.add(i.key)).toList();

  final rows = <HomeRow>[
    if (resume.isNotEmpty)
      HomeRow(title: 'Continue watching', items: resume, shape: RowShape.landscape, showProgress: true),
    if (next.isNotEmpty) HomeRow(title: 'Next up', items: next, shape: RowShape.landscape),
    for (final r in results)
      for (final (lib, items) in r.latest)
        if (items.isNotEmpty)
          HomeRow(
            title: 'Recently added in ${lib.title}${multi ? ' · ${lib.serverName}' : ''}',
            items: items,
            shape: lib.kind == LibraryKind.music ? RowShape.square : RowShape.poster,
          ),
  ];

  // Hero picks: newest movies and shows, one library at a time so a single
  // big library doesn't take every slot. Prefer items with backdrops.
  final pools = [
    for (final r in results)
      for (final (lib, items) in r.latest)
        if (lib.kind != LibraryKind.music)
          items.where((i) => i.type == MediaType.movie || i.type == MediaType.series).toList(),
  ];
  final featured = <MediaItem>[];
  for (var i = 0; featured.length < 6 && pools.any((p) => p.length > i); i++) {
    for (final p in pools) {
      if (p.length > i && featured.length < 6) featured.add(p[i]);
    }
  }
  final withArt = featured.where((i) => i.backdropUrl != null).toList();

  return HomeData(
    featured: withArt.length >= 3 ? withArt : featured,
    rows: rows,
    problems: [
      for (final r in results)
        if (r.problem != null) r.problem!,
    ],
  );
});

final librariesProvider = FutureProvider<List<MediaLibrary>>((ref) async {
  final servers = ref.watch(serversProvider).values;
  final lists = await Future.wait(servers.map((s) => s.libraries().catchError((Object _) => <MediaLibrary>[])));
  return lists.expand((l) => l).toList();
});

typedef ItemRef = ({String accountId, String id});

final itemProvider = FutureProvider.autoDispose.family<MediaItem, ItemRef>((ref, r) async {
  final server = ref.watch(serversProvider)[r.accountId];
  if (server == null) throw ApiException('That server is no longer signed in.');
  return server.item(r.id);
});

final childrenProvider = FutureProvider.autoDispose.family<List<MediaItem>, MediaItem>((ref, parent) async {
  final server = ref.watch(serversProvider)[parent.accountId];
  if (server == null) throw ApiException('That server is no longer signed in.');
  return server.children(parent);
});

final searchProvider = FutureProvider.autoDispose.family<List<MediaItem>, String>((ref, query) async {
  if (query.trim().length < 2) return const [];
  final servers = ref.watch(serversProvider).values;
  final lists = await Future.wait(servers.map((s) => s.search(query.trim()).catchError((Object _) => <MediaItem>[])));
  return lists.expand((l) => l).toList();
});

/// Call after playback or marking played so rows and progress bars catch up.
void refreshAfterPlayback(WidgetRef ref) {
  ref.invalidate(homeProvider);
  ref.invalidate(itemProvider);
  ref.invalidate(childrenProvider);
}
