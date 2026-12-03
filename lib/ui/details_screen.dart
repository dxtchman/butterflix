import 'package:flutter/foundation.dart';
import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/downloads.dart';
import '../core/profiles.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';
import 'downloads_screen.dart';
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
    // The full record (cast, file info) keeps the other-server copies the
    // tapped card carried.
    final copies = ref.watch(copiesProvider(item)).value ?? item.alsoOn;
    final current = (full.value ?? item).copyWith(alsoOn: copies);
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
                if (current.people.any((p) => p.kind == PersonKind.actor))
                  SliverToBoxAdapter(
                    child: _CastRow(people: current.people, side: side),
                  ),
                if (current.type == MediaType.movie || current.type == MediaType.series)
                  SliverToBoxAdapter(
                    child: _MoreLikeThis(item: current, side: side),
                  ),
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
        if (item.stream != null && item.stream!.badges.isNotEmpty) ...[
          const SizedBox(height: 12),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final b in item.stream!.badges) _TechBadge(b)]),
        ],
        const SizedBox(height: 20),
        _Actions(item: item),
        if (item.tagline != null && item.tagline!.isNotEmpty) ...[
          const SizedBox(height: 20),
          Text(
            item.tagline!,
            style: TextStyle(fontStyle: FontStyle.italic, color: look.text.withValues(alpha: 0.8), fontSize: 15),
          ),
        ],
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
        if (item.people.any((p) => p.kind != PersonKind.actor)) ...[
          const SizedBox(height: 14),
          _CrewLine(people: item.people),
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
        // Same title on other servers follows along.
        await WatchSync(ref.read(serversProvider)).markPlayed(item.alsoOn, !item.played);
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
        if (item.isPlayable) DownloadButton(item: item),
        if (item.type == MediaType.movie || item.type == MediaType.series) _FeedbackButtons(item: item),
        if (item.isPlayable && item.alsoOn.isNotEmpty)
          SoftButton(
            label: 'On ${item.alsoOn.length + 1} servers',
            icon: Icons.dns_rounded,
            onPressed: () => _chooseServer(context, item),
          ),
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
            if (!kIsWeb)
              SliverToBoxAdapter(
                child: Padding(
                  padding: EdgeInsets.fromLTRB(widget.side, 10, widget.side, 0),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      icon: const Icon(Icons.download_rounded),
                      label: Text('Download ${list[index].title}'),
                      onPressed: () async {
                        final episodes = await ref.read(childrenProvider(list[index]).future);
                        final downloads = ref.read(downloadsProvider.notifier);
                        for (final e in episodes.where((e) => !e.played)) {
                          await downloads.add(e);
                        }
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(
                              content: Text('Downloading ${episodes.where((e) => !e.played).length} episode(s)'),
                            ),
                          );
                        }
                      },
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

/// "Play from": the same title on each signed-in server, with its own
/// resume point (servers don't share watch progress).
Future<void> _chooseServer(BuildContext context, MediaItem item) {
  final look = context.look;
  final copies = [item, ...item.alsoOn];
  return showModalBottomSheet<void>(
    context: context,
    showDragHandle: true,
    builder: (sheet) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
            child: Text('Play from', style: Theme.of(sheet).textTheme.titleLarge),
          ),
          for (final c in copies)
            ListTile(
              leading: const Icon(Icons.dns_rounded),
              title: Text(c.serverName.isEmpty ? 'Server' : c.serverName),
              subtitle: Text(
                c.progress != null
                    ? 'Resume at ${formatClock(c.resumePosition)}'
                    : (c.played ? 'Watched here' : 'Not started here'),
                style: TextStyle(color: look.textDim),
              ),
              trailing: const Icon(Icons.play_arrow_rounded),
              onTap: () {
                Navigator.of(sheet).pop();
                playItem(context, c, start: c.progress != null ? c.resumePosition : Duration.zero);
              },
            ),
        ],
      ),
    ),
  );
}

class _TechBadge extends StatelessWidget {
  const _TechBadge(this.label);

  final String label;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final premium = const {'4K', 'Dolby Vision', 'HDR10+', 'HDR10', 'Atmos', 'DTS:X'}.contains(label);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(look.cardRadius < 8 ? 3 : 6),
        border: Border.all(color: premium ? look.text.withValues(alpha: 0.8) : look.textDim.withValues(alpha: 0.5)),
        color: premium ? Colors.white.withValues(alpha: 0.08) : null,
      ),
      child: Text(
        label,
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w700,
          letterSpacing: 0.3,
          color: premium ? look.text : look.textDim,
        ),
      ),
    );
  }
}

class _CrewLine extends StatelessWidget {
  const _CrewLine({required this.people});

  final List<Person> people;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    String names(PersonKind k) => people.where((p) => p.kind == k).map((p) => p.name).toSet().take(3).join(', ');
    final directors = names(PersonKind.director), writers = names(PersonKind.writer);
    return Text.rich(
      TextSpan(
        style: TextStyle(color: look.textDim, height: 1.5),
        children: [
          if (directors.isNotEmpty) ...[
            const TextSpan(text: 'Directed by '),
            TextSpan(
              text: directors,
              style: TextStyle(color: look.text),
            ),
          ],
          if (directors.isNotEmpty && writers.isNotEmpty) const TextSpan(text: '   ·   '),
          if (writers.isNotEmpty) ...[
            const TextSpan(text: 'Written by '),
            TextSpan(
              text: writers,
              style: TextStyle(color: look.text),
            ),
          ],
        ],
      ),
    );
  }
}

class _CastRow extends StatelessWidget {
  const _CastRow({required this.people, required this.side});

  final List<Person> people;
  final double side;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final cast = people.where((p) => p.kind == PersonKind.actor).take(20).toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Padding(
          padding: EdgeInsets.fromLTRB(side, 28, side, 12),
          child: Text('Cast', style: Theme.of(context).textTheme.titleLarge),
        ),
        SizedBox(
          height: 150,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            padding: EdgeInsets.symmetric(horizontal: side),
            itemCount: cast.length,
            separatorBuilder: (_, _) => const SizedBox(width: 16),
            itemBuilder: (context, i) {
              final p = cast[i];
              final initials = p.name.split(' ').where((w) => w.isNotEmpty).take(2).map((w) => w[0]).join();
              return SizedBox(
                width: 92,
                child: Column(
                  children: [
                    ClipOval(
                      child: SizedBox(
                        width: 84,
                        height: 84,
                        child: p.imageUrl == null
                            ? Container(
                                color: look.surfaceHigh,
                                alignment: Alignment.center,
                                child: Text(
                                  initials,
                                  style: TextStyle(color: look.textDim, fontSize: 24, fontWeight: FontWeight.w700),
                                ),
                              )
                            : Artwork(url: p.imageUrl, label: p.name, showLabel: false, alignment: Alignment.topCenter),
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      p.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      textAlign: TextAlign.center,
                      style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 13),
                    ),
                    if (p.role != null && p.role!.isNotEmpty)
                      Text(
                        p.role!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        textAlign: TextAlign.center,
                        style: TextStyle(color: look.textDim, fontSize: 12),
                      ),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

class _MoreLikeThis extends ConsumerWidget {
  const _MoreLikeThis({required this.item, required this.side});

  final MediaItem item;
  final double side;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final similar = ref.watch(similarProvider(item));
    final items = similar.value ?? const <MediaItem>[];
    if (items.isEmpty) return const SizedBox.shrink();
    return MediaRow(
      row: HomeRow(title: 'More like this', items: items, shape: RowShape.poster),
      sidePadding: side,
    );
  }
}

/// "Love it" boosts this title's genres in For You; "Not for me" hides it
/// from recommendations. Both belong to the active profile only.
class _FeedbackButtons extends ConsumerWidget {
  const _FeedbackButtons({required this.item});

  final MediaItem item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final feedback = ref.watch(tasteFeedbackProvider);
    final notifier = ref.read(tasteFeedbackProvider.notifier);
    final loved = feedback.loved.contains(item.matchKey);
    final hidden = feedback.hidden.contains(item.matchKey);
    void refresh() => ref.invalidate(homeProvider);
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        IconButton.filledTonal(
          tooltip: loved ? 'Loved' : 'Love it',
          isSelected: loved,
          icon: Icon(loved ? Icons.favorite_rounded : Icons.favorite_border_rounded),
          onPressed: () {
            notifier.toggleLoved(item);
            refresh();
          },
        ),
        const SizedBox(width: 6),
        IconButton.filledTonal(
          tooltip: hidden ? 'Hidden from For You' : 'Not for me',
          isSelected: hidden,
          icon: Icon(hidden ? Icons.thumb_down_alt_rounded : Icons.thumb_down_alt_outlined),
          onPressed: () {
            notifier.toggleHidden(item);
            refresh();
            ScaffoldMessenger.of(context).showSnackBar(
              SnackBar(
                content: Text(hidden ? 'Back in your recommendations' : "Got it. It won't be recommended."),
                duration: const Duration(seconds: 2),
              ),
            );
          },
        ),
      ],
    );
  }
}
