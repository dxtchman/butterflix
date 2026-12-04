import 'dart:async';

// media_kit_video's controls are still built on the framework's deprecated
// Material library, which is a separate copy from package:material_ui. The
// player gives them that library's Theme and Material (as `fm`), and the
// buttons Butterflix adds to the controls are fm widgets too, so they work in
// media_kit's own widgets. Everything else uses material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter/foundation.dart';
import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/media_server.dart';
import '../core/models.dart';
import '../core/playback_prefs.dart';
import '../core/profiles.dart';
import '../core/device.dart';
import '../core/downloads.dart';
import '../core/hub_client.dart';
import '../core/remote.dart';
import '../core/state.dart';
import '../core/watch_together.dart';
import '../theme/butterflix_theme.dart';
import 'common.dart';

/// Opens the player and refreshes progress everywhere when it closes.
Future<void> playItem(BuildContext context, MediaItem item, {Duration start = Duration.zero}) async {
  final container = ProviderScope.containerOf(context, listen: false);
  await Navigator.of(context).push(
    MaterialPageRoute(
      fullscreenDialog: true,
      builder: (_) => PlayerScreen(item: item, start: start),
    ),
  );
  container
    ..invalidate(homeProvider)
    ..invalidate(itemProvider)
    ..invalidate(childrenProvider)
    ..invalidate(copiesProvider)
    ..invalidate(unifiedLibraryProvider);
}

bool get _isMobile =>
    !kIsWeb && (defaultTargetPlatform == TargetPlatform.android || defaultTargetPlatform == TargetPlatform.iOS);

/// Full-screen playback through libmpv (media_kit) on every platform, so
/// MKV, HEVC, HDR and ASS/PGS subtitles play the same on a phone as on a PC.
///
/// On top of media_kit's controls: skip buttons for intros, recaps and
/// credits (or automatic skipping), an Up Next countdown, "Still watching?"
/// after a run of autoplayed episodes, preferred / remembered audio and
/// subtitle tracks, night mode and playback speed.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.item, this.start = Duration.zero, this.chain = 0});

  final MediaItem item;
  final Duration start;

  /// Episodes autoplayed in a row before this one, for "Still watching?".
  final int chain;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: 'Butterflix'));
  late final VideoController _video = VideoController(_player, configuration: VideoSupport.configuration);
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _ticker;

  MediaServer? _server;
  PlaybackSession? _session;
  Object? _error;
  bool _stopped = false;
  bool _wasPlaying = false;

  List<MediaSegment> _segments = const [];
  MediaItem? _next;
  MediaSegment? _active;
  final _autoSkipped = <MediaSegment>{};
  bool _upNext = false;
  bool _upNextDismissed = false;
  int? _countdown;
  Timer? _countdownTimer;
  bool _advancing = false;
  bool _stillWatching = false;
  bool _tracksChosen = false;
  bool _fullscreen = false;
  bool _nightMode = false;
  double _speed = 1;

  /// Position to report until mpv knows the real one (start, or where a
  /// version switch picked up).
  late Duration _floor = widget.start;

  // Watch Together
  late final WatchTogether _room = ref.read(watchTogetherProvider.notifier);
  final _roomSubs = <StreamSubscription<Object?>>[];
  DateTime _applyingRemoteUntil = DateTime(0);
  Duration _lastPos = Duration.zero;
  DateTime _lastPosAt = DateTime.now();
  Timer? _heartbeat;
  bool _roomPanel = false;
  ChatLine? _floatingReaction;
  Timer? _reactionTimer;
  int _seenChat = 0;
  bool _roomWasJoined = false;

  // Offline: playing a downloaded file.
  DownloadRecord? _download;
  late final Downloads _downloads = ref.read(downloadsProvider.notifier);
  late final OfflineReports _offlineReports = ref.read(offlineReportsProvider);

  // Remote control
  RemoteTarget? _remote;
  Timer? _remoteTimer;
  bool _isTv = false;

  bool get _inRoom {
    final s = ref.read(watchTogetherProvider);
    if (!s.active || s.item == null) return false;
    return fromDescription(s.item!).matchKey == widget.item.matchKey;
  }

  PlaybackPrefs get _prefs => ref.read(playbackPrefsProvider);

  /// Read once: the final "stopped" report runs in dispose(), where ref is
  /// off limits.
  late final bool _private = ref.read(activeProfileProvider).private;

  /// The same title on the profile's other servers, and the servers to
  /// reach them, captured up front so stopping can mirror progress even
  /// from dispose().
  List<MediaItem> _copies = const [];
  late final WatchSync _sync = WatchSync(ref.read(serversProvider));
  bool _completed = false;

  @override
  void initState() {
    super.initState();
    _nightMode = _prefs.nightMode;
    ref.read(isTvProvider.future).then((tv) {
      if (mounted && tv != _isTv) setState(() => _isTv = tv);
    });
    _private; // capture now, before dispose could need it
    _sync;
    _downloads;
    _offlineReports;
    if (_isMobile) {
      _fullscreen = true;
      defaultEnterNativeFullscreen();
    }
    _begin();
  }

  Future<void> _begin() async {
    try {
      _server = serverOf(ref, widget.item.accountId);
      // A downloaded copy plays from disk, no network needed.
      final local = _downloads.localFile(widget.item);
      _download = local == null ? null : _downloads.recordFor(widget.item);
      final session = local != null
          ? PlaybackSession(
              item: widget.item,
              url: Uri.file(local).toString(),
              headers: const {},
              start: widget.start,
              sessionId: ClientInfo.newId(),
            )
          : await _server!.startPlayback(widget.item, start: widget.start, prefer: await _preference());
      if (!mounted) return;
      _session = session;
      await _player.open(
        Media(session.url, httpHeaders: session.headers, start: widget.start > Duration.zero ? widget.start : null),
      );
      if (_nightMode) _applyNightMode(true);
      _report(PlaybackEvent.started);
      unawaited(_startRemote());
      unawaited(_loadExtras());
      if (_inRoom) _enterRoom();
      if (widget.chain >= 3 && !_inRoom) {
        await _player.pause();
        if (mounted) setState(() => _stillWatching = true);
      }
      _subs
        ..add(
          _player.stream.playing.listen((playing) {
            if (_wasPlaying && !playing) _report(PlaybackEvent.paused);
            if (!_wasPlaying && playing) _report(PlaybackEvent.progress);
            if (_wasPlaying != playing && _inRoom && !_applyingRemote) _sendRoomState();
            _wasPlaying = playing;
          }),
        )
        ..add(_player.stream.position.listen(_onPosition))
        ..add(_player.stream.tracks.listen(_onTracks))
        ..add(
          _player.stream.completed.listen((done) {
            if (done) _onCompleted();
          }),
        )
        ..add(
          _player.stream.error.listen((message) {
            if (mounted && message.isNotEmpty) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('Playback problem: $message')));
            }
          }),
        );
      _ticker = Timer.periodic(const Duration(seconds: 10), (_) {
        if (_player.state.playing) _report(PlaybackEvent.progress);
      });
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  /// Skip markers and the next episode load after playback starts, so they
  /// never delay the picture.
  Future<void> _loadExtras() async {
    final server = _server!;
    final item = widget.item;
    final offline = _download;
    if (offline != null) {
      // Skip markers were saved with the download.
      setState(() => _segments = offline.segments);
      server
          .nextEpisode(item)
          .then((n) {
            if (mounted) setState(() => _next = n);
          })
          .catchError((Object _) {});
      unawaited(_findCopies(item).catchError((Object _) {}));
      return;
    }
    unawaited(_findCopies(item));
    final results = await Future.wait([
      server.segments(item).catchError((Object _) => <MediaSegment>[]),
      if (item.type == MediaType.episode)
        server.nextEpisode(item).then<Object?>((v) => v).catchError((Object _) => null),
    ]);
    if (!mounted) return;
    setState(() {
      _segments = results[0] as List<MediaSegment>;
      _next = results.length > 1 ? results[1] as MediaItem? : null;
    });
  }

  /// Copies of this title on the profile's other servers: from the card if
  /// it came from a merged view, otherwise looked up on each server.
  Future<void> _findCopies(MediaItem item) async {
    if (item.alsoOn.isNotEmpty) {
      _copies = item.alsoOn;
      return;
    }
    final others = _sync.servers.values.where((s) => s.account.id != item.accountId);
    final found = await Future.wait(others.map((s) => findCopy(s, item).catchError((Object _) => null)));
    _copies = found.nonNulls.toList();
  }

  // ------------------------------------------------------------ segments

  void _onPosition(Duration pos) {
    if (!mounted || _advancing) return;
    _watchForSeek(pos);
    final prefs = _prefs;
    final active = _segments.where((s) => s.contains(pos) && prefs.skipFor(s.kind) != SkipMode.off).firstOrNull;
    if (active != null && prefs.skipFor(active.kind) == SkipMode.auto && _autoSkipped.add(active)) {
      _skip(active);
      return;
    }

    // Up Next: at the credits, or the last 30 s when the file has no
    // credits marker.
    final duration = _player.state.duration;
    final hasCredits = _segments.any((s) => s.kind == SegmentKind.credits);
    final atEnd =
        _next != null &&
        duration > Duration.zero &&
        (active?.kind == SegmentKind.credits ||
            (!hasCredits && duration - pos <= const Duration(seconds: 30) && duration > const Duration(minutes: 5)));
    if (atEnd && !_upNext && !_upNextDismissed) _showUpNext();
    if (!atEnd && _upNext) _hideUpNext(dismiss: false);

    if (active != _active) setState(() => _active = active);
  }

  void _skip(MediaSegment s) {
    if (s.kind == SegmentKind.credits && _next != null) {
      _goNext(auto: false);
    } else {
      _player.seek(s.end);
    }
  }

  void _showUpNext() {
    setState(() {
      _upNext = true;
      _countdown = _prefs.autoplayNext ? 10 : null;
    });
    _countdownTimer?.cancel();
    if (_countdown == null) return;
    _countdownTimer = Timer.periodic(const Duration(seconds: 1), (t) {
      if (!mounted) return t.cancel();
      if (!_player.state.playing) return; // paused: hold the countdown
      final left = (_countdown ?? 0) - 1;
      if (left <= 0) {
        t.cancel();
        _goNext(auto: true);
      } else {
        setState(() => _countdown = left);
      }
    });
  }

  void _hideUpNext({required bool dismiss}) {
    _countdownTimer?.cancel();
    setState(() {
      _upNext = false;
      _countdown = null;
      if (dismiss) _upNextDismissed = true;
    });
  }

  void _onCompleted() {
    if (!mounted) return;
    _completed = true;
    if (_next != null && _prefs.autoplayNext && !_upNextDismissed) {
      _goNext(auto: true);
    } else {
      _finish();
      if (mounted) Navigator.of(context).maybePop();
    }
  }

  /// Replaces this player with one for the next episode. An autoplay adds to
  /// the chain; pressing a button counts as "still here" and resets it.
  void _goNext({required bool auto}) {
    final next = _next;
    if (next == null || _advancing || !mounted) return;
    _advancing = true;
    _countdownTimer?.cancel();
    _finish();
    // The host takes the room along to the next episode.
    if (_inRoom && ref.read(watchTogetherProvider).host) _room.changeItem(next);
    Navigator.of(context).pushReplacement(
      MaterialPageRoute(
        fullscreenDialog: true,
        builder: (_) => PlayerScreen(
          item: next,
          start: next.progress != null ? next.resumePosition : Duration.zero,
          chain: auto ? widget.chain + 1 : 0,
        ),
      ),
    );
  }

  // ------------------------------------------------------- remote control

  /// With a Hub paired, this player shows up in other devices' Remote
  /// screen and follows their commands.
  Future<void> _startRemote() async {
    final link = await ref.read(hubLinkProvider.future).catchError((Object _) => null);
    final client = ref.read(clientInfoProvider);
    final target = await RemoteTarget.start(link, name: client.deviceName, onCommand: _onRemoteCommand);
    if (!mounted) {
      target?.close();
      return;
    }
    _remote = target;
    _remoteTimer = Timer.periodic(const Duration(seconds: 2), (_) => _reportRemote());
    _reportRemote();
  }

  void _reportRemote() {
    final item = widget.item;
    _remote?.report(
      RemoteStatus(
        title: item.cardTitle,
        subtitle: item.type == MediaType.episode ? item.cardSubtitle : (item.year?.toString()),
        position: _player.state.position,
        duration: _player.state.duration,
        playing: _player.state.playing,
        volume: _player.state.volume,
        skipLabel: _active?.kind.action,
        hasNext: _next != null,
      ),
    );
  }

  void _onRemoteCommand(Map<String, dynamic> c) {
    if (!mounted) return;
    final pos = _player.state.position;
    switch (c['action']) {
      case 'playpause':
        _player.playOrPause();
      case 'play':
        _player.play();
      case 'pause':
        _player.pause();
      case 'seek':
        _player.seek(pos + Duration(milliseconds: (c['deltaMs'] as num?)?.toInt() ?? 0));
      case 'seekTo':
        _player.seek(Duration(milliseconds: (c['positionMs'] as num?)?.toInt() ?? 0));
      case 'skip':
        final a = _active;
        if (a != null) _skip(a);
      case 'next':
        _goNext(auto: false);
      case 'volume':
        _player.setVolume(((c['value'] as num?)?.toDouble() ?? 100).clamp(0, 100));
      case 'stop':
        Navigator.of(context).maybePop();
    }
    Future<void>.delayed(const Duration(milliseconds: 300), _reportRemote);
  }

  // ------------------------------------------------------- watch together

  /// Follows the room: others' play / pause / seek are applied here, and
  /// this user's own changes are sent (but not the ones just applied, so
  /// nothing echoes back).
  void _enterRoom() {
    _roomWasJoined = true;
    _roomSubs
      ..add(_room.playback.listen(_applyRemote))
      ..add(
        _room.itemChanges.listen((item) async {
          if (fromDescription(item).matchKey == widget.item.matchKey) return;
          final mine = await resolveForMe(ref, item);
          if (!mounted) return;
          if (mine == null) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(const SnackBar(content: Text("The room moved on to something that isn't on your servers.")));
            return;
          }
          _next = mine;
          _goNext(auto: false);
        }),
      );
    final last = _room.lastPlayback;
    if (last != null) _applyRemote(last);
    // The host keeps everyone within a couple of seconds.
    _heartbeat = Timer.periodic(const Duration(seconds: 8), (_) {
      if (ref.read(watchTogetherProvider).host && _player.state.playing) _sendRoomState();
    });
  }

  void _applyRemote(RoomPlayback p) {
    if (!mounted) return;
    _applyingRemoteUntil = DateTime.now().add(const Duration(milliseconds: 1500));
    final here = _player.state.position;
    // Allow for a little network delay when the room is playing.
    final target = p.position + (p.playing ? const Duration(milliseconds: 250) : Duration.zero);
    if ((here - target).abs() > const Duration(seconds: 2)) _player.seek(target);
    if (p.playing && !_player.state.playing) _player.play();
    if (!p.playing && _player.state.playing) _player.pause();
  }

  bool get _applyingRemote => DateTime.now().isBefore(_applyingRemoteUntil);

  void _sendRoomState() => _room.sendPlayback(playing: _player.state.playing, position: _player.state.position);

  /// Called on every position tick: a jump much bigger than the time that
  /// passed is a seek by this user.
  void _watchForSeek(Duration pos) {
    final now = DateTime.now();
    final expected = _lastPos + (_player.state.playing ? now.difference(_lastPosAt) * _speed : Duration.zero);
    final jumped = (pos - expected).abs() > const Duration(seconds: 3);
    _lastPos = pos;
    _lastPosAt = now;
    if (jumped && _inRoom && !_applyingRemote) _sendRoomState();
  }

  Future<void> _watchTogether() async {
    final room = ref.read(watchTogetherProvider);
    if (room.active && _inRoom) {
      setState(() => _roomPanel = !_roomPanel);
      return;
    }
    try {
      final code = await _room.start(widget.item);
      _enterRoom();
      _sendRoomState();
      if (!mounted) return;
      setState(() => _roomPanel = true);
      await showDialog<void>(
        context: context,
        builder: (d) => AlertDialog(
          title: const Text('Watch Together'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Text('Friends join with this code: Butterflix → For You → Watch Together → Join.'),
              const SizedBox(height: 16),
              SelectableText(code, style: const TextStyle(fontSize: 40, fontWeight: FontWeight.w900, letterSpacing: 8)),
              const SizedBox(height: 8),
              const Text(
                'Everyone plays it from their own server; play, pause and seeking stay in sync.',
                textAlign: TextAlign.center,
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () {
                Clipboard.setData(ClipboardData(text: code));
                Navigator.pop(d);
              },
              child: const Text('Copy code'),
            ),
            FilledButton(onPressed: () => Navigator.pop(d), child: const Text('Start')),
          ],
        ),
      );
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Couldn't start: $e")));
    }
  }

  void _showReaction(ChatLine line) {
    setState(() => _floatingReaction = line);
    _reactionTimer?.cancel();
    _reactionTimer = Timer(const Duration(milliseconds: 2200), () {
      if (mounted) setState(() => _floatingReaction = null);
    });
  }

  // ------------------------------------------------------------ versions

  /// Best copy on TVs and computers; phones cap at 1080p; on mobile data
  /// with data saving, the lightest copy.
  Future<VersionPreference> _preference() async {
    if (!_isMobile) return VersionPreference.best;
    // Runs from initState, before this screen may depend on MediaQuery, so
    // read the window's size straight from the view.
    final view = WidgetsBinding.instance.platformDispatcher.implicitView;
    final shortestSide = view == null ? 0.0 : (view.physicalSize / view.devicePixelRatio).shortestSide;
    final tv = shortestSide >= 700 && defaultTargetPlatform == TargetPlatform.android;
    if (tv) return VersionPreference.best;
    if (_prefs.dataSaver) {
      try {
        final net = await Connectivity().checkConnectivity();
        final cellular =
            net.contains(ConnectivityResult.mobile) &&
            !net.contains(ConnectivityResult.wifi) &&
            !net.contains(ConnectivityResult.ethernet);
        if (cellular) return const VersionPreference(smallest: true);
      } catch (_) {}
    }
    return const VersionPreference(maxHeight: 1080);
  }

  Future<void> _pickVersion() async {
    final session = _session;
    if (session == null) return;
    final look = context.look;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (sheet) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Version', style: Theme.of(sheet).textTheme.titleLarge),
            ),
            for (final v in session.versions)
              ListTile(
                title: Text(v.label),
                subtitle: v.name == null ? null : Text(v.name!, style: TextStyle(color: look.textDim)),
                trailing: v.id == session.versionId ? Icon(Icons.check_rounded, color: look.accent) : null,
                onTap: () {
                  Navigator.of(sheet).pop();
                  if (v.id != session.versionId) _switchVersion(v);
                },
              ),
          ],
        ),
      ),
    );
  }

  /// Reopens the stream on another copy, keeping the position.
  Future<void> _switchVersion(MediaVersion v) async {
    final server = _server;
    if (server == null) return;
    final pos = _player.state.position;
    _report(PlaybackEvent.stopped);
    try {
      final next = await server.startPlayback(widget.item, start: pos, versionId: v.id);
      if (!mounted) return;
      setState(() {
        _session = next;
        _floor = pos;
        _tracksChosen = false;
      });
      await _player.open(Media(next.url, httpHeaders: next.headers, start: pos));
      _report(PlaybackEvent.started);
    } catch (e) {
      if (mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text("Couldn't switch: $e")));
    }
  }

  // -------------------------------------------------------------- tracks

  /// Picks audio and subtitles once the file's tracks are known: the show's
  /// remembered choice first, then the language preferences.
  void _onTracks(Tracks tracks) {
    if (_tracksChosen || (tracks.audio.length <= 2 && tracks.subtitle.length <= 2)) return;
    _tracksChosen = true;
    final prefs = _prefs;
    final memory = ref.read(trackMemoryProvider).recall(widget.item);
    final audios = tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
    final subs = tracks.subtitle.where((t) => t.id != 'auto' && t.id != 'no').toList();

    final audioWant = memory?.audio ?? prefs.audioLanguage;
    if (audioWant.isNotEmpty) {
      final match =
          audios.where((t) => _trackKey(t.title, t.language) == audioWant).firstOrNull ??
          audios.where((t) => languageMatches(t.language, audioWant)).firstOrNull;
      if (match != null) _player.setAudioTrack(match);
    }

    final remembered = memory?.subtitle;
    if (remembered == 'off') {
      _player.setSubtitleTrack(SubtitleTrack.no());
    } else if (remembered != null) {
      final match = subs.where((t) => _trackKey(t.title, t.language) == remembered).firstOrNull;
      if (match != null) _player.setSubtitleTrack(match);
    } else {
      bool forced(SubtitleTrack t) => (t.title ?? '').toLowerCase().contains('forced');
      final inLanguage = subs.where((t) => languageMatches(t.language, prefs.subtitleLanguage)).toList();
      switch (prefs.subtitleMode) {
        case SubtitleMode.off:
          _player.setSubtitleTrack(SubtitleTrack.no());
        case SubtitleMode.forced:
          final f = inLanguage.where(forced).firstOrNull;
          _player.setSubtitleTrack(f ?? SubtitleTrack.no());
        case SubtitleMode.always:
          final full = inLanguage.where((t) => !forced(t)).firstOrNull ?? inLanguage.firstOrNull;
          if (full != null) _player.setSubtitleTrack(full);
      }
    }
  }

  static String _trackKey(String? title, String? language) => '${language ?? ''}|${title ?? ''}'.toLowerCase();

  Future<void> _pickTrack({required bool subtitles}) async {
    final tracks = _player.state.tracks;
    final current = _player.state.track;
    final look = context.look;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) {
        final options = subtitles
            ? tracks.subtitle.where((t) => t.id != 'auto').toList()
            : tracks.audio.where((t) => t.id != 'auto' && t.id != 'no').toList();
        return SafeArea(
          child: ListView(
            shrinkWrap: true,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                child: Text(subtitles ? 'Subtitles' : 'Audio', style: Theme.of(context).textTheme.titleLarge),
              ),
              if (options.isEmpty) const ListTile(title: Text('Only one choice in this file')),
              for (final t in options)
                ListTile(
                  title: Text(_trackName(t.id, t.title, t.language)),
                  trailing: (subtitles ? current.subtitle.id : current.audio.id) == t.id
                      ? Icon(Icons.check_rounded, color: look.accent)
                      : null,
                  onTap: () {
                    final memory = ref.read(trackMemoryProvider);
                    if (t is SubtitleTrack) {
                      _player.setSubtitleTrack(t);
                      memory.remember(widget.item, subtitle: t.id == 'no' ? 'off' : _trackKey(t.title, t.language));
                    }
                    if (t is AudioTrack) {
                      _player.setAudioTrack(t);
                      memory.remember(widget.item, audio: _trackKey(t.title, t.language));
                    }
                    Navigator.of(context).pop();
                  },
                ),
              if (!subtitles || options.isNotEmpty)
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 4, 20, 12),
                  child: Text(
                    'Remembered for ${widget.item.type == MediaType.episode ? 'this show' : 'this title'}.',
                    style: TextStyle(color: look.textDim, fontSize: 12.5),
                  ),
                ),
            ],
          ),
        );
      },
    );
  }

  static String _trackName(String id, String? title, String? language) {
    if (id == 'no') return 'Off';
    final parts = [
      if (title != null && title.isNotEmpty) title,
      if (language != null && language.isNotEmpty) language.toUpperCase(),
    ];
    return parts.isEmpty ? 'Track $id' : parts.join(' · ');
  }

  // ------------------------------------------------------- night / speed

  /// Night mode: mpv's dynamic audio normaliser lifts dialogue and tames
  /// explosions, so nothing needs the remote at 11 pm.
  void _applyNightMode(bool on) {
    if (kIsWeb) return;
    final platform = _player.platform;
    if (platform == null) return;
    (platform as dynamic).setProperty('af', on ? 'lavfi=[dynaudnorm=f=200:g=11:p=0.6:m=8]' : '');
  }

  void _toggleNight() {
    setState(() => _nightMode = !_nightMode);
    _applyNightMode(_nightMode);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(_nightMode ? 'Night mode on: quieter loud parts' : 'Night mode off'),
        duration: const Duration(seconds: 2),
      ),
    );
  }

  Future<void> _pickSpeed() async {
    final look = context.look;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      builder: (context) => SafeArea(
        child: ListView(
          shrinkWrap: true,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
              child: Text('Playback speed', style: Theme.of(context).textTheme.titleLarge),
            ),
            for (final s in const [0.5, 0.75, 1.0, 1.25, 1.5, 1.75, 2.0])
              ListTile(
                title: Text(s == 1 ? 'Normal' : '${s}x'),
                trailing: s == _speed ? Icon(Icons.check_rounded, color: look.accent) : null,
                onTap: () {
                  setState(() => _speed = s);
                  _player.setRate(s);
                  Navigator.of(context).pop();
                },
              ),
          ],
        ),
      ),
    );
  }

  // ---------------------------------------------------------- fullscreen

  Future<void> _toggleFullscreen() async {
    if (_isMobile) return;
    if (_fullscreen) {
      await defaultExitNativeFullscreen();
    } else {
      await defaultEnterNativeFullscreen();
    }
    if (mounted) setState(() => _fullscreen = !_fullscreen);
  }

  void _back() {
    if (_fullscreen && !_isMobile) {
      _toggleFullscreen();
    } else {
      Navigator.of(context).maybePop();
    }
  }

  // ------------------------------------------------------------ progress

  void _report(PlaybackEvent event) {
    final server = _server, session = _session;
    if (server == null || session == null) return;
    // Private profiles leave no trace on the servers.
    if (_private) return;
    // Fire and forget: a slow server should never stall the player.
    // Until the resume seek lands, mpv reports 0:00; don't let that wipe the
    // server's resume point.
    final now = _player.state.position;
    final position = now == Duration.zero ? _floor : now;
    server.report(session, event, position).catchError((Object e) {
      debugPrint('Progress report failed: $e');
    });
  }

  void _finish() {
    if (_stopped) return;
    _stopped = true;
    _ticker?.cancel();
    _report(PlaybackEvent.stopped);
    _mirror();
    _finishOffline();
  }

  /// Downloads: progress goes to the offline queue (sent when the server is
  /// reachable), and a finished travel episode makes room for the next.
  void _finishOffline() {
    if (_download == null || _private) return;
    final pos = _player.state.position;
    final total = _player.state.duration > Duration.zero
        ? _player.state.duration
        : (widget.item.runtime ?? Duration.zero);
    final played = _completed || (total > Duration.zero && pos.inMilliseconds >= total.inMilliseconds * 0.9);
    _offlineReports.add(widget.item, pos, played: played);
    unawaited(_offlineReports.flush().catchError((Object _) => 0));
    if (played) unawaited(_downloads.markWatched(widget.item));
  }

  /// One library across servers: what you watched here is copied to the
  /// title's other servers (resume point, or watched at 90 %+).
  void _mirror() {
    if (_private || _copies.isEmpty || _session == null) return;
    final pos = _player.state.position;
    final total = _player.state.duration > Duration.zero
        ? _player.state.duration
        : (widget.item.runtime ?? Duration.zero);
    final played = _completed || (total > Duration.zero && pos.inMilliseconds >= total.inMilliseconds * 0.9);
    // A few seconds of a long film isn't worth copying around.
    if (!played && pos < const Duration(seconds: 30) && pos.inMilliseconds < total.inMilliseconds * 0.1) return;
    _sync.mirror(_copies, position: pos, played: played);
  }

  @override
  void dispose() {
    _finish();
    _countdownTimer?.cancel();
    _heartbeat?.cancel();
    _reactionTimer?.cancel();
    _remoteTimer?.cancel();
    _remote?.close();
    for (final s in _roomSubs) {
      s.cancel();
    }
    // Closing the player leaves the room; moving to the next episode doesn't.
    if (!_advancing && _roomWasJoined) _room.leave();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    if (_fullscreen && !_advancing) defaultExitNativeFullscreen();
    super.dispose();
  }

  // ---------------------------------------------------------------- build

  Map<ShortcutActivator, VoidCallback> get _shortcuts => {
    const SingleActivator(LogicalKeyboardKey.space): () => _player.playOrPause(),
    const SingleActivator(LogicalKeyboardKey.keyK): () => _player.playOrPause(),
    const SingleActivator(LogicalKeyboardKey.arrowLeft): () =>
        _player.seek(_player.state.position - const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.arrowRight): () =>
        _player.seek(_player.state.position + const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.keyJ): () =>
        _player.seek(_player.state.position - const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.keyL): () =>
        _player.seek(_player.state.position + const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.arrowUp): () =>
        _player.setVolume((_player.state.volume + 5).clamp(0, 100)),
    const SingleActivator(LogicalKeyboardKey.arrowDown): () =>
        _player.setVolume((_player.state.volume - 5).clamp(0, 100)),
    const SingleActivator(LogicalKeyboardKey.keyM): () => _player.setVolume(_player.state.volume > 0 ? 0 : 100),
    const SingleActivator(LogicalKeyboardKey.keyF): _toggleFullscreen,
    const SingleActivator(LogicalKeyboardKey.escape): _back,
    const SingleActivator(LogicalKeyboardKey.keyS): () {
      final a = _active;
      if (a != null) _skip(a);
    },
    const SingleActivator(LogicalKeyboardKey.keyN): () => _goNext(auto: false),
    // TV remotes and media keys.
    const SingleActivator(LogicalKeyboardKey.select): () => _player.playOrPause(),
    const SingleActivator(LogicalKeyboardKey.mediaPlayPause): () => _player.playOrPause(),
    const SingleActivator(LogicalKeyboardKey.mediaPlay): () => _player.play(),
    const SingleActivator(LogicalKeyboardKey.mediaPause): () => _player.pause(),
    const SingleActivator(LogicalKeyboardKey.mediaFastForward): () =>
        _player.seek(_player.state.position + const Duration(seconds: 30)),
    const SingleActivator(LogicalKeyboardKey.mediaRewind): () =>
        _player.seek(_player.state.position - const Duration(seconds: 10)),
    const SingleActivator(LogicalKeyboardKey.mediaTrackNext): () => _goNext(auto: false),
    const SingleActivator(LogicalKeyboardKey.mediaStop): () => Navigator.of(context).maybePop(),
  };

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final item = widget.item;

    if (_error != null) {
      return Scaffold(
        backgroundColor: Colors.black,
        body: CenteredMessage(
          icon: Icons.error_outline_rounded,
          title: "Can't play this",
          body: '$_error',
          action: FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Back')),
        ),
      );
    }

    final accent = look.accentGradient?.colors.first ?? look.accent;
    final title = Expanded(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.cardTitle,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
          ),
          if (item.type == MediaType.episode && item.cardSubtitle != null)
            Text(
              item.cardSubtitle!,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(color: Colors.white70, fontSize: 13),
            ),
        ],
      ),
    );
    fm.IconButton button(String tip, IconData icon, VoidCallback onPressed, {bool on = false}) => fm.IconButton(
      tooltip: tip,
      icon: Icon(icon, color: on ? accent : Colors.white),
      onPressed: onPressed,
    );
    final topBar = <Widget>[
      button('Back', Icons.arrow_back_rounded, () => Navigator.of(context).maybePop()),
      const SizedBox(width: 8),
      title,
      if (!item.isAudio) button('Audio', Icons.audiotrack_rounded, () => _pickTrack(subtitles: false)),
      if (!item.isAudio) button('Subtitles', Icons.closed_caption_rounded, () => _pickTrack(subtitles: true)),
      if ((_session?.versions.length ?? 0) > 1) button('Version', Icons.high_quality_rounded, _pickVersion),
      button('Playback speed', Icons.speed_rounded, _pickSpeed, on: _speed != 1),
      if (!kIsWeb) button('Night mode', Icons.nightlight_round, _toggleNight, on: _nightMode),
      if (_next != null) button('Next episode', Icons.skip_next_rounded, () => _goNext(auto: false)),
      if (!kIsWeb) button('Watch Together', Icons.groups_rounded, _watchTogether, on: _roomWasJoined),
    ];

    final mobile = MaterialVideoControlsThemeData(
      topButtonBar: topBar,
      bottomButtonBar: const [MaterialPositionIndicator(), Spacer()],
      seekBarPositionColor: accent,
      seekBarThumbColor: accent,
      buttonBarButtonColor: Colors.white,
      seekOnDoubleTap: true,
    );
    final desktop = MaterialDesktopVideoControlsThemeData(
      topButtonBar: topBar,
      seekBarPositionColor: accent,
      seekBarThumbColor: accent,
      toggleFullscreenOnDoublePress: false,
      keyboardShortcuts: _shortcuts,
      bottomButtonBar: [
        const MaterialDesktopPlayOrPauseButton(),
        const MaterialDesktopVolumeButton(),
        const MaterialDesktopPositionIndicator(),
        const Spacer(),
        MaterialDesktopCustomButton(
          icon: Icon(_fullscreen ? Icons.fullscreen_exit_rounded : Icons.fullscreen_rounded),
          onPressed: _toggleFullscreen,
        ),
      ],
    );

    final wide = MediaQuery.sizeOf(context).width >= 700;
    final overlayBottom = wide ? 96.0 : 84.0;
    final active = _active;
    final showSkip = active != null && _prefs.skipFor(active.kind) == SkipMode.button && !_upNext && !_stillWatching;
    final room = ref.watch(watchTogetherProvider);
    if (room.chat.length > _seenChat) {
      final fresh = room.chat.sublist(_seenChat.clamp(0, room.chat.length));
      _seenChat = room.chat.length;
      final reaction = fresh.where((l) => l.reaction).lastOrNull;
      if (reaction != null) WidgetsBinding.instance.addPostFrameCallback((_) => _showReaction(reaction));
    }

    return PopScope(
      canPop: !(_fullscreen && !_isMobile),
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _toggleFullscreen();
      },
      child: Scaffold(
        backgroundColor: Colors.black,
        body: Stack(
          fit: StackFit.expand,
          children: [
            if (item.isAudio) ...[
              Artwork(url: item.backdropUrl ?? item.posterUrl, label: item.title, showLabel: false),
              ColoredBox(color: Colors.black.withValues(alpha: 0.6)),
              Center(
                child: SizedBox(
                  width: 320,
                  child: ClipRRect(
                    borderRadius: BorderRadius.circular(look.cardRadius),
                    child: AspectRatio(
                      aspectRatio: 1,
                      child: Artwork(url: item.posterUrl, label: item.title),
                    ),
                  ),
                ),
              ),
            ],
            MaterialVideoControlsTheme(
              normal: mobile,
              fullscreen: mobile,
              child: MaterialDesktopVideoControlsTheme(
                normal: desktop,
                fullscreen: desktop,
                child: fm.Theme(
                  data: fm.ThemeData(brightness: Brightness.dark, colorSchemeSeed: accent),
                  child: fm.Material(
                    type: fm.MaterialType.transparency,
                    child: Video(
                      controller: _video,
                      fill: item.isAudio ? Colors.transparent : Colors.black,
                      // TVs have no touch screen: the desktop controls take
                      // the remote's D-pad and media keys.
                      controls: _isTv ? MaterialDesktopVideoControls : AdaptiveVideoControls,
                      onEnterFullscreen: () async {},
                      onExitFullscreen: () async {},
                    ),
                  ),
                ),
              ),
            ),
            if (_session == null) const Center(child: CircularProgressIndicator()),
            Positioned(
              right: wide ? 40 : 16,
              bottom: overlayBottom,
              child: AnimatedSwitcher(
                duration: const Duration(milliseconds: 220),
                child: showSkip
                    ? _SkipButton(key: ValueKey(active), label: active.kind.action, onTap: () => _skip(active))
                    : const SizedBox.shrink(),
              ),
            ),
            if (_upNext && _next != null && !_stillWatching)
              Positioned(
                right: wide ? 40 : 16,
                bottom: overlayBottom,
                child: _UpNextCard(
                  next: _next!,
                  countdown: _countdown,
                  onPlay: () => _goNext(auto: false),
                  onDismiss: () => _hideUpNext(dismiss: true),
                ),
              ),
            if (_floatingReaction != null)
              Positioned(
                left: 32,
                bottom: overlayBottom + 20,
                child: _ReactionBubble(line: _floatingReaction!),
              ),
            if (_roomPanel && _roomWasJoined)
              Positioned(
                right: 0,
                top: 0,
                bottom: 0,
                child: _RoomPanel(
                  room: room,
                  onChat: _room.chat,
                  onReact: _room.react,
                  onClose: () => setState(() => _roomPanel = false),
                  onLeave: () {
                    _room.leave();
                    setState(() {
                      _roomPanel = false;
                      _roomWasJoined = false;
                    });
                  },
                ),
              ),
            if (_stillWatching)
              _StillWatching(
                onContinue: () {
                  setState(() => _stillWatching = false);
                  _player.play();
                },
                onStop: () => Navigator.of(context).maybePop(),
              ),
          ],
        ),
      ),
    );
  }
}

class _SkipButton extends StatelessWidget {
  const _SkipButton({super.key, required this.label, required this.onTap});

  final String label;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final radius = BorderRadius.circular(look.cardRadius < 8 ? 4 : 999);
    return Material(
      color: Colors.transparent,
      child: InkWell(
        borderRadius: radius,
        onTap: onTap,
        child: Ink(
          padding: const EdgeInsets.symmetric(horizontal: 22, vertical: 13),
          decoration: BoxDecoration(
            borderRadius: radius,
            color: Colors.black.withValues(alpha: 0.6),
            border: Border.all(color: Colors.white.withValues(alpha: 0.85), width: 1.5),
          ),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Text(
                label,
                style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700, fontSize: 16),
              ),
              const SizedBox(width: 8),
              const Icon(Icons.skip_next_rounded, color: Colors.white),
            ],
          ),
        ),
      ),
    );
  }
}

class _UpNextCard extends StatelessWidget {
  const _UpNextCard({required this.next, required this.countdown, required this.onPlay, required this.onDismiss});

  final MediaItem next;
  final int? countdown;
  final VoidCallback onPlay;
  final VoidCallback onDismiss;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return Frosted(
      radius: look.cardRadius < 8 ? 6 : 18,
      opacity: 0.85,
      child: SizedBox(
        width: 420,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(
            children: [
              SizedBox(
                width: 132,
                child: ClipRRect(
                  borderRadius: BorderRadius.circular(look.cardRadius * 0.6),
                  child: AspectRatio(
                    aspectRatio: 16 / 9,
                    child: Artwork(url: next.thumbUrl ?? next.backdropUrl, label: next.title, showLabel: false),
                  ),
                ),
              ),
              const SizedBox(width: 14),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      countdown == null ? 'Up next' : 'Next episode in $countdown',
                      style: TextStyle(color: look.textDim, fontSize: 12.5, fontWeight: FontWeight.w600),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      [?next.episodeLabel, next.title].join('  '),
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 10),
                    Wrap(
                      spacing: 6,
                      runSpacing: 6,
                      crossAxisAlignment: WrapCrossAlignment.center,
                      children: [
                        PlayButton(label: 'Play now', onPressed: onPlay),
                        TextButton(onPressed: onDismiss, child: const Text('Watch credits')),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StillWatching extends StatelessWidget {
  const _StillWatching({required this.onContinue, required this.onStop});

  final VoidCallback onContinue;
  final VoidCallback onStop;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    return ColoredBox(
      color: Colors.black.withValues(alpha: 0.75),
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Text(
              'Still watching?',
              style: TextStyle(color: Colors.white, fontSize: 30, fontWeight: FontWeight.w800),
            ),
            const SizedBox(height: 8),
            Text('Three episodes played in a row.', style: TextStyle(color: look.textDim)),
            const SizedBox(height: 24),
            Wrap(
              spacing: 12,
              children: [
                PlayButton(label: 'Keep watching', onPressed: onContinue),
                SoftButton(label: 'Stop', icon: Icons.stop_rounded, onPressed: onStop),
              ],
            ),
          ],
        ),
      ),
    );
  }
}

class _ReactionBubble extends StatelessWidget {
  const _ReactionBubble({required this.line});

  final ChatLine line;

  @override
  Widget build(BuildContext context) {
    return TweenAnimationBuilder<double>(
      tween: Tween(begin: 0.6, end: 1),
      duration: const Duration(milliseconds: 300),
      curve: Curves.elasticOut,
      builder: (context, v, child) => Transform.scale(scale: v, child: child),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
        decoration: BoxDecoration(color: Colors.black.withValues(alpha: 0.6), borderRadius: BorderRadius.circular(999)),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(line.text, style: const TextStyle(fontSize: 34)),
            const SizedBox(width: 8),
            Text(
              line.from,
              style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    );
  }
}

/// Members, chat and reactions for a Watch Together room.
class _RoomPanel extends StatefulWidget {
  const _RoomPanel({
    required this.room,
    required this.onChat,
    required this.onReact,
    required this.onClose,
    required this.onLeave,
  });

  final RoomState room;
  final ValueChanged<String> onChat;
  final ValueChanged<String> onReact;
  final VoidCallback onClose;
  final VoidCallback onLeave;

  @override
  State<_RoomPanel> createState() => _RoomPanelState();
}

class _RoomPanelState extends State<_RoomPanel> {
  final _text = TextEditingController();

  @override
  void dispose() {
    _text.dispose();
    super.dispose();
  }

  void _send() {
    widget.onChat(_text.text);
    _text.clear();
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final room = widget.room;
    return Frosted(
      radius: 0,
      opacity: 0.9,
      child: SizedBox(
        width: 320,
        child: SafeArea(
          left: false,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    const Icon(Icons.groups_rounded, color: Colors.white),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        'Watch Together · ${room.code ?? ''}',
                        style: const TextStyle(color: Colors.white, fontWeight: FontWeight.w700),
                      ),
                    ),
                    IconButton(
                      tooltip: 'Hide',
                      icon: const Icon(Icons.close_rounded, color: Colors.white),
                      onPressed: widget.onClose,
                    ),
                  ],
                ),
                Text(
                  ['${room.members.length} watching', if (room.hostName != null) 'host: ${room.hostName}'].join(' · '),
                  style: TextStyle(color: look.textDim, fontSize: 12.5),
                ),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: [for (final m in room.members) Chip(label: Text(m), visualDensity: VisualDensity.compact)],
                ),
                if (room.error != null)
                  Padding(
                    padding: const EdgeInsets.only(top: 8),
                    child: Text(room.error!, style: TextStyle(color: Theme.of(context).colorScheme.error)),
                  ),
                const Divider(height: 24),
                Expanded(
                  child: ListView(
                    reverse: true,
                    children: [
                      for (final line in room.chat.reversed)
                        Padding(
                          padding: const EdgeInsets.symmetric(vertical: 3),
                          child: Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(
                                  text: '${line.from}  ',
                                  style: TextStyle(color: look.textDim, fontWeight: FontWeight.w600),
                                ),
                                TextSpan(
                                  text: line.text,
                                  style: TextStyle(color: Colors.white, fontSize: line.reaction ? 22 : 14),
                                ),
                              ],
                            ),
                          ),
                        ),
                    ],
                  ),
                ),
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    for (final e in const ['👍', '😂', '😮', '😢', '❤️', '🔥'])
                      InkWell(
                        borderRadius: BorderRadius.circular(20),
                        onTap: () => widget.onReact(e),
                        child: Padding(
                          padding: const EdgeInsets.all(6),
                          child: Text(e, style: const TextStyle(fontSize: 22)),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 8),
                TextField(
                  controller: _text,
                  onSubmitted: (_) => _send(),
                  decoration: InputDecoration(
                    hintText: 'Say something',
                    suffixIcon: IconButton(tooltip: 'Send', icon: const Icon(Icons.send_rounded), onPressed: _send),
                  ),
                ),
                const SizedBox(height: 8),
                TextButton(onPressed: widget.onLeave, child: const Text('Leave room')),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
