import 'dart:async';

// media_kit_video's controls are still built on the framework's deprecated
// Material library, which is a separate copy from package:material_ui. The
// player gives them that library's Theme and Material (as `fm`), and the
// buttons Mediafy adds to the controls are fm widgets too, so they work in
// media_kit's fullscreen route as well. Everything else uses material_ui.
// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/media_server.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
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
    ..invalidate(childrenProvider);
}

/// Full-screen playback through libmpv (media_kit) on every platform, so
/// MKV, HEVC, HDR and ASS/PGS subtitles play the same on a phone as on a PC.
class PlayerScreen extends ConsumerStatefulWidget {
  const PlayerScreen({super.key, required this.item, this.start = Duration.zero});

  final MediaItem item;
  final Duration start;

  @override
  ConsumerState<PlayerScreen> createState() => _PlayerScreenState();
}

class _PlayerScreenState extends ConsumerState<PlayerScreen> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: 'Mediafy'));
  late final VideoController _video = VideoController(_player);
  final _subs = <StreamSubscription<Object?>>[];
  Timer? _ticker;

  MediaServer? _server;
  PlaybackSession? _session;
  Object? _error;
  bool _stopped = false;
  bool _wasPlaying = false;

  @override
  void initState() {
    super.initState();
    _begin();
  }

  Future<void> _begin() async {
    try {
      _server = serverOf(ref, widget.item.accountId);
      final session = await _server!.startPlayback(widget.item, start: widget.start);
      if (!mounted) return;
      _session = session;
      await _player.open(
        Media(session.url, httpHeaders: session.headers, start: widget.start > Duration.zero ? widget.start : null),
      );
      _report(PlaybackEvent.started);
      _subs
        ..add(
          _player.stream.playing.listen((playing) {
            if (_wasPlaying && !playing) _report(PlaybackEvent.paused);
            if (!_wasPlaying && playing) _report(PlaybackEvent.progress);
            _wasPlaying = playing;
          }),
        )
        ..add(
          _player.stream.completed.listen((done) {
            if (done) {
              _finish();
              if (mounted) Navigator.of(context).maybePop();
            }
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

  void _report(PlaybackEvent event) {
    final server = _server, session = _session;
    if (server == null || session == null) return;
    // Fire and forget: a slow server should never stall the player.
    // Until the resume seek lands, mpv reports 0:00; don't let that wipe the
    // server's resume point.
    final now = _player.state.position;
    final position = now == Duration.zero ? widget.start : now;
    server.report(session, event, position).catchError((Object e) {
      debugPrint('Progress report failed: $e');
    });
  }

  void _finish() {
    if (_stopped) return;
    _stopped = true;
    _ticker?.cancel();
    _report(PlaybackEvent.stopped);
  }

  @override
  void dispose() {
    _finish();
    for (final s in _subs) {
      s.cancel();
    }
    _player.dispose();
    super.dispose();
  }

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
                    if (t is SubtitleTrack) _player.setSubtitleTrack(t);
                    if (t is AudioTrack) _player.setAudioTrack(t);
                    Navigator.of(context).pop();
                  },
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
    final back = fm.IconButton(
      tooltip: 'Back',
      icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
      onPressed: () => Navigator.of(context).maybePop(),
    );
    final audio = fm.IconButton(
      tooltip: 'Audio',
      icon: const Icon(Icons.audiotrack_rounded, color: Colors.white),
      onPressed: () => _pickTrack(subtitles: false),
    );
    final subs = fm.IconButton(
      tooltip: 'Subtitles',
      icon: const Icon(Icons.closed_caption_rounded, color: Colors.white),
      onPressed: () => _pickTrack(subtitles: true),
    );
    final topBar = <Widget>[back, const SizedBox(width: 8), title, if (!item.isAudio) audio, if (!item.isAudio) subs];

    final mobile = MaterialVideoControlsThemeData(
      topButtonBar: topBar,
      seekBarPositionColor: accent,
      seekBarThumbColor: accent,
      buttonBarButtonColor: Colors.white,
    );
    final desktop = MaterialDesktopVideoControlsThemeData(
      topButtonBar: topBar,
      seekBarPositionColor: accent,
      seekBarThumbColor: accent,
    );

    return Scaffold(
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
                    controls: AdaptiveVideoControls,
                  ),
                ),
              ),
            ),
          ),
          if (_session == null) const Center(child: CircularProgressIndicator()),
        ],
      ),
    );
  }
}
