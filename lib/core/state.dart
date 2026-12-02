import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'demo.dart';
import 'for_you.dart';
import 'jellyfin.dart';
import 'media_server.dart';
import 'models.dart';
import 'plex.dart';
import 'profiles.dart';

export 'for_you.dart' show HomeData;

/// Overridden in main() once preferences are loaded.
final prefsProvider = Provider<SharedPreferences>((ref) => throw UnimplementedError('prefsProvider'));

/// "Android", "iOS", "Windows", "macOS", "Linux" or "Web".
String get platformName => kIsWeb
    ? 'Web'
    : switch (defaultTargetPlatform) {
        TargetPlatform.android => 'Android',
        TargetPlatform.iOS => 'iOS',
        TargetPlatform.macOS => 'macOS',
        TargetPlatform.windows => 'Windows',
        TargetPlatform.linux => 'Linux',
        TargetPlatform.fuchsia => 'Fuchsia',
      };

final clientInfoProvider = Provider<ClientInfo>((ref) {
  final prefs = ref.watch(prefsProvider);
  var id = prefs.getString('deviceId');
  if (id == null) {
    id = ClientInfo.newId();
    prefs.setString('deviceId', id);
  }
  return ClientInfo(deviceId: id, platform: platformName);
});

// ------------------------------------------------------------------ theme

class ThemeChoice extends Notifier<String> {
  /// The active profile's own theme wins over the device default.
  @override
  String build() => ref.watch(activeProfileProvider).theme ?? ref.watch(prefsProvider).getString('theme') ?? 'cinema';

  void set(String id) {
    state = id;
    ref.read(prefsProvider).setString('theme', id);
    if (ref.read(profilesProvider).isNotEmpty) {
      final p = ref.read(activeProfileProvider);
      ref.read(profilesProvider.notifier).update(p.copyWith(theme: id));
    }
  }
}

final themeChoiceProvider = NotifierProvider<ThemeChoice, String>(ThemeChoice.new);

/// Whether first-launch theme picking is done.
class Onboarded extends Notifier<bool> {
  @override
  bool build() => ref.watch(prefsProvider).getBool('onboarded') ?? false;

  void set(bool value) {
    state = value;
    ref.read(prefsProvider).setBool('onboarded', value);
  }
}

final onboardedProvider = NotifierProvider<Onboarded, bool>(Onboarded.new);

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
      await _secure.delete(key: 'token.${account.id}').timeout(const Duration(seconds: 8));
    } catch (_) {}
    await _prefs.remove('token.fallback.${account.id}');
  }

  Future<String> _readToken(String id) async {
    try {
      // A keyring that never answers (e.g. an unlock prompt left open)
      // must not leave the app on a spinner.
      final t = await _secure.read(key: 'token.$id').timeout(const Duration(seconds: 8));
      if (t != null) return t;
    } catch (e) {
      debugPrint('Keyring read failed: $e');
    }
    return _prefs.getString('token.fallback.$id') ?? '';
  }

  Future<void> _writeToken(String id, String token) async {
    try {
      await _secure.write(key: 'token.$id', value: token).timeout(const Duration(seconds: 8));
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
    ref.read(profilesProvider.notifier).attachAccount(account.id);
  }

  Future<void> remove(ServerAccount account) async {
    final next = [...?state.value]..removeWhere((a) => a.id == account.id);
    await ref.read(accountStoreProvider).forget(account);
    await ref.read(accountStoreProvider).save(next);
    state = AsyncData(next);
    ref.read(profilesProvider.notifier).detachAccount(account.id);
  }
}

final accountsProvider = AsyncNotifierProvider<Accounts, List<ServerAccount>>(Accounts.new);

final apiProvider = Provider<Api>((ref) => Api());

/// The active profile's servers.
final serversProvider = Provider<Map<String, MediaServer>>((ref) {
  final profile = ref.watch(activeProfileProvider);
  final accounts = (ref.watch(accountsProvider).value ?? const <ServerAccount>[]).where((a) => profile.uses(a.id));
  final client = ref.watch(clientInfoProvider);
  final api = ref.watch(apiProvider);
  return {
    for (final a in accounts)
      a.id: switch (a.kind) {
        ServerKind.jellyfin || ServerKind.emby => EmbyFamilyServer(a, client, api),
        ServerKind.plex => PlexServer(a, client, api),
        ServerKind.demo => DemoServer(a),
      },
  };
});

MediaServer serverOf(WidgetRef ref, String accountId) {
  final server = ref.read(serversProvider)[accountId];
  if (server == null) throw ApiException('That server is no longer signed in.');
  return server;
}

// ------------------------------------------------------------------ home

/// Everything For You needs from one server, fetched in parallel. Any part
/// that fails is left empty so one slow endpoint can't blank the page.
Future<ServerSnapshot> loadSnapshot(MediaServer server) async {
  Future<List<T>> soft<T>(Future<List<T>> f) => f.catchError((Object _) => <T>[]);
  try {
    final libsF = server.libraries();
    final resumeF = server.continueWatching();
    final nextF = soft(server.nextUp());
    final historyF = soft(server.history(limit: 40));
    final poolF = soft(server.unwatched(limit: 200));
    final libs = await libsF;
    final latestF = Future.wait(libs.map((l) async => (l, await soft(server.latest(l)))));

    // Episodes rarely carry genres; borrow them from their series, which
    // also become the "Because you watched" seeds.
    final history = await historyF;
    final seriesIds = <String>[];
    for (final h in history) {
      final id = h.seriesId;
      if (h.type == MediaType.episode && id != null && !seriesIds.contains(id) && seriesIds.length < 4) {
        seriesIds.add(id);
      }
    }
    final found = await Future.wait(
      seriesIds.map((id) => server.item(id).then<MediaItem?>((v) => v).catchError((Object _) => null)),
    );
    final series = {for (final s in found.nonNulls) s.id: s};
    final enriched = [
      for (final h in history)
        if (h.type == MediaType.episode && h.genres.isEmpty && series[h.seriesId] != null)
          MediaItem(
            accountId: h.accountId,
            id: h.id,
            type: h.type,
            title: h.title,
            seriesId: h.seriesId,
            seriesTitle: h.seriesTitle,
            seasonNumber: h.seasonNumber,
            episodeNumber: h.episodeNumber,
            lastPlayed: h.lastPlayed,
            played: true,
            genres: series[h.seriesId]!.genres,
            serverName: h.serverName,
          )
        else
          h,
    ];

    final seedItems = <MediaItem>[];
    for (final h in history) {
      final seed = h.type == MediaType.episode ? series[h.seriesId] : h;
      if (seed != null && !seedItems.any((s) => s.id == seed.id) && seedItems.length < 3) seedItems.add(seed);
    }
    final seeds = await Future.wait(seedItems.map((s) async => (s, await soft(server.similar(s, limit: 20)))));

    return ServerSnapshot(
      serverName: server.account.serverName,
      resume: await resumeF,
      next: await nextF,
      latest: await latestF,
      history: enriched,
      pool: await poolF,
      seeds: seeds,
    );
  } catch (e) {
    return ServerSnapshot(serverName: server.account.serverName, problem: '${server.account.serverName}: $e');
  }
}

final homeProvider = FutureProvider<HomeData>((ref) async {
  final servers = ref.watch(serversProvider).values.toList();
  final filter = ref.watch(contentFilterProvider);
  final feedback = ref.watch(tasteFeedbackProvider);
  final snaps = await Future.wait(servers.map(loadSnapshot));
  return buildForYou(
    [
      for (final s in snaps)
        ServerSnapshot(
          serverName: s.serverName,
          resume: filter.apply(s.resume),
          next: filter.apply(s.next),
          latest: [for (final (lib, items) in s.latest) (lib, filter.apply(items))],
          history: s.history,
          pool: filter.apply(s.pool),
          seeds: [for (final (seed, similar) in s.seeds) (seed, filter.apply(similar))],
          problem: s.problem,
        ),
    ],
    hidden: feedback.hidden,
    lovedGenres: feedback.lovedGenres,
  );
});

/// Library count per server, as a cheap "is it reachable" check for Settings.
final serverStatusProvider = FutureProvider.autoDispose.family<int, String>((ref, accountId) async {
  final server = ref.watch(serversProvider)[accountId];
  if (server == null) throw ApiException('Not signed in');
  return (await server.libraries()).length;
});

/// Genres across all servers, one entry per name (A–Z).
final genresProvider = FutureProvider<List<(String, List<GenreRef>)>>((ref) async {
  final servers = ref.watch(serversProvider).values;
  final lists = await Future.wait(servers.map((s) => s.genres().catchError((Object _) => <GenreRef>[])));
  final byKey = <String, List<GenreRef>>{};
  for (final g in lists.expand((l) => l)) {
    (byKey[g.key] ??= []).add(g);
  }
  return [for (final refs in byKey.values) (refs.first.name, refs)]..sort((a, b) => a.$1.compareTo(b.$1));
});

/// Movies and shows in one genre from every server, merged.
final genreItemsProvider = FutureProvider.autoDispose.family<List<MediaItem>, String>((ref, key) async {
  final genres = await ref.watch(genresProvider.future);
  final refs = genres.where((g) => g.$1.toLowerCase().trim() == key).expand((g) => g.$2).toList();
  final servers = ref.watch(serversProvider);
  final lists = await Future.wait(
    refs.map(
      (g) => servers[g.accountId]?.genreItems(g).catchError((Object _) => <MediaItem>[]) ?? Future.value(<MediaItem>[]),
    ),
  );
  return ref.watch(contentFilterProvider).apply(mergeAcrossServers(lists.expand((l) => l)));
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

/// "More like this", merged across servers: each server's own similar
/// list for its copy of the title.
final similarProvider = FutureProvider.autoDispose.family<List<MediaItem>, MediaItem>((ref, item) async {
  final servers = ref.watch(serversProvider);
  final copies = [item, ...item.alsoOn];
  final lists = await Future.wait(
    copies.map((c) {
      final s = servers[c.accountId];
      return s == null ? Future.value(<MediaItem>[]) : s.similar(c, limit: 20).catchError((Object _) => <MediaItem>[]);
    }),
  );
  final filter = ref.watch(contentFilterProvider);
  return filter.apply(mergeAcrossServers(lists.expand((l) => l)).where((m) => m.matchKey != item.matchKey));
});

final searchProvider = FutureProvider.autoDispose.family<List<MediaItem>, String>((ref, query) async {
  if (query.trim().length < 2) return const [];
  final servers = ref.watch(serversProvider).values;
  final lists = await Future.wait(servers.map((s) => s.search(query.trim()).catchError((Object _) => <MediaItem>[])));
  return ref.watch(contentFilterProvider).apply(mergeAcrossServers(lists.expand((l) => l)));
});

/// The same title on the profile's other servers. Cards from merged views
/// already carry them; otherwise each other server is searched by title
/// (episodes: find the show, then season and episode number).
final copiesProvider = FutureProvider.autoDispose.family<List<MediaItem>, MediaItem>((ref, item) async {
  if (item.alsoOn.isNotEmpty) return item.alsoOn;
  final others = ref.watch(serversProvider).values.where((s) => s.account.id != item.accountId).toList();
  if (others.isEmpty) return const [];
  final found = await Future.wait(others.map((s) => findCopy(s, item).catchError((Object _) => null)));
  return found.nonNulls.toList();
});

Future<MediaItem?> findCopy(MediaServer server, MediaItem item) async {
  if (item.type == MediaType.episode) {
    final show = item.seriesTitle;
    if (show == null) return null;
    final norm = show.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
    final series = (await server.search(show))
        .where((m) => m.type == MediaType.series && m.title.toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '') == norm)
        .firstOrNull;
    if (series == null) return null;
    final seasons = await server.children(series);
    final season = seasons.where((s) => s.seasonNumber == item.seasonNumber).firstOrNull;
    if (season == null) return null;
    final episodes = await server.children(season);
    return episodes.where((e) => e.episodeNumber == item.episodeNumber).firstOrNull;
  }
  final results = await server.search(item.title);
  return results.where((m) => m.matchKey == item.matchKey).firstOrNull;
}

/// Mirrors watching to the other copies of a title, so resume points and
/// "watched" match on every server. Fire-and-forget; failures are logged.
class WatchSync {
  const WatchSync(this.servers);

  final Map<String, MediaServer> servers;

  Future<void> mirror(List<MediaItem> copies, {required Duration position, required bool played}) async {
    await Future.wait(
      copies.map((c) async {
        final s = servers[c.accountId];
        if (s == null) return;
        try {
          if (played) {
            await s.setPlayed(c, true);
          } else {
            await s.setProgress(c, position);
          }
        } catch (e) {
          debugPrint('Sync to ${s.account.serverName} failed: $e');
        }
      }),
    );
  }

  Future<void> markPlayed(List<MediaItem> copies, bool played) => Future.wait(
    copies.map((c) async {
      final s = servers[c.accountId];
      if (s == null) return;
      try {
        await s.setPlayed(c, played);
      } catch (e) {
        debugPrint('Sync to ${s.account.serverName} failed: $e');
      }
    }),
  );
}

/// Every movie (or show) on every server in one merged list, for the
/// library's "All movies" / "All shows".
final unifiedLibraryProvider = FutureProvider.autoDispose.family<List<MediaItem>, LibraryKind>((ref, kind) async {
  final servers = ref.watch(serversProvider).values.toList();
  final filter = ref.watch(contentFilterProvider);
  final perServer = await Future.wait(
    servers.map((s) async {
      try {
        final libs = (await s.libraries()).where((l) => l.kind == kind);
        final out = <MediaItem>[];
        for (final lib in libs) {
          var start = 0;
          while (true) {
            final page = await s.libraryItems(lib, start: start, limit: 500);
            out.addAll(page.items);
            start += page.items.length;
            if (page.items.isEmpty || start >= page.total || start > 20000) break;
          }
        }
        return out;
      } catch (_) {
        return <MediaItem>[];
      }
    }),
  );
  ref.keepAlive();
  return filter.apply(mergeAcrossServers(perServer.expand((l) => l)));
});

/// Call after playback or marking played so rows and progress bars catch up.
void refreshAfterPlayback(WidgetRef ref) {
  ref.invalidate(homeProvider);
  ref.invalidate(copiesProvider);
  ref.invalidate(unifiedLibraryProvider);
  ref.invalidate(itemProvider);
  ref.invalidate(childrenProvider);
}
