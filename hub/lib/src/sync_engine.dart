import 'dart:async';

import 'package:butterflix_core/butterflix_core.dart';

import 'db.dart';

/// Keeps watch state the same across a person's servers, whatever app the
/// watching happened in: every few minutes, each server's recent history
/// and in-progress items are compared with the same titles on the person's
/// other servers, and "watched" or a newer resume point is copied over.
class SyncEngine {
  SyncEngine(this._db, ClientInfo client, {MediaServer Function(ServerAccount)? connect})
    : _connect = connect ?? ((a) => _defaultConnect(a, client));

  final HubDb _db;
  final MediaServer Function(ServerAccount) _connect;
  Timer? _timer;
  bool _running = false;
  DateTime? lastRun;
  int lastChanges = 0;

  static MediaServer _defaultConnect(ServerAccount a, ClientInfo c) => switch (a.kind) {
    ServerKind.plex => PlexServer(a, c),
    _ => EmbyFamilyServer(a, c),
  };

  bool get enabled => _db.setting('sync.enabled') != 'false';
  int get intervalMinutes => int.tryParse(_db.setting('sync.interval') ?? '') ?? 15;

  void configure({bool? enabled, int? intervalMinutes}) {
    if (enabled != null) _db.setSetting('sync.enabled', '$enabled');
    if (intervalMinutes != null) _db.setSetting('sync.interval', '${intervalMinutes.clamp(5, 1440)}');
    start();
  }

  void start() {
    _timer?.cancel();
    if (!enabled) return;
    _timer = Timer.periodic(Duration(minutes: intervalMinutes), (_) => run());
  }

  void stop() => _timer?.cancel();

  DateTime? get nextRun => enabled && lastRun != null ? lastRun!.add(Duration(minutes: intervalMinutes)) : null;

  /// One pass over everyone. Returns how many items were changed.
  Future<int> run() async {
    if (_running) return 0;
    _running = true;
    var changes = 0;
    try {
      final accounts = {for (final a in _db.accounts()) a.id: a};
      for (final person in _db.people()) {
        final ids = (person['accountIds'] as List?)?.cast<String>() ?? accounts.keys.toList();
        final mine = [
          for (final id in ids)
            if (accounts[id] case final a? when a.kind != ServerKind.demo) a,
        ];
        // Only people on two or more different servers need syncing.
        if (mine.map((a) => '${a.kind.name}:${a.serverId}').toSet().length < 2) continue;
        changes += await _syncPerson('${person['name'] ?? 'Someone'}', mine);
      }
      lastChanges = changes;
      _db.log('sync', changes == 0 ? 'Sync: everything already matched' : 'Sync: updated $changes item(s)');
    } catch (e) {
      _db.log('error', 'Sync failed: $e');
    } finally {
      lastRun = DateTime.now();
      _running = false;
    }
    return changes;
  }

  Future<int> _syncPerson(String name, List<ServerAccount> accounts) async {
    final servers = {for (final a in accounts) a.id: _connect(a)};
    var changes = 0;
    for (final source in accounts) {
      final server = servers[source.id]!;
      final since = _db.cursor(source.id) ?? DateTime.now().subtract(const Duration(days: 7));
      List<MediaItem> recent;
      try {
        recent = [...await server.history(limit: 60), ...await server.continueWatching()]
            .where((i) => i.lastPlayed != null && i.lastPlayed!.millisecondsSinceEpoch > since.millisecondsSinceEpoch)
            .take(50)
            .toList();
      } catch (e) {
        _db.log('error', "Sync: couldn't read ${source.serverName} for $name: $e");
        continue;
      }
      var newest = since;
      for (final item in recent) {
        if (item.lastPlayed!.isAfter(newest)) newest = item.lastPlayed!;
        for (final target in accounts.where((a) => a.id != source.id && a.serverId != source.serverId)) {
          changes += await _apply(name, item, source, servers[target.id]!);
        }
      }
      _db.setCursor(source.id, newest);
    }
    return changes;
  }

  /// Copies [item]'s state to its copy on [target]. Returns 1 if changed.
  Future<int> _apply(String name, MediaItem item, ServerAccount source, MediaServer target) async {
    try {
      final copy = await findCopy(target, item);
      if (copy == null) return 0;
      final label = item.type == MediaType.episode
          ? '${item.seriesTitle} ${item.episodeLabel ?? ''}'.trim()
          : item.title;
      if (item.played && !copy.played) {
        await target.setPlayed(copy, true);
        _db.log('sync', '$name watched $label on ${source.serverName}; marked watched on ${target.account.serverName}');
        return 1;
      }
      // A newer resume point, more than a minute apart (avoids ping-pong
      // between servers that round positions differently).
      final newer = copy.lastPlayed == null || item.lastPlayed!.isAfter(copy.lastPlayed!);
      final apart = (item.resumePosition - copy.resumePosition).abs() > const Duration(minutes: 1);
      if (!item.played && !copy.played && item.resumePosition > const Duration(seconds: 30) && newer && apart) {
        await target.setProgress(copy, item.resumePosition);
        _db.log('sync', '$name: $label resumes at ${_clock(item.resumePosition)} on ${target.account.serverName} too');
        return 1;
      }
    } catch (e) {
      _db.log('error', "Sync: couldn't update ${target.account.serverName}: $e");
    }
    return 0;
  }

  static String _clock(Duration d) =>
      '${d.inHours > 0 ? '${d.inHours}:' : ''}${(d.inMinutes % 60).toString().padLeft(d.inHours > 0 ? 2 : 1, '0')}:${(d.inSeconds % 60).toString().padLeft(2, '0')}';
}
