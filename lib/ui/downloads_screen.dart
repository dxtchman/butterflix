import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/downloads.dart';
import '../core/models.dart';
import '../theme/butterflix_theme.dart';
import 'common.dart';
import 'player_screen.dart';

String formatBytes(int b) {
  if (b >= 1e9) return '${(b / 1e9).toStringAsFixed(1)} GB';
  if (b >= 1e6) return '${(b / 1e6).toStringAsFixed(0)} MB';
  return '${(b / 1e3).toStringAsFixed(0)} KB';
}

/// Download / progress / downloaded button for a movie or episode.
class DownloadButton extends ConsumerWidget {
  const DownloadButton({super.key, required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (kIsWeb || !item.isPlayable) return const SizedBox.shrink();
    ref.watch(downloadsProvider);
    final downloads = ref.read(downloadsProvider.notifier);
    final r = downloads.recordFor(item);
    final (label, icon) = switch (r?.state) {
      null => ('Download', Icons.download_rounded),
      DownloadState.done => ('Downloaded', Icons.download_done_rounded),
      DownloadState.failed => ('Retry download', Icons.refresh_rounded),
      DownloadState.waitingForWifi => ('Waiting for Wi-Fi', Icons.wifi_off_rounded),
      DownloadState.queued => ('Queued', Icons.schedule_rounded),
      DownloadState.downloading => (
        r!.progress == null ? 'Downloading' : '${(r.progress! * 100).round()}%',
        Icons.downloading_rounded,
      ),
    };
    return SoftButton(
      label: label,
      icon: icon,
      onPressed: () async {
        if (r == null) {
          await downloads.add(item);
        } else if (r.state == DownloadState.failed) {
          await downloads.remove(item);
          await downloads.add(item);
        } else if (r.state == DownloadState.done ||
            r.state == DownloadState.downloading ||
            r.state == DownloadState.queued) {
          final ok = await showDialog<bool>(
            context: context,
            builder: (d) => AlertDialog(
              title: Text(r.state == DownloadState.done ? 'Remove download?' : 'Cancel download?'),
              content: Text(
                r.state == DownloadState.done
                    ? 'Frees ${formatBytes(r.bytes)} on this device.'
                    : 'Stops and deletes it.',
              ),
              actions: [
                TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Keep')),
                FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Remove')),
              ],
            ),
          );
          if (ok == true) await downloads.remove(item);
        } else {
          downloads.resume();
        }
      },
    );
  }
}

/// Everything downloaded on this device, playable offline.
class DownloadsScreen extends ConsumerWidget {
  const DownloadsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final records = ref.watch(downloadsProvider);
    final downloads = ref.read(downloadsProvider.notifier);
    final done = records.where((r) => r.state == DownloadState.done).toList();
    final busy = records.where((r) => r.state != DownloadState.done).toList();
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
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
                  Expanded(child: Text('Downloads', style: Theme.of(context).textTheme.headlineMedium)),
                  Text(formatBytes(downloads.usedBytes), style: TextStyle(color: look.textDim)),
                ],
              ),
              const SizedBox(height: 8),
              const DownloadSettings(),
              const SizedBox(height: 20),
              if (records.isEmpty)
                const CenteredMessage(
                  icon: Icons.download_for_offline_outlined,
                  title: 'Nothing downloaded yet',
                  body: 'Tap Download on a movie or episode to watch it without a connection.',
                ),
              if (busy.isNotEmpty) ...[
                Text('In progress', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final r in busy) _DownloadTile(record: r),
                const SizedBox(height: 20),
              ],
              if (done.isNotEmpty) ...[
                Text('Ready to watch offline', style: Theme.of(context).textTheme.titleMedium),
                const SizedBox(height: 8),
                for (final r in done) _DownloadTile(record: r),
              ],
            ],
          ),
        ),
      ),
    );
  }
}

class _DownloadTile extends ConsumerWidget {
  const _DownloadTile({required this.record});

  final DownloadRecord record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final r = record;
    final item = r.item;
    final status = switch (r.state) {
      DownloadState.done => [
        formatBytes(r.bytes),
        ?r.versionLabel?.split(' · ').first,
        if (r.travel) 'Travel mode',
        if (r.segments.isNotEmpty) 'Skip markers saved',
      ].join(' · '),
      DownloadState.downloading => r.total > 0 ? '${formatBytes(r.bytes)} of ${formatBytes(r.total)}' : 'Starting…',
      DownloadState.queued => 'Queued',
      DownloadState.waitingForWifi => 'Waiting for Wi-Fi',
      DownloadState.failed => r.error ?? 'Failed',
    };
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Frosted(
        radius: look.cardRadius < 8 ? 6 : 14,
        child: InkWell(
          onTap: r.state == DownloadState.done
              ? () => playItem(context, item, start: item.progress != null ? item.resumePosition : Duration.zero)
              : null,
          child: Padding(
            padding: const EdgeInsets.all(10),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(look.cardRadius * 0.6),
                  child: SizedBox(
                    width: 54,
                    height: 80,
                    child: r.posterPath != null && File(r.posterPath!).existsSync()
                        ? Image.file(File(r.posterPath!), fit: BoxFit.cover)
                        : ArtPlaceholder(label: item.cardTitle, showLabel: false),
                  ),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(item.cardTitle, style: const TextStyle(fontWeight: FontWeight.w700)),
                      if (item.type == MediaType.episode)
                        Text(item.cardSubtitle ?? '', style: TextStyle(color: look.textDim, fontSize: 13)),
                      const SizedBox(height: 4),
                      Text(
                        status,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: r.state == DownloadState.failed ? Theme.of(context).colorScheme.error : look.textDim,
                          fontSize: 12.5,
                        ),
                      ),
                      if (r.state == DownloadState.downloading) ...[
                        const SizedBox(height: 6),
                        LinearProgressIndicator(value: r.progress),
                      ],
                    ],
                  ),
                ),
                if (r.state == DownloadState.done) const Icon(Icons.play_circle_fill_rounded, size: 34),
                if (r.state == DownloadState.failed || r.state == DownloadState.waitingForWifi)
                  IconButton(
                    tooltip: 'Retry',
                    icon: const Icon(Icons.refresh_rounded),
                    onPressed: () async {
                      final d = ref.read(downloadsProvider.notifier);
                      await d.remove(item);
                      await d.add(item);
                    },
                  ),
                IconButton(
                  tooltip: 'Remove',
                  icon: const Icon(Icons.delete_outline_rounded),
                  onPressed: () => ref.read(downloadsProvider.notifier).remove(item),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Wi-Fi only, smaller versions, travel mode.
class DownloadSettings extends ConsumerWidget {
  const DownloadSettings({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final prefs = ref.watch(downloadPrefsProvider);
    final notifier = ref.read(downloadPrefsProvider.notifier);
    return Frosted(
      radius: look.cardRadius < 8 ? 6 : 16,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 6),
        child: Column(
          children: [
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Download on Wi-Fi only'),
              value: prefs.wifiOnly,
              onChanged: (v) => notifier.update((p) => p.copyWith(wifiOnly: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Prefer smaller versions'),
              subtitle: const Text('When a title has several, download the lightest'),
              value: prefs.smaller,
              onChanged: (v) => notifier.update((p) => p.copyWith(smaller: v)),
            ),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: const Text('Travel mode'),
              subtitle: const Text(
                'Keeps the next episodes of shows you are watching downloaded, and clears them once watched',
              ),
              value: prefs.travel,
              onChanged: (v) async {
                notifier.update((p) => p.copyWith(travel: v));
                if (v) {
                  final added = await ref.read(downloadsProvider.notifier).syncTravel();
                  if (context.mounted) {
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          added == 0 ? 'Travel mode on: nothing new to fetch' : 'Fetching $added episode(s)',
                        ),
                      ),
                    );
                  }
                }
              },
            ),
            if (prefs.travel)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Row(
                  children: [
                    const Expanded(child: Text('Episodes ahead per show')),
                    SegmentedButton<int>(
                      showSelectedIcon: false,
                      segments: const [
                        ButtonSegment(value: 3, label: Text('3')),
                        ButtonSegment(value: 5, label: Text('5')),
                        ButtonSegment(value: 10, label: Text('10')),
                      ],
                      selected: {prefs.travelEpisodes},
                      onSelectionChanged: (s) => notifier.update((p) => p.copyWith(travelEpisodes: s.first)),
                    ),
                  ],
                ),
              ),
          ],
        ),
      ),
    );
  }
}
