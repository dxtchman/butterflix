// ignore: deprecated_member_use
import 'package:flutter/material.dart' as fm;
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';
import 'package:media_kit/media_kit.dart';
import 'package:media_kit_video/media_kit_video.dart';

import '../core/device.dart';
import '../core/media_server.dart';
import '../core/models.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';

String _time(DateTime t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';

/// Live TV from every server that has a tuner: what's on now, a guide grid,
/// and recordings.
class LiveTvScreen extends ConsumerStatefulWidget {
  const LiveTvScreen({super.key});

  @override
  ConsumerState<LiveTvScreen> createState() => _LiveTvScreenState();
}

class _LiveTvScreenState extends ConsumerState<LiveTvScreen> {
  int _tab = 0;

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;
    return Padding(
      padding: EdgeInsets.only(top: top),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: EdgeInsets.fromLTRB(side, 20, side, 12),
            child: Row(
              children: [
                Expanded(child: Text('Live TV', style: Theme.of(context).textTheme.headlineMedium)),
                SegmentedButton<int>(
                  showSelectedIcon: false,
                  segments: const [
                    ButtonSegment(value: 0, label: Text('On now')),
                    ButtonSegment(value: 1, label: Text('Guide')),
                    ButtonSegment(value: 2, label: Text('Recordings')),
                  ],
                  selected: {_tab},
                  onSelectionChanged: (s) => setState(() => _tab = s.first),
                ),
              ],
            ),
          ),
          Expanded(
            child: switch (_tab) {
              0 => _OnNow(side: side),
              1 => _Guide(side: side),
              _ => _Recordings(side: side),
            },
          ),
        ],
      ),
    );
  }
}

Future<void> _programSheet(BuildContext context, WidgetRef ref, LiveProgram p, LiveChannel? channel) {
  final look = context.look;
  final now = DateTime.now();
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(p.title, style: Theme.of(sheet).textTheme.titleLarge),
            Text(
              [?channel?.name, '${_time(p.start)}–${_time(p.end)}', ?p.episodeTitle].join(' · '),
              style: TextStyle(color: look.textDim),
            ),
            if (p.overview != null) ...[const SizedBox(height: 10), Text(p.overview!)],
            const SizedBox(height: 18),
            Wrap(
              spacing: 10,
              runSpacing: 10,
              children: [
                if (channel != null && p.isOnAt(now))
                  PlayButton(
                    label: 'Watch live',
                    onPressed: () {
                      Navigator.of(sheet).pop();
                      watchChannel(context, channel);
                    },
                  ),
                if (p.end.isAfter(now))
                  SoftButton(
                    label: p.timerId == null ? 'Record' : 'Cancel recording',
                    icon: p.timerId == null ? Icons.fiber_manual_record_rounded : Icons.cancel_outlined,
                    onPressed: () async {
                      Navigator.of(sheet).pop();
                      final server = ref.read(serversProvider)[p.accountId];
                      final messenger = ScaffoldMessenger.of(context);
                      try {
                        if (p.timerId == null) {
                          await server?.record(p);
                          messenger.showSnackBar(SnackBar(content: Text('Recording "${p.title}"')));
                        } else {
                          final timers = await ref.read(timersProvider.future);
                          final t = timers.where((t) => t.id == p.timerId).firstOrNull;
                          if (t != null) await server?.cancelTimer(t);
                          messenger.showSnackBar(const SnackBar(content: Text('Recording cancelled')));
                        }
                        ref
                          ..invalidate(guideProvider)
                          ..invalidate(timersProvider)
                          ..invalidate(liveChannelsProvider);
                      } catch (e) {
                        messenger.showSnackBar(SnackBar(content: Text('$e')));
                      }
                    },
                  ),
              ],
            ),
          ],
        ),
      ),
    ),
  );
}

void watchChannel(BuildContext context, LiveChannel channel) =>
    Navigator.of(context)
        .push(MaterialPageRoute(fullscreenDialog: true, builder: (_) => LivePlayerScreen(channel: channel)));

class _OnNow extends ConsumerWidget {
  const _OnNow({required this.side});

  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final channels = ref.watch(liveChannelsProvider);
    final now = DateTime.now();
    return channels.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => CenteredMessage(icon: Icons.live_tv_rounded, title: "Couldn't load channels", body: '$e'),
      data: (list) => GridView.builder(
        padding: EdgeInsets.fromLTRB(side, 4, side, 48),
        gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: context.isWide ? 360 : 400,
          mainAxisSpacing: 14,
          crossAxisSpacing: 14,
          mainAxisExtent: 128,
        ),
        itemCount: list.length,
        itemBuilder: (context, i) {
          final c = list[i];
          final p = c.current;
          return Pressable(
            onTap: () => watchChannel(context, c),
            child: Frosted(
              radius: look.cardRadius < 8 ? 6 : 16,
              child: Padding(
                padding: const EdgeInsets.all(14),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        if (c.number != null)
                          Container(
                            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                            margin: const EdgeInsets.only(right: 8),
                            decoration: BoxDecoration(color: look.surfaceHigh, borderRadius: BorderRadius.circular(6)),
                            child: Text(c.number!, style: const TextStyle(fontWeight: FontWeight.w800)),
                          ),
                        Expanded(
                          child: Text(
                            c.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(fontWeight: FontWeight.w700),
                          ),
                        ),
                        const Icon(Icons.play_circle_outline_rounded),
                      ],
                    ),
                    const Spacer(),
                    Text(
                      p?.title ?? 'No guide data',
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600),
                    ),
                    if (p != null) ...[
                      Text('${_time(p.start)}–${_time(p.end)}', style: TextStyle(color: look.textDim, fontSize: 12.5)),
                      const SizedBox(height: 6),
                      ClipRRect(
                        borderRadius: BorderRadius.circular(2),
                        child: ProgressStripe(value: p.progressAt(now)),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          );
        },
      ),
    );
  }
}

/// Channels down the side, time across; one horizontal scroll for all rows.
class _Guide extends ConsumerWidget {
  const _Guide({required this.side});

  final double side;
  static const _pxPerMinute = 5.0;
  static const _rowHeight = 64.0;
  static const _channelWidth = 140.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final channels = ref.watch(liveChannelsProvider).value ?? const <LiveChannel>[];
    final guide = ref.watch(guideProvider);
    final now = DateTime.now();
    final origin = DateTime(now.year, now.month, now.day, now.hour, now.minute < 30 ? 0 : 30);
    final end = origin.add(const Duration(hours: 6));
    double x(DateTime t) => (t.difference(origin).inMinutes.clamp(0, 360)) * _pxPerMinute;
    final width = x(end);
    return guide.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => CenteredMessage(icon: Icons.grid_on_rounded, title: "Couldn't load the guide", body: '$e'),
      data: (programs) => SingleChildScrollView(
        padding: EdgeInsets.fromLTRB(side, 0, side, 48),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: _channelWidth,
              child: Column(
                children: [
                  const SizedBox(height: 32),
                  for (final c in channels)
                    Container(
                      height: _rowHeight,
                      alignment: Alignment.centerLeft,
                      padding: const EdgeInsets.only(right: 8),
                      child: Text(
                        [?c.number, c.name].join('  '),
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(fontWeight: FontWeight.w700),
                      ),
                    ),
                ],
              ),
            ),
            Expanded(
              child: SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                child: SizedBox(
                  width: width,
                  child: Stack(
                    children: [
                      Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          SizedBox(
                            height: 32,
                            child: Stack(
                              children: [
                                for (var m = 0; m < 360; m += 30)
                                  Positioned(
                                    left: m * _pxPerMinute,
                                    top: 6,
                                    child: Text(
                                      _time(origin.add(Duration(minutes: m))),
                                      style: TextStyle(color: look.textDim, fontSize: 12.5),
                                    ),
                                  ),
                              ],
                            ),
                          ),
                          for (final c in channels)
                            SizedBox(
                              height: _rowHeight,
                              child: Stack(
                                children: [
                                  for (final p in programs.where(
                                    (p) => p.channelId == c.id && p.accountId == c.accountId && p.end.isAfter(origin),
                                  ))
                                    Positioned(
                                      left: x(p.start),
                                      width: (x(p.end) - x(p.start) - 4).clamp(8, width),
                                      top: 4,
                                      bottom: 4,
                                      child: _GuideCell(program: p, channel: c, now: now),
                                    ),
                                ],
                              ),
                            ),
                        ],
                      ),
                      // The "now" line.
                      Positioned(
                        left: x(now),
                        top: 24,
                        bottom: 0,
                        child: Container(width: 2, color: look.accentGradient?.colors.first ?? look.accent),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _GuideCell extends ConsumerWidget {
  const _GuideCell({required this.program, required this.channel, required this.now});

  final LiveProgram program;
  final LiveChannel channel;
  final DateTime now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final p = program;
    final on = p.isOnAt(now);
    return Pressable(
      radius: 8,
      onTap: () => _programSheet(context, ref, p, channel),
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
        decoration: BoxDecoration(
          color: on ? look.surfaceHigh : look.surface,
          borderRadius: BorderRadius.circular(8),
          border: Border.all(color: on ? (look.accentGradient?.colors.first ?? look.accent) : look.surfaceHigh),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Row(
              children: [
                if (p.timerId != null)
                  const Padding(
                    padding: EdgeInsets.only(right: 4),
                    child: Icon(Icons.fiber_manual_record_rounded, size: 12, color: Color(0xFFFF4D4D)),
                  ),
                Expanded(
                  child: Text(
                    p.title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                  ),
                ),
              ],
            ),
            Text(
              '${_time(p.start)}–${_time(p.end)}',
              maxLines: 1,
              overflow: TextOverflow.clip,
              style: TextStyle(color: look.textDim, fontSize: 11.5),
            ),
          ],
        ),
      ),
    );
  }
}

class _Recordings extends ConsumerWidget {
  const _Recordings({required this.side});

  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final timers = ref.watch(timersProvider).value ?? const <RecordingTimer>[];
    final recordings = ref.watch(recordingsProvider).value ?? const <MediaItem>[];
    if (timers.isEmpty && recordings.isEmpty) {
      return const CenteredMessage(
        icon: Icons.fiber_manual_record_outlined,
        title: 'No recordings',
        body: 'Pick a programme in the guide and choose Record.',
      );
    }
    return ListView(
      padding: EdgeInsets.fromLTRB(side, 4, side, 48),
      children: [
        if (timers.isNotEmpty) ...[
          Text('Scheduled', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 8),
          for (final t in timers)
            ListTile(
              contentPadding: EdgeInsets.zero,
              leading: const Icon(Icons.schedule_rounded),
              title: Text(t.title),
              subtitle: Text(
                [?t.channelName, '${_time(t.start)}–${_time(t.end)}', ?t.status].join(' · '),
                style: TextStyle(color: look.textDim),
              ),
              trailing: IconButton(
                tooltip: 'Cancel recording',
                icon: const Icon(Icons.cancel_outlined),
                onPressed: () async {
                  await ref.read(serversProvider)[t.accountId]?.cancelTimer(t);
                  ref
                    ..invalidate(timersProvider)
                    ..invalidate(guideProvider);
                },
              ),
            ),
          const SizedBox(height: 20),
        ],
        if (recordings.isNotEmpty)
          MediaRow(
            row: HomeRow(title: 'Recorded', items: recordings, shape: RowShape.landscape),
            sidePadding: 0,
          ),
      ],
    );
  }
}

/// Plays a live channel; channel up / down moves through the list.
class LivePlayerScreen extends ConsumerStatefulWidget {
  const LivePlayerScreen({super.key, required this.channel});

  final LiveChannel channel;

  @override
  ConsumerState<LivePlayerScreen> createState() => _LivePlayerScreenState();
}

class _LivePlayerScreenState extends ConsumerState<LivePlayerScreen> {
  late final Player _player = Player(configuration: const PlayerConfiguration(title: 'Butterflix'));
  late final VideoController _video = VideoController(_player, configuration: VideoSupport.configuration);
  late LiveChannel _channel = widget.channel;
  late final Map<String, MediaServer> _servers = ref.read(serversProvider);
  PlaybackSession? _session;
  Object? _error;

  @override
  void initState() {
    super.initState();
    _tune(_channel);
  }

  Future<void> _tune(LiveChannel c) async {
    final old = _session;
    if (old != null) _servers[old.item.accountId]?.stopLive(old).catchError((Object _) {});
    setState(() {
      _channel = c;
      _session = null;
      _error = null;
    });
    try {
      final server = _servers[c.accountId];
      if (server == null) throw ApiException('That server is no longer signed in.');
      final session = await server.playChannel(c);
      if (!mounted) return;
      setState(() => _session = session);
      await _player.open(Media(session.url, httpHeaders: session.headers));
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _step(int delta) {
    final list = ref.read(liveChannelsProvider).value ?? const <LiveChannel>[];
    if (list.isEmpty) return;
    final i = list.indexWhere((c) => c.key == _channel.key);
    _tune(list[(i + delta) % list.length]);
  }

  @override
  void dispose() {
    final s = _session;
    if (s != null) _servers[s.item.accountId]?.stopLive(s).catchError((Object _) {});
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final accent = look.accentGradient?.colors.first ?? look.accent;
    final p = _channel.current;
    final topBar = <Widget>[
      fm.IconButton(
        tooltip: 'Back',
        icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
        onPressed: () => Navigator.of(context).maybePop(),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(
              [?_channel.number, _channel.name].join('  '),
              style: const TextStyle(color: Colors.white, fontSize: 17, fontWeight: FontWeight.w700),
            ),
            if (p != null) Text(p.title, style: const TextStyle(color: Colors.white70, fontSize: 13)),
          ],
        ),
      ),
      fm.IconButton(
        tooltip: 'Channel down',
        icon: const Icon(Icons.keyboard_arrow_down_rounded, color: Colors.white),
        onPressed: () => _step(-1),
      ),
      fm.IconButton(
        tooltip: 'Channel up',
        icon: const Icon(Icons.keyboard_arrow_up_rounded, color: Colors.white),
        onPressed: () => _step(1),
      ),
    ];
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          MaterialVideoControlsTheme(
            normal: MaterialVideoControlsThemeData(topButtonBar: topBar, seekBarPositionColor: accent),
            fullscreen: MaterialVideoControlsThemeData(topButtonBar: topBar, seekBarPositionColor: accent),
            child: MaterialDesktopVideoControlsTheme(
              normal: MaterialDesktopVideoControlsThemeData(topButtonBar: topBar, seekBarPositionColor: accent),
              fullscreen: MaterialDesktopVideoControlsThemeData(topButtonBar: topBar, seekBarPositionColor: accent),
              child: fm.Theme(
                data: fm.ThemeData(brightness: Brightness.dark, colorSchemeSeed: accent),
                child: fm.Material(
                  type: fm.MaterialType.transparency,
                  child: Video(controller: _video, controls: AdaptiveVideoControls),
                ),
              ),
            ),
          ),
          if (_session == null && _error == null) const Center(child: CircularProgressIndicator()),
          if (_error != null)
            CenteredMessage(
              icon: Icons.live_tv_rounded,
              title: "Can't tune ${_channel.name}",
              body: '$_error',
              action: FilledButton(onPressed: () => Navigator.of(context).maybePop(), child: const Text('Back')),
            ),
        ],
      ),
    );
  }
}
