import 'package:flutter_test/flutter_test.dart';
import 'package:mediafy/core/for_you.dart';
import 'package:mediafy/core/models.dart';
import 'package:mediafy/core/profiles.dart';

MediaItem movie(
  String id,
  String title, {
  String account = 'a',
  List<String> genres = const [],
  double rating = 7,
  bool played = false,
  Duration resume = Duration.zero,
  DateTime? lastPlayed,
  String? imdb,
  int runtime = 110,
}) => MediaItem(
  accountId: account,
  id: id,
  type: MediaType.movie,
  title: title,
  year: 2024,
  genres: genres,
  communityRating: rating,
  played: played,
  resumePosition: resume,
  runtime: Duration(minutes: runtime),
  lastPlayed: lastPlayed,
  providerIds: {'imdb': ?imdb},
  serverName: account == 'a' ? 'Home' : 'Cabin',
);

void main() {
  final now = DateTime(2026, 12, 1, 20);

  test('learns taste from history and ranks matching titles first', () {
    final page = buildForYou([
      ServerSnapshot(
        serverName: 'Home',
        history: [
          movie('h1', 'Space One', genres: ['Sci-Fi'], played: true, lastPlayed: DateTime(2026, 11, 30)),
          movie('h2', 'Space Two', genres: ['Sci-Fi', 'Drama'], played: true, lastPlayed: DateTime(2026, 11, 29)),
        ],
        pool: [
          movie('p1', 'Rom Com', genres: ['Comedy'], rating: 8.5),
          movie('p2', 'Star Drift', genres: ['Sci-Fi'], rating: 7.0),
          movie('p3', 'Quiet Drama', genres: ['Drama'], rating: 7.2),
          movie('p4', 'Western', genres: ['Western'], rating: 6.5),
          movie('h1', 'Space One', genres: ['Sci-Fi']), // already watched: never suggested
        ],
      ),
    ], now: now);
    final picks = page.rows.firstWhere((r) => r.title == 'Top picks for you');
    expect(picks.subtitle, 'Based on Sci-Fi and Drama');
    expect(picks.items.first.title, 'Star Drift');
    expect(picks.items.map((i) => i.title), isNot(contains('Space One')));
  });

  test('the same film on two servers is one card, keeping the copy with progress', () {
    final page = buildForYou([
      ServerSnapshot(
        serverName: 'Home',
        resume: [movie('x1', 'Shared', imdb: 'tt1', lastPlayed: now)],
      ),
      ServerSnapshot(
        serverName: 'Cabin',
        resume: [
          movie('y9', 'Shared', account: 'b', imdb: 'tt1', resume: const Duration(minutes: 30), lastPlayed: now),
        ],
      ),
    ], now: now);
    final row = page.rows.firstWhere((r) => r.title == 'Continue watching');
    expect(row.items, hasLength(1));
    expect(row.items.single.accountId, 'b', reason: 'the copy with a resume point leads');
    expect(row.items.single.alsoOn.single.accountId, 'a');
  });

  test('"Because you watched" rows come from the seeds, minus what was seen', () {
    final seed = movie('s', 'Seed Film', genres: ['Thriller'], played: true, lastPlayed: now);
    final page = buildForYou([
      ServerSnapshot(
        serverName: 'Home',
        history: [seed],
        seeds: [
          (seed, [movie('a1', 'Alike 1'), movie('a2', 'Alike 2'), movie('a3', 'Alike 3'), seed]),
        ],
      ),
    ], now: now);
    final row = page.rows.firstWhere((r) => r.title == 'Because you watched Seed Film');
    expect(row.items.map((i) => i.title), ['Alike 1', 'Alike 2', 'Alike 3']);
  });

  test('evening brings a short-movies row; a server that failed is reported, not fatal', () {
    final page = buildForYou([
      ServerSnapshot(serverName: 'Home', pool: [for (var i = 0; i < 6; i++) movie('q$i', 'Short $i', runtime: 90)]),
      ServerSnapshot(serverName: 'Cabin', problem: 'Cabin: offline'),
    ], now: now);
    expect(page.rows.map((r) => r.title), contains('Short on time tonight?'));
    expect(page.problems, ['Cabin: offline']);
    expect(page.featured, isNotEmpty);
  });

  test('a show you are partway through is not suggested again', () {
    const ep = MediaItem(
      accountId: 'a',
      id: 'e1',
      type: MediaType.episode,
      title: 'Pilot',
      seriesTitle: 'Undertow',
      seasonNumber: 1,
      episodeNumber: 1,
      played: true,
    );
    const show = MediaItem(accountId: 'a', id: 's1', type: MediaType.series, title: 'Undertow', communityRating: 9);
    final page = buildForYou([
      ServerSnapshot(
        serverName: 'Home',
        history: [ep],
        pool: [show, for (var i = 0; i < 5; i++) movie('m$i', 'Movie $i')],
      ),
    ], now: now);
    final picks = page.rows.firstWhere((r) => r.title.startsWith('Top'));
    expect(picks.items.map((i) => i.title), isNot(contains('Undertow')));
  });

  test('Not for me hides a title; Love it pulls its genres up', () {
    final pool = [
      movie('w1', 'Western One', genres: ['Western'], rating: 6.0),
      movie('c1', 'Comedy One', genres: ['Comedy'], rating: 8.0),
      movie('c2', 'Comedy Two', genres: ['Comedy'], rating: 7.9),
      movie('d1', 'Drama One', genres: ['Drama'], rating: 7.0),
      movie('d2', 'Drama Two', genres: ['Drama'], rating: 6.9),
    ];
    final page = buildForYou(
      [ServerSnapshot(serverName: 'Home', pool: pool)],
      now: now,
      hidden: {pool[1].matchKey},
      lovedGenres: {'Western': 2},
    );
    final picks = page.rows.firstWhere((r) => r.title.startsWith('Top'));
    expect(picks.items.first.title, 'Western One');
    expect(picks.items.map((i) => i.title), isNot(contains('Comedy One')));
  });

  test('kids profiles only see family ratings', () {
    const kids = ContentFilter(kids: true);
    MediaItem rated(String? r, {MediaType type = MediaType.movie}) =>
        MediaItem(accountId: 'a', id: '$r', type: type, title: 'T', officialRating: r);
    expect(kids.allows(rated('PG')), isTrue);
    expect(kids.allows(rated('TV-Y7')), isTrue);
    expect(kids.allows(rated('PG-13')), isFalse);
    expect(kids.allows(rated('R')), isFalse);
    expect(kids.allows(rated(null)), isFalse, reason: 'unrated movies are hidden to be safe');
    expect(kids.allows(rated(null, type: MediaType.episode)), isTrue);
    expect(const ContentFilter().allows(rated('R')), isTrue);
  });
}
