import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';

import 'media_server.dart';
import 'models.dart';
import 'profiles.dart';
import 'state.dart';

enum DownloadState { queued, downloading, done, failed, waitingForWifi }

/// One downloaded (or downloading) title: enough to list and play it with
/// no network, including its skip markers.
class DownloadRecord {
  const DownloadRecord({
    required this.item,
    required this.state,
    this.path,
    this.posterPath,
    this.bytes = 0,
    this.total = 0,
    this.error,
    this.segments = const [],
    this.versionLabel,
    this.travel = false,
  });

  final MediaItem item;
  final DownloadState state;
  final String? path;
  final String? posterPath;
  final int bytes;
  final int total;
  final String? error;
  final List<MediaSegment> segments;
  final String? versionLabel;

  /// Added automatically by travel mode (and removed by it once watched).
  final bool travel;

  String get key => item.key;
  double? get progress => total > 0 ? (bytes / total).clamp(0.0, 1.0) : null;

  DownloadRecord copyWith({
    DownloadState? state,
    String? path,
    String? posterPath,
    int? bytes,
    int? total,
    String? error,
    List<MediaSegment>? segments,
    String? versionLabel,
    MediaItem? item,
  }) => DownloadRecord(
    item: item ?? this.item,
    state: state ?? this.state,
    path: path ?? this.path,
    posterPath: posterPath ?? this.posterPath,
    bytes: bytes ?? this.bytes,
    total: total ?? this.total,
    error: error,
    segments: segments ?? this.segments,
    versionLabel: versionLabel ?? this.versionLabel,
    travel: travel,
  );

  Map<String, Object?> toJson() => {
    'item': itemToJson(item),
    'state': state == DownloadState.downloading ? DownloadState.queued.name : state.name,
    'path': path,
    'posterPath': posterPath,
    'bytes': bytes,
    'total': total,
    'error': error,
    'segments': [
      for (final s in segments) {'kind': s.kind.name, 'start': s.start.inMilliseconds, 'end': s.end.inMilliseconds},
    ],
    'versionLabel': versionLabel,
    'travel': travel,
  };

  factory DownloadRecord.fromJson(Map<String, dynamic> j) => DownloadRecord(
    item: itemFromJson((j['item'] as Map).cast<String, dynamic>()),
    state: DownloadState.values.where((s) => s.name == j['state']).firstOrNull ?? DownloadState.queued,
    path: j['path'] as String?,
    posterPath: j['posterPath'] as String?,
    bytes: (j['bytes'] as num?)?.toInt() ?? 0,
    total: (j['total'] as num?)?.toInt() ?? 0,
    error: j['error'] as String?,
    segments: [
      for (final s in (j['segments'] as List? ?? const []).whereType<Map>())
        MediaSegment(
          SegmentKind.values.firstWhere((k) => k.name == s['kind'], orElse: () => SegmentKind.intro),
          Duration(milliseconds: (s['start'] as num).toInt()),
          Duration(milliseconds: (s['end'] as num).toInt()),
        ),
    ],
    versionLabel: j['versionLabel'] as String?,
    travel: j['travel'] == true,
  );
}

/// The parts of a MediaItem worth keeping offline.
Map<String, Object?> itemToJson(MediaItem m) => {
  'accountId': m.accountId,
  'id': m.id,
  'type': m.type.name,
  'title': m.title,
  'overview': m.overview,
  'year': m.year,
  'runtimeMs': m.runtime?.inMilliseconds,
  'officialRating': m.officialRating,
  'communityRating': m.communityRating,
  'resumeMs': m.resumePosition.inMilliseconds,
  'played': m.played,
  'seriesId': m.seriesId,
  'seriesTitle': m.seriesTitle,
  'seasonId': m.seasonId,
  'seasonNumber': m.seasonNumber,
  'episodeNumber': m.episodeNumber,
  'genres': m.genres,
  'serverName': m.serverName,
  'providerIds': m.providerIds,
  'posterUrl': m.posterUrl,
};

MediaItem itemFromJson(Map<String, dynamic> j) => MediaItem(
  accountId: '${j['accountId']}',
  id: '${j['id']}',
  type: MediaType.values.where((t) => t.name == j['type']).firstOrNull ?? MediaType.movie,
  title: '${j['title'] ?? ''}',
  overview: j['overview'] as String?,
  year: (j['year'] as num?)?.toInt(),
  runtime: j['runtimeMs'] == null ? null : Duration(milliseconds: (j['runtimeMs'] as num).toInt()),
  officialRating: j['officialRating'] as String?,
  communityRating: (j['communityRating'] as num?)?.toDouble(),
  resumePosition: Duration(milliseconds: (j['resumeMs'] as num?)?.toInt() ?? 0),
  played: j['played'] == true,
  seriesId: j['seriesId'] as String?,
  seriesTitle: j['seriesTitle'] as String?,
  seasonId: j['seasonId'] as String?,
  seasonNumber: (j['seasonNumber'] as num?)?.toInt(),
  episodeNumber: (j['episodeNumber'] as num?)?.toInt(),
  genres: [...(j['genres'] as List? ?? const []).map((g) => '$g')],
  serverName: '${j['serverName'] ?? ''}',
  providerIds: {...(j['providerIds'] as Map? ?? const {}).map((k, v) => MapEntry('$k', '$v'))},
  posterUrl: j['posterUrl'] as String?,
);

/// Download settings for this device.
class DownloadPrefs {
  const DownloadPrefs({this.wifiOnly = true, this.smaller = false, this.travel = false, this.travelEpisodes = 3});

  final bool wifiOnly;

  /// Prefer the lightest version of a title (saves space and data).
  final bool smaller;

  /// Keep the next episodes of shows in progress downloaded.
  final bool travel;
  final int travelEpisodes;

  DownloadPrefs copyWith({bool? wifiOnly, bool? smaller, bool? travel, int? travelEpisodes}) => DownloadPrefs(
    wifiOnly: wifiOnly ?? this.wifiOnly,
    smaller: smaller ?? this.smaller,
    travel: travel ?? this.travel,
    travelEpisodes: travelEpisodes ?? this.travelEpisodes,
  );
}

class DownloadPrefsNotifier extends Notifier<DownloadPrefs> {
  @override
  DownloadPrefs build() {
    final p = ref.watch(prefsProvider);
    return DownloadPrefs(
      wifiOnly: p.getBool('downloads.wifiOnly') ?? true,
      smaller: p.getBool('downloads.smaller') ?? false,
      travel: p.getBool('downloads.travel') ?? false,
      travelEpisodes: p.getInt('downloads.travelEpisodes') ?? 3,
    );
  }

  void update(DownloadPrefs Function(DownloadPrefs) change) {
    state = change(state);
    final p = ref.read(prefsProvider);
    p.setBool('downloads.wifiOnly', state.wifiOnly);
    p.setBool('downloads.smaller', state.smaller);
    p.setBool('downloads.travel', state.travel);
    p.setInt('downloads.travelEpisodes', state.travelEpisodes);
  }
}

final downloadPrefsProvider = NotifierProvider<DownloadPrefsNotifier, DownloadPrefs>(DownloadPrefsNotifier.new);

/// Downloads, one at a time, resumable (HTTP Range), with offline progress
/// queued and sent back to the server later. Not available on the web.
class Downloads extends Notifier<List<DownloadRecord>> {
  Directory? _dir;
  bool _working = false;
  bool _disposed = false;
  http.Client? _client;

  /// Tests point this at a temp folder.
  @visibleForTesting
  static Directory? overrideDirectory;

  @visibleForTesting
  static http.Client Function()? overrideClient;

  @override
  List<DownloadRecord> build() {
    ref.onDispose(() => _disposed = true);
    if (kIsWeb) return const [];
    Future.microtask(_load);
    return const [];
  }

  Future<Directory> _folder() async {
    if (_dir != null) return _dir!;
    final base = overrideDirectory ?? Directory('${(await getApplicationSupportDirectory()).path}/downloads');
    _dir = await base.create(recursive: true);
    return _dir!;
  }

  File _index(Directory d) => File('${d.path}/downloads.json');

  Future<void> _load() async {
    try {
      final f = _index(await _folder());
      if (await f.exists()) {
        final list = (jsonDecode(await f.readAsString()) as List).cast<Map<String, dynamic>>();
        state = [for (final j in list) DownloadRecord.fromJson(j)];
      }
    } catch (e) {
      debugPrint('Downloads index unreadable: $e');
    }
    unawaited(_pump());
  }

  Future<void> _saving = Future.value();

  /// Completes when every save asked for so far is on disk.
  @visibleForTesting
  Future<void> get saved => _saving;

  /// Saves one at a time, writing a temp file and renaming it over the index,
  /// so a reader (or a crash mid-write) never sees a half-written index.
  Future<void> _save() {
    if (kIsWeb) return Future.value();
    return _saving = _saving.then((_) async {
      try {
        final d = await _folder();
        final tmp = File('${d.path}/downloads.json.tmp');
        await tmp.writeAsString(jsonEncode([for (final r in state) r.toJson()]), flush: true);
        await tmp.rename(_index(d).path);
      } catch (e) {
        debugPrint('Saving the downloads index failed: $e');
      }
    });
  }

  void _put(DownloadRecord r, {bool save = true}) {
    if (_disposed) return;
    state = [for (final x in state) x.key == r.key ? r : x];
    if (save) unawaited(_save());
  }

  DownloadRecord? recordFor(MediaItem item) => state.where((r) => r.key == item.key).firstOrNull;

  /// The local file for [item], if it's fully downloaded.
  String? localFile(MediaItem item) {
    final r = recordFor(item);
    return r?.state == DownloadState.done && r?.path != null && File(r!.path!).existsSync() ? r.path : null;
  }

  Future<void> add(MediaItem item, {bool travel = false}) async {
    if (kIsWeb || !item.isPlayable || recordFor(item) != null) return;
    state = [...state, DownloadRecord(item: item, state: DownloadState.queued, travel: travel)];
    await _save();
    unawaited(_pump());
  }

  Future<void> remove(MediaItem item) async {
    final r = recordFor(item);
    if (r == null) return;
    for (final p in [r.path, r.posterPath]) {
      if (p != null) {
        try {
          await File(p).delete();
        } catch (_) {}
      }
      if (p != null) {
        try {
          await File('$p.part').delete();
        } catch (_) {}
      }
    }
    state = state.where((x) => x.key != r.key).toList();
    await _save();
  }

  /// Retry failed / waiting downloads.
  void resume() => unawaited(_pump());

  Future<bool> _wifiOk() async {
    if (!ref.read(downloadPrefsProvider).wifiOnly) return true;
    try {
      final net = await Connectivity().checkConnectivity();
      return net.contains(ConnectivityResult.wifi) ||
          net.contains(ConnectivityResult.ethernet) ||
          !net.contains(ConnectivityResult.mobile);
    } catch (_) {
      return true;
    }
  }

  Future<void> _pump() async {
    if (_working) return;
    _working = true;
    try {
      while (!_disposed) {
        final next = state
            .where((r) => r.state == DownloadState.queued || r.state == DownloadState.waitingForWifi)
            .firstOrNull;
        if (next == null) break;
        if (!await _wifiOk()) {
          _put(next.copyWith(state: DownloadState.waitingForWifi));
          break;
        }
        await _download(next);
      }
    } finally {
      _working = false;
    }
  }

  Future<void> _download(DownloadRecord r) async {
    final server = ref.read(serversProvider)[r.item.accountId];
    if (server == null) {
      _put(r.copyWith(state: DownloadState.failed, error: 'That server is no longer signed in.'));
      return;
    }
    _put(r.copyWith(state: DownloadState.downloading));
    try {
      final smaller = ref.read(downloadPrefsProvider).smaller;
      final session = await server.startPlayback(
        r.item,
        prefer: smaller ? const VersionPreference(smallest: true) : VersionPreference.best,
      );
      final segments = await server.segments(r.item).catchError((Object _) => <MediaSegment>[]);
      final dir = await _folder();
      final safe = '${r.item.accountId}_${r.item.id}'.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
      final ext = _extension(session.url);
      final path = '${dir.path}/$safe$ext';
      final part = File('$path.part');
      final have = await part.exists() ? await part.length() : 0;

      final client = _client ??= (overrideClient?.call() ?? http.Client());
      final request = http.Request('GET', Uri.parse(session.url))
        ..headers.addAll(session.headers)
        ..headers.remove('Accept');
      if (have > 0) request.headers['Range'] = 'bytes=$have-';
      final response = await client.send(request);
      if (response.statusCode >= 400) throw ApiException('The server answered HTTP ${response.statusCode}.');
      final resumed = response.statusCode == 206;
      final total = (response.contentLength ?? 0) + (resumed ? have : 0);
      var bytes = resumed ? have : 0;
      final sink = part.openWrite(mode: resumed ? FileMode.append : FileMode.write);
      var lastUpdate = DateTime.now();
      final version = session.versions.where((v) => v.id == session.versionId).firstOrNull?.label;
      await for (final chunk in response.stream) {
        if (_disposed) break;
        sink.add(chunk);
        bytes += chunk.length;
        if (DateTime.now().difference(lastUpdate) > const Duration(milliseconds: 400)) {
          lastUpdate = DateTime.now();
          _put(r.copyWith(state: DownloadState.downloading, bytes: bytes, total: total), save: false);
          if (recordFor(r.item) == null) break; // removed meanwhile
        }
      }
      await sink.close();
      if (_disposed) return;
      if (recordFor(r.item) == null) {
        await part.delete().catchError((Object _) => part);
        return;
      }
      await part.rename(path);
      final poster = await _poster(r.item, dir, safe);
      _put(
        r.copyWith(
          state: DownloadState.done,
          path: path,
          posterPath: poster,
          bytes: bytes,
          total: bytes,
          segments: segments,
          versionLabel: version,
        ),
      );
    } catch (e) {
      _put(r.copyWith(state: DownloadState.failed, error: '$e'));
    }
  }

  Future<String?> _poster(MediaItem item, Directory dir, String safe) async {
    final url = item.posterUrl ?? item.thumbUrl;
    if (url == null) return null;
    try {
      final res = await (_client ?? http.Client()).get(Uri.parse(url));
      if (res.statusCode != 200) return null;
      final f = File('${dir.path}/$safe.poster');
      await f.writeAsBytes(res.bodyBytes);
      return f.path;
    } catch (_) {
      return null;
    }
  }

  static String _extension(String url) {
    final path = Uri.parse(url).path;
    final dot = path.lastIndexOf('.');
    final ext = dot > path.lastIndexOf('/') ? path.substring(dot) : '';
    return ext.length > 1 && ext.length <= 5 ? ext : '.mkv';
  }

  int get usedBytes => state.where((r) => r.state == DownloadState.done).fold(0, (a, r) => a + r.bytes);

  // ------------------------------------------------------------ travel mode

  /// Keeps the next N unwatched episodes of each show in progress
  /// downloaded, and removes travel downloads that have been watched.
  Future<int> syncTravel() async {
    final prefs = ref.read(downloadPrefsProvider);
    if (kIsWeb || !prefs.travel) return 0;
    var added = 0;
    final servers = ref.read(serversProvider).values;
    for (final server in servers) {
      try {
        final shows = <String, MediaItem>{};
        for (final e in [...await server.continueWatching(), ...await server.nextUp()]) {
          if (e.type == MediaType.episode && e.seriesTitle != null) shows.putIfAbsent(e.seriesTitle!, () => e);
        }
        for (final first in shows.values) {
          var episode = first;
          for (var i = 0; i < prefs.travelEpisodes; i++) {
            if (!episode.played && recordFor(episode) == null) {
              await add(episode, travel: true);
              added++;
            }
            final next = await server.nextEpisode(episode).catchError((Object _) => null);
            if (next == null) break;
            episode = next;
          }
        }
      } catch (e) {
        debugPrint('Travel mode on ${server.account.serverName}: $e');
      }
    }
    return added;
  }

  /// Watched travel downloads make room for the next ones.
  Future<void> markWatched(MediaItem item) async {
    final r = recordFor(item);
    if (r == null) return;
    if (r.travel) {
      await remove(item);
    } else {
      _put(r.copyWith(item: r.item.copyWith(played: true)));
    }
  }
}

final downloadsProvider = NotifierProvider<Downloads, List<DownloadRecord>>(Downloads.new);

/// Progress made with no connection, sent to the server when it's back.
class OfflineReports {
  OfflineReports(this._ref);

  final Ref _ref;
  static const _key = 'offline.reports';

  void add(MediaItem item, Duration position, {required bool played}) {
    final prefs = _ref.read(prefsProvider);
    final list = (jsonDecode(prefs.getString(_key) ?? '[]') as List).cast<Map<String, dynamic>>()
      ..removeWhere((r) => r['accountId'] == item.accountId && r['id'] == item.id)
      ..add({
        'item': itemToJson(item),
        'accountId': item.accountId,
        'id': item.id,
        'ms': position.inMilliseconds,
        'played': played,
      });
    prefs.setString(_key, jsonEncode(list));
  }

  /// Sends what it can; keeps the rest for next time.
  Future<int> flush() async {
    if (_ref.read(activeProfileProvider).private) return 0;
    final prefs = _ref.read(prefsProvider);
    final list = (jsonDecode(prefs.getString(_key) ?? '[]') as List).cast<Map<String, dynamic>>();
    if (list.isEmpty) return 0;
    final servers = _ref.read(serversProvider);
    final left = <Map<String, dynamic>>[];
    var sent = 0;
    for (final r in list) {
      final server = servers[r['accountId']];
      if (server == null) {
        left.add(r);
        continue;
      }
      final item = itemFromJson((r['item'] as Map).cast<String, dynamic>());
      try {
        if (r['played'] == true) {
          await server.setPlayed(item, true);
        } else {
          await server.setProgress(item, Duration(milliseconds: (r['ms'] as num).toInt()));
        }
        sent++;
      } catch (_) {
        left.add(r);
      }
    }
    await prefs.setString(_key, jsonEncode(left));
    return sent;
  }
}

final offlineReportsProvider = Provider<OfflineReports>(OfflineReports.new);
