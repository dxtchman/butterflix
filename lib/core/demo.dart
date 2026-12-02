import 'media_server.dart';
import 'models.dart';

/// A small offline library with made-up titles, so the themes can be tried
/// before any server is added. Artwork is drawn by the app (no images).
class DemoServer implements MediaServer {
  DemoServer() : account = demoAccount;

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
        played: i == 6,
        added: DateTime(2026, 11, 28).subtract(Duration(days: i * 3)),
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
  }) async {
    final all = [...(library.id == 'movies' ? _allMovies : _allShows)];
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

  @override
  Future<MediaItem> item(String id) async {
    for (final m in [..._allMovies, ..._allShows]) {
      if (m.id == id) return m;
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
  Future<PlaybackSession> startPlayback(MediaItem item, {Duration start = Duration.zero}) async =>
      throw ApiException('The demo library has no video files. Add a Jellyfin, Emby or Plex server to watch.');

  @override
  Future<void> report(PlaybackSession session, PlaybackEvent event, Duration position) async {}

  @override
  Future<void> setPlayed(MediaItem item, bool played) async {}
}
