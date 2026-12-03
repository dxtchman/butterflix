import 'package:meta/meta.dart';

import 'media_server.dart';
import 'models.dart';

Map<String, String> plexHeaders(ClientInfo c, {String? token}) => {
  'Accept': 'application/json',
  'X-Plex-Product': ClientInfo.appName,
  'X-Plex-Version': c.version,
  'X-Plex-Client-Identifier': c.deviceId,
  'X-Plex-Platform': c.platform,
  'X-Plex-Device': c.platform,
  'X-Plex-Device-Name': c.deviceName,
  if (token != null && token.isNotEmpty) 'X-Plex-Token': token,
};

/// One Plex Media Server, reached at [ServerAccount.baseUrl] with that
/// server's own access token.
class PlexServer implements MediaServer {
  PlexServer(this.account, this.client, [Api? api]) : _api = api ?? Api();

  @override
  final ServerAccount account;
  final ClientInfo client;
  final Api _api;

  Map<String, String> get _headers => plexHeaders(client, token: account.token);

  Uri _u(String path, [Map<String, Object?>? q]) => buildUri(account.baseUrl, path, q);

  Future<Map> _container(String path, [Map<String, Object?>? q]) async {
    // includeGuids adds imdb/tmdb ids, used to match titles across servers.
    final json = await _api.get(_u(path, {'includeGuids': 1, ...?q}), headers: _headers);
    return json is Map ? jMap(json, 'MediaContainer') : const {};
  }

  Future<List<MediaLibrary>> _videoLibraries() async =>
      (await libraries()).where((l) => l.kind == LibraryKind.movies || l.kind == LibraryKind.shows).toList();

  Future<List<MediaItem>> _fromLibraries(Map<String, Object?> Function(MediaLibrary) query) async {
    final libs = await _videoLibraries();
    final lists = await Future.wait(
      libs.map(
        (l) =>
            _container('/library/sections/${l.id}/all', query(l)).then(_items).catchError((Object _) => <MediaItem>[]),
      ),
    );
    return lists.expand((l) => l).toList();
  }

  @override
  Future<List<MediaItem>> history({int limit = 40}) async {
    // Watched movies (type 1) and episodes (type 4), most recently viewed.
    final items = await _fromLibraries(
      (l) => {
        'type': l.kind == LibraryKind.movies ? 1 : 4,
        'unwatched': 0,
        'sort': 'lastViewedAt:desc',
        'X-Plex-Container-Start': 0,
        'X-Plex-Container-Size': limit,
      },
    );
    items.sort((a, b) => (b.lastPlayed ?? DateTime(0)).compareTo(a.lastPlayed ?? DateTime(0)));
    return items.take(limit).toList();
  }

  @override
  Future<List<MediaItem>> unwatched({int limit = 200}) async {
    final items = await _fromLibraries(
      (l) => {
        'type': l.kind == LibraryKind.movies ? 1 : 2,
        'unwatched': 1,
        'sort': 'audienceRating:desc',
        'X-Plex-Container-Start': 0,
        'X-Plex-Container-Size': limit,
      },
    );
    items.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
    return items.take(limit).toList();
  }

  @override
  Future<List<MediaSegment>> segments(MediaItem item) async {
    final c = await _container('/library/metadata/${item.id}', {'includeMarkers': 1, 'includeChapters': 1});
    final meta = jList(c, 'Metadata').whereType<Map>().firstOrNull;
    if (meta == null) return const [];
    final out = [
      for (final m in jList(meta, 'Marker').whereType<Map>())
        if (switch (jStr(m, 'type')) {
              'intro' => SegmentKind.intro,
              'credits' => SegmentKind.credits,
              'commercial' => SegmentKind.commercial,
              _ => null,
            }
            case final kind?)
          MediaSegment(
            kind,
            Duration(milliseconds: jInt(m, 'startTimeOffset') ?? 0),
            Duration(milliseconds: jInt(m, 'endTimeOffset') ?? 0),
          ),
    ];
    if (out.isNotEmpty) return out;
    return segmentsFromChapters([
      for (final ch in jList(meta, 'Chapter').whereType<Map>())
        (jStr(ch, 'tag') ?? '', Duration(milliseconds: jInt(ch, 'startTimeOffset') ?? 0)),
    ], item.runtime);
  }

  @override
  Future<MediaItem?> nextEpisode(MediaItem episode) async {
    final showId = episode.seriesId;
    if (episode.type != MediaType.episode || showId == null) return null;
    final leaves = _items(await _container('/library/metadata/$showId/allLeaves'));
    final i = leaves.indexWhere((e) => e.id == episode.id);
    return i >= 0 && i + 1 < leaves.length ? leaves[i + 1] : null;
  }

  // Plex Live TV runs through plex.tv's EPG service; not supported yet.
  @override
  Future<List<LiveChannel>> liveChannels() async => const [];

  @override
  Future<List<LiveProgram>> guide(DateTime from, DateTime to) async => const [];

  @override
  Future<PlaybackSession> playChannel(LiveChannel channel) async =>
      throw ApiException('Plex Live TV is not supported yet.');

  @override
  Future<void> stopLive(PlaybackSession session) async {}

  @override
  Future<List<MediaItem>> recordings() async => const [];

  @override
  Future<List<RecordingTimer>> timers() async => const [];

  @override
  Future<void> record(LiveProgram program) async => throw ApiException('Plex DVR is not supported yet.');

  @override
  Future<void> cancelTimer(RecordingTimer timer) async {}

  @override
  Future<List<GenreRef>> genres() async {
    // Plex keeps genres per library; fold them into one entry per name.
    final libs = await _videoLibraries();
    final byName = <String, Map<String, String>>{};
    final names = <String, String>{};
    for (final lib in libs) {
      final c = await _container(
        '/library/sections/${lib.id}/genre',
      ).catchError((Object _) => const <dynamic, dynamic>{});
      for (final d in jList(c, 'Directory').whereType<Map>()) {
        final title = jStr(d, 'title');
        final key = jStr(d, 'key');
        if (title == null || key == null) continue;
        // Older servers give a path ("/library/sections/1/all?genre=12").
        final id = key.contains('genre=') ? key.split('genre=').last : key.split('/').last;
        final k = title.toLowerCase();
        names[k] = title;
        (byName[k] ??= {})[lib.id] = id;
      }
    }
    return [for (final e in byName.entries) GenreRef(accountId: account.id, name: names[e.key]!, refs: e.value)];
  }

  @override
  Future<List<MediaItem>> genreItems(GenreRef genre, {int limit = 300}) async {
    final lists = await Future.wait(
      genre.refs.entries.map(
        (e) => _container('/library/sections/${e.key}/all', {
          'genre': e.value,
          'sort': 'audienceRating:desc',
          'X-Plex-Container-Start': 0,
          'X-Plex-Container-Size': limit,
        }).then(_items).catchError((Object _) => <MediaItem>[]),
      ),
    );
    return lists.expand((l) => l).toList();
  }

  @override
  Future<List<MediaItem>> similar(MediaItem item, {int limit = 20}) async =>
      _items(await _container('/library/metadata/${item.id}/similar', {'count': limit}));

  List<MediaItem> _items(Map container) => jList(container, 'Metadata').whereType<Map>().map(parseItem).toList();

  @override
  Future<List<MediaLibrary>> libraries() async {
    final c = await _container('/library/sections');
    final out = <MediaLibrary>[];
    for (final d in jList(c, 'Directory').whereType<Map>()) {
      final kind = switch (jStr(d, 'type')) {
        'movie' => LibraryKind.movies,
        'show' => LibraryKind.shows,
        'artist' when kMusicEnabled => LibraryKind.music,
        _ => null,
      };
      if (kind == null) continue;
      out.add(
        MediaLibrary(
          accountId: account.id,
          id: jStr(d, 'key')!,
          title: jStr(d, 'title') ?? 'Library',
          kind: kind,
          serverName: account.serverName,
        ),
      );
    }
    return out;
  }

  /// Plex's On Deck mixes partly watched items with the next episode of
  /// shows in progress, so it covers both rows.
  @override
  Future<List<MediaItem>> continueWatching() async =>
      _items(await _container('/library/onDeck', {'X-Plex-Container-Start': 0, 'X-Plex-Container-Size': 24}));

  @override
  Future<List<MediaItem>> nextUp() async => const [];

  @override
  Future<List<MediaItem>> latest(MediaLibrary library) async => _items(
    await _container('/library/sections/${library.id}/recentlyAdded', {
      'X-Plex-Container-Start': 0,
      'X-Plex-Container-Size': 24,
    }),
  );

  @override
  Future<Paged<MediaItem>> libraryItems(
    MediaLibrary library, {
    int start = 0,
    int limit = 60,
    LibrarySort sort = LibrarySort.title,
    bool unwatchedOnly = false,
  }) async {
    final c = await _container('/library/sections/${library.id}/all', {
      'sort': switch (sort) {
        LibrarySort.title => 'titleSort',
        LibrarySort.added => 'addedAt:desc',
        LibrarySort.year => 'year:desc',
        LibrarySort.rating => 'audienceRating:desc',
      },
      if (library.kind == LibraryKind.music) 'type': 9, // albums rather than artists
      if (unwatchedOnly) 'unwatched': 1,
      'X-Plex-Container-Start': start,
      'X-Plex-Container-Size': limit,
    });
    final items = _items(c);
    return Paged(items, jInt(c, 'totalSize') ?? jInt(c, 'size') ?? items.length);
  }

  @override
  Future<MediaItem> item(String id) async {
    final items = _items(await _container('/library/metadata/$id'));
    if (items.isEmpty) throw ApiException('Item not found on ${account.serverName}.');
    return items.first;
  }

  @override
  Future<List<MediaItem>> children(MediaItem parent) async =>
      _items(await _container('/library/metadata/${parent.id}/children'));

  @override
  Future<List<MediaItem>> search(String query) async {
    final c = await _container('/hubs/search', {'query': query, 'limit': 12});
    final out = <MediaItem>[];
    for (final hub in jList(c, 'Hub').whereType<Map>()) {
      final type = jStr(hub, 'type');
      final wanted =
          const {'movie', 'show', 'episode', 'collection'}.contains(type) || (kMusicEnabled && type == 'album');
      if (!wanted) continue;
      out.addAll(jList(hub, 'Metadata').whereType<Map>().map(parseItem));
    }
    return out;
  }

  @override
  Future<PlaybackSession> startPlayback(
    MediaItem item, {
    Duration start = Duration.zero,
    VersionPreference prefer = VersionPreference.best,
    String? versionId,
  }) async {
    final c = await _container('/library/metadata/${item.id}');
    final meta = jList(c, 'Metadata').whereType<Map>().firstOrNull;
    final medias = meta == null ? const <Map>[] : jList(meta, 'Media').whereType<Map>().toList();
    // Each Media is one version of the title.
    final versions = [
      for (final m in medias)
        MediaVersion(
          id: jStr(m, 'id') ?? '',
          height: jInt(m, 'height'),
          bitrate: jInt(m, 'bitrate') == null ? null : jInt(m, 'bitrate')! * 1000,
          sizeBytes: jInt(jList(m, 'Part').whereType<Map>().firstOrNull ?? const {}, 'size'),
        ),
    ];
    final chosen = versions.where((v) => v.id == versionId).firstOrNull ?? prefer.pick(versions);
    final media = medias.where((m) => jStr(m, 'id') == chosen?.id).firstOrNull ?? medias.firstOrNull;
    final part = media == null ? null : jList(media, 'Part').whereType<Map>().firstOrNull;
    final key = part == null ? null : jStr(part, 'key');
    if (key == null) throw ApiException("Plex didn't return a playable file for this item.");
    // Direct play of the original file; the token rides in the URL so it
    // works on every platform, browsers included.
    final url = _u(key, {'X-Plex-Token': account.token});
    return PlaybackSession(
      item: item,
      url: url.toString(),
      headers: _headers,
      start: start,
      sessionId: ClientInfo.newId(),
      versions: versions,
      versionId: chosen?.id,
    );
  }

  @override
  Future<void> report(PlaybackSession s, PlaybackEvent event, Duration position) async {
    final state = switch (event) {
      PlaybackEvent.started || PlaybackEvent.progress => 'playing',
      PlaybackEvent.paused => 'paused',
      PlaybackEvent.stopped => 'stopped',
    };
    await _api.get(
      _u('/:/timeline', {
        'ratingKey': s.item.id,
        'key': '/library/metadata/${s.item.id}',
        'state': state,
        'time': position.inMilliseconds,
        'duration': s.item.runtime?.inMilliseconds,
      }),
      headers: {..._headers, 'X-Plex-Session-Identifier': s.sessionId},
    );
  }

  @override
  Future<void> setProgress(MediaItem item, Duration position) async {
    await _api.get(
      _u('/:/progress', {
        'key': item.id,
        'identifier': 'com.plexapp.plugins.library',
        'time': position.inMilliseconds,
        'state': 'stopped',
      }),
      headers: _headers,
    );
  }

  @override
  Future<void> setPlayed(MediaItem item, bool played) async {
    await _api.get(
      _u(played ? '/:/scrobble' : '/:/unscrobble', {'identifier': 'com.plexapp.plugins.library', 'key': item.id}),
      headers: _headers,
    );
  }

  String? _image(String? path, int width, int height) {
    if (path == null || path.isEmpty) return null;
    return _u('/photo/:/transcode', {
      'width': width,
      'height': height,
      'minSize': 1,
      'upscale': 1,
      'url': path,
      'X-Plex-Token': account.token,
    }).toString();
  }

  @visibleForTesting
  MediaItem parseItem(Map j) {
    final type = switch (jStr(j, 'type')) {
      'movie' => MediaType.movie,
      'show' => MediaType.series,
      'season' => MediaType.season,
      'episode' => MediaType.episode,
      'collection' => MediaType.collection,
      'artist' => MediaType.artist,
      'album' => MediaType.album,
      'track' => MediaType.track,
      'clip' => MediaType.video,
      'playlist' => MediaType.playlist,
      _ => MediaType.other,
    };
    final leafs = jInt(j, 'leafCount');
    final viewedLeafs = jInt(j, 'viewedLeafCount') ?? 0;
    final logoPath = jList(
      j,
      'Image',
    ).whereType<Map>().where((i) => i['type'] == 'clearLogo').map((i) => jStr(i, 'url')).firstOrNull;
    final isEpisode = type == MediaType.episode;
    final square = type == MediaType.album || type == MediaType.track || type == MediaType.artist;
    final posterPath = isEpisode ? (jStr(j, 'grandparentThumb') ?? jStr(j, 'thumb')) : jStr(j, 'thumb');
    final artPath = jStr(j, 'art') ?? jStr(j, 'grandparentArt') ?? jStr(j, 'parentArt');
    final seconds = jInt(j, 'lastViewedAt');
    final addedAt = jInt(j, 'addedAt');

    return MediaItem(
      accountId: account.id,
      id: jStr(j, 'ratingKey') ?? '',
      type: type,
      title: jStr(j, 'title') ?? '',
      overview: jStr(j, 'summary'),
      year: jInt(j, 'year'),
      runtime: jInt(j, 'duration') == null ? null : Duration(milliseconds: jInt(j, 'duration')!),
      communityRating: jDouble(j, 'audienceRating') ?? jDouble(j, 'rating'),
      officialRating: jStr(j, 'contentRating'),
      posterUrl: _image(posterPath, 480, square ? 480 : 720),
      thumbUrl: isEpisode ? _image(jStr(j, 'thumb'), 640, 360) : null,
      backdropUrl: _image(artPath, 1920, 1080),
      logoUrl: _image(logoPath, 800, 310),
      resumePosition: Duration(milliseconds: jInt(j, 'viewOffset') ?? 0),
      played: leafs != null ? (leafs > 0 && viewedLeafs >= leafs) : (jInt(j, 'viewCount') ?? 0) > 0,
      unplayedCount: leafs == null ? null : leafs - viewedLeafs,
      lastPlayed: seconds == null ? null : DateTime.fromMillisecondsSinceEpoch(seconds * 1000),
      added: addedAt == null ? null : DateTime.fromMillisecondsSinceEpoch(addedAt * 1000),
      seriesId: isEpisode
          ? jStr(j, 'grandparentRatingKey')
          : (type == MediaType.season ? jStr(j, 'parentRatingKey') : null),
      seriesTitle: isEpisode ? jStr(j, 'grandparentTitle') : (type == MediaType.season ? jStr(j, 'parentTitle') : null),
      seasonId: isEpisode ? jStr(j, 'parentRatingKey') : null,
      seasonNumber: isEpisode ? jInt(j, 'parentIndex') : (type == MediaType.season ? jInt(j, 'index') : null),
      episodeNumber: isEpisode ? jInt(j, 'index') : null,
      genres: jList(j, 'Genre').whereType<Map>().map((g) => jStr(g, 'tag') ?? '').where((g) => g.isNotEmpty).toList(),
      serverName: account.serverName,
      providerIds: {
        for (final g in jList(j, 'Guid').whereType<Map>())
          if ((jStr(g, 'id') ?? '').contains('://'))
            jStr(g, 'id')!.split('://').first: jStr(g, 'id')!.split('://').last,
      },
      people: [
        for (final r in jList(j, 'Role').whereType<Map>())
          Person(
            name: jStr(r, 'tag') ?? '',
            role: jStr(r, 'role'),
            imageUrl: (jStr(r, 'thumb') ?? '').startsWith('http')
                ? jStr(r, 'thumb')
                : _image(jStr(r, 'thumb'), 240, 240),
          ),
        for (final d in jList(j, 'Director').whereType<Map>())
          Person(name: jStr(d, 'tag') ?? '', role: 'Director', kind: PersonKind.director),
        for (final w in jList(j, 'Writer').whereType<Map>())
          Person(name: jStr(w, 'tag') ?? '', role: 'Writer', kind: PersonKind.writer),
      ],
      stream: _streamInfo(j),
      tagline: jStr(j, 'tagline'),
    );
  }

  static StreamInfo? _streamInfo(Map j) {
    final media = jList(j, 'Media').whereType<Map>().firstOrNull;
    if (media == null) return null;
    final streams = [
      for (final part in jList(media, 'Part').whereType<Map>()) ...jList(part, 'Stream').whereType<Map>(),
    ];
    final video = streams.where((s) => jInt(s, 'streamType') == 1).firstOrNull;
    final audio = streams.where((s) => jInt(s, 'streamType') == 2).firstOrNull;
    final videoTitle = '${video?['displayTitle'] ?? ''} ${video?['extendedDisplayTitle'] ?? ''}'.toLowerCase();
    final hdr = video?['DOVIPresent'] == true || videoTitle.contains('dovi') || videoTitle.contains('dolby vision')
        ? 'Dolby Vision'
        : videoTitle.contains('hdr10+')
        ? 'HDR10+'
        : videoTitle.contains('hlg')
        ? 'HLG'
        : videoTitle.contains('hdr') || video?['colorTrc'] == 'smpte2084'
        ? 'HDR10'
        : null;
    final audioTitle = '${audio?['displayTitle'] ?? ''} ${audio?['extendedDisplayTitle'] ?? ''}'.toLowerCase();
    final codec = (jStr(media, 'audioCodec') ?? '').toLowerCase();
    final audioLabel = audioTitle.contains('atmos')
        ? 'Atmos'
        : audioTitle.contains('dts:x')
        ? 'DTS:X'
        : switch (codec) {
            'truehd' => 'TrueHD',
            'dca' || 'dts' => audioTitle.contains('ma') ? 'DTS-HD MA' : 'DTS',
            'eac3' => 'Dolby Digital+',
            'ac3' => 'Dolby Digital',
            'flac' => 'FLAC',
            '' => null,
            _ => codec.toUpperCase(),
          };
    final res = (jStr(media, 'videoResolution') ?? '').toLowerCase();
    return StreamInfo(
      resolution: switch (res) {
        '4k' => '4K',
        '1080' => '1080p',
        '720' => '720p',
        '' => StreamInfo.resolutionFor(jInt(media, 'width'), jInt(media, 'height')),
        _ => 'SD',
      },
      hdr: hdr,
      videoCodec: jStr(media, 'videoCodec')?.toUpperCase(),
      audio: audioLabel,
      channels: StreamInfo.channelsFor(jInt(media, 'audioChannels')),
    );
  }
}

// ------------------------------------------------------------------ sign-in

class PlexPin {
  const PlexPin(this.id, this.code);

  final int id;
  final String code;
}

class PlexServerChoice {
  const PlexServerChoice({
    required this.name,
    required this.clientIdentifier,
    required this.accessToken,
    required this.owned,
    required this.connections,
  });

  final String name;
  final String clientIdentifier;
  final String accessToken;
  final bool owned;

  /// (uri, local, relay)
  final List<({String uri, bool local, bool relay})> connections;
}

/// plex.tv PIN sign-in: Butterflix shows a code, the user approves it at
/// plex.tv in their browser, and Butterflix never sees their password.
class PlexAuth {
  PlexAuth(this.client, [Api? api]) : _api = api ?? Api();

  final ClientInfo client;
  final Api _api;

  static const _plexTv = 'https://plex.tv';

  Future<PlexPin> createPin() async {
    final json = expectMap(
      await _api.post(Uri.parse('$_plexTv/api/v2/pins?strong=true'), headers: plexHeaders(client)),
      'plex.tv',
    );
    return PlexPin(jInt(json, 'id')!, jStr(json, 'code')!);
  }

  Uri authPage(PlexPin pin) => Uri.parse(
    'https://app.plex.tv/auth#?clientID=${Uri.encodeComponent(client.deviceId)}'
    '&code=${Uri.encodeComponent(pin.code)}'
    '&context%5Bdevice%5D%5Bproduct%5D=${ClientInfo.appName}',
  );

  /// The user's plex.tv token once they approve, otherwise null.
  Future<String?> checkPin(PlexPin pin) async {
    final json = expectMap(
      await _api.get(Uri.parse('$_plexTv/api/v2/pins/${pin.id}'), headers: plexHeaders(client)),
      'plex.tv',
    );
    final token = jStr(json, 'authToken');
    return token == null || token.isEmpty ? null : token;
  }

  Future<String> userName(String token) async {
    final json = expectMap(
      await _api.get(Uri.parse('$_plexTv/api/v2/user'), headers: plexHeaders(client, token: token)),
      'plex.tv',
    );
    return jStr(json, 'username') ?? jStr(json, 'title') ?? 'Plex user';
  }

  Future<List<PlexServerChoice>> servers(String token) async {
    final json = await _api.get(
      Uri.parse('$_plexTv/api/v2/resources?includeHttps=1&includeRelay=1'),
      headers: plexHeaders(client, token: token),
    );
    final out = <PlexServerChoice>[];
    for (final r in (json is List ? json : const []).whereType<Map>()) {
      if (!(jStr(r, 'provides') ?? '').split(',').contains('server')) continue;
      out.add(
        PlexServerChoice(
          name: jStr(r, 'name') ?? 'Plex server',
          clientIdentifier: jStr(r, 'clientIdentifier') ?? '',
          accessToken: jStr(r, 'accessToken') ?? token,
          owned: r['owned'] == true,
          connections: [
            for (final c in jList(r, 'connections').whereType<Map>())
              if (jStr(c, 'uri') != null) (uri: jStr(c, 'uri')!, local: c['local'] == true, relay: c['relay'] == true),
          ],
        ),
      );
    }
    return out;
  }

  /// Tries the server's addresses (home network first, Plex relay last)
  /// and returns the first that answers.
  Future<String?> reachableUrl(PlexServerChoice server) async {
    final ordered = [...server.connections]..sort((a, b) => _rank(a).compareTo(_rank(b)));
    for (final c in ordered) {
      try {
        await _api.get(
          Uri.parse('${c.uri}/identity'),
          headers: plexHeaders(client, token: server.accessToken),
          timeout: const Duration(seconds: 4),
        );
        return c.uri;
      } on ApiException {
        continue;
      }
    }
    return null;
  }

  static int _rank(({String uri, bool local, bool relay}) c) => c.relay ? 2 : (c.local ? 0 : 1);
}
