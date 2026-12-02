import 'config.dart';
import 'media_server.dart';
import 'models.dart';

/// Finds [item] on another server: by external ids / title + year for
/// films and shows, by show + season + episode number for episodes.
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
          CoreConfig.log('Sync to ${s.account.serverName} failed: $e');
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
        CoreConfig.log('Sync to ${s.account.serverName} failed: $e');
      }
    }),
  );
}
