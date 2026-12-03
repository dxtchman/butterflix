import 'package:meta/meta.dart';

import 'config.dart';

import 'media_server.dart';
import 'models.dart';

/// Jellyfin and Emby share most of their API (Jellyfin is an Emby fork).
/// The differences Butterflix cares about:
///  * auth header: Jellyfin wants `Authorization: MediaBrowser ...`
///    (servers like Andyfin have legacy auth turned off); Emby wants
///    `X-Emby-Authorization` / `X-Emby-Token`.
///  * user routes: Jellyfin 10.9+ dropped `/Users/{id}/Items` and friends in
///    favour of `/Items?userId=`, `/UserViews`, `/UserItems/Resume`. Emby
///    still uses the `/Users/{id}/...` forms.
class EmbyFamilyServer implements MediaServer {
  EmbyFamilyServer(this.account, this.client, [Api? api]) : _api = api ?? Api();

  @override
  final ServerAccount account;
  final ClientInfo client;
  final Api _api;

  bool get _jf => account.kind == ServerKind.jellyfin;
  String get _uid => account.userId;

  static const _fields = 'Overview,Genres,DateCreated,ParentId,ProviderIds';
  static const _detailFields = '$_fields,People,MediaStreams,Taglines,Studios';
  static const _imageTypes = 'Primary,Backdrop,Thumb,Logo';

  Map<String, String> get _headers => authHeaders(account.kind, client, account.token);

  static String authValue(ClientInfo c, {String? token}) {
    final parts = [
      'Client="${ClientInfo.appName}"',
      'Device="${c.deviceName}"',
      'DeviceId="${c.deviceId}"',
      'Version="${c.version}"',
      if (token != null && token.isNotEmpty) 'Token="$token"',
    ];
    return 'MediaBrowser ${parts.join(', ')}';
  }

  static Map<String, String> authHeaders(ServerKind kind, ClientInfo c, String? token) {
    if (kind == ServerKind.jellyfin) return {'Authorization': authValue(c, token: token)};
    return {
      'X-Emby-Authorization': authValue(c, token: token),
      if (token != null && token.isNotEmpty) 'X-Emby-Token': token,
    };
  }

  Uri _u(String path, [Map<String, Object?>? q]) => buildUri(account.baseUrl, path, q);

  Future<dynamic> _get(String path, [Map<String, Object?>? q]) => _api.get(_u(path, q), headers: _headers);

  Map<String, Object?> get _user => _jf ? {'userId': _uid} : const {};

  String get _itemsPath => _jf ? '/Items' : '/Users/$_uid/Items';

  List<MediaItem> _items(dynamic json) {
    final list = json is List ? json : (json is Map ? jList(json, 'Items') : const []);
    return list.whereType<Map>().map(parseItem).toList();
  }

  // ---------------------------------------------------------------- browse

  @override
  Future<List<MediaLibrary>> libraries() async {
    final json = await _get(_jf ? '/UserViews' : '/Users/$_uid/Views', _user);
    final out = <MediaLibrary>[];
    for (final v in jList(expectMap(json, 'the library list'), 'Items').whereType<Map>()) {
      final type = jStr(v, 'CollectionType');
      final kind = switch (type) {
        'movies' => LibraryKind.movies,
        'tvshows' => LibraryKind.shows,
        'music' when kMusicEnabled => LibraryKind.music,
        null || 'mixed' || 'homevideos' || 'boxsets' => LibraryKind.mixed,
        'musicvideos' when kMusicEnabled => LibraryKind.mixed,
        _ => null, // live TV, playlists, books, photos: not handled yet
      };
      if (kind == null) continue;
      out.add(
        MediaLibrary(
          accountId: account.id,
          id: jStr(v, 'Id')!,
          title: jStr(v, 'Name') ?? 'Library',
          kind: kind,
          serverName: account.serverName,
        ),
      );
    }
    return out;
  }

  @override
  Future<List<MediaItem>> continueWatching() async => _items(
    await _get(_jf ? '/UserItems/Resume' : '/Users/$_uid/Items/Resume', {
      ..._user,
      'Limit': 24,
      'MediaTypes': 'Video',
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
    }),
  );

  @override
  Future<List<MediaItem>> nextUp() async => _items(
    await _get('/Shows/NextUp', {
      'userId': _uid,
      'Limit': 24,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
      'EnableResumable': false,
    }),
  );

  @override
  Future<List<MediaItem>> latest(MediaLibrary library) async => _items(
    await _get(_jf ? '/Items/Latest' : '/Users/$_uid/Items/Latest', {
      ..._user,
      'ParentId': library.id,
      'Limit': 24,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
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
    final types = switch (library.kind) {
      LibraryKind.movies => 'Movie',
      LibraryKind.shows => 'Series',
      LibraryKind.music => 'MusicAlbum',
      LibraryKind.mixed => null,
    };
    final (sortBy, order) = switch (sort) {
      LibrarySort.title => ('SortName', 'Ascending'),
      LibrarySort.added => ('DateCreated,SortName', 'Descending'),
      LibrarySort.year => ('ProductionYear,PremiereDate,SortName', 'Descending'),
      LibrarySort.rating => ('CommunityRating,SortName', 'Descending'),
    };
    final json = await _get(_itemsPath, {
      ..._user,
      'ParentId': library.id,
      'IncludeItemTypes': types,
      'Recursive': types != null,
      if (unwatchedOnly) 'Filters': 'IsUnplayed',
      'SortBy': sortBy,
      'SortOrder': order,
      'StartIndex': start,
      'Limit': limit,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
      'ImageTypeLimit': 1,
    });
    final page = expectMap(json, 'the library request');
    return Paged(_items(page), jInt(page, 'TotalRecordCount') ?? 0);
  }

  @override
  Future<MediaItem> item(String id) async => parseItem(
    expectMap(
      await _get(_jf ? '/Items/$id' : '/Users/$_uid/Items/$id', {..._user, 'Fields': _detailFields}),
      'the item request',
    ),
  );

  @override
  Future<List<MediaItem>> history({int limit = 40}) async => _items(
    await _get(_itemsPath, {
      ..._user,
      'Filters': 'IsPlayed',
      'IncludeItemTypes': 'Movie,Episode',
      'Recursive': true,
      'SortBy': 'DatePlayed',
      'SortOrder': 'Descending',
      'Limit': limit,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
    }),
  );

  @override
  Future<List<MediaItem>> unwatched({int limit = 200}) async => _items(
    await _get(_itemsPath, {
      ..._user,
      'Filters': 'IsUnplayed',
      'IncludeItemTypes': 'Movie,Series',
      'Recursive': true,
      'SortBy': 'CommunityRating,SortName',
      'SortOrder': 'Descending',
      'Limit': limit,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
      'ImageTypeLimit': 1,
    }),
  );

  @override
  Future<List<MediaSegment>> segments(MediaItem item) async {
    if (_jf) {
      // Jellyfin 10.10+: segments from plugins such as Intro Skipper.
      try {
        final json = expectMap(await _get('/MediaSegments/${item.id}'), 'media segments');
        final out = [
          for (final s in jList(json, 'Items').whereType<Map>())
            if (_segmentKind(jStr(s, 'Type')) case final kind?)
              MediaSegment(kind, ticksToDuration(s['StartTicks'] as num?), ticksToDuration(s['EndTicks'] as num?)),
        ];
        if (out.isNotEmpty) return out;
      } on ApiException {
        // Older server or no segment providers: fall back to chapters.
      }
    }
    final json = expectMap(
      await _get(_jf ? '/Items/${item.id}' : '/Users/$_uid/Items/${item.id}', {..._user, 'Fields': 'Chapters'}),
      'chapters',
    );
    final chapters = jList(json, 'Chapters').whereType<Map>().toList();
    // Emby marks intros and credits on chapters.
    final markers = <String, Duration>{
      for (final c in chapters)
        if (jStr(c, 'MarkerType') case final m? when m != 'Chapter')
          m: ticksToDuration(c['StartPositionTicks'] as num?),
    };
    final out = <MediaSegment>[];
    if (markers['IntroStart'] != null && markers['IntroEnd'] != null) {
      out.add(MediaSegment(SegmentKind.intro, markers['IntroStart']!, markers['IntroEnd']!));
    }
    if (markers['CreditsStart'] != null) {
      out.add(MediaSegment(SegmentKind.credits, markers['CreditsStart']!, item.runtime ?? markers['CreditsStart']!));
    }
    if (out.isNotEmpty) return out;
    return segmentsFromChapters([
      for (final c in chapters) (jStr(c, 'Name') ?? '', ticksToDuration(c['StartPositionTicks'] as num?)),
    ], item.runtime);
  }

  static SegmentKind? _segmentKind(String? type) => switch (type) {
    'Intro' => SegmentKind.intro,
    'Recap' => SegmentKind.recap,
    'Outro' => SegmentKind.credits,
    'Preview' => SegmentKind.preview,
    'Commercial' => SegmentKind.commercial,
    _ => null,
  };

  @override
  Future<MediaItem?> nextEpisode(MediaItem episode) async {
    final seriesId = episode.seriesId;
    if (episode.type != MediaType.episode || seriesId == null) return null;
    final list = _items(
      await _get('/Shows/$seriesId/Episodes', {
        'userId': _uid,
        'startItemId': episode.id,
        'Limit': 2,
        'Fields': _fields,
        'EnableImageTypes': _imageTypes,
      }),
    );
    final i = list.indexWhere((e) => e.id == episode.id);
    return i >= 0 && i + 1 < list.length ? list[i + 1] : null;
  }

  // ------------------------------------------------------------- live TV

  DateTime? _date(Map m, String k) => DateTime.tryParse(jStr(m, k) ?? '')?.toLocal();

  LiveProgram _program(Map p) => LiveProgram(
    accountId: account.id,
    id: jStr(p, 'Id') ?? '',
    channelId: jStr(p, 'ChannelId') ?? '',
    title: jStr(p, 'Name') ?? '',
    episodeTitle: jStr(p, 'EpisodeTitle'),
    overview: jStr(p, 'Overview'),
    start: _date(p, 'StartDate') ?? DateTime.now(),
    end: _date(p, 'EndDate') ?? DateTime.now(),
    isMovie: p['IsMovie'] == true,
    isSeries: p['IsSeries'] == true,
    timerId: jStr(p, 'TimerId'),
    imageUrl: _image(jStr(p, 'Id'), 'Primary', jStr(jMap(p, 'ImageTags'), 'Primary'), 480),
  );

  @override
  Future<List<LiveChannel>> liveChannels() async {
    final dynamic json;
    try {
      json = await _get('/LiveTv/Channels', {
        'userId': _uid,
        'addCurrentProgram': true,
        'enableImages': true,
        'sortBy': 'SortName',
        'Fields': 'Overview',
      });
    } on ApiException catch (e) {
      if (e.status == 404) return const []; // Live TV not set up
      rethrow;
    }
    return [
      for (final c in jList(expectMap(json, 'channels'), 'Items').whereType<Map>())
        LiveChannel(
          accountId: account.id,
          id: jStr(c, 'Id') ?? '',
          name: jStr(c, 'Name') ?? 'Channel',
          number: jStr(c, 'ChannelNumber') ?? jStr(c, 'Number'),
          logoUrl: _image(jStr(c, 'Id'), 'Primary', jStr(jMap(c, 'ImageTags'), 'Primary'), 200),
          current: c['CurrentProgram'] is Map ? _program(c['CurrentProgram'] as Map) : null,
          serverName: account.serverName,
        ),
    ];
  }

  @override
  Future<List<LiveProgram>> guide(DateTime from, DateTime to) async {
    final json = await _get('/LiveTv/Programs', {
      'userId': _uid,
      'minEndDate': from.toUtc().toIso8601String(),
      'maxStartDate': to.toUtc().toIso8601String(),
      'sortBy': 'StartDate',
      'enableImages': true,
      'Fields': 'Overview',
      'limit': 2000,
    });
    return [for (final p in jList(expectMap(json, 'the guide'), 'Items').whereType<Map>()) _program(p)];
  }

  @override
  Future<PlaybackSession> playChannel(LiveChannel channel) async {
    final session = ClientInfo.newId();
    // Ask the server to tune the channel; libmpv plays whatever it sends.
    final info = expectMap(
      await _api.post(
        _u('/Items/${channel.id}/PlaybackInfo', {'userId': _uid, 'autoOpenLiveStream': true}),
        headers: _headers,
        body: {
          'AutoOpenLiveStream': true,
          'EnableDirectPlay': true,
          'EnableDirectStream': true,
          'DeviceProfile': {
            'MaxStreamingBitrate': 200000000,
            'DirectPlayProfiles': [
              {'Type': 'Video'},
            ],
            'TranscodingProfiles': [
              {'Type': 'Video', 'Container': 'ts', 'Protocol': 'hls', 'VideoCodec': 'h264', 'AudioCodec': 'aac'},
            ],
          },
        },
      ),
      'tuning the channel',
    );
    final source = jList(info, 'MediaSources').whereType<Map>().firstOrNull;
    if (source == null) throw ApiException("The server couldn't tune ${channel.name}.");
    final liveId = jStr(source, 'LiveStreamId');
    final transcode = jStr(source, 'TranscodingUrl');
    final direct = source['SupportsDirectStream'] != false;
    final url = direct || transcode == null
        ? _u('/Videos/${channel.id}/stream', {
            'static': true,
            'mediaSourceId': jStr(source, 'Id'),
            'liveStreamId': liveId,
            'playSessionId': session,
            if (CoreConfig.browser) (_jf ? 'ApiKey' : 'api_key'): account.token,
          }).toString()
        : '${account.baseUrl}$transcode';
    final item = MediaItem(accountId: account.id, id: channel.id, type: MediaType.video, title: channel.name);
    return PlaybackSession(
      item: item,
      url: url,
      headers: _headers,
      start: Duration.zero,
      sessionId: session,
      liveStreamId: liveId,
    );
  }

  @override
  Future<void> stopLive(PlaybackSession session) async {
    final id = session.liveStreamId;
    if (id == null) return;
    await _api.post(_u('/LiveStreams/Close', {'liveStreamId': id}), headers: _headers);
  }

  @override
  Future<List<MediaItem>> recordings() async {
    try {
      return _items(
        await _get('/LiveTv/Recordings', {'userId': _uid, 'Fields': _fields, 'EnableImageTypes': _imageTypes}),
      );
    } on ApiException catch (e) {
      if (e.status == 404) return const [];
      rethrow;
    }
  }

  @override
  Future<List<RecordingTimer>> timers() async {
    final dynamic json;
    try {
      json = await _get('/LiveTv/Timers');
    } on ApiException catch (e) {
      if (e.status == 404) return const [];
      rethrow;
    }
    return [
      for (final t in jList(expectMap(json, 'timers'), 'Items').whereType<Map>())
        RecordingTimer(
          accountId: account.id,
          id: jStr(t, 'Id') ?? '',
          title: jStr(t, 'Name') ?? 'Recording',
          programId: jStr(t, 'ProgramId'),
          channelName: jStr(t, 'ChannelName'),
          start: _date(t, 'StartDate') ?? DateTime.now(),
          end: _date(t, 'EndDate') ?? DateTime.now(),
          status: jStr(t, 'Status'),
        ),
    ];
  }

  @override
  Future<void> record(LiveProgram program) async {
    // The server fills in padding, keep-until etc. from its defaults.
    final defaults = expectMap(await _get('/LiveTv/Timers/Defaults', {'programId': program.id}), 'timer defaults');
    await _api.post(_u('/LiveTv/Timers'), headers: _headers, body: defaults);
  }

  @override
  Future<void> cancelTimer(RecordingTimer timer) async =>
      _api.delete(_u('/LiveTv/Timers/${timer.id}'), headers: _headers);

  @override
  Future<List<GenreRef>> genres() async {
    final json = await _get('/Genres', {
      'userId': _uid,
      'IncludeItemTypes': 'Movie,Series',
      'Recursive': true,
      'SortBy': 'SortName',
    });
    return [
      for (final g in jList(expectMap(json, 'the genre list'), 'Items').whereType<Map>())
        if (jStr(g, 'Name') != null)
          GenreRef(accountId: account.id, name: jStr(g, 'Name')!, refs: {'': jStr(g, 'Id') ?? ''}),
    ];
  }

  @override
  Future<List<MediaItem>> genreItems(GenreRef genre, {int limit = 300}) async => _items(
    await _get(_itemsPath, {
      ..._user,
      'Genres': genre.name,
      'IncludeItemTypes': 'Movie,Series',
      'Recursive': true,
      'SortBy': 'CommunityRating,SortName',
      'SortOrder': 'Descending',
      'Limit': limit,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
      'ImageTypeLimit': 1,
    }),
  );

  @override
  Future<List<MediaItem>> similar(MediaItem item, {int limit = 20}) async => _items(
    await _get('/Items/${item.id}/Similar', {
      'userId': _uid,
      'Limit': limit,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
    }),
  );

  @override
  Future<List<MediaItem>> children(MediaItem parent) async {
    final common = {'userId': _uid, 'Fields': _fields, 'EnableImageTypes': _imageTypes};
    switch (parent.type) {
      case MediaType.series:
        return _items(await _get('/Shows/${parent.id}/Seasons', common));
      case MediaType.season:
        final seriesId = parent.seriesId;
        if (seriesId != null) {
          return _items(await _get('/Shows/$seriesId/Episodes', {...common, 'seasonId': parent.id}));
        }
      default:
    }
    final sortBy = parent.type == MediaType.album ? 'ParentIndexNumber,IndexNumber,SortName' : 'SortName';
    return _items(await _get(_itemsPath, {..._user, ...common, 'ParentId': parent.id, 'SortBy': sortBy}));
  }

  @override
  Future<List<MediaItem>> search(String query) async => _items(
    await _get(_itemsPath, {
      ..._user,
      'searchTerm': query,
      'Recursive': true,
      'IncludeItemTypes': kMusicEnabled ? 'Movie,Series,Episode,MusicAlbum,BoxSet' : 'Movie,Series,Episode,BoxSet',
      'Limit': 40,
      'Fields': _fields,
      'EnableImageTypes': _imageTypes,
    }),
  );

  // -------------------------------------------------------------- playback

  @override
  Future<PlaybackSession> startPlayback(
    MediaItem item, {
    Duration start = Duration.zero,
    VersionPreference prefer = VersionPreference.best,
    String? versionId,
  }) async {
    final session = ClientInfo.newId();
    final path = item.isAudio ? '/Audio/${item.id}/stream' : '/Videos/${item.id}/stream';
    // Several files for one title show up as media sources.
    var versions = const <MediaVersion>[];
    try {
      final json = expectMap(
        await _get(_jf ? '/Items/${item.id}' : '/Users/$_uid/Items/${item.id}', {..._user, 'Fields': 'MediaSources'}),
        'media sources',
      );
      versions = [
        for (final s in jList(json, 'MediaSources').whereType<Map>())
          if (jStr(s, 'Id') != null) _version(s),
      ];
    } on ApiException {
      // Fall back to the item itself.
    }
    final chosen = versions.where((v) => v.id == versionId).firstOrNull ?? prefer.pick(versions);
    final sourceId = chosen?.id ?? item.id;
    // `static=true` asks for the original file untouched: libmpv plays
    // almost anything, so the server never has to transcode.
    final url = _u(path, {
      'static': true,
      'mediaSourceId': sourceId,
      'playSessionId': session,
      'deviceId': client.deviceId,
      // Browsers can't attach headers to a <video> request, so the web build
      // passes the token in the URL instead.
      if (CoreConfig.browser) (_jf ? 'ApiKey' : 'api_key'): account.token,
    });
    return PlaybackSession(
      item: item,
      url: url.toString(),
      headers: _headers,
      start: start,
      sessionId: session,
      versions: versions,
      versionId: sourceId,
    );
  }

  static MediaVersion _version(Map s) {
    final video = jList(s, 'MediaStreams').whereType<Map>().where((m) => m['Type'] == 'Video').firstOrNull;
    final range = '${video?['VideoRangeType'] ?? ''}'.toUpperCase();
    return MediaVersion(
      id: jStr(s, 'Id')!,
      name: jStr(s, 'Name'),
      height: video == null ? null : jInt(video, 'Height'),
      bitrate: jInt(s, 'Bitrate'),
      sizeBytes: jInt(s, 'Size'),
      hdr: range.contains('DOVI') ? 'Dolby Vision' : (range.contains('HDR') ? 'HDR' : null),
    );
  }

  @override
  Future<void> report(PlaybackSession s, PlaybackEvent event, Duration position) async {
    final path = switch (event) {
      PlaybackEvent.started => '/Sessions/Playing',
      PlaybackEvent.progress || PlaybackEvent.paused => '/Sessions/Playing/Progress',
      PlaybackEvent.stopped => '/Sessions/Playing/Stopped',
    };
    await _api.post(
      _u(path),
      headers: _headers,
      body: {
        'ItemId': s.item.id,
        'MediaSourceId': s.versionId ?? s.item.id,
        'PlaySessionId': s.sessionId,
        'PositionTicks': durationToTicks(position),
        'IsPaused': event == PlaybackEvent.paused,
        'CanSeek': true,
        'PlayMethod': 'DirectPlay',
      },
    );
  }

  @override
  Future<void> setProgress(MediaItem item, Duration position) async {
    final body = {'PlaybackPositionTicks': durationToTicks(position)};
    if (_jf) {
      await _api.post(_u('/UserItems/${item.id}/UserData', _user), headers: _headers, body: body);
    } else {
      await _api.post(_u('/Users/$_uid/Items/${item.id}/UserData'), headers: _headers, body: body);
    }
  }

  @override
  Future<void> setPlayed(MediaItem item, bool played) async {
    final uri = _jf ? _u('/UserPlayedItems/${item.id}', _user) : _u('/Users/$_uid/PlayedItems/${item.id}');
    played ? await _api.post(uri, headers: _headers) : await _api.delete(uri, headers: _headers);
  }

  // --------------------------------------------------------------- parsing

  String? _image(String? itemId, String type, String? tag, int maxWidth) {
    if (itemId == null || tag == null) return null;
    final path = type == 'Backdrop' ? '/Items/$itemId/Images/Backdrop/0' : '/Items/$itemId/Images/$type';
    return _u(path, {'tag': tag, 'maxWidth': maxWidth, 'quality': 90}).toString();
  }

  static StreamInfo? _streamInfo(List streams) {
    final video = streams.whereType<Map>().where((s) => s['Type'] == 'Video').firstOrNull;
    final audio = streams.whereType<Map>().where((s) => s['Type'] == 'Audio').firstOrNull;
    if (video == null && audio == null) return null;
    final range = '${video?['VideoRangeType'] ?? video?['VideoRange'] ?? ''}'.toUpperCase();
    final hdr = range.contains('DOVI')
        ? 'Dolby Vision'
        : range.contains('HDR10PLUS') || range.contains('HDR10+')
        ? 'HDR10+'
        : range.contains('HLG')
        ? 'HLG'
        : range.contains('HDR')
        ? 'HDR10'
        : null;
    final profile = '${audio?['Profile'] ?? ''} ${audio?['DisplayTitle'] ?? ''}'.toLowerCase();
    final codec = '${audio?['Codec'] ?? ''}'.toLowerCase();
    final audioLabel = profile.contains('atmos')
        ? 'Atmos'
        : profile.contains('dts:x') || profile.contains('dts-x')
        ? 'DTS:X'
        : switch (codec) {
            'truehd' => 'TrueHD',
            'dts' => profile.contains('ma') ? 'DTS-HD MA' : 'DTS',
            'eac3' => 'Dolby Digital+',
            'ac3' => 'Dolby Digital',
            'flac' => 'FLAC',
            '' => null,
            _ => codec.toUpperCase(),
          };
    return StreamInfo(
      resolution: StreamInfo.resolutionFor(video?['Width'] as int?, video?['Height'] as int?),
      hdr: hdr,
      videoCodec: video == null ? null : '${video['Codec'] ?? ''}'.toUpperCase(),
      audio: audioLabel,
      channels: StreamInfo.channelsFor(audio?['Channels'] as int?),
    );
  }

  @visibleForTesting
  MediaItem parseItem(Map j) {
    final id = jStr(j, 'Id')!;
    final type = switch (jStr(j, 'Type')) {
      'Movie' => MediaType.movie,
      'Series' => MediaType.series,
      'Season' => MediaType.season,
      'Episode' => MediaType.episode,
      'BoxSet' => MediaType.collection,
      'Folder' || 'CollectionFolder' || 'UserView' => MediaType.folder,
      'Video' || 'MusicVideo' || 'Trailer' || 'Recording' => MediaType.video,
      'MusicAlbum' => MediaType.album,
      'MusicArtist' => MediaType.artist,
      'Audio' => MediaType.track,
      'Playlist' => MediaType.playlist,
      _ => MediaType.other,
    };
    final tags = jMap(j, 'ImageTags');
    final backdrops = jList(j, 'BackdropImageTags');
    final parentBackdrops = jList(j, 'ParentBackdropImageTags');
    final ud = jMap(j, 'UserData');

    final primary = _image(id, 'Primary', jStr(tags, 'Primary'), type == MediaType.episode ? 640 : 480);
    final seriesPoster = _image(jStr(j, 'SeriesId'), 'Primary', jStr(j, 'SeriesPrimaryImageTag'), 480);
    final backdrop = backdrops.isNotEmpty
        ? _image(id, 'Backdrop', backdrops.first.toString(), 1920)
        : _image(
            jStr(j, 'ParentBackdropItemId'),
            'Backdrop',
            parentBackdrops.isNotEmpty ? parentBackdrops.first.toString() : null,
            1920,
          );
    final thumb =
        _image(id, 'Thumb', jStr(tags, 'Thumb'), 640) ??
        _image(jStr(j, 'ParentThumbItemId'), 'Thumb', jStr(j, 'ParentThumbImageTag'), 640);
    final logo =
        _image(id, 'Logo', jStr(tags, 'Logo'), 800) ??
        _image(jStr(j, 'ParentLogoItemId'), 'Logo', jStr(j, 'ParentLogoImageTag'), 800);

    return MediaItem(
      accountId: account.id,
      id: id,
      type: type,
      title: jStr(j, 'Name') ?? '',
      overview: jStr(j, 'Overview'),
      year: jInt(j, 'ProductionYear'),
      runtime: j['RunTimeTicks'] == null ? null : ticksToDuration(j['RunTimeTicks'] as num),
      communityRating: jDouble(j, 'CommunityRating'),
      officialRating: jStr(j, 'OfficialRating'),
      // Episodes: the primary image is a 16:9 still, so the poster is the
      // series poster and the still becomes the landscape thumb.
      posterUrl: type == MediaType.episode ? (seriesPoster ?? primary) : primary,
      thumbUrl: type == MediaType.episode ? (primary ?? thumb) : thumb,
      backdropUrl: backdrop,
      logoUrl: logo,
      resumePosition: ticksToDuration(ud['PlaybackPositionTicks'] as num?),
      played: ud['Played'] == true,
      unplayedCount: jInt(ud, 'UnplayedItemCount'),
      lastPlayed: jDate(ud, 'LastPlayedDate'),
      seriesId: jStr(j, 'SeriesId'),
      seriesTitle: jStr(j, 'SeriesName'),
      serverName: account.serverName,
      providerIds: {
        for (final e in jMap(j, 'ProviderIds').entries)
          if (e.value != null && '${e.value}'.isNotEmpty) '${e.key}'.toLowerCase(): '${e.value}',
      },
      people: [
        for (final p in jList(j, 'People').whereType<Map>())
          Person(
            name: jStr(p, 'Name') ?? '',
            role: jStr(p, 'Role'),
            kind: switch (jStr(p, 'Type')) {
              'Actor' || 'GuestStar' => PersonKind.actor,
              'Director' => PersonKind.director,
              'Writer' => PersonKind.writer,
              _ => PersonKind.other,
            },
            imageUrl: _image(jStr(p, 'Id'), 'Primary', jStr(p, 'PrimaryImageTag'), 240),
          ),
      ],
      stream: _streamInfo(jList(j, 'MediaStreams')),
      tagline: jList(j, 'Taglines').isEmpty ? null : '${jList(j, 'Taglines').first}',
      seasonId: jStr(j, 'SeasonId'),
      seasonNumber: type == MediaType.season ? jInt(j, 'IndexNumber') : jInt(j, 'ParentIndexNumber'),
      episodeNumber: type == MediaType.episode ? jInt(j, 'IndexNumber') : null,
      genres: jList(j, 'Genres').map((e) => e.toString()).toList(),
      added: jDate(j, 'DateCreated'),
    );
  }
}

// ------------------------------------------------------------------ sign-in

class EmbyFamilyProbe {
  const EmbyFamilyProbe({
    required this.kind,
    required this.baseUrl,
    required this.serverName,
    required this.serverId,
    required this.version,
  });

  final ServerKind kind;
  final String baseUrl;
  final String serverName;
  final String serverId;
  final String version;
}

class QuickConnectCode {
  const QuickConnectCode(this.code, this.secret);

  final String code;
  final String secret;
}

/// Finds out whether a URL is Jellyfin or Emby and signs in.
class EmbyFamilyAuth {
  EmbyFamilyAuth(this.client, [Api? api]) : _api = api ?? Api();

  final ClientInfo client;
  final Api _api;

  Future<EmbyFamilyProbe> probe(String input) async {
    final roots = serverUrlCandidates(input);
    if (roots.isEmpty) throw ApiException('Enter the server address.');
    ApiException? firstError;
    for (final root in roots) {
      for (final base in [root, '$root/emby']) {
        try {
          final reply = await _api.fetch(
            'GET',
            Uri.parse('$base/System/Info/Public'),
            timeout: const Duration(seconds: 8),
          );
          final info = reply.body;
          if (info is! Map || info['Id'] == null) continue;
          // Keep the address that actually answered, so a server that
          // redirects http to https is saved as https.
          final path = reply.url.path;
          final suffix = path.endsWith('/System/Info/Public')
              ? path.substring(0, path.length - '/System/Info/Public'.length)
              : '';
          final product = jStr(info, 'ProductName') ?? '';
          return EmbyFamilyProbe(
            kind: product.toLowerCase().contains('jellyfin') ? ServerKind.jellyfin : ServerKind.emby,
            baseUrl: '${reply.url.origin}$suffix',
            serverName: jStr(info, 'ServerName') ?? 'Media server',
            serverId: jStr(info, 'Id')!,
            version: jStr(info, 'Version') ?? '',
          );
        } on ApiException catch (e) {
          firstError ??= e;
        }
      }
    }
    throw firstError ?? ApiException("That address doesn't look like a Jellyfin or Emby server.");
  }

  Map<String, String> _headers(ServerKind kind) => EmbyFamilyServer.authHeaders(kind, client, null);

  Future<ServerAccount> signIn(EmbyFamilyProbe server, String username, String password) async {
    final json = await _api.post(
      Uri.parse('${server.baseUrl}/Users/AuthenticateByName'),
      headers: _headers(server.kind),
      body: {'Username': username, 'Pw': password},
    );
    return _account(server, expectMap(json, 'the sign-in'));
  }

  Future<bool> quickConnectEnabled(EmbyFamilyProbe server) async {
    if (server.kind != ServerKind.jellyfin) return false;
    try {
      return await _api.get(Uri.parse('${server.baseUrl}/QuickConnect/Enabled')) == true;
    } on ApiException {
      return false;
    }
  }

  Future<QuickConnectCode> startQuickConnect(EmbyFamilyProbe server) async {
    final json = expectMap(
      await _api.post(Uri.parse('${server.baseUrl}/QuickConnect/Initiate'), headers: _headers(server.kind)),
      'Quick Connect',
    );
    return QuickConnectCode(jStr(json, 'Code')!, jStr(json, 'Secret')!);
  }

  /// Returns the account once the code has been approved, otherwise null.
  Future<ServerAccount?> checkQuickConnect(EmbyFamilyProbe server, QuickConnectCode code) async {
    final state = expectMap(
      await _api.get(
        buildUri(server.baseUrl, '/QuickConnect/Connect', {'secret': code.secret}),
        headers: _headers(server.kind),
      ),
      'Quick Connect',
    );
    if (state['Authenticated'] != true) return null;
    final json = await _api.post(
      Uri.parse('${server.baseUrl}/Users/AuthenticateWithQuickConnect'),
      headers: _headers(server.kind),
      body: {'Secret': code.secret},
    );
    return _account(server, expectMap(json, 'the sign-in'));
  }

  ServerAccount _account(EmbyFamilyProbe server, Map json) {
    final user = jMap(json, 'User');
    return ServerAccount(
      kind: server.kind,
      serverId: jStr(json, 'ServerId') ?? server.serverId,
      serverName: server.serverName,
      baseUrl: server.baseUrl,
      userId: jStr(user, 'Id') ?? '',
      userName: jStr(user, 'Name') ?? '',
      token: jStr(json, 'AccessToken') ?? '',
    );
  }
}
