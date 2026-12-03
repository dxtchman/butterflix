import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/profiles.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';
import 'details_screen.dart';

/// Every library on every server, one at a time, as an endless grid.
class LibraryScreen extends ConsumerStatefulWidget {
  const LibraryScreen({super.key});

  @override
  ConsumerState<LibraryScreen> createState() => _LibraryScreenState();
}

class _LibraryScreenState extends ConsumerState<LibraryScreen> {
  MediaLibrary? _library;

  /// "All movies" / "All shows": every server merged into one grid.
  LibraryKind? _all;
  LibrarySort _sort = LibrarySort.title;
  bool _unwatched = false;
  final _items = <MediaItem>[];
  int _total = 0;
  bool _loading = false;
  Object? _error;
  int _generation = 0;

  static const _page = 60;

  void _chooseAll(LibraryKind kind) => setState(() {
    _all = kind;
    _library = null;
    _error = null;
    _generation++;
  });

  void _choose(MediaLibrary library, {LibrarySort? sort, bool? unwatched}) {
    setState(() {
      _all = null;
      _library = library;
      _sort = sort ?? _sort;
      _unwatched = unwatched ?? _unwatched;
      _items.clear();
      _total = 0;
      _error = null;
      _generation++;
    });
    _loadMore();
  }

  Future<void> _loadMore() async {
    final library = _library;
    if (library == null || _loading || (_items.isNotEmpty && _items.length >= _total)) return;
    final generation = _generation;
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final page = await serverOf(
        ref,
        library.accountId,
      ).libraryItems(library, start: _items.length, limit: _page, sort: _sort, unwatchedOnly: _unwatched);
      if (!mounted || generation != _generation) return;
      setState(() {
        _items.addAll(ref.read(contentFilterProvider).apply(page.items));
        _total = page.items.isEmpty ? _items.length : page.total;
      });
    } catch (e) {
      if (mounted && generation == _generation) setState(() => _error = e);
    } finally {
      if (mounted && generation == _generation) setState(() => _loading = false);
    }
  }

  /// Opens a random unwatched title from what's loaded (or anything, if
  /// everything has been watched).
  void _surprise(List<MediaItem> items) {
    final fresh = items.where((i) => !i.played).toList();
    final pool = fresh.isEmpty ? items : fresh;
    openItem(context, pool[Random().nextInt(pool.length)]);
  }

  List<MediaItem> _sorted(List<MediaItem> all) {
    final list = _unwatched ? all.where((m) => !m.played).toList() : [...all];
    switch (_sort) {
      case LibrarySort.title:
        list.sort((a, b) => a.title.toLowerCase().compareTo(b.title.toLowerCase()));
      case LibrarySort.added:
        list.sort((a, b) => (b.added ?? DateTime(0)).compareTo(a.added ?? DateTime(0)));
      case LibrarySort.year:
        list.sort((a, b) => (b.year ?? 0).compareTo(a.year ?? 0));
      case LibrarySort.rating:
        list.sort((a, b) => (b.communityRating ?? 0).compareTo(a.communityRating ?? 0));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final libraries = ref.watch(librariesProvider);
    final look = context.look;
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;

    return libraries.when(
      loading: () => const Center(child: CircularProgressIndicator()),
      error: (e, _) => CenteredMessage(icon: Icons.cloud_off_rounded, title: "Couldn't load libraries", body: '$e'),
      data: (libs) {
        if (libs.isEmpty) {
          return const CenteredMessage(icon: Icons.video_library_outlined, title: 'No libraries found');
        }
        final multiServer = libs.map((l) => l.accountId).toSet().length > 1;
        final kinds = [
          for (final k in const [LibraryKind.movies, LibraryKind.shows])
            if (libs.any((l) => l.kind == k)) k,
        ];
        if (_all == null && (_library == null || !libs.contains(_library))) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (!mounted) return;
            // Several servers: open on everything merged.
            multiServer && kinds.isNotEmpty ? _chooseAll(kinds.first) : _choose(libs.first);
          });
        }
        final square = _library?.kind == LibraryKind.music;
        final unified = _all == null ? null : ref.watch(unifiedLibraryProvider(_all!));
        final shown = unified == null ? _items : _sorted(unified.value ?? const []);
        final total = unified == null ? _total : shown.length;
        final loading = unified == null ? _loading : unified.isLoading;
        final error = unified == null ? _error : unified.error;

        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (_all == null && _error == null && n.metrics.pixels > n.metrics.maxScrollExtent - 900) _loadMore();
            return false;
          },
          child: CustomScrollView(
            slivers: [
              SliverPadding(
                padding: EdgeInsets.fromLTRB(side, top + 20, side, 8),
                sliver: SliverToBoxAdapter(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text('Library', style: Theme.of(context).textTheme.headlineMedium),
                      const SizedBox(height: 16),
                      Wrap(
                        spacing: 8,
                        runSpacing: 8,
                        children: [
                          if (multiServer)
                            for (final k in kinds)
                              ChoiceChip(
                                avatar: const Icon(Icons.layers_rounded, size: 16),
                                label: Text(k == LibraryKind.movies ? 'All movies' : 'All shows'),
                                selected: _all == k,
                                showCheckmark: false,
                                onSelected: (_) => _chooseAll(k),
                              ),
                          for (final l in libs)
                            ChoiceChip(
                              label: Text(multiServer ? '${l.title} · ${l.serverName}' : l.title),
                              selected: l == _library,
                              showCheckmark: false,
                              onSelected: (_) => _choose(l),
                            ),
                        ],
                      ),
                      const SizedBox(height: 12),
                      Row(
                        children: [
                          Text(
                            total > 0 ? '$total titles${_all != null ? ' on all servers' : ''}' : '',
                            style: TextStyle(color: look.textDim),
                          ),
                          const Spacer(),
                          FilterChip(
                            label: const Text('Unwatched'),
                            selected: _unwatched,
                            showCheckmark: false,
                            avatar: Icon(
                              _unwatched ? Icons.visibility_off_rounded : Icons.visibility_outlined,
                              size: 16,
                            ),
                            onSelected: (v) => _all != null
                                ? setState(() => _unwatched = v)
                                : (_library == null ? null : _choose(_library!, unwatched: v)),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Surprise me',
                            icon: const Icon(Icons.shuffle_rounded),
                            onPressed: shown.isEmpty ? null : () => _surprise(shown),
                          ),
                          const SizedBox(width: 4),
                          PopupMenuButton<LibrarySort>(
                            tooltip: 'Sort',
                            initialValue: _sort,
                            onSelected: (s) => _all != null
                                ? setState(() => _sort = s)
                                : (_library == null ? null : _choose(_library!, sort: s)),
                            itemBuilder: (_) => [
                              for (final s in LibrarySort.values) PopupMenuItem(value: s, child: Text(s.label)),
                            ],
                            child: Padding(
                              padding: const EdgeInsets.symmetric(vertical: 8),
                              child: Row(
                                children: [
                                  Icon(Icons.sort_rounded, color: look.textDim, size: 20),
                                  const SizedBox(width: 6),
                                  Text(_sort.label, style: TextStyle(color: look.textDim)),
                                ],
                              ),
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                ),
              ),
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side, vertical: 8),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: context.isWide ? 190 : 140,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: context.isWide ? 20 : 12,
                    childAspectRatio: square ? 0.78 : 0.56,
                  ),
                  itemCount: shown.length,
                  itemBuilder: (context, i) => LayoutBuilder(
                    builder: (context, box) => PosterCard(item: shown[i], width: box.maxWidth, square: square),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: error != null
                        ? Column(
                            children: [
                              Text('$error', style: TextStyle(color: look.textDim)),
                              TextButton(
                                onPressed: () =>
                                    _all != null ? ref.invalidate(unifiedLibraryProvider(_all!)) : _loadMore(),
                                child: const Text('Try again'),
                              ),
                            ],
                          )
                        : (loading ? const CircularProgressIndicator() : const SizedBox.shrink()),
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
