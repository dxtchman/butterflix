import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';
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
  });

  Future<MediaItem> item(String id);

  /// Seasons of a series, episodes of a season, tracks of an album, and so on.
  Future<List<MediaItem>> children(MediaItem parent);

  Future<List<MediaItem>> search(String query);

  Future<PlaybackSession> startPlayback(MediaItem item, {Duration start = Duration.zero});

  Future<void> report(PlaybackSession session, PlaybackEvent event, Duration position);

  Future<void> setPlayed(MediaItem item, bool played);
}

/// Who we are, sent to servers so they can show "Mediafy on Linux" in their
/// device lists.
class ClientInfo {
  const ClientInfo({required this.deviceId, this.version = '0.1.0'});

  final String deviceId;
  final String version;

  static const appName = 'Mediafy';

  String get platform => kIsWeb
      ? 'Web'
      : switch (defaultTargetPlatform) {
          TargetPlatform.android => 'Android',
          TargetPlatform.iOS => 'iOS',
          TargetPlatform.macOS => 'macOS',
          TargetPlatform.windows => 'Windows',
          TargetPlatform.linux => 'Linux',
          TargetPlatform.fuchsia => 'Fuchsia',
        };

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

/// Thin JSON-over-HTTP helper shared by the backends.
class Api {
  Api([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  Future<dynamic> get(Uri uri, {Map<String, String>? headers, Duration timeout = const Duration(seconds: 20)}) =>
      _send('GET', uri, headers: headers, timeout: timeout);

  Future<dynamic> post(
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 20),
  }) => _send('POST', uri, headers: headers, body: body, timeout: timeout);

  Future<dynamic> delete(Uri uri, {Map<String, String>? headers}) => _send('DELETE', uri, headers: headers);

  Future<dynamic> _send(
    String method,
    Uri uri, {
    Map<String, String>? headers,
    Object? body,
    Duration timeout = const Duration(seconds: 20),
  }) async {
    final request = http.Request(method, uri)..headers.addAll({'Accept': 'application/json', ...?headers});
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    late http.Response response;
    try {
      response = await http.Response.fromStream(await _client.send(request).timeout(timeout));
    } on ApiException {
      rethrow;
    } catch (e) {
      throw ApiException("Couldn't reach ${uri.host}: ${_short(e)}");
    }
    if (response.statusCode == 401 || response.statusCode == 403) {
      throw ApiException('The server refused the sign-in (HTTP ${response.statusCode}).', status: response.statusCode);
    }
    if (response.statusCode >= 400) {
      throw ApiException('${uri.host} answered HTTP ${response.statusCode}.', status: response.statusCode);
    }
    if (response.body.isEmpty) return null;
    final type = response.headers['content-type'] ?? '';
    if (!type.contains('json')) return response.body;
    return jsonDecode(utf8.decode(response.bodyBytes));
  }

  static String _short(Object e) {
    final s = e.toString();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }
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
