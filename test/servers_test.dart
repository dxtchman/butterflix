import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mediafy/core/jellyfin.dart';
import 'package:mediafy/core/media_server.dart';
import 'package:mediafy/core/models.dart';
import 'package:mediafy/core/plex.dart';

const client = ClientInfo(deviceId: 'dev123');

ServerAccount account(ServerKind kind, String base) => ServerAccount(
  kind: kind,
  serverId: 'srv',
  serverName: 'Test',
  baseUrl: base,
  userId: 'u1',
  userName: 'andy',
  token: 'tok',
);

void main() {
  group('normalizeServerUrl', () {
    test('adds http and trims slashes', () {
      expect(normalizeServerUrl(' 192.168.0.2:8096/ '), 'http://192.168.0.2:8096');
      expect(normalizeServerUrl('https://media.example.com//'), 'https://media.example.com');
    });
  });

  group('redirects', () {
    test('a sign-in POST follows nginx http -> https 308 with its body', () async {
      final seen = <String>[];
      final mock = MockClient((req) async {
        seen.add('${req.method} ${req.url} ${req.body}');
        if (req.url.scheme == 'http') {
          return http.Response('', 308, headers: {'location': 'https://${req.url.host}${req.url.path}'});
        }
        return http.Response(
          jsonEncode({
            'AccessToken': 't0k',
            'ServerId': 'srv',
            'User': {'Id': 'u9', 'Name': 'andy'},
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final auth = EmbyFamilyAuth(client, Api(mock));
      const probe = EmbyFamilyProbe(
        kind: ServerKind.jellyfin,
        baseUrl: 'http://andyfin.example',
        serverName: 'Andyfin',
        serverId: 'srv',
        version: '12.4.0',
      );
      final account = await auth.signIn(probe, 'andy', 'pw');
      expect(account.token, 't0k');
      expect(seen.last, startsWith('POST https://andyfin.example/Users/AuthenticateByName'));
      expect(seen.last, contains('"Pw":"pw"'));
    });

    test('never follows a redirect to another host', () async {
      final mock = MockClient((req) async => http.Response('', 302, headers: {'location': 'https://evil.example/x'}));
      expect(
        () => Api(mock).get(Uri.parse('https://media.example/System/Info/Public')),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('evil.example'))),
      );
    });

    test('probe tries https first and saves the address that answered', () async {
      final mock = MockClient((req) async {
        if (req.url.scheme == 'http') {
          return http.Response('', 308, headers: {'location': 'https://${req.url.host}${req.url.path}'});
        }
        return http.Response(
          jsonEncode({'Id': 'abc', 'ServerName': 'Andyfin', 'ProductName': 'Jellyfin Server', 'Version': '12.4.0'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final auth = EmbyFamilyAuth(client, Api(mock));
      expect((await auth.probe('andyfin.example')).baseUrl, 'https://andyfin.example');
      expect((await auth.probe('http://andyfin.example/')).baseUrl, 'https://andyfin.example');
    });

    test('a non-JSON sign-in reply gives a readable error', () async {
      final mock = MockClient(
        (req) async => http.Response('<html>oops</html>', 200, headers: {'content-type': 'text/html'}),
      );
      const probe = EmbyFamilyProbe(
        kind: ServerKind.jellyfin,
        baseUrl: 'https://x.example',
        serverName: 'X',
        serverId: 's',
        version: '',
      );
      expect(
        () => EmbyFamilyAuth(client, Api(mock)).signIn(probe, 'a', 'b'),
        throwsA(isA<ApiException>().having((e) => e.message, 'message', contains('sign-in'))),
      );
    });
  });

  group('Jellyfin', () {
    final server = EmbyFamilyServer(account(ServerKind.jellyfin, 'http://jf:8096'), client);

    test('episode uses series poster and its own still', () {
      final item = server.parseItem({
        'Id': 'ep1',
        'Type': 'Episode',
        'Name': 'Pilot',
        'SeriesName': 'Signal',
        'SeriesId': 'show1',
        'SeriesPrimaryImageTag': 'sp',
        'ParentIndexNumber': 2,
        'IndexNumber': 5,
        'RunTimeTicks': 26000000000,
        'ImageTags': {'Primary': 'still'},
        'UserData': {'PlaybackPositionTicks': 13000000000, 'Played': false},
      });
      expect(item.type, MediaType.episode);
      expect(item.cardTitle, 'Signal');
      expect(item.episodeLabel, 'S2 · E5');
      expect(item.runtime, const Duration(minutes: 43, seconds: 20));
      expect(item.progress, closeTo(0.5, 0.001));
      expect(item.posterUrl, contains('/Items/show1/Images/Primary'));
      expect(item.thumbUrl, contains('/Items/ep1/Images/Primary'));
    });

    test('uses Authorization header, not the legacy Emby one', () {
      final h = EmbyFamilyServer.authHeaders(ServerKind.jellyfin, client, 'tok');
      expect(h.keys, ['Authorization']);
      expect(
        h['Authorization'],
        allOf(startsWith('MediaBrowser '), contains('Token="tok"'), contains('DeviceId="dev123"')),
      );
    });

    test('talks to the 10.9+ routes', () async {
      final paths = <String>[];
      final mock = MockClient((req) async {
        paths.add('${req.method} ${req.url.path}?${req.url.query}');
        return http.Response(
          jsonEncode({'Items': [], 'TotalRecordCount': 0}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final s = EmbyFamilyServer(account(ServerKind.jellyfin, 'http://jf:8096'), client, Api(mock));
      await s.libraries();
      await s.continueWatching();
      expect(paths[0], startsWith('GET /UserViews?userId=u1'));
      expect(paths[1], startsWith('GET /UserItems/Resume?'));
    });
  });

  group('Emby', () {
    test('uses /Users/{id} routes and X-Emby headers', () async {
      final seen = <http.BaseRequest>[];
      final mock = MockClient((req) async {
        seen.add(req);
        return http.Response(jsonEncode({'Items': []}), 200, headers: {'content-type': 'application/json'});
      });
      final s = EmbyFamilyServer(account(ServerKind.emby, 'http://emby:8096/emby'), client, Api(mock));
      await s.libraries();
      expect(seen.single.url.path, '/emby/Users/u1/Views');
      expect(seen.single.headers['X-Emby-Token'], 'tok');
      expect(seen.single.headers.containsKey('Authorization'), isFalse);
    });

    test('probe tells Jellyfin and Emby apart', () async {
      final mock = MockClient((req) async {
        // A LAN server with no TLS: https fails, plain http answers.
        if (req.url.scheme == 'https') throw const SocketLikeError();
        if (req.url.path == '/System/Info/Public') return http.Response('nope', 404);
        return http.Response(
          jsonEncode({'Id': 'abc', 'ServerName': 'Embee', 'Version': '4.9'}),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      final probe = await EmbyFamilyAuth(client, Api(mock)).probe('emby.local:8096');
      expect(probe.kind, ServerKind.emby);
      expect(probe.baseUrl, 'http://emby.local:8096/emby');
    });
  });

  group('Plex', () {
    final server = PlexServer(account(ServerKind.plex, 'https://plex:32400'), client);

    test('episode fields map across', () {
      final item = server.parseItem({
        'ratingKey': '77',
        'type': 'episode',
        'title': 'Crossing',
        'grandparentTitle': 'Undertow',
        'grandparentRatingKey': '70',
        'parentIndex': 3,
        'index': 4,
        'duration': 2400000,
        'viewOffset': 600000,
        'thumb': '/library/metadata/77/thumb/1',
        'grandparentThumb': '/library/metadata/70/thumb/1',
        'art': '/library/metadata/70/art/1',
        'Genre': [
          {'tag': 'Crime'},
        ],
      });
      expect(item.id, '77');
      expect(item.seriesId, '70');
      expect(item.episodeLabel, 'S3 · E4');
      expect(item.progress, closeTo(0.25, 0.001));
      expect(item.posterUrl, contains('url=%2Flibrary%2Fmetadata%2F70%2Fthumb'));
      expect(item.posterUrl, contains('X-Plex-Token=tok'));
      expect(item.genres, ['Crime']);
    });

    test('show counts unwatched episodes', () {
      final item = server.parseItem({
        'ratingKey': '70',
        'type': 'show',
        'title': 'Undertow',
        'leafCount': 10,
        'viewedLeafCount': 4,
      });
      expect(item.type, MediaType.series);
      expect(item.unplayedCount, 6);
      expect(item.played, isFalse);
    });

    test('playback picks the first part and puts the token in the URL', () async {
      final mock = MockClient(
        (req) async => http.Response(
          jsonEncode({
            'MediaContainer': {
              'Metadata': [
                {
                  'ratingKey': '5',
                  'type': 'movie',
                  'title': 'X',
                  'Media': [
                    {
                      'Part': [
                        {'key': '/library/parts/9/file.mkv'},
                      ],
                    },
                  ],
                },
              ],
            },
          }),
          200,
          headers: {'content-type': 'application/json'},
        ),
      );
      final s = PlexServer(account(ServerKind.plex, 'https://plex:32400'), client, Api(mock));
      final item = s.parseItem({'ratingKey': '5', 'type': 'movie', 'title': 'X'});
      final session = await s.startPlayback(item);
      expect(session.url, 'https://plex:32400/library/parts/9/file.mkv?X-Plex-Token=tok');
    });
  });
  group('skip markers', () {
    http.Response json(Object body) =>
        http.Response(jsonEncode(body), 200, headers: {'content-type': 'application/json'});
    const ep = MediaItem(
      accountId: 'a',
      id: 'ep1',
      type: MediaType.episode,
      title: 'Pilot',
      seriesId: 'show1',
      runtime: Duration(minutes: 42),
    );

    test('Jellyfin media segments (Intro Skipper) map to intro / recap / credits', () async {
      final mock = MockClient((req) async {
        expect(req.url.path, '/MediaSegments/ep1');
        return json({
          'Items': [
            {'Type': 'Recap', 'StartTicks': 0, 'EndTicks': 450000000},
            {'Type': 'Intro', 'StartTicks': 600000000, 'EndTicks': 900000000},
            {'Type': 'Outro', 'StartTicks': 24000000000, 'EndTicks': 25200000000},
          ],
        });
      });
      final s = EmbyFamilyServer(account(ServerKind.jellyfin, 'http://jf'), client, Api(mock));
      final segs = await s.segments(ep);
      expect(segs.map((x) => x.kind), [SegmentKind.recap, SegmentKind.intro, SegmentKind.credits]);
      expect(segs[1].start, const Duration(seconds: 60));
      expect(segs[1].end, const Duration(seconds: 90));
    });

    test('Emby chapter markers become segments', () async {
      final mock = MockClient(
        (req) async => json({
          'Chapters': [
            {'StartPositionTicks': 0, 'Name': 'Chapter 1', 'MarkerType': 'Chapter'},
            {'StartPositionTicks': 300000000, 'MarkerType': 'IntroStart'},
            {'StartPositionTicks': 900000000, 'MarkerType': 'IntroEnd'},
            {'StartPositionTicks': 24000000000, 'MarkerType': 'CreditsStart'},
          ],
        }),
      );
      final s = EmbyFamilyServer(account(ServerKind.emby, 'http://emby/emby'), client, Api(mock));
      final segs = await s.segments(ep);
      expect(segs.first.kind, SegmentKind.intro);
      expect(segs.first.start, const Duration(seconds: 30));
      expect(segs.last.kind, SegmentKind.credits);
      expect(segs.last.end, const Duration(minutes: 42));
    });

    test('Plex markers map across, in milliseconds', () async {
      final mock = MockClient((req) async {
        expect(req.url.queryParameters['includeMarkers'], '1');
        return json({
          'MediaContainer': {
            'Metadata': [
              {
                'ratingKey': 'ep1',
                'type': 'episode',
                'Marker': [
                  {'type': 'intro', 'startTimeOffset': 61000, 'endTimeOffset': 92000},
                  {'type': 'credits', 'startTimeOffset': 2400000, 'endTimeOffset': 2520000},
                ],
              },
            ],
          },
        });
      });
      final s = PlexServer(account(ServerKind.plex, 'https://plex'), client, Api(mock));
      final segs = await s.segments(ep);
      expect(segs.map((x) => x.toString()), ['intro 61-92s', 'credits 2400-2520s']);
    });

    test('chapter names are a last resort', () {
      final segs = segmentsFromChapters([
        ('Previously on', Duration.zero),
        ('Opening', const Duration(seconds: 40)),
        ('Part 1', const Duration(seconds: 100)),
        ('End Credits', const Duration(minutes: 40)),
      ], const Duration(minutes: 42));
      expect(segs.map((s) => s.kind), [SegmentKind.recap, SegmentKind.intro, SegmentKind.credits]);
      expect(segs[1].end, const Duration(seconds: 100));
    });

    test('Jellyfin next episode comes from startItemId', () async {
      final mock = MockClient((req) async {
        expect(req.url.queryParameters['startItemId'], 'ep1');
        return json({
          'Items': [
            {'Id': 'ep1', 'Type': 'Episode', 'Name': 'Pilot'},
            {'Id': 'ep2', 'Type': 'Episode', 'Name': 'Second'},
          ],
        });
      });
      final s = EmbyFamilyServer(account(ServerKind.jellyfin, 'http://jf'), client, Api(mock));
      expect((await s.nextEpisode(ep))?.id, 'ep2');
    });
  });
}

class SocketLikeError implements Exception {
  const SocketLikeError();

  @override
  String toString() => 'Connection refused';
}
