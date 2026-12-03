import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/butterflix_theme.dart';
import 'cards.dart';
import 'common.dart';

/// Searches every signed-in server at once.
class SearchScreen extends ConsumerStatefulWidget {
  const SearchScreen({super.key});

  @override
  ConsumerState<SearchScreen> createState() => _SearchScreenState();
}

class _SearchScreenState extends ConsumerState<SearchScreen> {
  final _controller = TextEditingController();
  Timer? _debounce;
  String _query = '';

  @override
  void dispose() {
    _debounce?.cancel();
    _controller.dispose();
    super.dispose();
  }

  void _changed(String text) {
    _debounce?.cancel();
    _debounce = Timer(const Duration(milliseconds: 350), () {
      setState(() => _query = text.trim());
      _remember(text.trim());
    });
  }

  static const _recentKey = 'search.recent';

  List<String> get _recent => ref.read(prefsProvider).getStringList(_recentKey) ?? const [];

  /// Keeps the last eight searches (three letters or more) on this device.
  void _remember(String q) {
    if (q.length < 3) return;
    final list = [
      q,
      ..._recent.where((r) => r.toLowerCase() != q.toLowerCase() && !q.toLowerCase().startsWith(r.toLowerCase())),
    ];
    ref.read(prefsProvider).setStringList(_recentKey, list.take(8).toList());
  }

  void _use(String q) {
    _controller.text = q;
    _controller.selection = TextSelection.collapsed(offset: q.length);
    setState(() => _query = q);
  }

  @override
  Widget build(BuildContext context) {
    final look = context.look;
    final top = MediaQuery.paddingOf(context).top;
    final side = context.isWide ? 48.0 : 16.0;
    final results = ref.watch(searchProvider(_query));

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: EdgeInsets.fromLTRB(side, top + 20, side, 16),
          sliver: SliverToBoxAdapter(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text('Search', style: Theme.of(context).textTheme.headlineMedium),
                const SizedBox(height: 16),
                ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 640),
                  child: TextField(
                    controller: _controller,
                    autofocus: context.isWide,
                    onChanged: _changed,
                    onSubmitted: (q) {
                      setState(() => _query = q.trim());
                      _remember(q.trim());
                    },
                    textInputAction: TextInputAction.search,
                    decoration: InputDecoration(
                      hintText: 'Movies, shows, episodes, albums',
                      prefixIcon: const Icon(Icons.search_rounded),
                      suffixIcon: _controller.text.isEmpty
                          ? null
                          : IconButton(
                              tooltip: 'Clear',
                              icon: const Icon(Icons.close_rounded),
                              onPressed: () {
                                _controller.clear();
                                setState(() => _query = '');
                              },
                            ),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
        ...results.when(
          loading: () => [const SliverToBoxAdapter(child: Center(child: CircularProgressIndicator()))],
          error: (e, _) => [
            SliverToBoxAdapter(
              child: CenteredMessage(icon: Icons.error_outline, title: 'Search failed', body: '$e'),
            ),
          ],
          data: (items) {
            if (_query.length < 2) {
              final recent = _recent;
              return [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: recent.isEmpty
                        ? Text('Searches every server you are signed in to.', style: TextStyle(color: look.textDim))
                        : Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Row(
                                children: [
                                  Text('Recent', style: Theme.of(context).textTheme.titleMedium),
                                  const Spacer(),
                                  TextButton(
                                    onPressed: () {
                                      ref.read(prefsProvider).remove(_recentKey);
                                      setState(() {});
                                    },
                                    child: const Text('Clear'),
                                  ),
                                ],
                              ),
                              const SizedBox(height: 8),
                              Wrap(
                                spacing: 8,
                                runSpacing: 8,
                                children: [
                                  for (final r in recent)
                                    ActionChip(
                                      avatar: const Icon(Icons.history_rounded, size: 16),
                                      label: Text(r),
                                      onPressed: () => _use(r),
                                    ),
                                ],
                              ),
                            ],
                          ),
                  ),
                ),
              ];
            }
            if (items.isEmpty) {
              return [
                SliverToBoxAdapter(
                  child: CenteredMessage(icon: Icons.search_off_rounded, title: 'Nothing found for "$_query"'),
                ),
              ];
            }
            // One row per kind, best matches first within each.
            List<MediaItem> of(Set<MediaType> types) => items.where((i) => types.contains(i.type)).toList();
            final groups = [
              ('Movies', of({MediaType.movie, MediaType.video}), RowShape.poster),
              ('Shows', of({MediaType.series}), RowShape.poster),
              ('Episodes', of({MediaType.episode}), RowShape.landscape),
              ('Collections', of({MediaType.collection, MediaType.folder, MediaType.playlist}), RowShape.poster),
              ('Albums', of({MediaType.album, MediaType.artist}), RowShape.square),
            ].where((g) => g.$2.isNotEmpty);
            return [
              SliverList.list(
                children: [
                  for (final (title, list, shape) in groups)
                    MediaRow(
                      row: HomeRow(title: '$title  ·  ${list.length}', items: list, shape: shape),
                      sidePadding: side,
                    ),
                ],
              ),
            ];
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 48)),
      ],
    );
  }
}
