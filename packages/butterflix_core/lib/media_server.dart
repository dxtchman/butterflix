import 'dart:convert';
import 'dart:math';

import 'config.dart';
import 'package:http/http.dart' as http;

import 'models.dart';

/// What every backend has to provide. The UI talks only to this.
abstract class MediaServer {
  ServerAccount get account;

  Future<List<MediaLibrary>> libraries();

  /// Partly watched movies and episodes, most recent first.
  Future<List<MediaItem>> continueWatching();

  /// Next unwatched episode of shows in progress.
  Future<List<MediaItem>> nextUp();

  Future<List<MediaItem>> latest(MediaLibrary library);

  Future<Paged<MediaItem>> libraryItems(
    MediaLibrary library, {
    int start = 0,
    int limit = 60,
    LibrarySort sort = LibrarySort.title,
    bool unwatchedOnly = false,
  });

  Future<MediaItem> item(String id);

  /// Seasons of a series, episodes of a season, tracks of an album, and so on.
  Future<List<MediaItem>> children(MediaItem parent);

  Future<List<MediaItem>> search(String query);

  /// Recently watched movies and episodes, newest first. Feeds For You.
  Future<List<MediaItem>> history({int limit = 40});

  /// Unwatched movies and shows, best rated first. The For You candidate pool.
  Future<List<MediaItem>> unwatched({int limit = 200});

  /// Intro / recap / credits markers for a video, if the server has any.
  Future<List<MediaSegment>> segments(MediaItem item);

  /// The episode after this one (next season included), or null.
  Future<MediaItem?> nextEpisode(MediaItem episode);

  // ---- Live TV and DVR (empty lists when the server has none)

  Future<List<LiveChannel>> liveChannels();

  /// Programmes starting before [to] and ending after [from].
  Future<List<LiveProgram>> guide(DateTime from, DateTime to);

  Future<PlaybackSession> playChannel(LiveChannel channel);

  /// Frees the tuner when live playback stops.
  Future<void> stopLive(PlaybackSession session);

  Future<List<MediaItem>> recordings();

  Future<List<RecordingTimer>> timers();

  Future<void> record(LiveProgram program);

  Future<void> cancelTimer(RecordingTimer timer);

  /// Genres used by movies and shows.
  Future<List<GenreRef>> genres();

  /// Movies and shows in a genre, best rated first.
  Future<List<MediaItem>> genreItems(GenreRef genre, {int limit = 300});

  /// Titles the server considers similar ("More like this").
  Future<List<MediaItem>> similar(MediaItem item, {int limit = 20});

  /// Opens a stream for [item]. With several versions on the server, the one
  /// named by [versionId] plays, otherwise the best match for [prefer].
  Future<PlaybackSession> startPlayback(
    MediaItem item, {
    Duration start = Duration.zero,
    VersionPreference prefer = VersionPreference.best,
    String? versionId,
  });

  Future<void> report(PlaybackSession session, PlaybackEvent event, Duration position);

  Future<void> setPlayed(MediaItem item, bool played);

  /// Moves the resume point without playing (used to mirror progress made
  /// on another server).
  Future<void> setProgress(MediaItem item, Duration position);
}

/// Who we are, sent to servers so they can show "Butterflix on Linux" in their
/// device lists.
class ClientInfo {
  const ClientInfo({required this.deviceId, this.version = '0.2.0', this.platform = 'Linux'});

  final String deviceId;
  final String version;

  /// "Android", "iOS", "Windows", "macOS", "Linux", "Web" or "Hub".
  final String platform;

  static const appName = 'Butterflix';

  String get deviceName => '$appName on $platform';

  static String newId() {
    final r = Random.secure();
    return List.generate(16, (_) => r.nextInt(256).toRadixString(16).padLeft(2, '0')).join();
  }
}

class ApiException implements Exception {
  ApiException(this.message, {this.status});

  final String message;
  final int? status;

  bool get unauthorized => status == 401 || status == 403;

  @override
  String toString() => message;
}

/// A decoded reply plus the address that finally answered (after redirects).
class ApiReply {
  const ApiReply(this.body, this.url);

  final dynamic body;
  final Uri url;
}

/// Thin JSON-over-HTTP helper shared by the backends.
class Api {
  Api([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  static const _redirects = {301, 302, 303, 307, 308};

  Future<dynamic> get(Uri uri, {Map<String, String>? headers, Duration timeout = const Duration(seconds: 20)}) async =>
      (await fetch('GET', uri, headers: headers, timeout: timeout)).body;

  Future<dynamic> post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 20),
  }) async => (await fetch('POST', uri, headers: headers, body: body, timeout: timeout)).body;

  Future<dynamic> delete(Uri uri, {Map<String, String>? headers}) async =>
      (await fetch('DELETE', uri, headers: headers)).body;

  /// Sends a request and follows redirects for every method. dart:io only
  /// follows them for GET, so a sign-in POST to http://server that nginx
  /// redirects to https:// would otherwise come back as an empty 308.
  /// Redirects that leave the host or drop from https to http are refused,
  /// so a token is never sent somewhere the user didn't type.
  Future<ApiReply> fetch(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    var current = uri;
    var verb = method;
    var payload = body;
    for (var hop = 0; ; hop++) {
      // Browsers follow redirects themselves and can't be told not to.
      final request = http.Request(verb, current)
        ..followRedirects = CoreConfig.browser
        ..headers.addAll({'Accept': 'application/json', ...?headers});
      if (payload != null) {
        request.headers['Content-Type'] = 'application/json';
        request.body = jsonEncode(payload);
      }
      late http.Response response;
      try {
        response = await http.Response.fromStream(await _client.send(request).timeout(timeout));
      } catch (e) {
        throw ApiException("Couldn't reach ${current.host}: ${_short(e)}");
      }
      final status = response.statusCode;
      final location = response.headers['location'];
      if (_redirects.contains(status) && location != null) {
        final next = current.resolve(location);
        if (hop >= 5) throw ApiException('${uri.host} redirected too many times.');
        if (next.host != current.host || (current.scheme == 'https' && next.scheme != 'https')) {
          throw ApiException('${current.host} sends Butterflix to ${next.origin}. Enter that address instead.');
        }
        if (status == 303 || ((status == 301 || status == 302) && verb != 'GET')) {
          verb = 'GET';
          payload = null;
        }
        current = next;
        continue;
      }
      if (status == 401 || status == 403) {
        throw ApiException('The server refused the sign-in (HTTP $status).', status: status);
      }
      if (status >= 400) {
        throw ApiException('${current.host} answered HTTP $status.', status: status);
      }
      if (response.body.isEmpty) return ApiReply(null, current);
      final type = response.headers['content-type'] ?? '';
      if (!type.contains('json')) return ApiReply(response.body, current);
      try {
        return ApiReply(jsonDecode(utf8.decode(response.bodyBytes)), current);
      } on FormatException {
        throw ApiException('${current.host} sent a reply Butterflix could not read.');
      }
    }
  }

  static String _short(Object e) {
    final s = e.toString();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }
}

/// Reads a JSON object out of a reply, with a readable error when the
/// server sent something else (an HTML error page, nothing at all…).
Map expectMap(dynamic json, String what) {
  if (json is Map) return json;
  throw ApiException("The server's reply to $what wasn't what Butterflix expected.");
}

/// Builds a URI from a base URL, a path and optional query values, skipping
/// nulls and empty strings.
Uri buildUri(String base, String path, [Map<String, Object?>? query]) {
  final q = <String, String>{};
  query?.forEach((k, v) {
    if (v != null && v.toString().isNotEmpty) q[k] = v.toString();
  });
  final uri = Uri.parse('$base$path');
  return q.isEmpty ? uri : uri.replace(queryParameters: {...uri.queryParameters, ...q});
}

/// Addresses to try for what the user typed: exactly that when it has a
/// scheme, otherwise https first (most servers on the internet redirect
/// http to https) and then plain http (home servers on a LAN port).
List<String> serverUrlCandidates(String input) {
  final s = input.trim();
  if (s.isEmpty) return const [];
  if (s.contains('://')) return [normalizeServerUrl(s)];
  return [normalizeServerUrl('https://$s'), normalizeServerUrl('http://$s')];
}

/// Accepts "192.168.0.2:8096", "jellyfin.example.com" or a full URL and
/// returns "scheme://host[:port][/path]" without a trailing slash.
String normalizeServerUrl(String input) {
  var s = input.trim();
  if (s.isEmpty) return s;
  if (!s.contains('://')) s = 'http://$s';
  while (s.endsWith('/')) {
    s = s.substring(0, s.length - 1);
  }
  return s;
}

// Small JSON readers that tolerate missing or oddly typed fields.
String? jStr(Map m, String k) {
  return m[k]?.toString();
}

int? jInt(Map m, String k) {
  final v = m[k];
  if (v is int) return v;
  if (v is num) return v.toInt();
  if (v is String) return int.tryParse(v);
  return null;
}

double? jDouble(Map m, String k) {
  final v = m[k];
  if (v is num) return v.toDouble();
  if (v is String) return double.tryParse(v);
  return null;
}

Map jMap(Map m, String k) => m[k] is Map ? m[k] as Map : const {};

List jList(Map m, String k) => m[k] is List ? m[k] as List : const [];

DateTime? jDate(Map m, String k) {
  final v = m[k];
  if (v is String) return DateTime.tryParse(v);
  return null;
}
