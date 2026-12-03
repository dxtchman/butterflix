import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/downloads.dart';
import '../core/models.dart';
import '../core/hub_client.dart';
import '../core/state.dart';
import '../core/watch_together.dart';
import 'downloads_screen.dart';
import 'player_screen.dart';
import 'remote_screen.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';
import 'hero.dart';

class HomeScreen extends ConsumerWidget {
  const HomeScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final home = ref.watch(homeProvider);
    final look = context.look;
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;

    return home.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => CenteredMessage(
        icon: Icons.cloud_off_rounded,
        title: "Couldn't load your home screen",
        body: '$e',
        action: FilledButton(onPressed: () => ref.invalidate(homeProvider), child: const Text('Try again')),
      ),
      data: (data) {
        final downloaded = ref
            .watch(downloadsProvider)
            .where((r) => r.state == DownloadState.done)
            .map((r) => r.item)
            .toList();
        if (data.rows.isEmpty && data.featured.isEmpty) {
          return CenteredMessage(
            icon: data.problems.isEmpty ? Icons.video_library_outlined : Icons.cloud_off_rounded,
            title: data.problems.isEmpty ? 'Nothing here yet' : "Couldn't reach your servers",
            body: data.problems.isEmpty
                ? 'Your libraries are empty, or still being scanned by the server.'
                : data.problems.join('\n'),
            action: Wrap(
              spacing: 10,
              alignment: WrapAlignment.center,
              children: [
                FilledButton(onPressed: () => ref.invalidate(homeProvider), child: const Text('Try again')),
                if (downloaded.isNotEmpty)
                  OutlinedButton.icon(
                    icon: const Icon(Icons.download_for_offline_rounded),
                    label: Text('Watch your ${downloaded.length} download(s)'),
                    onPressed: () =>
                        Navigator.of(context).push(MaterialPageRoute(builder: (_) => const DownloadsScreen())),
                  ),
              ],
            ),
          );
        }
        return RefreshIndicator(
          color: look.accent,
          edgeOffset: top,
          onRefresh: () => ref.refresh(homeProvider.future),
          child: CustomScrollView(
            slivers: [
              SliverToBoxAdapter(
                child: HomeHero(items: data.featured, topInset: top, sidePadding: side),
              ),
              if (ref.watch(hubLinkProvider).value != null)
                SliverToBoxAdapter(
                  child: Padding(padding: EdgeInsets.fromLTRB(side, 16, side, 0), child: const WatchTogetherStrip()),
                ),
              if (data.problems.isNotEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.fromLTRB(side, 12, side, 0),
                    child: Frosted(
                      radius: look.cardRadius,
                      child: ListTile(
                        leading: const Icon(Icons.warning_amber_rounded, color: Color(0xFFFFB74D)),
                        title: const Text('Some servers did not answer'),
                        subtitle: Text(data.problems.join('\n')),
                        trailing: IconButton(
                          tooltip: 'Try again',
                          icon: const Icon(Icons.refresh_rounded),
                          onPressed: () => ref.invalidate(homeProvider),
                        ),
                      ),
                    ),
                  ),
                ),
              if (downloaded.isNotEmpty)
                SliverToBoxAdapter(
                  child: MediaRow(
                    row: HomeRow(
                      title: 'Downloaded',
                      subtitle: 'Ready to watch offline',
                      items: downloaded,
                      shape: RowShape.landscape,
                    ),
                    sidePadding: side,
                  ),
                ),
              SliverList.builder(
                itemCount: data.rows.length,
                itemBuilder: (context, i) => MediaRow(row: data.rows[i], sidePadding: side),
              ),
              SliverToBoxAdapter(child: SizedBox(height: 32 + MediaQuery.paddingOf(context).bottom)),
            ],
          ),
        );
      },
    );
  }
}

/// "Watch Together: join a friend with a code".
class WatchTogetherStrip extends ConsumerWidget {
  const WatchTogetherStrip({super.key});

  Future<void> _join(BuildContext context, WidgetRef ref) async {
    final code = await showDialog<String>(
      context: context,
      builder: (d) {
        final controller = TextEditingController();
        return AlertDialog(
          title: const Text('Join Watch Together'),
          content: TextField(
            controller: controller,
            autofocus: true,
            textCapitalization: TextCapitalization.characters,
            maxLength: 6,
            decoration: const InputDecoration(labelText: 'Room code', counterText: ''),
            onSubmitted: (v) => Navigator.pop(d, v),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(d), child: const Text('Cancel')),
            FilledButton(onPressed: () => Navigator.pop(d, controller.text), child: const Text('Join')),
          ],
        );
      },
    );
    if (code == null || code.trim().isEmpty || !context.mounted) return;
    final messenger = ScaffoldMessenger.of(context);
    try {
      final room = ref.read(watchTogetherProvider.notifier);
      final description = await room.join(code);
      final mine = await resolveForMe(ref, description);
      if (mine == null) {
        room.leave();
        messenger.showSnackBar(SnackBar(content: Text("\"${description['title']}\" isn't on any of your servers.")));
        return;
      }
      if (!context.mounted) return;
      await playItem(context, mine, start: room.lastPlayback?.position ?? Duration.zero);
    } catch (e) {
      messenger.showSnackBar(SnackBar(content: Text("Couldn't join: $e")));
    }
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    return Frosted(
      radius: look.cardRadius < 8 ? 6 : 16,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
        child: Row(
          children: [
            Icon(Icons.groups_rounded, color: look.accentGradient?.colors.first ?? look.accent),
            const SizedBox(width: 12),
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    const TextSpan(
                      text: 'Watch Together  ',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    TextSpan(
                      text: 'Start one from any player, or join a friend with their code.',
                      style: TextStyle(color: look.textDim),
                    ),
                  ],
                ),
              ),
            ),
            const SizedBox(width: 12),
            IconButton(
              tooltip: 'Remote',
              icon: const Icon(Icons.settings_remote_rounded),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => const RemoteScreen())),
            ),
            const SizedBox(width: 4),
            FilledButton(onPressed: () => _join(context, ref), child: const Text('Join')),
          ],
        ),
      ),
    );
  }
}
