import 'dart:convert';
import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:butterflix/core/demo.dart';
import 'package:butterflix/core/downloads.dart';
import 'package:butterflix/core/models.dart';
import 'package:butterflix/core/state.dart';
import 'package:shared_preferences/shared_preferences.dart';

final _file = List<int>.generate(100000, (i) => i % 251);

/// The demo library, but its "files" are served by a mock HTTP client.
class FileDemo extends DemoServer {
  FileDemo() : super();

  final calls = <String>[];

  @override
  Future<PlaybackSession> startPlayback(
    MediaItem item, {
    Duration start = Duration.zero,
    VersionPreference prefer = VersionPreference.best,
    String? versionId,
  }) async =>
      PlaybackSession(item: item, url: 'http://files/${item.id}.mkv', headers: const {}, start: start, sessionId: 's');

  @override
  Future<void> setProgress(MediaItem item, Duration position) async => calls.add('${item.id}@${position.inSeconds}');

  @override
  Future<void> setPlayed(MediaItem item, bool played) async => calls.add('${item.id}:$played');
}

http.Client fileClient(List<String> ranges) => MockClient.streaming((req, _) async {
  if (!req.url.path.endsWith('.mkv')) return http.StreamedResponse(Stream.value(const []), 404);
  final range = req.headers['Range'];
  ranges.add(range ?? 'none');
  if (range != null) {
    final from = int.parse(range.substring(6, range.length - 1));
    return http.StreamedResponse(Stream.value(_file.sublist(from)), 206, contentLength: _file.length - from);
  }
  return http.StreamedResponse(Stream.value(_file), 200, contentLength: _file.length);
});

void main() {
  late Directory dir;
  late ProviderContainer c;
  late FileDemo server;
  late List<String> ranges;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('butterflix-downloads');
    ranges = [];
    Downloads.overrideDirectory = dir;
    Downloads.overrideClient = () => fileClient(ranges);
    SharedPreferences.setMockInitialValues({});
    FlutterSecureStorage.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    server = FileDemo();
    c = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        serversProvider.overrideWithValue({server.account.id: server}),
      ],
    );
    c.read(downloadPrefsProvider.notifier).update((p) => p.copyWith(wifiOnly: false));
  });

  tearDown(() async {
    c.dispose();
    await dir.delete(recursive: true);
  });

  Future<void> waitDone(MediaItem item) async {
    for (var i = 0; i < 100; i++) {
      final r = c.read(downloadsProvider.notifier).recordFor(item);
      if (r?.state == DownloadState.done || r?.state == DownloadState.failed) return;
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  test('downloads a file, keeps skip markers, and resumes a partial one with Range', () async {
    final downloads = c.read(downloadsProvider.notifier);
    final show = (await server.search('Signal')).first;
    final episode = (await server.children((await server.children(show)).first))[2];
    await downloads.add(episode);
    await waitDone(episode);
    final r = downloads.recordFor(episode)!;
    expect(r.state, DownloadState.done, reason: r.error);
    expect(await File(r.path!).readAsBytes(), _file);
    expect(r.segments.map((s) => s.kind), contains(SegmentKind.intro), reason: 'skip markers saved for offline');
    expect(downloads.localFile(episode), r.path);

    // Survives a restart: the index is on disk.
    await downloads.saved;
    final index = jsonDecode(await File('${dir.path}/downloads.json').readAsString()) as List;
    expect(index.single['state'], 'done');

    // A half-finished download picks up where it stopped.
    final movie = (await server.search('Neon Harbor')).first;
    final safe = '${movie.accountId}_${movie.id}'.replaceAll(RegExp(r'[^A-Za-z0-9_.-]'), '_');
    await File('${dir.path}/$safe.mkv.part').writeAsBytes(_file.sublist(0, 40000));
    await downloads.add(movie);
    await waitDone(movie);
    expect(ranges.last, 'bytes=40000-');
    expect(await File(downloads.recordFor(movie)!.path!).readAsBytes(), _file);
  });

  test('travel mode fetches the next episodes and clears watched ones', () async {
    c.read(downloadPrefsProvider.notifier).update((p) => p.copyWith(travel: true, travelEpisodes: 2));
    final downloads = c.read(downloadsProvider.notifier);
    final added = await downloads.syncTravel();
    expect(added, greaterThan(0));
    final first = c.read(downloadsProvider).first;
    expect(first.travel, isTrue);
    await waitDone(first.item);
    await downloads.markWatched(first.item);
    expect(downloads.recordFor(first.item), isNull, reason: 'watched travel downloads make room');
  });

  test('progress made offline is sent when the server is back', () async {
    final reports = c.read(offlineReportsProvider);
    final movie = (await server.search('Low Tide')).first;
    final other = (await server.search('Static')).first;
    reports.add(movie, const Duration(minutes: 20), played: false);
    reports.add(other, const Duration(minutes: 95), played: true);
    expect(await reports.flush(), 2);
    expect(server.calls, ['m4@1200', 'm6:true']);
    expect(await reports.flush(), 0, reason: 'sent once');
  });
}
