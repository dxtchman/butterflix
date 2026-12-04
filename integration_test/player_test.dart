import 'dart:convert';
import 'dart:io';

import 'package:flutter/gestures.dart';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:butterflix/core/demo.dart';
import 'package:butterflix/core/device.dart';
import 'package:butterflix/core/downloads.dart';
import 'package:butterflix/core/models.dart';
import 'package:butterflix/core/state.dart';
import 'package:butterflix/theme/themes.dart';
import 'package:butterflix/ui/player_screen.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// Serves one local file and records what the player reports back.
class FileServer extends DemoServer {
  FileServer(this.path);

  final String path;
  final reports = <(PlaybackEvent, Duration)>[];
  final started = <String>[];

  @override
  Future<PlaybackSession> startPlayback(
    MediaItem item, {
    Duration start = Duration.zero,
    VersionPreference prefer = VersionPreference.best,
    String? versionId,
  }) async {
    started.add(item.id);
    return PlaybackSession(item: item, url: Uri.file(path).toString(), headers: const {}, start: start, sessionId: 's');
  }

  @override
  Future<void> report(PlaybackSession session, PlaybackEvent event, Duration position) async =>
      reports.add((event, position));

  List<MediaSegment> segmentList = const [];
  MediaItem? next;

  final mirrored = <String>[];

  @override
  Future<void> setProgress(MediaItem item, Duration position) async => mirrored.add('${item.id}@${position.inSeconds}');

  @override
  Future<void> setPlayed(MediaItem item, bool played) async =>
      mirrored.add('${item.id}:${played ? 'watched' : 'unwatched'}');

  @override
  Future<List<MediaSegment>> segments(MediaItem item) async => item.id == 'ep1' ? segmentList : const [];

  @override
  Future<MediaItem?> nextEpisode(MediaItem episode) async => episode.id == 'ep1' ? next : null;
}

/// Every text on screen, for failure messages: on a phone or simulator the
/// screen can't be seen, so a failed check says what was there instead.
String screenTexts() =>
    'On screen: ${find.byType(Text).evaluate().map((e) => (e.widget as Text).data ?? '').where((t) => t.isNotEmpty).join(' | ')}';

bool get onPhone => Platform.isAndroid || Platform.isIOS;

/// Pumps frames until [finder] matches or [timeout] passes. The controls
/// hide again after 3 seconds, so a fixed wait can miss them on a slow
/// machine or emulator.
Future<void> pumpUntilFound(WidgetTester tester, Finder finder, {Duration timeout = const Duration(seconds: 3)}) async {
  final end = DateTime.now().add(timeout);
  while (finder.evaluate().isEmpty && DateTime.now().isBefore(end)) {
    await tester.pump(const Duration(milliseconds: 50));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 50)));
  }
}

Future<void> settle(WidgetTester tester, {int seconds = 1}) async {
  await tester.runAsync(() => Future<void>.delayed(Duration(seconds: seconds)));
  for (var i = 0; i < 5; i++) {
    await tester.pump(const Duration(milliseconds: 100));
  }
}

/// The clip the tests play. BUTTERFLIX_TEST_CLIP (an environment variable or
/// a --dart-define) can name a video file or an http URL; a URL is downloaded
/// to the app's temp folder first, so phones, simulators and the sandboxed
/// macOS app can use a clip served from the computer running the tests.
/// Without it, the generated 30-second clip in integration_test/fixtures.
Future<String> testClip() async {
  var clip = Platform.environment['BUTTERFLIX_TEST_CLIP'] ?? const String.fromEnvironment('BUTTERFLIX_TEST_CLIP');
  if (clip.isEmpty) clip = 'integration_test/fixtures/test_clip.mkv';
  if (!clip.startsWith('http')) return File(clip).absolute.path;
  final dir = await getTemporaryDirectory();
  await dir.create(recursive: true); // a fresh sandboxed Mac app has no Caches folder yet
  final file = File('${dir.path}/butterflix_test_clip.mkv');
  if (!file.existsSync()) {
    final client = HttpClient();
    try {
      final response = await (await client.getUrl(Uri.parse(clip))).close();
      if (response.statusCode != 200) throw HttpException('HTTP ${response.statusCode} for $clip');
      await response.pipe(file.openWrite());
    } finally {
      client.close();
    }
  }
  return file.path;
}

/// Runs on a real device, simulator or desktop:
/// `flutter test integration_test/player_test.dart -d linux` (or -d windows,
/// macos, an emulator or a simulator).
void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // As the app does at startup: software video where the GPU can't do it.
  setUpAll(VideoSupport.probe);

  testWidgets('libmpv plays a local MKV, resumes from a position and reports progress', (tester) async {
    final clip = (await tester.runAsync(testClip))!;
    MediaKit.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final server = FileServer(clip);
    final cabin = FileServer(clip);
    const copy = MediaItem(accountId: 'demo:cabin:u', id: 'clip-on-cabin', type: MediaType.movie, title: 'Test clip');
    const item = MediaItem(
      accountId: 'demo:demo:demo',
      id: 'clip',
      type: MediaType.movie,
      title: 'Test clip',
      runtime: Duration(seconds: 20),
      alsoOn: [copy],
    );

    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          serversProvider.overrideWithValue({DemoServer.demoAccount.id: server, 'demo:cabin:u': cabin}),
        ],
        child: MaterialApp(
          theme: buildTheme(wave),
          home: Builder(
            builder: (context) => Center(
              child: FilledButton(
                onPressed: () => playItem(context, item, start: const Duration(seconds: 5)),
                child: const Text('Play'),
              ),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Play'));
    for (var i = 0; i < 40; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    // Let real time pass for decoding (pump alone doesn't advance mpv).
    await tester.runAsync(() => Future<void>.delayed(const Duration(seconds: 4)));
    await tester.pump();

    expect(find.text("Can't play this"), findsNothing, reason: screenTexts());
    // media_kit shows its controls when the mouse moves over the video on a
    // computer, and on a tap on a phone.
    if (onPhone) {
      await tester.tapAt(tester.getCenter(find.byType(Scaffold).last));
    } else {
      final mouse = await tester.createGesture(kind: PointerDeviceKind.mouse);
      await mouse.addPointer(location: const Offset(10, 10));
      await mouse.moveTo(tester.getCenter(find.byType(Scaffold).last));
    }
    await pumpUntilFound(tester, find.text('Test clip'));
    expect(find.text('Test clip'), findsWidgets, reason: 'player top bar shows the title. ${screenTexts()}');
    expect(tester.takeException(), isNull);

    await tester.tap(find.byTooltip('Back').first);
    for (var i = 0; i < 10; i++) {
      await tester.pump(const Duration(milliseconds: 100));
    }
    final stopped = server.reports.where((r) => r.$1 == PlaybackEvent.stopped).toList();
    // ignore: avoid_print
    print('reports: ${server.reports.map((r) => '${r.$1.name}@${r.$2.inMilliseconds}ms').join(', ')}');
    expect(server.reports.first.$1, PlaybackEvent.started);
    expect(stopped, hasLength(1));
    // Started at 5 s and played for a few seconds.
    expect(stopped.single.$2, greaterThan(const Duration(seconds: 6)));
    // One library: the copy on the other server follows: a resume point, or
    // watched if playback got past 90 %.
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(cabin.mirrored, hasLength(1));
    expect(cabin.mirrored.single, anyOf(startsWith('clip-on-cabin@1'), 'clip-on-cabin:watched'));
  });

  testWidgets('skip intro jumps past it; credits bring Up Next, which plays the next episode', (tester) async {
    final clip = (await tester.runAsync(testClip))!;
    MediaKit.ensureInitialized();
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final server = FileServer(clip)
      ..segmentList = const [
        MediaSegment(SegmentKind.intro, Duration(seconds: 1), Duration(seconds: 9)),
        MediaSegment(SegmentKind.credits, Duration(seconds: 14), Duration(seconds: 20)),
      ]
      ..next = const MediaItem(
        accountId: 'demo:demo:demo',
        id: 'ep2',
        type: MediaType.episode,
        title: 'The Next One',
        seriesTitle: 'Test Show',
        seasonNumber: 1,
        episodeNumber: 2,
      );
    const ep = MediaItem(
      accountId: 'demo:demo:demo',
      id: 'ep1',
      type: MediaType.episode,
      title: 'Pilot',
      seriesTitle: 'Test Show',
      seasonNumber: 1,
      episodeNumber: 1,
      seriesId: 'show',
      runtime: Duration(seconds: 20),
    );
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          prefsProvider.overrideWithValue(prefs),
          serversProvider.overrideWithValue({DemoServer.demoAccount.id: server}),
        ],
        child: MaterialApp(
          theme: buildTheme(cinema),
          home: Builder(
            builder: (context) => Center(
              child: FilledButton(onPressed: () => playItem(context, ep), child: const Text('Play')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Play'));
    // The intro runs from 1 s to 9 s; catch the button as soon as it shows.
    await pumpUntilFound(tester, find.text('Skip intro'), timeout: const Duration(seconds: 10));

    expect(find.text('Skip intro'), findsOneWidget, reason: 'inside the intro the button shows. ${screenTexts()}');
    await tester.tap(find.text('Skip intro'));
    await settle(tester, seconds: 2);
    expect(find.text('Skip intro'), findsNothing);

    // Credits start at 14 s: Up Next appears with a countdown.
    var waited = 0;
    while (find.textContaining('Next episode in').evaluate().isEmpty && waited < 12) {
      await settle(tester);
      waited++;
    }
    expect(find.textContaining('Next episode in'), findsOneWidget);
    expect(find.textContaining('The Next One'), findsOneWidget);

    await tester.tap(find.text('Play now'));
    await settle(tester, seconds: 2);
    expect(server.started, ['ep1', 'ep2'], reason: 'Play now opened episode 2');
    final stops = server.reports.where((r) => r.$1 == PlaybackEvent.stopped).toList();
    expect(stops, isNotEmpty, reason: 'episode 1 reported as stopped when Up Next took over');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a downloaded title plays from disk with its saved skip markers', (tester) async {
    final clip = (await tester.runAsync(testClip))!;
    MediaKit.ensureInitialized();
    final dir = await (await getTemporaryDirectory()).createTemp('butterflix-offline');
    addTearDown(() => dir.delete(recursive: true));
    const ep = MediaItem(
      accountId: 'demo:demo:demo',
      id: 'offline1',
      type: MediaType.episode,
      title: 'Offline Pilot',
      seriesTitle: 'Plane Show',
      seasonNumber: 1,
      episodeNumber: 1,
      runtime: Duration(seconds: 20),
    );
    final record = DownloadRecord(
      item: ep,
      state: DownloadState.done,
      path: clip,
      bytes: File(clip).lengthSync(),
      segments: const [MediaSegment(SegmentKind.intro, Duration(seconds: 1), Duration(seconds: 9))],
    );
    await File('${dir.path}/downloads.json').writeAsString(jsonEncode([record.toJson()]));
    Downloads.overrideDirectory = dir;
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    final server = FileServer(clip);
    final container = ProviderContainer(
      overrides: [
        prefsProvider.overrideWithValue(prefs),
        serversProvider.overrideWithValue({DemoServer.demoAccount.id: server}),
      ],
    );
    addTearDown(container.dispose);
    container.read(downloadsProvider);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    expect(container.read(downloadsProvider.notifier).localFile(ep), clip);

    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: container,
        child: MaterialApp(
          theme: buildTheme(glass),
          home: Builder(
            builder: (context) => Center(
              child: FilledButton(onPressed: () => playItem(context, ep), child: const Text('Play')),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('Play'));
    await pumpUntilFound(tester, find.text('Skip intro'), timeout: const Duration(seconds: 10));
    expect(server.started, isEmpty, reason: 'no stream requested: it played the local file');
    expect(find.text('Skip intro'), findsOneWidget, reason: 'skip markers came from the download. ${screenTexts()}');
    expect(tester.takeException(), isNull);
  });
}
