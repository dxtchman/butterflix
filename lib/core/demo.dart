import 'media_server.dart';
import 'models.dart';

/// A small offline library with made-up titles, so the themes can be tried
/// before any server is added. Artwork is drawn by the app (no images).
class DemoServer implements MediaServer {
  DemoServer([ServerAccount? account]) : account = account ?? demoAccount;

  static const demoAccount = ServerAccount(
    kind: ServerKind.demo,
    serverId: 'demo',
    serverName: 'Demo library',
    baseUrl: '',
    userId: 'demo',
    userName: 'Guest',
  );

  @override
  final ServerAccount account;

  static const _movies = [
    (
      'm1',
      'The Lighthouse Keeper',
      2024,
      118,
      7.9,
      'PG-13',
      'Drama, Mystery',
      'A retired sailor takes a job at a remote lighthouse and finds a logbook that describes storms before they happen.',
    ),
    (
      'm2',
      'Neon Harbor',
      2023,
      104,
      7.2,
      'R',
      'Thriller, Sci-Fi',
      'In a port city that never sleeps, a courier carrying an unmarked case has eight hours to find out who sent it.',
    ),
    (
      'm3',
      'Paper Planets',
      2025,
      96,
      8.1,
      'PG',
      'Animation, Family',
      'Two siblings fold a paper rocket that actually flies, and spend one summer charting a galaxy in their backyard.',
    ),
    (
      'm4',
      'Low Tide',
      2022,
      111,
      6.8,
      'PG-13',
      'Drama',
      'A marine biologist returns to her hometown as the bay that defined it begins to disappear.',
    ),
    (
      'm5',
      'Last Train to Solenne',
      2024,
      127,
      7.6,
      'PG-13',
      'Adventure, Romance',
      'Strangers share a sleeper car across the mountains on the final run of a railway line about to close.',
    ),
    (
      'm6',
      'Static',
      2021,
      99,
      6.5,
      'R',
      'Horror',
      'A late-night radio host starts receiving calls from listeners who say they are tuning in from next week.',
    ),
    (
      'm7',
      'Golden Hour',
      2025,
      108,
      7.4,
      'PG',
      'Comedy',
      'A wedding photographer gets one day to shoot three weddings in three towns, and the cars keep breaking down.',
    ),
    (
      'm8',
      'Glass Garden',
      2023,
      121,
      8.3,
      'PG-13',
      'Sci-Fi, Drama',
      'The last botanist on an orbital greenhouse must decide which plants make the journey home.',
    ),
    (
      'm9',
      'Fault Lines',
      2022,
      115,
      7.0,
      'R',
      'Crime, Thriller',
      'A seismologist notices a pattern in small quakes and realises someone is digging under the city.',
    ),
    (
      'm10',
      'Northern Lights',
      2024,
      93,
      7.8,
      'G',
      'Documentary',
      'A year above the Arctic Circle, following the people who chase the aurora for a living.',
    ),
    (
      'm11',
      'Orbit of Small Things',
      2025,
      102,
      7.7,
      'PG',
      'Sci-Fi, Family',
      'A schoolteacher on a mining station builds a telescope out of salvage and spots something heading their way.',
    ),
    (
      'm12',
      'The Quiet Floor',
      2023,
      95,
      7.1,
      'PG-13',
      'Thriller, Mystery',
      'Night staff at a city archive notice that one floor is never on the building plans.',
    ),
    (
      'm13',
      'Saltwater Choir',
      2022,
      113,
      7.9,
      'PG',
      'Drama, Music',
      'A fishing village choir enters a national competition to save their harbour.',
    ),
    (
      'm14',
      'Second Sunrise',
      2024,
      121,
      8.0,
      'PG-13',
      'Sci-Fi, Drama',
      'After a failed launch, an astronaut wakes up a year later and nobody will tell her what happened.',
    ),
    (
      'm15',
      'Dinner for Nine',
      2025,
      97,
      6.9,
      'PG-13',
      'Comedy',
      "A chef agrees to cater her ex-husband's engagement party, with predictable results.",
    ),
    (
      'm16',
      'Iron Valley',
      2021,
      118,
      7.3,
      'R',
      'Western, Drama',
      'A retired marshal is pulled back into the valley he swore he would never see again.',
    ),
  ];

  static const _shows = [
    (
      's1',
      'Signal & Noise',
      2023,
      'TV-14',
      'Drama, Sci-Fi',
      'A team of radio astronomers picks up a repeating message, and the world argues about whether to answer.',
      2,
      6,
    ),
    (
      's2',
      'Small Kitchen',
      2024,
      'TV-PG',
      'Comedy',
      'Four friends open a twelve-seat restaurant with no money, no plan and one very old oven.',
      1,
      8,
    ),
    (
      's3',
      'Undertow',
      2022,
      'TV-MA',
      'Crime, Drama',
      'A coastal detective reopens a decades-old disappearance after a boat washes ashore.',
      3,
      5,
    ),
  ];

  late final List<MediaItem> _allMovies = [
    for (final (i, m) in _movies.indexed)
      MediaItem(
        accountId: account.id,
        id: m.$1,
        type: MediaType.movie,
        title: m.$2,
        year: m.$3,
        runtime: Duration(minutes: m.$4),
        communityRating: m.$5,
        officialRating: m.$6,
        genres: m.$7.split(', '),
        overview: m.$8,
        resumePosition: i == 1 ? const Duration(minutes: 41) : (i == 4 ? const Duration(minutes: 88) : Duration.zero),
        // A watch history that leans Sci-Fi and Drama, so For You has a taste to learn.
        played: const {6, 7, 13}.contains(i),
        lastPlayed: switch (i) {
          7 => DateTime(2026, 11, 30),
          13 => DateTime(2026, 11, 27),
          6 => DateTime(2026, 11, 20),
          1 || 4 => DateTime(2026, 11, 29),
          _ => null,
        },
        added: DateTime(2026, 11, 28).subtract(Duration(days: i * 3)),
        serverName: account.serverName,
        providerIds: {'demo': m.$1},
      ),
  ];

  late final List<MediaItem> _allShows = [
    for (final s in _shows)
      MediaItem(
        accountId: account.id,
        id: s.$1,
        type: MediaType.series,
        title: s.$2,
        year: s.$3,
        officialRating: s.$4,
        genres: s.$5.split(', '),
        overview: s.$6,
        communityRating: 8.0,
        unplayedCount: s.$7 * s.$8 - 3,
        serverName: account.serverName,
        providerIds: {'demo': s.$1},
      ),
  ];

  List<MediaItem> _seasons(MediaItem show) {
    final count = _shows.firstWhere((s) => s.$1 == show.id).$7;
    return [
      for (var n = 1; n <= count; n++)
        MediaItem(
          accountId: account.id,
          id: '${show.id}-s$n',
          type: MediaType.season,
          title: 'Season $n',
          seriesId: show.id,
          seriesTitle: show.title,
          seasonNumber: n,
          year: (show.year ?? 2024) + n - 1,
        ),
    ];
  }

  List<MediaItem> _episodes(MediaItem season) {
    final show = _allShows.firstWhere((s) => s.id == season.seriesId);
    final count = _shows.firstWhere((s) => s.$1 == show.id).$8;
    final n = season.seasonNumber ?? 1;
    const names = [
      'Pilot',
      'First Contact',
      'The Long Night',
      'Crossing',
      'Old Friends',
      'Static',
      'Homecoming',
      'Finale',
    ];
    return [
      for (var e = 1; e <= count; e++)
        MediaItem(
          accountId: account.id,
          id: '${season.id}-e$e',
          type: MediaType.episode,
          title: e == count ? 'Finale' : names[(e - 1) % names.length],
          seriesId: show.id,
          seriesTitle: show.title,
          seasonId: season.id,
          seasonNumber: n,
          episodeNumber: e,
          runtime: Duration(minutes: 42 + e % 3 * 4),
          overview: 'Episode $e of season $n of ${show.title}.',
          played: n == 1 && e <= 2,
          resumePosition: n == 1 && e == 3 ? const Duration(minutes: 17) : Duration.zero,
          lastPlayed: n == 1 && e <= 2 ? DateTime(2026, 11, 26, 20 + e) : null,
          serverName: account.serverName,
        ),
    ];
  }

  late final _libraries = [
    MediaLibrary(
      accountId: account.id,
      id: 'movies',
      title: 'Movies',
      kind: LibraryKind.movies,
      serverName: account.serverName,
    ),
    MediaLibrary(
      accountId: account.id,
      id: 'shows',
      title: 'Shows',
      kind: LibraryKind.shows,
      serverName: account.serverName,
    ),
  ];

  @override
  Future<List<MediaLibrary>> libraries() async => _libraries;

  @override
  Future<List<MediaItem>> continueWatching() async => [
    ..._allMovies.where((m) => m.progress != null),
    _episodes(_seasons(_allShows.first).first)[2],
  ];

  @override
  Future<List<MediaItem>> nextUp() async => [
    _episodes(_seasons(_allShows[1]).first)[0],
    _episodes(_seasons(_allShows[2]).last)[0],
  ];

  @override
  Future<List<MediaItem>> latest(MediaLibrary library) async => library.id == 'movies' ? _allMovies : _allShows;

  @override
  Future<Paged<MediaItem>> libraryItems(
    MediaLibrary library, {
    int start = 0,
    int limit = 60,
    LibrarySort sort = LibrarySort.title,
    bool unwatchedOnly = false,
  }) async {
    final all = [...(library.id == 'movies' ? _allMovies : _allShows)];
    if (unwatchedOnly) all.removeWhere((m) => m.played);
    switch (sort) {
      case LibrarySort.title:
        all.sort((a, b) => a.title.compareTo(b.title));
      case LibrarySort.added:
        all.sort((a, b) => (b.added ?? DateTime(0)).compareTo(a.added ?? DateTime(0)));
      case LibrarySort.year:
        all.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
      case LibrarySort.rating:
        all.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
    }
    return Paged(all.skip(start).take(limit).toList(), all.length);
  }

  static const _cast = [
    'Maya Okafor',
    'Daniel Reyes',
    'Sofia Lindqvist',
    'Tom Haverford',
    'Priya Nair',
    'Jonas Weber',
    'Amara Cole',
    'Luis Moreno',
    'Hana Sato',
    'Ezra Blake',
  ];
  static const _roles = ['Lead', 'Friend', 'Rival', 'Mentor', 'Detective', 'Captain', 'Neighbour', 'Doctor'];

  /// Full record: cast, crew and file details, made up but stable.
  MediaItem _detailed(MediaItem m) {
    final seed = m.id.codeUnits.fold<int>(0, (a, c) => a + c);
    return MediaItem(
      accountId: m.accountId,
      id: m.id,
      type: m.type,
      title: m.title,
      overview: m.overview,
      year: m.year,
      runtime: m.runtime,
      communityRating: m.communityRating,
      officialRating: m.officialRating,
      resumePosition: m.resumePosition,
      played: m.played,
      genres: m.genres,
      unplayedCount: m.unplayedCount,
      lastPlayed: m.lastPlayed,
      added: m.added,
      serverName: m.serverName,
      providerIds: m.providerIds,
      seriesId: m.seriesId,
      seriesTitle: m.seriesTitle,
      seasonId: m.seasonId,
      seasonNumber: m.seasonNumber,
      episodeNumber: m.episodeNumber,
      people: [
        for (var k = 0; k < 6; k++)
          Person(name: _cast[(seed + k * 3) % _cast.length], role: _roles[(seed + k) % _roles.length]),
        Person(name: _cast[(seed + 7) % _cast.length], role: 'Director', kind: PersonKind.director),
      ],
      stream: StreamInfo(
        resolution: seed % 3 == 0 ? '1080p' : '4K',
        hdr: seed % 3 == 0 ? null : (seed % 2 == 0 ? 'Dolby Vision' : 'HDR10'),
        videoCodec: 'HEVC',
        audio: seed % 2 == 0 ? 'Atmos' : 'Dolby Digital+',
        channels: seed % 2 == 0 ? '7.1' : '5.1',
      ),
    );
  }

  @override
  Future<List<MediaItem>> history({int limit = 40}) async {
    final watched = [
      ..._allMovies.where((m) => m.played),
      for (final show in _allShows)
        for (final season in _seasons(show)) ..._episodes(season).where((e) => e.played),
    ]..sort((a, b) => (b.lastPlayed ?? DateTime(0)).compareTo(a.lastPlayed ?? DateTime(0)));
    return watched.take(limit).toList();
  }

  @override
  Future<List<MediaItem>> unwatched({int limit = 200}) async {
    final pool = [..._allMovies.where((m) => !m.played), ..._allShows]
      ..sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
    return pool.take(limit).toList();
  }

  @override
  Future<List<MediaSegment>> segments(MediaItem item) async => item.type == MediaType.episode
      ? [
          const MediaSegment(SegmentKind.recap, Duration.zero, Duration(seconds: 45)),
          const MediaSegment(SegmentKind.intro, Duration(seconds: 60), Duration(seconds: 90)),
          if (item.runtime != null)
            MediaSegment(SegmentKind.credits, item.runtime! - const Duration(minutes: 1), item.runtime!),
        ]
      : const [];

  @override
  Future<MediaItem?> nextEpisode(MediaItem episode) async {
    final show = _allShows.where((s) => s.id == episode.seriesId).firstOrNull;
    if (show == null) return null;
    final all = [for (final season in _seasons(show)) ..._episodes(season)];
    final i = all.indexWhere((e) => e.id == episode.id);
    return i >= 0 && i + 1 < all.length ? all[i + 1] : null;
  }

  // ------------------------------------------------------------- live TV

  static const _channelNames = [
    ('1', 'Butterflix News', ['Morning Brief', 'World Today', 'Markets Hour', 'Evening Report']),
    ('2', 'Nature One', ['Ocean Worlds', 'The Long Migration', 'Night Hunters', 'Wild Coasts']),
    ('3', 'Cinema Classics', ['Glass Garden', 'Low Tide', 'Iron Valley', 'Last Train to Solenne']),
    ('4', 'Kids Fun', ['Paper Planets', 'Puzzle Pals', 'Story Time', 'Space Cadets']),
  ];
  final _timers = <RecordingTimer>[];

  List<LiveProgram> _programs(DateTime from, DateTime to) {
    final out = <LiveProgram>[];
    final dayStart = DateTime(from.year, from.month, from.day, from.hour).subtract(const Duration(hours: 1));
    for (final (number, _, shows) in _channelNames) {
      var t = dayStart;
      var i = int.parse(number);
      while (t.isBefore(to)) {
        final length = Duration(minutes: number == '3' ? 120 : (i.isEven ? 60 : 30));
        final end = t.add(length);
        if (end.isAfter(from)) {
          final id = 'p$number-${t.millisecondsSinceEpoch}';
          out.add(
            LiveProgram(
              accountId: account.id,
              id: id,
              channelId: 'ch$number',
              title: shows[i % shows.length],
              start: t,
              end: end,
              isMovie: number == '3',
              overview: 'A made-up programme for trying the guide.',
              timerId: _timers.where((x) => x.programId == id).firstOrNull?.id,
            ),
          );
        }
        t = end;
        i++;
      }
    }
    return out;
  }

  @override
  Future<List<LiveChannel>> liveChannels() async {
    final now = DateTime.now();
    final programs = _programs(now, now.add(const Duration(minutes: 1)));
    return [
      for (final (number, name, _) in _channelNames)
        LiveChannel(
          accountId: account.id,
          id: 'ch$number',
          name: name,
          number: number,
          serverName: account.serverName,
          current: programs.where((p) => p.channelId == 'ch$number' && p.isOnAt(now)).firstOrNull,
        ),
    ];
  }

  @override
  Future<List<LiveProgram>> guide(DateTime from, DateTime to) async => _programs(from, to);

  @override
  Future<PlaybackSession> playChannel(LiveChannel channel) async =>
      throw ApiException('The demo library has no tuner. Add a Jellyfin or Emby server with Live TV to watch.');

  @override
  Future<void> stopLive(PlaybackSession session) async {}

  @override
  Future<List<MediaItem>> recordings() async => const [];

  @override
  Future<List<RecordingTimer>> timers() async => List.unmodifiable(_timers);

  @override
  Future<void> record(LiveProgram program) async => _timers.add(
    RecordingTimer(
      accountId: account.id,
      id: 't${program.id}',
      title: program.title,
      programId: program.id,
      channelName: _channelNames.firstWhere((c) => 'ch${c.$1}' == program.channelId).$2,
      start: program.start,
      end: program.end,
      status: 'New',
    ),
  );

  @override
  Future<void> cancelTimer(RecordingTimer timer) async => _timers.removeWhere((t) => t.id == timer.id);

  @override
  Future<List<GenreRef>> genres() async {
    final names = {
      for (final m in [..._allMovies, ..._allShows]) ...m.genres,
    }.toList()..sort();
    return [for (final n in names) GenreRef(accountId: account.id, name: n)];
  }

  @override
  Future<List<MediaItem>> genreItems(GenreRef genre, {int limit = 300}) async =>
      [..._allMovies, ..._allShows].where((m) => m.genres.contains(genre.name)).take(limit).toList();

  @override
  Future<List<MediaItem>> similar(MediaItem item, {int limit = 20}) async {
    int shared(MediaItem m) => m.genres.where(item.genres.contains).length;
    final candidates = [..._allMovies, ..._allShows].where((m) => m.id != item.id && shared(m) > 0).toList()
      ..sort((a, b) => shared(b).compareTo(shared(a)));
    return candidates.take(limit).toList();
  }

  @override
  Future<MediaItem> item(String id) async {
    for (final m in [..._allMovies, ..._allShows]) {
      if (m.id == id) return _detailed(m);
    }
    for (final show in _allShows) {
      for (final season in _seasons(show)) {
        if (season.id == id) return season;
        for (final e in _episodes(season)) {
          if (e.id == id) return e;
        }
      }
    }
    throw ApiException('Not in the demo library.');
  }

  @override
  Future<List<MediaItem>> children(MediaItem parent) async => switch (parent.type) {
    MediaType.series => _seasons(parent),
    MediaType.season => _episodes(parent),
    _ => const [],
  };

  @override
  Future<List<MediaItem>> search(String query) async {
    final q = query.toLowerCase();
    return [..._allMovies, ..._allShows].where((m) => m.title.toLowerCase().contains(q)).toList();
  }

  @override
  Future<PlaybackSession> startPlayback(
    MediaItem item, {
    Duration start = Duration.zero,
    VersionPreference prefer = VersionPreference.best,
    String? versionId,
  }) async => throw ApiException('The demo library has no video files. Add a Jellyfin, Emby or Plex server to watch.');

  @override
  Future<void> report(PlaybackSession session, PlaybackEvent event, Duration position) async {}

  @override
  Future<void> setPlayed(MediaItem item, bool played) async {}

  @override
  Future<void> setProgress(MediaItem item, Duration position) async {}
}
