import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:material_ui/material_ui.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';

/// Every genre on every server as a big tile with artwork from a title in it.
class GenresScreen extends ConsumerWidget {
  const GenresScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final genres = ref.watch(genresProvider);
    final catalog = ref.watch(homeProvider).value?.catalog ?? const <MediaItem>[];
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;
    return genres.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => CenteredMessage(icon: Icons.cloud_off_rounded, title: "Couldn't load genres", body: '$e'),
      data: (list) {
        if (list.isEmpty) return const CenteredMessage(icon: Icons.category_outlined, title: 'No genres yet');
        // Genres with more titles in the catalog first; the rest A–Z.
        int count(String name) => catalog.where((m) => m.genres.contains(name)).length;
        final sorted = [...list]..sort((a, b) => count(b.$1).compareTo(count(a.$1)));
        return CustomScrollView(
          slivers: [
            SliverPadding(
              padding: EdgeInsets.fromLTRB(side, top + 20, side, 16),
              sliver: SliverToBoxAdapter(child: Text('Genres', style: Theme.of(context).textTheme.headlineMedium)),
            ),
            SliverPadding(
              padding: EdgeInsets.symmetric(horizontal: side),
              sliver: SliverGrid.builder(
                gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                  maxCrossAxisExtent: context.isWide ? 340 : 220,
                  mainAxisSpacing: 16,
                  crossAxisSpacing: 16,
                  childAspectRatio: 16 / 9,
                ),
                itemCount: sorted.length,
                itemBuilder: (context, i) {
                  final name = sorted[i].$1;
                  final art = catalog.where((m) => m.genres.contains(name) && m.backdropUrl != null).firstOrNull;
                  return _GenreTile(name: name, artUrl: art?.backdropUrl);
                },
              ),
            ),
            const SliverToBoxAdapter(child: SizedBox(height: 48)),
          ],
        );
      },
    );
  }
}

class _GenreTile extends StatelessWidget {
  const _GenreTile({required this.name, this.artUrl});

  final String name;
  final String? artUrl;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final r = BorderRadius.circular(look.cardRadius);
    return Pressable(
      onTap: () => Navigator.of(context).push(MaterialPageRoute(builder: (_) => GenreScreen(name: name))),
      child: ClipRRect(
        borderRadius: r,
        child: Stack(
          fit: StackFit.expand,
          children: [
            ArtPlaceholder(label: name, showLabel: false),
            if (artUrl != null)
              Opacity(
                opacity: 0.55,
                child: Artwork(url: artUrl, label: name, showLabel: false),
              ),
            DecoratedBox(
              decoration: BoxDecoration(
                gradient: LinearGradient(
                  begin: Alignment.bottomLeft,
                  end: Alignment.topRight,
                  colors: [Colors.black.withValues(alpha: 0.75), Colors.transparent],
                ),
              ),
            ),
            Padding(
              padding: const EdgeInsets.all(14),
              child: Align(
                alignment: Alignment.bottomLeft,
                child: Text(
                  name,
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: context.isWide ? 24 : 18,
                    fontWeight: FontWeight.w800,
                    letterSpacing: look.id == 'cinema' ? -0.3 : 0,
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

enum _GenreSort { rating, newest, title }

/// One genre across all servers.
class GenreScreen extends ConsumerStatefulWidget {
  const GenreScreen({super.key, required this.name});

  final String name;

  @override
  ConsumerState<GenreScreen> createState() => _GenreScreenState();
}

class _GenreScreenState extends ConsumerState<GenreScreen> {
  _GenreSort _sort = _GenreSort.rating;
  bool _unwatched = false;
  bool _moviesOnly = false;
  bool _showsOnly = false;

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final side = context.isWide ? 48.0 : 16.0;
    final items = ref.watch(genreItemsProvider(widget.name.toLowerCase().trim()));
    return Scaffold(
      backgroundColor: Colors.transparent,
      body: LookBackground(
        child: SafeArea(
          bottom: false,
          child: items.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) =>
                CenteredMessage(icon: Icons.error_outline, title: "Couldn't load ${widget.name}", body: '$e'),
            data: (all) {
              var list = all.where((m) {
                if (_unwatched && m.played) return false;
                if (_moviesOnly && m.type != MediaType.movie) return false;
                if (_showsOnly && m.type != MediaType.series) return false;
                return true;
              }).toList();
              switch (_sort) {
                case _GenreSort.rating:
                  list.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
                case _GenreSort.newest:
                  list.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
                case _GenreSort.title:
                  list.sort((a, b) => a.title.compareTo(b.title));
              }
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(8, 8, side, 8),
                    sliver: SliverToBoxAdapter(
                      child: Row(
                        children: [
                          IconButton(
                            tooltip: 'Back',
                            icon: const Icon(Icons.arrow_back_rounded),
                            onPressed: () => Navigator.of(context).maybePop(),
                          ),
                          const SizedBox(width: 8),
                          Expanded(child: Text(widget.name, style: Theme.of(context).textTheme.headlineMedium)),
                          Text('${list.length} titles', style: TextStyle(color: look.textDim)),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    sliver: SliverToBoxAdapter(
                      child: Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          for (final (s, label) in const [
                            (_GenreSort.rating, 'Top rated'),
                            (_GenreSort.newest, 'Newest'),
                            (_GenreSort.title, 'A–Z'),
                          ])
                            ChoiceChip(
                              label: Text(label),
                              selected: _sort == s,
                              showCheckmark: false,
                              onSelected: (_) => setState(() => _sort = s),
                            ),
                          const SizedBox(width: 8),
                          FilterChip(
                            label: const Text('Movies'),
                            selected: _moviesOnly,
                            onSelected: (v) => setState(() {
                              _moviesOnly = v;
                              if (v) _showsOnly = false;
                            }),
                          ),
                          FilterChip(
                            label: const Text('Shows'),
                            selected: _showsOnly,
                            onSelected: (v) => setState(() {
                              _showsOnly = v;
                              if (v) _moviesOnly = false;
                            }),
                          ),
                          FilterChip(
                            label: const Text('Unwatched'),
                            selected: _unwatched,
                            onSelected: (v) => setState(() => _unwatched = v),
                          ),
                        ],
                      ),
                    ),
                  ),
                  SliverPadding(
                    padding: EdgeInsets.fromLTRB(side, 20, side, 48),
                    sliver: SliverGrid.builder(
                      gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                        maxCrossAxisExtent: context.isWide ? 190 : 140,
                        mainAxisSpacing: 18,
                        crossAxisSpacing: context.isWide ? 20 : 12,
                        childAspectRatio: 0.56,
                      ),
                      itemCount: list.length,
                      itemBuilder: (context, i) => LayoutBuilder(
                        builder: (context, box) => PosterCard(item: list[i], width: box.maxWidth),
                      ),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}
