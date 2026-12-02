import 'dart:math';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/profiles.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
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
  LibrarySort _sort = LibrarySort.title;
  bool _unwatched = false;
  final _items = <MediaItem>[];
  int _total = 0;
  bool _loading = false;
  Object? _error;
  int _generation = 0;

  static const _page = 60;

  void _choose(MediaLibrary library, {LibrarySort? sort, bool? unwatched}) {
    setState(() {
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
  void _surprise() {
    final fresh = _items.where((i) => !i.played).toList();
    final pick = (fresh.isEmpty ? _items : fresh)[Random().nextInt(fresh.isEmpty ? _items.length : fresh.length)];
    openItem(context, pick);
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
        if (_library == null || !libs.contains(_library)) {
          WidgetsBinding.instance.addPostFrameCallback((_) {
            if (mounted) _choose(libs.first);
          });
        }
        final multiServer = libs.map((l) => l.accountId).toSet().length > 1;
        final square = _library?.kind == LibraryKind.music;

        return NotificationListener<ScrollNotification>(
          onNotification: (n) {
            if (_error == null && n.metrics.pixels > n.metrics.maxScrollExtent - 900) _loadMore();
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
                          Text(_total > 0 ? '$_total titles' : '', style: TextStyle(color: look.textDim)),
                          const Spacer(),
                          FilterChip(
                            label: const Text('Unwatched'),
                            selected: _unwatched,
                            showCheckmark: false,
                            avatar: Icon(
                              _unwatched ? Icons.visibility_off_rounded : Icons.visibility_outlined,
                              size: 16,
                            ),
                            onSelected: (v) => _library == null ? null : _choose(_library!, unwatched: v),
                          ),
                          const SizedBox(width: 8),
                          IconButton(
                            tooltip: 'Surprise me',
                            icon: const Icon(Icons.shuffle_rounded),
                            onPressed: _items.isEmpty ? null : _surprise,
                          ),
                          const SizedBox(width: 4),
                          PopupMenuButton<LibrarySort>(
                            tooltip: 'Sort',
                            initialValue: _sort,
                            onSelected: (s) => _library == null ? null : _choose(_library!, sort: s),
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
                  itemCount: _items.length,
                  itemBuilder: (context, i) => LayoutBuilder(
                    builder: (context, box) => PosterCard(item: _items[i], width: box.maxWidth, square: square),
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Center(
                    child: _error != null
                        ? Column(
                            children: [
                              Text('$_error', style: TextStyle(color: look.textDim)),
                              TextButton(onPressed: _loadMore, child: const Text('Try again')),
                            ],
                          )
                        : (_loading ? const CircularProgressIndicator() : const SizedBox.shrink()),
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
