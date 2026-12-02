import 'dart:async';

import 'package:material_ui/material_ui.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../core/models.dart';
import '../core/state.dart';
import '../theme/mediafy_theme.dart';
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
    _debounce = Timer(const Duration(milliseconds: 350), () => setState(() => _query = text.trim()));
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
              return [
                SliverToBoxAdapter(
                  child: Padding(
                    padding: EdgeInsets.symmetric(horizontal: side),
                    child: Text('Type at least two letters.', style: TextStyle(color: look.textDim)),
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
            return [
              SliverPadding(
                padding: EdgeInsets.symmetric(horizontal: side),
                sliver: SliverGrid.builder(
                  gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
                    maxCrossAxisExtent: context.isWide ? 190 : 140,
                    mainAxisSpacing: 18,
                    crossAxisSpacing: 16,
                    childAspectRatio: 0.56,
                  ),
                  itemCount: items.length,
                  itemBuilder: (context, i) => LayoutBuilder(
                    builder: (context, box) =>
                        PosterCard(item: items[i], width: box.maxWidth, square: items[i].type == MediaType.album),
                  ),
                ),
              ),
            ];
          },
        ),
        const SliverToBoxAdapter(child: SizedBox(height: 48)),
      ],
    );
  }
}
