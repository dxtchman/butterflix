import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/remote.dart';
import '../theme/mediafy_theme.dart';
import 'common.dart';

/// Phone as a remote: controls Mediafy playing on a TV or computer in the
/// same household (through the Hub).
class RemoteScreen extends ConsumerStatefulWidget {
  const RemoteScreen({super.key});

  @override
  ConsumerState<RemoteScreen> createState() => _RemoteScreenState();
}

class _RemoteScreenState extends ConsumerState<RemoteScreen> {
  String? _selected;
  Object? _error;
  double? _dragging;

  @override
  void initState() {
    super.initState();
    ref.read(remoteControlProvider.notifier).connect().catchError((Object e) {
      if (mounted) setState(() => _error = e);
    });
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final players = ref.watch(remoteControlProvider);
    final remote = ref.read(remoteControlProvider.notifier);
    final player = players.where((p) => p.id == _selected).firstOrNull ?? players.firstOrNull;
    final s = player?.status;
    void send(Map<String, Object?> c) => player == null ? null : remote.send(player.id, c);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 520),
              child: ListView(
                padding: const EdgeInsets.all(20),
                children: [
                  Row(
                    children: [
                      IconButton(
                        tooltip: 'Back',
                        icon: const Icon(Icons.arrow_back_rounded),
                        onPressed: () => Navigator.of(context).maybePop(),
                      ),
                      const SizedBox(width: 8),
                      Text('Remote', style: Theme.of(context).textTheme.headlineMedium),
                    ],
                  ),
                  const SizedBox(height: 16),
                  if (_error != null)
                    CenteredMessage(icon: Icons.hub_outlined, title: "Can't reach the Hub", body: '$_error')
                  else if (players.isEmpty)
                    const CenteredMessage(
                      icon: Icons.cast_rounded,
                      title: 'Nothing playing',
                      body:
                          'Start something in Mediafy on a TV or computer paired with your Hub, and it shows up here.',
                    )
                  else ...[
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final p in players)
                          ChoiceChip(
                            avatar: const Icon(Icons.tv_rounded, size: 18),
                            label: Text(p.name),
                            selected: p.id == player?.id,
                            showCheckmark: false,
                            onSelected: (_) => setState(() => _selected = p.id),
                          ),
                      ],
                    ),
                    const SizedBox(height: 24),
                    Frosted(
                      radius: look.cardRadius < 8 ? 8 : 22,
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          children: [
                            Text(
                              s?.title.isNotEmpty == true ? s!.title : 'Waiting for the player…',
                              textAlign: TextAlign.center,
                              style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w800),
                            ),
                            if (s?.subtitle != null)
                              Text(
                                s!.subtitle!,
                                style: TextStyle(color: look.textDim),
                                textAlign: TextAlign.center,
                              ),
                            const SizedBox(height: 16),
                            if (s != null && s.duration > Duration.zero) ...[
                              Slider(
                                value: (_dragging ?? s.position.inMilliseconds / s.duration.inMilliseconds).clamp(0, 1),
                                onChanged: (v) => setState(() => _dragging = v),
                                onChangeEnd: (v) {
                                  send({'action': 'seekTo', 'positionMs': (v * s.duration.inMilliseconds).round()});
                                  setState(() => _dragging = null);
                                },
                              ),
                              Row(
                                mainAxisAlignment: MainAxisAlignment.spaceBetween,
                                children: [
                                  Text(formatClock(s.position), style: TextStyle(color: look.textDim)),
                                  Text(formatClock(s.duration), style: TextStyle(color: look.textDim)),
                                ],
                              ),
                            ],
                            const SizedBox(height: 12),
                            Row(
                              mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                              children: [
                                IconButton(
                                  tooltip: 'Back 10 seconds',
                                  iconSize: 36,
                                  icon: const Icon(Icons.replay_10_rounded),
                                  onPressed: () => send({'action': 'seek', 'deltaMs': -10000}),
                                ),
                                IconButton.filled(
                                  tooltip: s?.playing == true ? 'Pause' : 'Play',
                                  iconSize: 52,
                                  icon: Icon(s?.playing == true ? Icons.pause_rounded : Icons.play_arrow_rounded),
                                  onPressed: () => send({'action': 'playpause'}),
                                ),
                                IconButton(
                                  tooltip: 'Forward 30 seconds',
                                  iconSize: 36,
                                  icon: const Icon(Icons.forward_30_rounded),
                                  onPressed: () => send({'action': 'seek', 'deltaMs': 30000}),
                                ),
                              ],
                            ),
                            const SizedBox(height: 12),
                            Wrap(
                              spacing: 10,
                              runSpacing: 10,
                              alignment: WrapAlignment.center,
                              children: [
                                if (s?.skipLabel != null)
                                  FilledButton.icon(
                                    icon: const Icon(Icons.skip_next_rounded),
                                    label: Text(s!.skipLabel!),
                                    onPressed: () => send({'action': 'skip'}),
                                  ),
                                if (s?.hasNext == true)
                                  OutlinedButton.icon(
                                    icon: const Icon(Icons.queue_play_next_rounded),
                                    label: const Text('Next episode'),
                                    onPressed: () => send({'action': 'next'}),
                                  ),
                                OutlinedButton.icon(
                                  icon: const Icon(Icons.stop_rounded),
                                  label: const Text('Stop'),
                                  onPressed: () => send({'action': 'stop'}),
                                ),
                              ],
                            ),
                            const SizedBox(height: 16),
                            Row(
                              children: [
                                Icon(Icons.volume_down_rounded, color: look.textDim),
                                Expanded(
                                  child: Slider(
                                    value: (s?.volume ?? 100).clamp(0, 100) / 100,
                                    onChanged: (v) => send({'action': 'volume', 'value': (v * 100).round()}),
                                  ),
                                ),
                                Icon(Icons.volume_up_rounded, color: look.textDim),
                              ],
                            ),
                          ],
                        ),
                      ),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
