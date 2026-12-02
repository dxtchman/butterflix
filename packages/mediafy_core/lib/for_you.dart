import 'dart:math';

import 'models.dart';

/// What one server told us, gathered for the For You page.
class ServerSnapshot {
  ServerSnapshot({
    required this.serverName,
    this.resume = const [],
    this.next = const [],
    this.latest = const [],
    this.history = const [],
    this.pool = const [],
    this.seeds = const [],
    this.problem,
  });

  final String serverName;
  final List<MediaItem> resume;
  final List<MediaItem> next;
  final List<(MediaLibrary, List<MediaItem>)> latest;

  /// Recently watched, newest first. Episodes carry their series' genres
  /// when the loader could find them.
  final List<MediaItem> history;

  /// Unwatched movies and shows.
  final List<MediaItem> pool;

  /// Recently watched titles with the server's "similar" list for each.
  final List<(MediaItem, List<MediaItem>)> seeds;
  final String? problem;
}

class HomeData {
  const HomeData({required this.featured, required this.rows, required this.problems, this.catalog = const []});

  final List<MediaItem> featured;

  /// Every movie and show seen while building the page (merged), used for
  /// artwork elsewhere, e.g. genre tiles.
  final List<MediaItem> catalog;
  final List<HomeRow> rows;

  /// One line per server that failed to load, shown above the rows.
  final List<String> problems;
}

/// Builds the For You page from every server's snapshot. Pure: same input,
/// same page, so it is easy to test and reason about.
///
/// Everything is merged across servers first (the same film on two servers
/// is one card), then scored against a taste profile learned from what you
/// watched recently: genre weights, decaying with age, plus rating and
/// freshness. Each row says why it is there.
HomeData buildForYou(
  List<ServerSnapshot> snaps, {
  DateTime? now,
  Set<String> hidden = const {},
  Map<String, int> lovedGenres = const {},
}) {
  final clock = now ?? DateTime.now();

  final resume = mergeAcrossServers(
    snaps.expand((s) => s.resume).toList()
      ..sort((a, b) => (b.lastPlayed ?? DateTime(0)).compareTo(a.lastPlayed ?? DateTime(0))),
  );
  final resumeKeys = resume.map((i) => i.matchKey).toSet();
  final next = mergeAcrossServers(snaps.expand((s) => s.next)).where((i) => !resumeKeys.contains(i.matchKey)).toList();

  final history = mergeAcrossServers(
    snaps.expand((s) => s.history).toList()
      ..sort((a, b) => (b.lastPlayed ?? DateTime(0)).compareTo(a.lastPlayed ?? DateTime(0))),
  );
  final watched = {...history.map((i) => i.matchKey), ...resumeKeys};

  // Shows you're partway through live in Continue watching / Next up, not
  // in the suggestions.
  String norm(String? s) => (s ?? '').toLowerCase().replaceAll(RegExp(r'[^a-z0-9]'), '');
  final inProgressShows = {
    for (final e in [...history, ...resume, ...next])
      if (e.type == MediaType.episode && e.seriesTitle != null) norm(e.seriesTitle),
  };
  bool fresh(MediaItem m) =>
      !watched.contains(m.matchKey) &&
      !hidden.contains(m.matchKey) &&
      !(m.type == MediaType.series && inProgressShows.contains(norm(m.title)));

  // ---- taste profile: genre -> weight in 0..1
  final taste = <String, double>{};
  for (final (i, item) in history.indexed) {
    final w = 1 / (1 + i * 0.15);
    for (final g in item.genres) {
      taste[g] = (taste[g] ?? 0) + w;
    }
  }
  for (final item in resume) {
    for (final g in item.genres) {
      taste[g] = (taste[g] ?? 0) + 0.8;
    }
  }
  // "Love it" counts for more than a single watch.
  lovedGenres.forEach((g, n) => taste[g] = (taste[g] ?? 0) + 1.5 * n);
  final top = taste.values.fold<double>(0, max);
  if (top > 0) taste.updateAll((_, v) => v / top);
  final favouriteGenres = (taste.entries.toList()..sort((a, b) => b.value.compareTo(a.value)))
      .map((e) => e.key)
      .toList();
  final hasTaste = favouriteGenres.isNotEmpty;

  double affinity(MediaItem m) {
    if (m.genres.isEmpty || !hasTaste) return 0;
    final ws = m.genres.map((g) => taste[g] ?? 0).toList()..sort((a, b) => b.compareTo(a));
    // Strongest two genres count most; a long genre list isn't a bonus.
    return ((ws.first + (ws.length > 1 ? ws[1] * 0.5 : 0)) / 1.5).clamp(0.0, 1.0);
  }

  double score(MediaItem m) {
    final rating = (m.communityRating ?? 6.0) / 10;
    final age = m.added == null ? 999 : clock.difference(m.added!).inDays;
    final fresh = age < 0 ? 0.0 : (age <= 60 ? 1 - age / 60 : 0.0);
    return hasTaste ? 0.55 * affinity(m) + 0.35 * rating + 0.10 * fresh : 0.75 * rating + 0.25 * fresh;
  }

  final pool = mergeAcrossServers(snaps.expand((s) => s.pool)).where(fresh).toList();
  final ranked = [...pool]..sort((a, b) => score(b).compareTo(score(a)));

  // Similar lists come from one server each; swap in the merged copy (with
  // its other-server copies) wherever the title is known.
  final known = <String, MediaItem>{for (final m in pool) m.matchKey: m};
  MediaItem canonical(MediaItem m) => known[m.matchKey] ?? m;

  final rows = <HomeRow>[];
  final used = <String>{};
  void add(String title, List<MediaItem> items, {String? subtitle, RowShape shape = RowShape.poster, int min = 4}) {
    final unique = <String>{};
    final list = items.where((i) => unique.add(i.matchKey)).take(24).toList();
    if (list.length < min) return;
    rows.add(HomeRow(title: title, subtitle: subtitle, items: list, shape: shape));
    used.addAll(list.take(8).map((i) => i.matchKey));
  }

  if (resume.isNotEmpty) {
    rows.add(HomeRow(title: 'Continue watching', items: resume, shape: RowShape.landscape, showProgress: true));
  }
  if (next.isNotEmpty) rows.add(HomeRow(title: 'Next up', items: next, shape: RowShape.landscape));

  add(
    hasTaste ? 'Top picks for you' : 'Top rated on your servers',
    ranked.take(20).toList(),
    subtitle: hasTaste ? 'Based on ${favouriteGenres.take(2).join(' and ')}' : null,
  );

  // "Because you watched" rows are built when placed, so each one skips
  // titles already shown higher up the page.
  final seedQueue = <(MediaItem, List<MediaItem>)>[];
  final seenSeeds = <String>{};
  for (final (seed, similar) in snaps.expand((s) => s.seeds)) {
    if (!seenSeeds.add(seed.matchKey)) continue;
    seedQueue.add((seed, mergeAcrossServers(similar).where(fresh).map(canonical).toList()));
  }
  void because() {
    while (seedQueue.isNotEmpty) {
      final (seed, items) = seedQueue.removeAt(0);
      final before = rows.length;
      add('Because you watched ${seed.cardTitle}', items.where((m) => !used.contains(m.matchKey)).toList(), min: 3);
      if (rows.length > before) return;
    }
  }

  final latest = mergeAcrossServers(
    snaps.expand((s) => s.latest).where((e) => e.$1.kind != LibraryKind.music).expand((e) => e.$2).toList()
      ..sort((a, b) => (b.added ?? DateTime(0)).compareTo(a.added ?? DateTime(0))),
  );
  final music = mergeAcrossServers(
    snaps.expand((s) => s.latest).where((e) => e.$1.kind == LibraryKind.music).expand((e) => e.$2),
  );

  because();
  add('Recently added', latest, subtitle: snaps.length > 1 ? 'New on all your servers' : null);
  if (favouriteGenres.isNotEmpty) {
    final g = favouriteGenres.first;
    add(
      '$g for you',
      ranked.where((m) => m.genres.contains(g) && !used.contains(m.matchKey)).toList(),
      subtitle: 'You watch a lot of $g',
    );
  }
  because();
  add(
    'Hidden gems',
    pool.where((m) => (m.communityRating ?? 0) >= 7.5 && !used.contains(m.matchKey)).toList()
      ..sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0)),
    subtitle: 'Highly rated, not watched yet',
  );
  if (favouriteGenres.length > 1) {
    final g = favouriteGenres[1];
    add('More $g', ranked.where((m) => m.genres.contains(g) && !used.contains(m.matchKey)).toList());
  }
  final evening = clock.hour >= 17 || clock.hour < 2;
  add(
    evening ? 'Short on time tonight?' : 'Under 100 minutes',
    ranked
        .where((m) => m.type == MediaType.movie && m.runtime != null && m.runtime! <= const Duration(minutes: 100))
        .toList(),
    subtitle: evening ? 'Movies under 100 minutes' : null,
  );
  because();
  add(
    'Watch it again',
    history.where((m) => m.type == MediaType.movie && (m.communityRating ?? 0) >= 7.5).toList(),
    subtitle: 'Favourites from your history',
  );
  if (kMusicEnabled) add('New music', music, shape: RowShape.square);

  // Hero: the best-scoring picks that have big artwork.
  final heroPool = ranked.isNotEmpty
      ? ranked
      : latest.where((m) => m.type == MediaType.movie || m.type == MediaType.series).toList();
  final withArt = heroPool.where((m) => m.backdropUrl != null).take(6).toList();

  return HomeData(
    featured: withArt.length >= 3 ? withArt : heroPool.take(6).toList(),
    rows: rows,
    problems: [
      for (final s in snaps)
        if (s.problem != null) s.problem!,
    ],
    catalog: mergeAcrossServers([...ranked, ...latest, ...history.where((m) => m.type != MediaType.episode)]),
  );
}
