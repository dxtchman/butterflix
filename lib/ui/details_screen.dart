import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
import 'cards.dart';
import 'common.dart';
import 'player_screen.dart';

void openItem(BuildContext context, MediaItem item) {
  Navigator.of(context).push(
    PageRouteBuilder(
      pageBuilder: (_, _, _) => DetailsScreen(item: item),
      transitionDuration: const Duration(milliseconds: 280),
      reverseTransitionDuration: const Duration(milliseconds: 220),
      transitionsBuilder: (_, animation, _, child) => FadeTransition(
        opacity: CurvedAnimation(parent: animation, curve: Curves.easeOut),
        child: SlideTransition(
          position: Tween(
            begin: const Offset(0, 0.03),
            end: Offset.zero,
          ).animate(CurvedAnimation(parent: animation, curve: Curves.easeOutCubic)),
          child: child,
        ),
      ),
    ),
  );
}

/// Backdrop header, artwork, facts and actions; seasons and episodes for
/// shows; contents for collections and albums.
class DetailsScreen extends ConsumerWidget {
  const DetailsScreen({super.key, required this.item});

  /// What was tapped. Shown straight away while the full record loads.
  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final full = ref.watch(itemProvider((accountId: item.accountId, id: item.id)));
    final current = full.value ?? item;
    final look = context.look;
    final size = MediaQuery.sizeOf(context);
    final wide = context.isWide;
    final side = wide ? 48.0 : 16.0;
    final headerHeight = (size.height * (wide ? 0.62 : 0.45)).clamp(280.0, 720.0);

    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: Stack(
          children: [
            CustomScrollView(
              slivers: [
                // Header and summary share one box: a viewport paints later
                // slivers underneath earlier ones, so a summary in its own
                // sliver can't overlap the backdrop.
                SliverToBoxAdapter(
                  child: ConstrainedBox(
                    constraints: BoxConstraints(minHeight: headerHeight),
                    child: Stack(
                      children: [
                        Positioned(
                          left: 0,
                          right: 0,
                          top: 0,
                          height: headerHeight,
                          child: Stack(
                            fit: StackFit.expand,
                            children: [
                              Artwork(
                                url: current.backdropUrl ?? current.thumbUrl ?? current.posterUrl,
                                label: current.cardTitle,
                                showLabel: false,
                                alignment: Alignment.topCenter,
                              ),
                              DecoratedBox(
                                decoration: BoxDecoration(
                                  gradient: LinearGradient(
                                    begin: Alignment.topCenter,
                                    end: Alignment.bottomCenter,
                                    colors: [
                                      Colors.black.withValues(alpha: 0.4),
                                      Colors.transparent,
                                      look.background.withValues(alpha: 0.85),
                                      look.background,
                                    ],
                                    stops: const [0, 0.3, 0.8, 1],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                        Padding(
                          padding: EdgeInsets.fromLTRB(side, wide ? headerHeight * 0.58 : headerHeight - 90, side, 24),
                          child: _Summary(item: current),
                        ),
                      ],
                    ),
                  ),
                ),
                if (const {MediaType.series}.contains(current.type))
                  _SeasonsSliver(series: current, side: side)
                else if (current.type == MediaType.season)
                  _EpisodesSliver(season: current, side: side)
                else if (!current.isPlayable)
                  _ChildrenSliver(parent: current, side: side),
                SliverToBoxAdapter(child: SizedBox(height: 48 + MediaQuery.paddingOf(context).bottom)),
              ],
            ),
            SafeArea(
              child: Padding(
                padding: const EdgeInsets.all(8),
                child: IconButton.filledTonal(
                  tooltip: 'Back',
                  style: IconButton.styleFrom(backgroundColor: Colors.black.withValues(alpha: 0.45)),
                  icon: const Icon(Icons.arrow_back_rounded, color: Colors.white),
                  onPressed: () => Navigator.of(context).maybePop(),
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _Summary extends ConsumerWidget {
  const _Summary({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final look = context.look;
    final wide = context.isWide;
    final square = item.type == MediaType.album || item.type == MediaType.track;
    final poster = item.type == MediaType.episode ? null : item.posterUrl;

    final info = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (item.type == MediaType.episode && item.seriesTitle != null)
          Text(
            item.seriesTitle!,
            style: TextStyle(color: look.textDim, fontWeight: FontWeight.w600, fontSize: 16),
          ),
        if (item.type == MediaType.season && item.seriesTitle != null)
          Text(
            item.seriesTitle!,
            style: TextStyle(color: look.textDim, fontWeight: FontWeight.w600, fontSize: 16),
          ),
        if (item.logoUrl != null && item.type != MediaType.episode)
          ConstrainedBox(
            constraints: BoxConstraints(maxHeight: wide ? 130 : 90, maxWidth: wide ? 460 : 300),
            child: Image.network(
              item.logoUrl!,
              fit: BoxFit.contain,
              alignment: Alignment.centerLeft,
              errorBuilder: (_, _, _) => _title(context),
            ),
          )
        else
          _title(context),
        const SizedBox(height: 10),
        Text(
          [if (item.episodeLabel != null) item.episodeLabel!, metaLine(item)].where((s) => s.isNotEmpty).join('  ·  '),
          style: TextStyle(color: look.text.withValues(alpha: 0.85), fontWeight: FontWeight.w500),
        ),
        if (item.genres.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(item.genres.take(4).join(' / '), style: TextStyle(color: look.textDim)),
        ],
        const SizedBox(height: 20),
        _Actions(item: item),
        if (item.overview != null && item.overview!.isNotEmpty) ...[
          const SizedBox(height: 20),
          ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760),
            child: Text(
              item.overview!,
              style: TextStyle(fontSize: 15.5, height: 1.45, color: look.text.withValues(alpha: 0.9)),
            ),
          ),
        ],
      ],
    );

    if (!wide || poster == null) return info;
    return Row(
      crossAxisAlignment: CrossAxisAlignment.end,
      children: [
        SizedBox(
          width: 230,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(look.cardRadius),
            child: AspectRatio(
              aspectRatio: square ? 1 : 2 / 3,
              child: Artwork(url: poster, label: item.title),
            ),
          ),
        ),
        const SizedBox(width: 32),
        Expanded(child: info),
      ],
    );
  }

  Widget _title(BuildContext context) => Text(
    item.title,
    style: TextStyle(
      fontSize: context.isWide ? 44 : 30,
      fontWeight: FontWeight.w800,
      height: 1.05,
      letterSpacing: -0.5,
      color: context.look.text,
    ),
  );
}

class _Actions extends ConsumerWidget {
  const _Actions({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final progress = item.progress;
    Future<void> togglePlayed() async {
      try {
        await serverOf(ref, item.accountId).setPlayed(item, !item.played);
        refreshAfterPlayback(ref);
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e')));
      }
    }

    return Wrap(
      spacing: 12,
      runSpacing: 12,
      crossAxisAlignment: WrapCrossAlignment.center,
      children: [
        if (item.isPlayable && progress != null) ...[
          PlayButton(
            label: 'Resume ${formatClock(item.resumePosition)}',
            onPressed: () => playItem(context, item, start: item.resumePosition),
          ),
          SoftButton(label: 'From the start', icon: Icons.replay_rounded, onPressed: () => playItem(context, item)),
        ] else if (item.isPlayable)
          PlayButton(label: 'Play', onPressed: () => playItem(context, item)),
        if (item.type != MediaType.folder && item.type != MediaType.collection && item.type != MediaType.playlist)
          SoftButton(
            label: item.played ? 'Watched' : 'Mark watched',
            icon: item.played ? Icons.check_circle_rounded : Icons.check_circle_outline_rounded,
            onPressed: togglePlayed,
          ),
        if (progress != null)
          SizedBox(
            width: 160,
            child: ClipRRect(
              borderRadius: BorderRadius.circular(2),
              child: ProgressStripe(value: progress, height: 4),
            ),
          ),
      ],
    );
  }
}

class _SeasonsSliver extends ConsumerStatefulWidget {
  const _SeasonsSliver({required this.series, required this.side});

  final MediaItem series;
  final double side;

  @override
  ConsumerState<_SeasonsSliver> createState() => _SeasonsSliverState();
}

class _SeasonsSliverState extends ConsumerState<_SeasonsSliver> {
  int? _selected;

  @override
  Widget build(BuildContext context) {
    final seasons = ref.watch(childrenProvider(widget.series));
    return seasons.when(
      loading: () => const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator())),
      error: (e, _) => SliverToBoxAdapter(
        child: CenteredMessage(icon: Icons.error_outline, title: "Couldn't load seasons", body: '$e'),
      ),
      data: (list) {
        if (list.isEmpty) return const SliverToBoxAdapter(child: SizedBox.shrink());
        // Open on the first season that still has something to watch.
        final firstUnwatched = list.indexWhere((s) => !s.played);
        final index = (_selected ?? (firstUnwatched < 0 ? 0 : firstUnwatched)).clamp(0, list.length - 1);
        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: SizedBox(
                height: 44,
                child: ListView.separated(
                  scrollDirection: Axis.horizontal,
                  padding: EdgeInsets.symmetric(horizontal: widget.side),
                  itemCount: list.length,
                  separatorBuilder: (_, _) => const SizedBox(width: 8),
                  itemBuilder: (_, i) => ChoiceChip(
                    label: Text(list[i].title),
                    selected: i == index,
                    showCheckmark: false,
                    onSelected: (_) => setState(() => _selected = i),
                  ),
                ),
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 12)),
            _EpisodesSliver(season: list[index], side: widget.side),
          ],
        );
      },
    );
  }
}

class _EpisodesSliver extends ConsumerWidget {
  const _EpisodesSliver({required this.season, required this.side});

  final MediaItem season;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final episodes = ref.watch(childrenProvider(season));
    return episodes.when(
      loading: () => const SliverToBoxAdapter(
        child: Padding(
          padding: EdgeInsets.all(24),
          child: Center(child: CircularProgressIndicator()),
        ),
      ),
      error: (e, _) => SliverToBoxAdapter(
        child: CenteredMessage(icon: Icons.error_outline, title: "Couldn't load episodes", body: '$e'),
      ),
      data: (list) => SliverPadding(
        padding: EdgeInsets.symmetric(horizontal: side),
        sliver: SliverList.separated(
          itemCount: list.length,
          separatorBuilder: (_, _) => const SizedBox(height: 14),
          itemBuilder: (context, i) => _EpisodeTile(episode: list[i]),
        ),
      ),
    );
  }
}

class _EpisodeTile extends StatelessWidget {
  const _EpisodeTile({required this.episode});

  final MediaItem episode;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final wide = context.isWide;
    final thumbWidth = wide ? 260.0 : 150.0;
    return Pressable(
      radius: look.cardRadius,
      onTap: () => playItem(context, episode, start: episode.progress != null ? episode.resumePosition : Duration.zero),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: look.surface.withValues(alpha: 0.6),
          borderRadius: BorderRadius.circular(look.cardRadius),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            SizedBox(
              width: thumbWidth,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(look.cardRadius * 0.75),
                child: AspectRatio(
                  aspectRatio: 16 / 9,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      Artwork(url: episode.thumbUrl ?? episode.backdropUrl, label: episode.title),
                      Center(
                        child: Container(
                          padding: const EdgeInsets.all(6),
                          decoration: BoxDecoration(
                            color: Colors.black.withValues(alpha: 0.45),
                            shape: BoxShape.circle,
                          ),
                          child: const Icon(Icons.play_arrow_rounded, color: Colors.white, size: 26),
                        ),
                      ),
                      if (episode.progress != null)
                        Positioned(left: 0, right: 0, bottom: 0, child: ProgressStripe(value: episode.progress!)),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(width: 16),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          '${episode.episodeNumber != null ? '${episode.episodeNumber}. ' : ''}${episode.title}',
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(fontWeight: FontWeight.w700, fontSize: 16),
                        ),
                      ),
                      if (episode.played) Icon(Icons.check_circle_rounded, size: 18, color: look.textDim),
                    ],
                  ),
                  if (episode.runtime != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 2),
                      child: Text(formatRuntime(episode.runtime!), style: TextStyle(color: look.textDim, fontSize: 13)),
                    ),
                  if (episode.overview != null) ...[
                    const SizedBox(height: 6),
                    Text(
                      episode.overview!,
                      maxLines: wide ? 3 : 2,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(color: look.textDim, height: 1.35),
                    ),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// Contents of collections, folders, albums and playlists.
class _ChildrenSliver extends ConsumerWidget {
  const _ChildrenSliver({required this.parent, required this.side});

  final MediaItem parent;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final children = ref.watch(childrenProvider(parent));
    final square = parent.type == MediaType.album || parent.type == MediaType.artist;
    return children.when(
      loading: () => const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator())),
      error: (e, _) => SliverToBoxAdapter(
        child: CenteredMessage(icon: Icons.error_outline, title: "Couldn't load contents", body: '$e'),
      ),
      data: (list) {
        if (parent.type == MediaType.album) {
          return SliverPadding(
            padding: EdgeInsets.symmetric(horizontal: side),
            sliver: SliverList.builder(
              itemCount: list.length,
              itemBuilder: (context, i) {
                final t = list[i];
                return ListTile(
                  leading: SizedBox(
                    width: 28,
                    child: Text('${t.episodeNumber ?? i + 1}', style: TextStyle(color: context.look.textDim)),
                  ),
                  title: Text(t.title),
                  trailing: t.runtime == null
                      ? null
                      : Text(formatClock(t.runtime!), style: TextStyle(color: context.look.textDim)),
                  onTap: () => playItem(context, t),
                );
              },
            ),
          );
        }
        return SliverPadding(
          padding: EdgeInsets.symmetric(horizontal: side),
          sliver: SliverGrid.builder(
            gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
              maxCrossAxisExtent: context.isWide ? 190 : 140,
              mainAxisSpacing: 18,
              crossAxisSpacing: 16,
              childAspectRatio: square ? 0.78 : 0.56,
            ),
            itemCount: list.length,
            itemBuilder: (context, i) => LayoutBuilder(
              builder: (context, box) => PosterCard(item: list[i], width: box.maxWidth, square: square),
            ),
          ),
        );
      },
    );
  }
}
